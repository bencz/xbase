/* The poller of sockets on Windows (platform.h): WSAPoll over the sockets armed, each one shot (reported once, then
 * dropped until armed again). A wake is a datagram to a loopback socket of the poller's own, which every wait also
 * polls. The armed sockets are an array under a lock, copied for each wait; a wait polls them all, so its cost grows
 * with the sockets that wait (an I/O completion port is the poller for many). WSAPoll before Windows 10 2004 reports
 * no connection that failed: the sockets that wait to write are reported ready every WRITE_SLICE_MS (a deadline that
 * wakes do not move), and the operation's try looks (one that finds nothing waits again). */
#define _WIN32_WINNT 0x0602
#include "platform/os.h"

#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>

#include <stdlib.h>
#include <string.h>

enum { WRITE_SLICE_MS = 100 };

typedef struct armed {
  SOCKET s;
  void *key;
  uint32_t want;
} armed;

struct xb_poller_impl {
  SRWLOCK lock;
  armed *list;
  uint32_t count, cap;
  SOCKET wake;         /* the loopback datagram socket a wake writes to */
  struct sockaddr_in wakeAt;
  int64_t writeDue;    /* when the sockets that wait to write are reported (0: none wait); the waiter's alone */
};

int xb_platform_poller_open(xb_poller *p) {
  *p = NULL;
  if (!xb_os_net_start()) return 0;
  struct xb_poller_impl *q = calloc(1, sizeof *q);
  if (!q) return 0;
  InitializeSRWLock(&q->lock);
  q->wake = WSASocketW(AF_INET, SOCK_DGRAM, 0, NULL, 0, WSA_FLAG_NO_HANDLE_INHERIT);
  q->wakeAt.sin_family = AF_INET;
  q->wakeAt.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  int len = (int)sizeof q->wakeAt;
  u_long on = 1;
  if (q->wake == INVALID_SOCKET || bind(q->wake, (struct sockaddr *)&q->wakeAt, len) != 0 ||
      getsockname(q->wake, (struct sockaddr *)&q->wakeAt, &len) != 0 || ioctlsocket(q->wake, (long)FIONBIO, &on) != 0) {
    if (q->wake != INVALID_SOCKET) closesocket(q->wake);
    free(q);
    return 0;
  }
  *p = q;
  return 1;
}

int xb_platform_poller_arm(xb_poller p, xb_socket s, void *key, uint32_t want, int *added) {
  int ok = 1;
  AcquireSRWLockExclusive(&p->lock);
  uint32_t i = 0;
  while (i < p->count && p->list[i].s != (SOCKET)s) ++i;
  if (i == p->count) {
    if (p->count == p->cap) {
      uint32_t cap = p->cap ? 2 * p->cap : 16;
      armed *grown = realloc(p->list, cap * sizeof *grown);
      if (!grown) ok = 0;
      else {
        p->list = grown;
        p->cap = cap;
      }
    }
    if (ok) ++p->count;
  }
  if (ok) {
    p->list[i].s = (SOCKET)s;
    p->list[i].key = key;
    p->list[i].want = want;
    *added = 1;
  }
  ReleaseSRWLockExclusive(&p->lock);
  if (ok) xb_platform_poller_wake(p); /* a wait polling the sockets of before polls this one too */
  return ok;
}

/* Socket `s` of `key` dropped from the armed ones (the lock held): a socket closed meanwhile whose number the system
 * gave to another one, armed since, is that one's, under its own key. */
static void drop(xb_poller p, SOCKET s, const void *key) {
  for (uint32_t i = 0; i < p->count; ++i)
    if (p->list[i].s == s && p->list[i].key == key) {
      p->list[i] = p->list[--p->count];
      return;
    }
}

void xb_platform_poller_forget(xb_poller p, xb_socket s) {
  AcquireSRWLockExclusive(&p->lock);
  for (uint32_t i = 0; i < p->count; ++i)
    if (p->list[i].s == (SOCKET)s) {
      p->list[i] = p->list[--p->count];
      break;
    }
  ReleaseSRWLockExclusive(&p->lock);
}

int xb_os_poller_wait(xb_poller p, xb_poll_event *events, int max, int64_t ns) {
  AcquireSRWLockShared(&p->lock);
  uint32_t n = p->count, writers = 0;
  WSAPOLLFD *fds = malloc((n + 1) * sizeof *fds);
  armed *copy = malloc((n + 1) * sizeof *copy);
  if (fds && copy) {
    for (uint32_t i = 0; i < n; ++i) {
      copy[i] = p->list[i];
      fds[i].fd = p->list[i].s;
      fds[i].events = (SHORT)(((p->list[i].want & XB_POLL_READ) ? POLLRDNORM : 0) |
                              ((p->list[i].want & XB_POLL_WRITE) ? POLLWRNORM : 0));
      fds[i].revents = 0;
      if (p->list[i].want & XB_POLL_WRITE) ++writers;
    }
  }
  ReleaseSRWLockShared(&p->lock);
  if (!fds || !copy) {
    free(fds);
    free(copy);
    return 0;
  }
  fds[n].fd = p->wake;
  fds[n].events = POLLRDNORM;
  fds[n].revents = 0;
  int64_t now = xb_platform_monotonic_ns();
  if (!writers) p->writeDue = 0;
  else if (!p->writeDue) p->writeDue = now + WRITE_SLICE_MS * XB_NS_PER_MS;
  if (writers && (ns < 0 || ns > p->writeDue - now)) ns = p->writeDue > now ? p->writeDue - now : 0;
  int r = WSAPoll(fds, n + 1, xb_os_wait_ms(ns));
  if (writers && xb_platform_monotonic_ns() >= p->writeDue) { /* the slice over: the sockets that wait to write */
    p->writeDue = 0;
    for (uint32_t i = 0; i < n; ++i)
      if (copy[i].want & XB_POLL_WRITE) fds[i].revents |= POLLWRNORM;
    r = 1;
  }
  int out = 0;
  if (r > 0) {
    if (fds[n].revents) { /* the wake: taken back */
      char buf[16];
      while (recv(p->wake, buf, (int)sizeof buf, 0) > 0) {
      }
    }
    AcquireSRWLockExclusive(&p->lock);
    for (uint32_t i = 0; i < n && out < max; ++i) { /* the rest stay armed: the next wait reports them again */
      SHORT e = fds[i].revents;
      if (!e) continue;
      uint32_t ready = 0;
      if (e & (POLLRDNORM | POLLHUP | POLLERR)) ready |= XB_POLL_READ;
      if (e & (POLLWRNORM | POLLHUP | POLLERR)) ready |= XB_POLL_WRITE;
      drop(p, copy[i].s, copy[i].key); /* one shot */
      events[out].key = copy[i].key;
      events[out].ready = ready;
      ++out;
    }
    ReleaseSRWLockExclusive(&p->lock);
  }
  free(fds);
  free(copy);
  return out;
}

void xb_platform_poller_wake(xb_poller p) {
  char b = 0;
  sendto(p->wake, &b, 1, 0, (const struct sockaddr *)&p->wakeAt, (int)sizeof p->wakeAt);
}

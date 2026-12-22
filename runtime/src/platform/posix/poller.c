/* The poller of sockets on POSIX systems (platform.h): epoll on Linux, kqueue on macOS and the BSDs. A socket's
 * interest is armed one shot (EPOLLONESHOT, EV_ONESHOT): reported once, then nothing until armed again, so that the
 * layer above (runtime/src/io) arms it while someone waits and an event never comes for a socket no one waits on. A
 * wake ends a wait from another thread: an eventfd on Linux, EVFILT_USER on kqueue (a pipe where it has none). The
 * wait itself blocks (os.h). Both are readiness pollers: no slots, an operation is the socket's own non-blocking call,
 * tried when the socket is ready. */
#if defined(__linux__)
#define _GNU_SOURCE
#endif

#include "platform/os.h"

#include <errno.h>
#include <stdlib.h>
#include <unistd.h>

#if defined(__linux__)
#include <sys/epoll.h>
#include <sys/eventfd.h>
#else
#include <fcntl.h>
#include <sys/types.h>
#include <sys/event.h>
#include <sys/time.h>
#endif

struct xb_poller_impl {
  int fd;      /* the epoll or kqueue descriptor */
  int wakeFd;  /* the eventfd that ends a wait (Linux), the pipe's read end (a kqueue without EVFILT_USER) */
  int wakeOut; /* the pipe's write end */
};

#if defined(__linux__)

int xb_platform_poller_open(xb_poller *p) {
  *p = NULL;
  struct xb_poller_impl *q = calloc(1, sizeof *q);
  if (!q) return 0;
  q->fd = epoll_create1(EPOLL_CLOEXEC);
  q->wakeOut = -1;
  q->wakeFd = eventfd(0, EFD_NONBLOCK | EFD_CLOEXEC);
  struct epoll_event ev = {EPOLLIN, {.ptr = NULL}}; /* the wake: level-triggered, its key NULL */
  if (q->fd < 0 || q->wakeFd < 0 || epoll_ctl(q->fd, EPOLL_CTL_ADD, q->wakeFd, &ev) != 0) {
    if (q->fd >= 0) close(q->fd);
    if (q->wakeFd >= 0) close(q->wakeFd);
    free(q);
    return 0;
  }
  *p = q;
  return 1;
}

int xb_platform_poller_arm(xb_poller p, xb_socket s, void *key, uint32_t want, int *added) {
  struct epoll_event ev;
  ev.events = EPOLLONESHOT | ((want & XB_POLL_READ) ? EPOLLIN | EPOLLRDHUP : 0u) |
              ((want & XB_POLL_WRITE) ? EPOLLOUT : 0u);
  ev.data.ptr = key;
  if (!*added) {
    if (epoll_ctl(p->fd, EPOLL_CTL_ADD, (int)s, &ev) != 0) return 0;
    *added = 1;
    return 1;
  }
  return epoll_ctl(p->fd, EPOLL_CTL_MOD, (int)s, &ev) == 0;
}

void xb_platform_poller_forget(xb_poller p, xb_socket s) {
  struct epoll_event ev = {0, {.ptr = NULL}};
  epoll_ctl(p->fd, EPOLL_CTL_DEL, (int)s, &ev);
}

int xb_os_poller_wait(xb_poller p, xb_poll_event *events, int max, int64_t ns) {
  struct epoll_event got[XB_POLL_EVENTS];
  if (max > XB_POLL_EVENTS) max = XB_POLL_EVENTS;
  int ms = xb_os_wait_ms(ns);
  int n;
  do {
    n = epoll_wait(p->fd, got, max, ms);
  } while (n < 0 && errno == EINTR);
  int out = 0;
  for (int i = 0; i < n; ++i) {
    if (!got[i].data.ptr) { /* the wake: taken back */
      uint64_t v;
      while (read(p->wakeFd, &v, sizeof v) > 0) {
      }
      continue;
    }
    uint32_t e = got[i].events, ready = 0;
    if (e & (EPOLLIN | EPOLLRDHUP | EPOLLHUP | EPOLLERR)) ready |= XB_POLL_READ;
    if (e & (EPOLLOUT | EPOLLHUP | EPOLLERR)) ready |= XB_POLL_WRITE;
    events[out].key = got[i].data.ptr;
    events[out].ready = ready;
    ++out;
  }
  return out;
}

void xb_platform_poller_wake(xb_poller p) {
  uint64_t one = 1;
  ssize_t r = write(p->wakeFd, &one, sizeof one); /* full (EAGAIN): a wake is pending already */
  (void)r;
}

#else

/* The wake: EVFILT_USER where kqueue has it, else a pipe whose read end the poller watches. */
#if defined(EVFILT_USER)
#define WAKE_USER 1
#else
#define WAKE_USER 0
#endif

int xb_platform_poller_open(xb_poller *p) {
  *p = NULL;
  struct xb_poller_impl *q = calloc(1, sizeof *q);
  if (!q) return 0;
  q->fd = kqueue();
  q->wakeFd = q->wakeOut = -1;
  struct kevent ev;
  int ok = q->fd >= 0 && fcntl(q->fd, F_SETFD, FD_CLOEXEC) == 0;
#if WAKE_USER
  EV_SET(&ev, 0, EVFILT_USER, EV_ADD | EV_CLEAR, 0, 0, NULL); /* its key NULL */
#else
  int ends[2] = {-1, -1};
  if (ok && pipe(ends) == 0) {
    q->wakeFd = ends[0];
    q->wakeOut = ends[1];
    for (int k = 0; k < 2; ++k)
      ok = ok && fcntl(ends[k], F_SETFD, FD_CLOEXEC) == 0 && fcntl(ends[k], F_SETFL, O_NONBLOCK) == 0;
  } else {
    ok = 0;
  }
  EV_SET(&ev, (uintptr_t)q->wakeFd, EVFILT_READ, EV_ADD, 0, 0, NULL); /* level-triggered, its key NULL */
#endif
  if (!ok || kevent(q->fd, &ev, 1, NULL, 0, NULL) != 0) {
    if (q->fd >= 0) close(q->fd);
    if (q->wakeFd >= 0) close(q->wakeFd);
    if (q->wakeOut >= 0) close(q->wakeOut);
    free(q);
    return 0;
  }
  *p = q;
  return 1;
}

/* Both filters set at once, the one not wanted disabled (EV_ADD changes a filter there already and adds one that is
 * not, so that neither fails for a filter's absence): an event never comes for a direction no one waits on. */
int xb_platform_poller_arm(xb_poller p, xb_socket s, void *key, uint32_t want, int *added) {
  struct kevent ev[2];
  EV_SET(&ev[0], (uintptr_t)s, EVFILT_READ, EV_ADD | EV_ONESHOT | ((want & XB_POLL_READ) ? EV_ENABLE : EV_DISABLE), 0,
         0, key);
  EV_SET(&ev[1], (uintptr_t)s, EVFILT_WRITE, EV_ADD | EV_ONESHOT | ((want & XB_POLL_WRITE) ? EV_ENABLE : EV_DISABLE),
         0, 0, key);
  if (kevent(p->fd, ev, 2, NULL, 0, NULL) != 0) return 0;
  *added = 1;
  return 1;
}

void xb_platform_poller_forget(xb_poller p, xb_socket s) {
  struct kevent ev[2];
  EV_SET(&ev[0], (uintptr_t)s, EVFILT_READ, EV_DELETE, 0, 0, NULL);
  EV_SET(&ev[1], (uintptr_t)s, EVFILT_WRITE, EV_DELETE, 0, 0, NULL);
  for (int i = 0; i < 2; ++i) kevent(p->fd, &ev[i], 1, NULL, 0, NULL); /* one fired already (one shot): ENOENT */
}

int xb_os_poller_wait(xb_poller p, xb_poll_event *events, int max, int64_t ns) {
  struct kevent got[XB_POLL_EVENTS];
  struct timespec ts, *limit = NULL;
  if (max > XB_POLL_EVENTS) max = XB_POLL_EVENTS;
  if (ns >= 0) {
    ts.tv_sec = (time_t)(ns / XB_NS_PER_SEC);
    ts.tv_nsec = (long)(ns % XB_NS_PER_SEC);
    limit = &ts;
  }
  int n;
  do {
    n = kevent(p->fd, NULL, 0, got, max, limit);
  } while (n < 0 && errno == EINTR);
  int out = 0;
  for (int i = 0; i < n; ++i) {
    if (!got[i].udata) { /* the wake: EV_CLEAR took it back, or the pipe is drained */
#if !WAKE_USER
      char buf[64];
      while (read(p->wakeFd, buf, sizeof buf) > 0) {
      }
#endif
      continue;
    }
    uint32_t ready = got[i].filter == EVFILT_READ ? XB_POLL_READ : XB_POLL_WRITE;
    if (got[i].flags & (EV_EOF | EV_ERROR)) ready |= XB_POLL_READ | XB_POLL_WRITE;
    events[out].key = got[i].udata;
    events[out].ready = ready;
    ++out;
  }
  return out;
}

void xb_platform_poller_wake(xb_poller p) {
#if WAKE_USER
  struct kevent ev;
  EV_SET(&ev, 0, EVFILT_USER, 0, NOTE_TRIGGER, 0, NULL);
  kevent(p->fd, &ev, 1, NULL, 0, NULL);
#else
  char b = 0;
  ssize_t r = write(p->wakeOut, &b, 1); /* full (EAGAIN): a wake is pending already */
  (void)r;
#endif
}

#endif

int xb_platform_poller_completes(void) { return 0; }

int xb_platform_poller_attach(xb_poller p, xb_socket s, void *key, xb_poll_slot *slots[2]) {
  (void)p;
  (void)s;
  (void)key;
  slots[0] = slots[1] = NULL;
  return 1;
}

/* No slot is ever given out: nothing to abandon, to look at or to give back. */
void xb_platform_poller_abandon(xb_poll_slot *slot) { (void)slot; }
int xb_platform_poller_slot_state(const xb_poll_slot *slot) {
  (void)slot;
  return XB_SLOT_FREE;
}
void xb_platform_poller_detach(xb_poll_slot *slot) { (void)slot; }
void xb_platform_poller_take_only(xb_poll_slot *slot, int on) {
  (void)slot;
  (void)on;
}
int xb_platform_poller_owed(xb_poller p) {
  (void)p;
  return 0;
}

int xb_platform_io_accept(xb_poll_slot *slot, xb_socket s, xb_socket *out, xb_sock_error *err) {
  (void)slot;
  return xb_platform_socket_accept(s, out, err);
}

int xb_platform_io_connect(xb_poll_slot *slot, xb_socket s, const xb_sockaddr *a, xb_sock_error *err) {
  (void)slot;
  return xb_platform_socket_connect(s, a, err);
}

int xb_platform_io_connected(xb_poll_slot *slot, xb_socket s, xb_sock_error *err) {
  (void)slot;
  return xb_platform_socket_connected(s, err);
}

int64_t xb_platform_io_recv(xb_poll_slot *slot, xb_socket s, void *buf, size_t n, xb_sockaddr *from,
                            xb_sock_error *err) {
  (void)slot;
  return xb_platform_socket_recv(s, buf, n, from, err);
}

int64_t xb_platform_io_send(xb_poll_slot *slot, xb_socket s, const void *buf, size_t n, const xb_sockaddr *to,
                            xb_sock_error *err) {
  (void)slot;
  return xb_platform_socket_send(s, buf, n, to, err);
}

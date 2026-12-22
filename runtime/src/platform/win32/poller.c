/* The poller of sockets on Windows (platform.h): an I/O completion port, a completion poller. A socket the reactor
 * gives it (xb_platform_poller_attach) is associated with the port and gets two slots, each the place of one
 * overlapped operation at a time (WSARecv, WSARecvFrom and AcceptEx in its read slot; WSASend, WSASendTo and ConnectEx
 * in its write slot), whose OVERLAPPED, buffers and addresses are the slot's own memory: the system never writes into
 * the collector's memory, and a send's bytes are copied there (at most SEND_CHUNK of them at a time). The slot is the
 * completion's lpOverlapped, so its packet names it. Where the socket's provider gives real handles
 * (XP1_IFS_HANDLES), FILE_SKIP_COMPLETION_PORT_ON_SUCCESS is set: an operation that succeeds at once queues no packet
 * and is taken in the call; elsewhere every operation's packet comes, even one that succeeded at once.
 *
 * A slot is free, under way (its packet to come) or done (a result to take: read from the system with
 * WSAGetOverlappedResult by the line holder, who has the socket in use). The port's wait moves a slot from under way
 * to done and gives its line as the event of its key; the slot's state, a word, also carries `SLOT_DETACHED` (its
 * socket gone): the wait and the detach each change that word with one atomic step, so that exactly one of them frees
 * the slot, the wait when its packet comes after the detach (no event then), the detach when no packet is to come. An
 * operation canceled (abandoned) is CancelIoEx'ed; its packet still comes, aborted or with what it took. The count of
 * operations under way (`owed`) keeps the reactor waiting on the port until every packet came. A wake is a packet of
 * no OVERLAPPED, one at a time (`woken`). */
#define _WIN32_WINNT 0x0602
#include "platform/os.h"
#include "platform/atomic.h"
#include "platform/win32/net.h"

#include "socket.ch"

#define WIN32_NO_STATUS /* the status codes from ntstatus.h instead (a packet's status: STATUS_CANCELLED) */
#include <winsock2.h>
#include <ws2tcpip.h>
#include <mswsock.h>
#include <windows.h>
#undef WIN32_NO_STATUS
#include <ntstatus.h>

#include <limits.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

/* A send copies at most SEND_CHUNK bytes into its slot at a time; a slot keeps a buffer up to SLOT_KEPT bytes between
 * operations. A datagram is received whole into DATAGRAM_ROOM bytes (more than UDP carries), then cut to the size
 * asked: the system never cuts it (WSAEMSGSIZE), whose completion the port is not reliably told about when it comes
 * at once. AcceptEx writes each address with 16 bytes more than the largest of the transport (ADDRESS_ROOM). The
 * port lets any number of its threads run (PORT_THREADS): workers that once waited on it run tasks meanwhile, and a
 * limit would keep the one waiting there from waking. */
enum {
  SEND_CHUNK = 1024 * 1024,
  DATAGRAM_ROOM = 64 * 1024,
  SLOT_KEPT = DATAGRAM_ROOM,
  ADDRESS_ROOM = (int)sizeof(SOCKADDR_STORAGE) + 16
};
#define PORT_THREADS ((DWORD)INT32_MAX)

/* The state word: XB_SLOT_FREE, XB_SLOT_UNDER_WAY or XB_SLOT_DONE (one more than under way: the wait adds 1), with
 * SLOT_DETACHED. */
enum { SLOT_STATE = 3u, SLOT_DETACHED = 4u };
_Static_assert(XB_SLOT_DONE == XB_SLOT_UNDER_WAY + 1, "the wait moves a slot from under way to done by adding 1");

/* What a slot's operation is. */
enum { SLOT_NONE, SLOT_ACCEPT, SLOT_CONNECT, SLOT_RECV, SLOT_SEND };

struct xb_poller_impl {
  HANDLE port;
  uint32_t woken; /* a wake's packet is queued */
  uint32_t owed;  /* operations under way: their packets still to come */
};

struct xb_poll_slot {
  OVERLAPPED ov; /* first: a packet's lpOverlapped is its slot */
  struct xb_poller_impl *poller;
  void *key;
  SOCKET s;
  uint32_t line;  /* XB_POLL_READ or XB_POLL_WRITE: its events' */
  uint32_t state; /* the state word */
  int kind;       /* the operation under way or done */
  uint32_t orphan;   /* abandoned: what is under way or done is no operation's */
  uint32_t canceled; /* its packet says it was canceled (the wait's, before the slot is done) */
  int skip;       /* an operation that succeeds at once queues no packet */
  int family;     /* AF_INET or AF_INET6 */
  int taken;      /* the result read (`bytes`, `error`) */
  int takeOnly;   /* a result there is taken, none started (xb_platform_poller_take_only) */
  DWORD bytes;
  int error;      /* the system's code of the result, 0 for none */
  char *buf;      /* a receive's bytes (`bytes`, given from `off`), a send's copy, an accept's addresses */
  size_t cap, off;
  SOCKADDR_STORAGE from; /* a datagram's sender */
  INT fromLen;
  DWORD flags;
  SOCKET accepted;       /* the socket an accept takes the connection on */
  LPFN_ACCEPTEX acceptEx; /* the extensions, asked of the socket at its first accept or connect */
  LPFN_CONNECTEX connectEx;
};

int xb_platform_poller_open(xb_poller *p) {
  *p = NULL;
  if (!xb_os_net_start()) return 0;
  struct xb_poller_impl *q = calloc(1, sizeof *q);
  if (!q) return 0;
  q->port = CreateIoCompletionPort(INVALID_HANDLE_VALUE, NULL, 0, PORT_THREADS);
  if (!q->port) {
    free(q);
    return 0;
  }
  *p = q;
  return 1;
}

/* Nothing to arm: an operation's completion is its event. */
int xb_platform_poller_arm(xb_poller p, xb_socket s, void *key, uint32_t want, int *added) {
  (void)p;
  (void)s;
  (void)key;
  (void)want;
  *added = 1;
  return 1;
}

/* Nothing to forget: the socket's close ends what is under way in its slots. */
void xb_platform_poller_forget(xb_poller p, xb_socket s) {
  (void)p;
  (void)s;
}

int xb_platform_poller_completes(void) { return 1; }

int xb_platform_poller_attach(xb_poller p, xb_socket s, void *key, xb_poll_slot *slots[2]) {
  slots[0] = slots[1] = NULL;
  WSAPROTOCOL_INFOW info;
  int len = (int)sizeof info;
  if (getsockopt((SOCKET)s, SOL_SOCKET, SO_PROTOCOL_INFOW, (char *)&info, &len) != 0) return 0;
  xb_poll_slot *made[2] = {calloc(1, sizeof(xb_poll_slot)), calloc(1, sizeof(xb_poll_slot))};
  if (!made[0] || !made[1] || !CreateIoCompletionPort((HANDLE)s, p->port, 0, 0)) {
    free(made[0]);
    free(made[1]);
    return 0;
  }
  int skip = (info.dwServiceFlags1 & XP1_IFS_HANDLES) &&
             SetFileCompletionNotificationModes((HANDLE)s, FILE_SKIP_COMPLETION_PORT_ON_SUCCESS);
  for (int k = 0; k < 2; ++k) {
    made[k]->poller = p;
    made[k]->key = key;
    made[k]->s = (SOCKET)s;
    made[k]->line = k ? XB_POLL_WRITE : XB_POLL_READ;
    made[k]->skip = skip;
    made[k]->family = info.iAddressFamily;
    made[k]->accepted = INVALID_SOCKET;
    slots[k] = made[k];
  }
  return 1;
}

static void slot_free(xb_poll_slot *q) {
  if (q->accepted != INVALID_SOCKET) closesocket(q->accepted);
  free(q->buf);
  free(q);
}

static int raw_state(const xb_poll_slot *q) { return (int)(xb_atomic_load32(&q->state, XB_ACQUIRE) & SLOT_STATE); }

/* Whether the slot's operation was abandoned, then canceled before it took anything: it leaves no result. */
static int voided(const xb_poll_slot *q) {
  return xb_atomic_load32(&q->canceled, XB_RELAXED) && xb_atomic_load32(&q->orphan, XB_ACQUIRE);
}

/* A voided result is no result: the slot is free as far as anyone asks (its next operation clears it). */
int xb_platform_poller_slot_state(const xb_poll_slot *q) {
  int st = raw_state(q);
  return st == XB_SLOT_DONE && voided(q) ? XB_SLOT_FREE : st;
}

void xb_platform_poller_abandon(xb_poll_slot *q) {
  xb_atomic_store32(&q->orphan, 1, XB_RELEASE);
  if (raw_state(q) == XB_SLOT_UNDER_WAY) CancelIoEx((HANDLE)q->s, &q->ov);
}

void xb_platform_poller_detach(xb_poll_slot *q) {
  if ((xb_atomic_or32(&q->state, SLOT_DETACHED, XB_ACQ_REL) & SLOT_STATE) != XB_SLOT_UNDER_WAY) slot_free(q);
}

void xb_platform_poller_take_only(xb_poll_slot *q, int on) { q->takeOnly = on; }

int xb_platform_poller_owed(xb_poller p) { return xb_atomic_load32(&p->owed, XB_ACQUIRE) != 0; }

int xb_os_poller_wait(xb_poller p, xb_poll_event *events, int max, int64_t ns) {
  OVERLAPPED_ENTRY got[XB_POLL_EVENTS];
  ULONG n = 0;
  if (max > XB_POLL_EVENTS) max = XB_POLL_EVENTS;
  if (!GetQueuedCompletionStatusEx(p->port, got, (ULONG)max, &n, (DWORD)xb_os_wait_ms(ns), FALSE)) return 0;
  int out = 0;
  for (ULONG i = 0; i < n; ++i) {
    if (!got[i].lpOverlapped) { /* a wake: the next one queues a packet again */
      xb_atomic_store32(&p->woken, 0, XB_RELEASE);
      continue;
    }
    xb_poll_slot *q = (xb_poll_slot *)got[i].lpOverlapped;
    void *key = q->key; /* read first: once done, a socket given back may free the slot at once */
    uint32_t line = q->line;
    /* the status is the 32-bit NTSTATUS the system wrote (the field is wider on 64-bit systems) */
    xb_atomic_store32(&q->canceled, (uint32_t)q->ov.Internal == (uint32_t)STATUS_CANCELLED, XB_RELAXED);
    xb_atomic_add32(&p->owed, (uint32_t)-1, XB_ACQ_REL);
    if (xb_atomic_add32(&q->state, 1, XB_ACQ_REL) & SLOT_DETACHED) { /* under way to done */
      slot_free(q);
      continue;
    }
    events[out].key = key;
    events[out].ready = line;
    ++out;
  }
  return out;
}

void xb_platform_poller_wake(xb_poller p) {
  uint32_t none = 0;
  if (xb_atomic_cas32(&p->woken, &none, 1, XB_ACQ_REL) && !PostQueuedCompletionStatus(p->port, 0, 0, NULL))
    xb_atomic_store32(&p->woken, 0, XB_RELEASE);
}

/* The slot's buffer of at least `n` bytes (the slot free): 0 when there is no memory. */
static int room(xb_poll_slot *q, size_t n) {
  if (q->buf && q->cap >= n) return 1;
  char *b = malloc(n ? n : 1);
  if (!b) return 0;
  free(q->buf);
  q->buf = b;
  q->cap = n;
  return 1;
}

/* An operation of `kind` about to start in the slot: under way until its call says otherwise. */
static void starting(xb_poll_slot *q, int kind) {
  memset(&q->ov, 0, sizeof q->ov);
  q->kind = kind;
  xb_atomic_store32(&q->orphan, 0, XB_RELAXED);
  xb_atomic_store32(&q->canceled, 0, XB_RELAXED);
  q->taken = 0;
  q->off = 0;
  xb_atomic_add32(&q->poller->owed, 1, XB_ACQ_REL);
  xb_atomic_store32(&q->state, XB_SLOT_UNDER_WAY, XB_RELEASE);
}

/* The call that started the slot's operation returned (`ok`: it succeeded at once with `bytes`; else its error `e`):
 * 1 when its result is in the slot already (no packet comes: it failed at once, or succeeded where none is queued
 * then), 0 when it is under way. */
static int started(xb_poll_slot *q, int ok, DWORD bytes, int e) {
  if (ok ? !q->skip : e == WSA_IO_PENDING) return 0;
  q->bytes = bytes;
  q->error = ok ? 0 : e;
  q->taken = 1;
  xb_atomic_add32(&q->poller->owed, (uint32_t)-1, XB_ACQ_REL);
  xb_atomic_store32(&q->state, XB_SLOT_DONE, XB_RELEASE);
  return 1;
}

/* The slot's state, its result read from the system once it is done. */
static int state_of(xb_poll_slot *q) {
  int st = raw_state(q);
  if (st == XB_SLOT_DONE && !q->taken) {
    DWORD bytes = 0, flags = 0;
    q->error = WSAGetOverlappedResult(q->s, &q->ov, &bytes, FALSE, &flags) ? 0 : WSAGetLastError();
    q->bytes = bytes;
    q->taken = 1;
  }
  return st;
}

/* The slot's result given up: free again (an accept's socket closed, a large buffer given back). */
static void drop(xb_poll_slot *q) {
  if (q->accepted != INVALID_SOCKET) {
    closesocket(q->accepted);
    q->accepted = INVALID_SOCKET;
  }
  if (q->cap > SLOT_KEPT) {
    free(q->buf);
    q->buf = NULL;
    q->cap = 0;
  }
  q->kind = SLOT_NONE;
  xb_atomic_store32(&q->state, XB_SLOT_FREE, XB_RELEASE);
}

/* Whether the slot's result is no one's to take: another kind of operation's, or voided. */
static int stale(const xb_poll_slot *q, int kind) { return q->kind != kind || voided(q); }

static void under_way(xb_sock_error *err) { xb_os_net_fail(err, WSAEWOULDBLOCK); }

/* A failure of the slot's operation, final: an error that reads as one still under way (too many operations under way
 * at once, a connection in progress elsewhere) is another error here, so that no one waits for a packet that does not
 * come. */
static void failed(xb_sock_error *err, int e) {
  xb_os_net_fail(err, e);
  if (err->code == SOCKET_EAGAIN) err->code = SOCKET_EOTHER;
}

/* An extension of the socket's provider (AcceptEx, ConnectEx) into `*fn` (`size` bytes), asked once. */
static int extension(SOCKET s, GUID id, void *fn, DWORD size, xb_sock_error *err) {
  DWORD bytes = 0;
  if (WSAIoctl(s, SIO_GET_EXTENSION_FUNCTION_POINTER, &id, sizeof id, fn, size, &bytes, NULL, NULL) == 0) return 1;
  failed(err, WSAGetLastError());
  return 0;
}

int xb_platform_io_accept(xb_poll_slot *q, xb_socket s, xb_socket *out, xb_sock_error *err) {
  if (!q) return xb_platform_socket_accept(s, out, err);
  *out = XB_SOCKET_NONE;
  for (;;) {
    int st = state_of(q);
    if (st == XB_SLOT_UNDER_WAY) {
      under_way(err);
      return 0;
    }
    if (st == XB_SLOT_DONE) {
      int e = q->error;
      if (stale(q, SLOT_ACCEPT) || e == WSAECONNRESET || e == ERROR_NETNAME_DELETED) { /* gone before it was taken */
        drop(q);
        continue;
      }
      SOCKET k = q->accepted;
      q->accepted = INVALID_SOCKET;
      drop(q);
      if (!e && setsockopt(k, SOL_SOCKET, SO_UPDATE_ACCEPT_CONTEXT, (const char *)&q->s, (int)sizeof q->s) != 0)
        e = WSAGetLastError();
      if (e) {
        if (k != INVALID_SOCKET) closesocket(k);
        failed(err, e);
        return 0;
      }
      *out = (xb_socket)k;
      xb_os_net_ok(err);
      return 1;
    }
    if (q->takeOnly) { /* nothing left to take */
      under_way(err);
      return 0;
    }
    GUID id = WSAID_ACCEPTEX;
    if (!q->acceptEx && !extension(q->s, id, &q->acceptEx, sizeof q->acceptEx, err)) return 0;
    if (q->accepted == INVALID_SOCKET) {
      xb_socket k;
      if (!xb_platform_socket_open(q->family == AF_INET6 ? SOCKET_IPV6 : SOCKET_IPV4, SOCKET_STREAM, &k, err))
        return 0;
      q->accepted = (SOCKET)k;
    }
    if (!room(q, 2 * ADDRESS_ROOM)) {
      failed(err, WSAENOBUFS);
      return 0;
    }
    starting(q, SLOT_ACCEPT);
    DWORD got = 0;
    BOOL ok = q->acceptEx(q->s, q->accepted, q->buf, 0, ADDRESS_ROOM, ADDRESS_ROOM, &got, &q->ov);
    if (!started(q, ok, got, ok ? 0 : WSAGetLastError())) {
      under_way(err);
      return 0;
    }
  }
}

/* The result of a connection that ended in the slot taken: made (the socket's context updated, so that its addresses
 * and shutdown work) or failed. */
static int connect_result(xb_poll_slot *q, xb_sock_error *err) {
  int e = q->error;
  drop(q);
  if (!e && setsockopt(q->s, SOL_SOCKET, SO_UPDATE_CONNECT_CONTEXT, NULL, 0) != 0) e = WSAGetLastError();
  if (e) {
    failed(err, e);
    return 0;
  }
  xb_os_net_ok(err);
  return 1;
}

/* The socket bound to any address of its family when it is not bound yet (ConnectEx takes only a bound socket). */
static int bound(xb_poll_slot *q, xb_sock_error *err) {
  SOCKADDR_STORAGE a;
  int len = (int)sizeof a;
  if (getsockname(q->s, (struct sockaddr *)&a, &len) == 0) return 1;
  int e = WSAGetLastError();
  if (e == WSAEINVAL) { /* not bound */
    memset(&a, 0, sizeof a);
    ((struct sockaddr *)&a)->sa_family = (u_short)q->family;
    len = q->family == AF_INET6 ? (int)sizeof(struct sockaddr_in6) : (int)sizeof(struct sockaddr_in);
    if (bind(q->s, (struct sockaddr *)&a, len) == 0) return 1;
    e = WSAGetLastError();
  }
  failed(err, e);
  return 0;
}

int xb_platform_io_connect(xb_poll_slot *q, xb_socket s, const xb_sockaddr *a, xb_sock_error *err) {
  if (!q) return xb_platform_socket_connect(s, a, err);
  int st = state_of(q);
  if (st == XB_SLOT_UNDER_WAY) { /* an earlier connection's, which this one waits for */
    under_way(err);
    return 0;
  }
  if (st == XB_SLOT_DONE) {
    xb_sock_error ignored;
    if (stale(q, SLOT_CONNECT)) drop(q);
    else connect_result(q, &ignored); /* an earlier connection's, which no one took */
  }
  GUID id = WSAID_CONNECTEX;
  if (!q->connectEx && !extension(q->s, id, &q->connectEx, sizeof q->connectEx, err)) return 0;
  if (!bound(q, err)) return 0;
  starting(q, SLOT_CONNECT);
  BOOL ok = q->connectEx(q->s, (const struct sockaddr *)a->bytes, (int)a->len, NULL, 0, NULL, &q->ov);
  if (!started(q, ok, 0, ok ? 0 : WSAGetLastError())) {
    under_way(err);
    return 0;
  }
  return connect_result(q, err);
}

int xb_platform_io_connected(xb_poll_slot *q, xb_socket s, xb_sock_error *err) {
  if (!q) return xb_platform_socket_connected(s, err);
  int st = state_of(q);
  if (st == XB_SLOT_UNDER_WAY) {
    under_way(err);
    return 0;
  }
  if (st == XB_SLOT_DONE && !stale(q, SLOT_CONNECT)) return connect_result(q, err);
  if (st == XB_SLOT_DONE) drop(q);
  return xb_platform_socket_connected(s, err); /* none started here: the socket's own state */
}

/* What a receive that ended in the slot took, given to the one asking (`n` bytes at most): a stream's bytes in
 * order, what is left kept for the next; a datagram whole, cut to `n` bytes (SOCKET_ETRUNCATED) when it is longer. */
static int64_t received(xb_poll_slot *q, void *buf, size_t n, xb_sockaddr *from, xb_sock_error *err) {
  int e = q->error;
  if (e && e != WSAEMSGSIZE) {
    drop(q);
    failed(err, e);
    return -1;
  }
  size_t have = q->bytes - q->off, take = have < n ? have : n;
  memcpy(buf, q->buf + q->off, take);
  if (from) {
    memcpy(from->bytes, &q->from, (size_t)q->fromLen);
    from->len = (uint32_t)q->fromLen;
    drop(q);
    if (e || have > n) { /* cut: its first bytes */
      err->code = SOCKET_ETRUNCATED;
      err->sys = WSAEMSGSIZE;
      return (int64_t)take;
    }
  } else {
    q->off += take;
    if (q->off >= q->bytes) drop(q); /* all given (the end of the stream: once) */
  }
  xb_os_net_ok(err);
  return (int64_t)take;
}

int64_t xb_platform_io_recv(xb_poll_slot *q, xb_socket s, void *buf, size_t n, xb_sockaddr *from,
                            xb_sock_error *err) {
  if (!q) return xb_platform_socket_recv(s, buf, n, from, err);
  for (;;) {
    int st = state_of(q);
    if (st == XB_SLOT_UNDER_WAY) {
      under_way(err);
      return -1;
    }
    if (st == XB_SLOT_DONE) {
      if (!stale(q, SLOT_RECV)) return received(q, buf, n, from, err);
      drop(q);
      continue;
    }
    if (q->takeOnly) { /* nothing left to take */
      under_way(err);
      return -1;
    }
    size_t ask = from && n < DATAGRAM_ROOM ? DATAGRAM_ROOM : n; /* a datagram: whole */
    ULONG want = ask > INT_MAX ? INT_MAX : (ULONG)ask;
    if (!room(q, want)) {
      failed(err, WSAENOBUFS);
      return -1;
    }
    starting(q, SLOT_RECV);
    WSABUF b = {want, q->buf};
    DWORD got = 0;
    int r;
    q->flags = 0;
    if (from) {
      q->fromLen = (INT)sizeof q->from;
      r = WSARecvFrom(q->s, &b, 1, &got, &q->flags, (struct sockaddr *)&q->from, &q->fromLen, &q->ov, NULL);
    } else {
      r = WSARecv(q->s, &b, 1, &got, &q->flags, &q->ov, NULL);
    }
    if (!started(q, r == 0, got, r == 0 ? 0 : WSAGetLastError())) {
      under_way(err);
      return -1;
    }
  }
}

int64_t xb_platform_io_send(xb_poll_slot *q, xb_socket s, const void *buf, size_t n, const xb_sockaddr *to,
                            xb_sock_error *err) {
  if (!q) return xb_platform_socket_send(s, buf, n, to, err);
  for (;;) {
    int st = state_of(q);
    if (st == XB_SLOT_UNDER_WAY) {
      under_way(err);
      return -1;
    }
    if (st == XB_SLOT_DONE) {
      if (stale(q, SLOT_SEND) || xb_atomic_load32(&q->orphan, XB_ACQUIRE)) { /* what it sent is not this one's */
        drop(q);
        continue;
      }
      int e = q->error;
      DWORD sent = q->bytes;
      drop(q);
      if (e) {
        failed(err, e);
        return -1;
      }
      xb_os_net_ok(err);
      return (int64_t)sent;
    }
    ULONG len = n > SEND_CHUNK ? SEND_CHUNK : (ULONG)n;
    if (!room(q, len)) {
      failed(err, WSAENOBUFS);
      return -1;
    }
    memcpy(q->buf, buf, len);
    starting(q, SLOT_SEND);
    WSABUF b = {len, q->buf};
    DWORD sent = 0;
    int r = to ? WSASendTo(q->s, &b, 1, &sent, 0, (const struct sockaddr *)to->bytes, (int)to->len, &q->ov, NULL)
               : WSASend(q->s, &b, 1, &sent, 0, &q->ov, NULL);
    if (!started(q, r == 0, sent, r == 0 ? 0 : WSAGetLastError())) {
      under_way(err);
      return -1;
    }
  }
}

/* Sockets on POSIX systems (platform.h): BSD sockets, every one non-blocking and closed on exec (from the call that
 * makes it where the system has SOCK_CLOEXEC; macOS sets it right after); a wait for one socket is poll(); a name
 * resolves through getaddrinfo, a close is close() (os.h: both may block, run by platform/blocking.c). */
#if defined(__linux__)
#define _GNU_SOURCE /* accept4 */
#elif defined(__NetBSD__)
#define _NETBSD_SOURCE
#endif

#include "platform/os.h"

#include "socket.ch"

#include <errno.h>
#include <fcntl.h>
#include <netdb.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/uio.h>
#include <unistd.h>

_Static_assert(sizeof(struct sockaddr_storage) <= XB_SOCKADDR_MAX, "xb_sockaddr holds any of the system's addresses");

/* Sockets made non-blocking and closed on exec by the call that makes them (accept4 too); macOS has neither. */
#if defined(SOCK_NONBLOCK) && defined(SOCK_CLOEXEC) && !defined(__APPLE__)
#define MADE_READY 1
#else
#define MADE_READY 0
#endif

/* The system's error `e` as the runtime's (socket.ch), kept in `*err` with the system's own. */
static void fail(xb_sock_error *err, int e) {
  int32_t code;
  switch (e) {
  case EAGAIN:
#if EWOULDBLOCK != EAGAIN
  case EWOULDBLOCK:
#endif
  case EINPROGRESS:
  case EALREADY: code = SOCKET_EAGAIN; break;
  case ECONNREFUSED: code = SOCKET_EREFUSED; break;
  case ECONNRESET: code = SOCKET_ERESET; break;
  case EPIPE:
  case ESHUTDOWN: code = SOCKET_ECLOSED; break;
  case ETIMEDOUT: code = SOCKET_ETIMEOUT; break;
  case EHOSTUNREACH:
  case ENETUNREACH:
  case ENETDOWN: code = SOCKET_EUNREACHABLE; break;
  case EADDRINUSE: code = SOCKET_EINUSE; break;
  case EADDRNOTAVAIL: code = SOCKET_ENOTAVAIL; break;
  case ENOTCONN: code = SOCKET_ENOTCONN; break;
  case ECONNABORTED: code = SOCKET_EABORTED; break;
  case EACCES:
  case EPERM: code = SOCKET_EACCESS; break;
  case ENOMEM:
  case ENOBUFS:
  case EMFILE:
  case ENFILE: code = SOCKET_ENOMEM; break;
  case EINVAL:
  case EBADF:
  case ENOTSOCK:
  case EDESTADDRREQ:
  case EISCONN: code = SOCKET_EINVALID; break;
  case EAFNOSUPPORT:
  case EPROTONOSUPPORT:
  case EOPNOTSUPP: code = SOCKET_EUNSUPPORTED; break;
  default: code = SOCKET_EOTHER; break;
  }
  err->code = code;
  err->sys = e;
}

static void ok(xb_sock_error *err) {
  err->code = SOCKET_OK;
  err->sys = 0;
}

int xb_os_net_start(void) { return 1; }

/* A descriptor the system made without the flags made non-blocking and closed on exec; a write to a closed peer an
 * error, not a signal, where that is the socket's option (SO_NOSIGPIPE; elsewhere each send says MSG_NOSIGNAL). */
static int prepared(int fd) {
#if !MADE_READY
  int fl = fcntl(fd, F_GETFL);
  if (fl < 0 || fcntl(fd, F_SETFL, fl | O_NONBLOCK) != 0 || fcntl(fd, F_SETFD, FD_CLOEXEC) != 0) return 0;
#endif
#ifdef SO_NOSIGPIPE
  int one = 1;
  if (setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof one) != 0) return 0;
#endif
  (void)fd;
  return 1;
}

int xb_platform_socket_open(int family, int kind, xb_socket *s, xb_sock_error *err) {
  int af = family == SOCKET_IPV6 ? AF_INET6 : family == SOCKET_IPV4 ? AF_INET : -1;
  int type = kind == SOCKET_DATAGRAM ? SOCK_DGRAM : kind == SOCKET_STREAM ? SOCK_STREAM : -1;
  *s = XB_SOCKET_NONE;
  if (af < 0 || type < 0) {
    fail(err, EAFNOSUPPORT);
    return 0;
  }
#if MADE_READY
  int fd = socket(af, type | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
#else
  int fd = socket(af, type, 0);
#endif
  if (fd < 0 || !prepared(fd)) {
    fail(err, errno);
    if (fd >= 0) close(fd);
    return 0;
  }
  *s = fd;
  ok(err);
  return 1;
}

int xb_platform_socket_bind(xb_socket s, const xb_sockaddr *a, xb_sock_error *err) {
  if (bind((int)s, (const struct sockaddr *)a->bytes, (socklen_t)a->len) != 0) {
    fail(err, errno);
    return 0;
  }
  ok(err);
  return 1;
}

int xb_platform_socket_listen(xb_socket s, int backlog, xb_sock_error *err) {
  if (listen((int)s, backlog > 0 ? backlog : SOMAXCONN) != 0) {
    fail(err, errno);
    return 0;
  }
  ok(err);
  return 1;
}

/* Whether an error of accept() belongs to the connection it took (gone already, or the network's state): the next
 * one is tried, as the systems' manuals ask. */
static int passing(int e) {
  switch (e) {
  case ECONNABORTED:
  case EINTR:
  case EPROTO:
  case ENETDOWN:
  case ENOPROTOOPT:
  case EHOSTUNREACH:
  case ENETUNREACH:
#ifdef EHOSTDOWN
  case EHOSTDOWN:
#endif
#ifdef ENONET
  case ENONET:
#endif
    return 1;
  default: return 0;
  }
}

int xb_platform_socket_accept(xb_socket s, xb_socket *out, xb_sock_error *err) {
  *out = XB_SOCKET_NONE;
  for (;;) {
#if MADE_READY
    int fd = accept4((int)s, NULL, NULL, SOCK_NONBLOCK | SOCK_CLOEXEC);
#else
    int fd = accept((int)s, NULL, NULL);
#endif
    if (fd >= 0 && prepared(fd)) {
      *out = fd;
      ok(err);
      return 1;
    }
    int e = errno;
    if (fd >= 0) close(fd);
    if (!passing(e)) {
      fail(err, e);
      return 0;
    }
  }
}

int xb_platform_socket_connect(xb_socket s, const xb_sockaddr *a, xb_sock_error *err) {
  if (connect((int)s, (const struct sockaddr *)a->bytes, (socklen_t)a->len) != 0) {
    fail(err, errno); /* EINPROGRESS: SOCKET_EAGAIN, finished when the socket can be written */
    return 0;
  }
  ok(err);
  return 1;
}

int xb_platform_socket_connected(xb_socket s, xb_sock_error *err) {
  int e = 0;
  socklen_t len = sizeof e;
  if (getsockopt((int)s, SOL_SOCKET, SO_ERROR, &e, &len) != 0) e = errno;
  if (e) {
    fail(err, e);
    return 0;
  }
  ok(err);
  return 1;
}

int64_t xb_platform_socket_recv(xb_socket s, void *buf, size_t n, xb_sockaddr *from, xb_sock_error *err) {
  ssize_t got;
  if (from) { /* a datagram: recvmsg tells one cut to the buffer (MSG_TRUNC) */
    struct sockaddr_storage st;
    struct iovec io = {buf, n};
    struct msghdr m;
    memset(&m, 0, sizeof m);
    m.msg_name = &st;
    m.msg_namelen = sizeof st;
    m.msg_iov = &io;
    m.msg_iovlen = 1;
    do {
      got = recvmsg((int)s, &m, 0);
    } while (got < 0 && errno == EINTR);
    if (got >= 0) {
      memcpy(from->bytes, &st, m.msg_namelen);
      from->len = (uint32_t)m.msg_namelen;
      if (m.msg_flags & MSG_TRUNC) {
        err->code = SOCKET_ETRUNCATED;
        err->sys = 0;
        return (int64_t)got;
      }
    }
  } else {
    do {
      got = recv((int)s, buf, n, 0);
    } while (got < 0 && errno == EINTR);
  }
  if (got < 0) {
    fail(err, errno);
    return -1;
  }
  ok(err);
  return (int64_t)got;
}

int64_t xb_platform_socket_send(xb_socket s, const void *buf, size_t n, const xb_sockaddr *to, xb_sock_error *err) {
#ifdef MSG_NOSIGNAL
  int flags = MSG_NOSIGNAL; /* a write to a closed peer is an error, not a signal */
#else
  int flags = 0; /* the socket says so (SO_NOSIGPIPE: prepared()) */
#endif
  ssize_t sent;
  do {
    sent = to ? sendto((int)s, buf, n, flags, (const struct sockaddr *)to->bytes, (socklen_t)to->len)
              : send((int)s, buf, n, flags);
  } while (sent < 0 && errno == EINTR);
  if (sent < 0) {
    fail(err, errno);
    return -1;
  }
  ok(err);
  return (int64_t)sent;
}

int xb_platform_socket_shutdown(xb_socket s, int how, xb_sock_error *err) {
  int h = how == SOCKET_SHUT_READ ? SHUT_RD : how == SOCKET_SHUT_WRITE ? SHUT_WR : SHUT_RDWR;
  if (shutdown((int)s, h) != 0) {
    fail(err, errno);
    return 0;
  }
  ok(err);
  return 1;
}

void xb_os_socket_close(xb_socket s) {
  close((int)s); /* no retry on EINTR: the descriptor is gone either way */
}

int xb_platform_socket_set(xb_socket s, int option, int64_t value, xb_sock_error *err) {
  int level = SOL_SOCKET, name, v = value > INT32_MAX ? INT32_MAX : value < INT32_MIN ? INT32_MIN : (int)value;
  const void *arg = &v;
  socklen_t len = sizeof v;
  struct linger lg;
  switch (option) {
  case SOCKET_NODELAY:
    level = IPPROTO_TCP;
    name = TCP_NODELAY;
    break;
  case SOCKET_REUSEADDR: name = SO_REUSEADDR; break;
  case SOCKET_REUSEPORT:
#ifdef SO_REUSEPORT
    name = SO_REUSEPORT;
    break;
#else
    fail(err, EOPNOTSUPP);
    return 0;
#endif
  case SOCKET_EXCLUSIVEADDR: ok(err); return 1; /* the rule here: a bound address is the socket's alone */
  case SOCKET_KEEPALIVE: name = SO_KEEPALIVE; break;
  case SOCKET_SENDBUFFER: name = SO_SNDBUF; break;
  case SOCKET_RECVBUFFER: name = SO_RCVBUF; break;
  case SOCKET_BROADCAST: name = SO_BROADCAST; break;
  case SOCKET_V6ONLY:
    level = IPPROTO_IPV6;
    name = IPV6_V6ONLY;
    break;
  case SOCKET_LINGER:
    lg.l_onoff = v >= 0;
    lg.l_linger = v >= 0 ? v : 0;
#ifdef SO_LINGER_SEC
    name = SO_LINGER_SEC; /* macOS: SO_LINGER counts in ticks */
#else
    name = SO_LINGER;
#endif
    arg = &lg;
    len = sizeof lg;
    break;
  default: fail(err, EINVAL); return 0;
  }
  if (setsockopt((int)s, level, name, arg, len) != 0) {
    fail(err, errno);
    return 0;
  }
  ok(err);
  return 1;
}

int xb_platform_socket_address(xb_socket s, int peer, xb_sockaddr *a, xb_sock_error *err) {
  struct sockaddr_storage st;
  socklen_t len = sizeof st;
  struct sockaddr *sa = (struct sockaddr *)&st;
  if ((peer ? getpeername((int)s, sa, &len) : getsockname((int)s, sa, &len)) != 0) {
    fail(err, errno);
    return 0;
  }
  memcpy(a->bytes, &st, len);
  a->len = len;
  ok(err);
  return 1;
}

int xb_os_socket_wait(xb_socket s, int write, int64_t ns, xb_sock_error *err) {
  struct pollfd p = {(int)s, (short)(write ? POLLOUT : POLLIN), 0};
  int64_t until = ns < 0 ? -1 : xb_platform_monotonic_ns() + ns;
  for (;;) {
    int ms = -1;
    if (until >= 0) {
      int64_t left = until - xb_platform_monotonic_ns();
      if (left < 0) left = 0;
      ms = left / XB_NS_PER_MS > INT32_MAX ? INT32_MAX : (int)((left + XB_NS_PER_MS - 1) / XB_NS_PER_MS);
    }
    int r = poll(&p, 1, ms);
    if (r > 0) break; /* ready, or an error the operation reports */
    if (r == 0) {
      ok(err);
      return 0;
    }
    if (errno != EINTR) {
      fail(err, errno);
      return -1;
    }
  }
  ok(err);
  return 1;
}

int xb_os_resolve(const char *host, int family, int kind, xb_sockaddr *out, uint32_t max, uint32_t *count,
                  xb_sock_error *err) {
  struct addrinfo hints, *list = NULL;
  memset(&hints, 0, sizeof hints);
  hints.ai_family = family == SOCKET_IPV4 ? AF_INET : family == SOCKET_IPV6 ? AF_INET6 : AF_UNSPEC;
  hints.ai_socktype = kind == SOCKET_DATAGRAM ? SOCK_DGRAM : SOCK_STREAM;
  hints.ai_flags = AI_ADDRCONFIG;
  *count = 0;
  int r = getaddrinfo(host, NULL, &hints, &list);
  if (r != 0) {
    err->code = r == EAI_MEMORY ? SOCKET_ENOMEM
                : r == EAI_FAMILY ? SOCKET_EUNSUPPORTED
                : r == EAI_AGAIN  ? SOCKET_ETIMEOUT /* the name servers did not answer: it may resolve later */
                                  : SOCKET_ENAME;
#ifdef EAI_SYSTEM
    err->sys = r == EAI_SYSTEM ? errno : r;
#else
    err->sys = r;
#endif
    return 0;
  }
  for (struct addrinfo *p = list; p && *count < max; p = p->ai_next)
    xb_os_address_take(out, count, p->ai_addr, p->ai_addrlen);
  freeaddrinfo(list);
  if (!*count) {
    err->code = SOCKET_ENAME;
    err->sys = 0;
    return 0;
  }
  ok(err);
  return 1;
}

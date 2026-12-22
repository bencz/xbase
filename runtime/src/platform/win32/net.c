/* Sockets on Windows (platform.h): Winsock 2, started once at the first socket; every socket non-blocking and not
 * inherited by programs the process runs; a wait for one socket is select() (which, unlike WSAPoll before Windows 10
 * 2004, reports a connection that failed); a name resolves through GetAddrInfoW from its UTF-8 text, a close is
 * closesocket() (os.h: both may block, run by platform/blocking.c). */
#define _WIN32_WINNT 0x0602
#include "platform/os.h"
#include "platform/win32/net.h"

#include "socket.ch"

#include <winsock2.h>
#include <ws2tcpip.h>
#include <mswsock.h>
#include <windows.h>

#include <limits.h>
#include <stdlib.h>
#include <string.h>

_Static_assert(sizeof(SOCKADDR_STORAGE) <= XB_SOCKADDR_MAX, "xb_sockaddr holds any of the system's addresses");

#ifndef SIO_UDP_CONNRESET
#define SIO_UDP_CONNRESET _WSAIOW(IOC_VENDOR, 12)
#endif

static INIT_ONCE started = INIT_ONCE_STATIC_INIT;
static int startedOk;

static BOOL CALLBACK start(PINIT_ONCE once, PVOID param, PVOID *context) {
  (void)once;
  (void)param;
  (void)context;
  WSADATA data;
  startedOk = WSAStartup(MAKEWORD(2, 2), &data) == 0;
  return TRUE;
}

/* Winsock started (once, for the process's life: the system ends it with the process). */
int xb_os_net_start(void) {
  InitOnceExecuteOnce(&started, start, NULL, NULL);
  return startedOk;
}

void xb_os_net_fail(xb_sock_error *err, int e) {
  int32_t code;
  switch (e) {
  case WSAEWOULDBLOCK:
  case WSAEINPROGRESS:
  case WSAEALREADY: code = SOCKET_EAGAIN; break;
  case WSAECONNREFUSED: code = SOCKET_EREFUSED; break;
  case WSAECONNRESET:
  case WSAENETRESET: code = SOCKET_ERESET; break;
  case WSAESHUTDOWN: code = SOCKET_ECLOSED; break;
  case WSAETIMEDOUT: code = SOCKET_ETIMEOUT; break;
  case WSAEHOSTUNREACH:
  case WSAENETUNREACH:
  case WSAENETDOWN: code = SOCKET_EUNREACHABLE; break;
  case WSAEADDRINUSE: code = SOCKET_EINUSE; break;
  case WSAEADDRNOTAVAIL: code = SOCKET_ENOTAVAIL; break;
  case WSAENOTCONN: code = SOCKET_ENOTCONN; break;
  case WSAECONNABORTED: code = SOCKET_EABORTED; break;
  case WSAEACCES: code = SOCKET_EACCESS; break;
  case WSAENOBUFS:
  case WSAEMFILE:
  case WSA_NOT_ENOUGH_MEMORY: code = SOCKET_ENOMEM; break;
  case WSAEINVAL:
  case WSAENOTSOCK:
  case WSAEDESTADDRREQ:
  case WSAEISCONN:
  case WSAEFAULT: code = SOCKET_EINVALID; break;
  case WSAEAFNOSUPPORT:
  case WSAEPROTONOSUPPORT:
  case WSAEOPNOTSUPP: code = SOCKET_EUNSUPPORTED; break;
  default: code = SOCKET_EOTHER; break;
  }
  err->code = code;
  err->sys = e;
}

void xb_os_net_ok(xb_sock_error *err) {
  err->code = SOCKET_OK;
  err->sys = 0;
}

/* A socket made non-blocking and not inherited (an accepted one inherits its listener's flags in part). */
static int prepared(SOCKET s) {
  u_long on = 1;
  return ioctlsocket(s, (long)FIONBIO, &on) == 0 && /* the command the API takes as a long */
         SetHandleInformation((HANDLE)s, HANDLE_FLAG_INHERIT, 0);
}

int xb_platform_socket_open(int family, int kind, xb_socket *s, xb_sock_error *err) {
  int af = family == SOCKET_IPV6 ? AF_INET6 : family == SOCKET_IPV4 ? AF_INET : -1;
  int type = kind == SOCKET_DATAGRAM ? SOCK_DGRAM : kind == SOCKET_STREAM ? SOCK_STREAM : -1;
  *s = XB_SOCKET_NONE;
  if (!xb_os_net_start()) {
    xb_os_net_fail(err, WSASYSNOTREADY);
    return 0;
  }
  if (af < 0 || type < 0) {
    xb_os_net_fail(err, WSAEAFNOSUPPORT);
    return 0;
  }
  SOCKET k = WSASocketW(af, type, 0, NULL, 0, WSA_FLAG_OVERLAPPED | WSA_FLAG_NO_HANDLE_INHERIT);
  if (k == INVALID_SOCKET || !prepared(k)) {
    xb_os_net_fail(err, WSAGetLastError());
    if (k != INVALID_SOCKET) closesocket(k);
    return 0;
  }
  if (type == SOCK_DGRAM) { /* a datagram to a closed port must not fail the next receive (an ICMP's reset) */
    BOOL off = FALSE;
    DWORD bytes = 0;
    WSAIoctl(k, SIO_UDP_CONNRESET, &off, sizeof off, NULL, 0, &bytes, NULL, NULL);
  }
  *s = (xb_socket)k;
  xb_os_net_ok(err);
  return 1;
}

int xb_platform_socket_bind(xb_socket s, const xb_sockaddr *a, xb_sock_error *err) {
  if (bind((SOCKET)s, (const struct sockaddr *)a->bytes, (int)a->len) != 0) {
    xb_os_net_fail(err, WSAGetLastError());
    return 0;
  }
  xb_os_net_ok(err);
  return 1;
}

int xb_platform_socket_listen(xb_socket s, int backlog, xb_sock_error *err) {
  if (listen((SOCKET)s, backlog > 0 ? backlog : SOMAXCONN) != 0) {
    xb_os_net_fail(err, WSAGetLastError());
    return 0;
  }
  xb_os_net_ok(err);
  return 1;
}

int xb_platform_socket_accept(xb_socket s, xb_socket *out, xb_sock_error *err) {
  *out = XB_SOCKET_NONE;
  for (;;) {
    SOCKET k = accept((SOCKET)s, NULL, NULL);
    if (k != INVALID_SOCKET && prepared(k)) {
      *out = (xb_socket)k;
      xb_os_net_ok(err);
      return 1;
    }
    int e = WSAGetLastError();
    if (k != INVALID_SOCKET) closesocket(k);
    if (e != WSAECONNRESET) { /* a connection gone before it was taken: the next one is tried */
      xb_os_net_fail(err, e);
      return 0;
    }
  }
}

int xb_platform_socket_connect(xb_socket s, const xb_sockaddr *a, xb_sock_error *err) {
  if (connect((SOCKET)s, (const struct sockaddr *)a->bytes, (int)a->len) != 0) {
    xb_os_net_fail(err, WSAGetLastError()); /* WSAEWOULDBLOCK: SOCKET_EAGAIN, finished when the socket can be written */
    return 0;
  }
  xb_os_net_ok(err);
  return 1;
}

int xb_platform_socket_connected(xb_socket s, xb_sock_error *err) {
  int e = 0, len = (int)sizeof e;
  if (getsockopt((SOCKET)s, SOL_SOCKET, SO_ERROR, (char *)&e, &len) != 0) e = WSAGetLastError();
  if (e) {
    xb_os_net_fail(err, e);
    return 0;
  }
  xb_os_net_ok(err);
  return 1;
}

int64_t xb_platform_socket_recv(xb_socket s, void *buf, size_t n, xb_sockaddr *from, xb_sock_error *err) {
  int want = n > INT_MAX ? INT_MAX : (int)n, got;
  if (from) {
    SOCKADDR_STORAGE st;
    int len = (int)sizeof st;
    got = recvfrom((SOCKET)s, buf, want, 0, (struct sockaddr *)&st, &len);
    int e = got < 0 ? WSAGetLastError() : 0;
    if (got >= 0 || e == WSAEMSGSIZE) {
      memcpy(from->bytes, &st, (size_t)len);
      from->len = (uint32_t)len;
    }
    if (e == WSAEMSGSIZE) { /* a datagram cut to the buffer: its first bytes there */
      err->code = SOCKET_ETRUNCATED;
      err->sys = e;
      return want;
    }
  } else {
    got = recv((SOCKET)s, buf, want, 0);
  }
  if (got < 0) {
    xb_os_net_fail(err, WSAGetLastError());
    return -1;
  }
  xb_os_net_ok(err);
  return got;
}

int64_t xb_platform_socket_send(xb_socket s, const void *buf, size_t n, const xb_sockaddr *to, xb_sock_error *err) {
  int want = n > INT_MAX ? INT_MAX : (int)n;
  int sent = to ? sendto((SOCKET)s, buf, want, 0, (const struct sockaddr *)to->bytes, (int)to->len)
                : send((SOCKET)s, buf, want, 0);
  if (sent < 0) {
    xb_os_net_fail(err, WSAGetLastError());
    return -1;
  }
  xb_os_net_ok(err);
  return sent;
}

int xb_platform_socket_shutdown(xb_socket s, int how, xb_sock_error *err) {
  int h = how == SOCKET_SHUT_READ ? SD_RECEIVE : how == SOCKET_SHUT_WRITE ? SD_SEND : SD_BOTH;
  if (shutdown((SOCKET)s, h) != 0) {
    xb_os_net_fail(err, WSAGetLastError());
    return 0;
  }
  xb_os_net_ok(err);
  return 1;
}

void xb_os_socket_close(xb_socket s) { closesocket((SOCKET)s); }

int xb_platform_socket_set(xb_socket s, int option, int64_t value, xb_sock_error *err) {
  int level = SOL_SOCKET, name, v = value > INT32_MAX ? INT32_MAX : value < INT32_MIN ? INT32_MIN : (int)value;
  const char *arg = (const char *)&v;
  int len = (int)sizeof v;
  struct linger lg;
  switch (option) {
  case SOCKET_NODELAY:
    level = IPPROTO_TCP;
    name = TCP_NODELAY;
    break;
  case SOCKET_REUSEADDR: name = SO_REUSEADDR; break;
  case SOCKET_REUSEPORT: xb_os_net_fail(err, WSAEOPNOTSUPP); return 0; /* Windows has no port shared by listeners */
  case SOCKET_EXCLUSIVEADDR: name = SO_EXCLUSIVEADDRUSE; break;
  case SOCKET_KEEPALIVE: name = SO_KEEPALIVE; break;
  case SOCKET_SENDBUFFER: name = SO_SNDBUF; break;
  case SOCKET_RECVBUFFER: name = SO_RCVBUF; break;
  case SOCKET_BROADCAST: name = SO_BROADCAST; break;
  case SOCKET_V6ONLY:
    level = IPPROTO_IPV6;
    name = IPV6_V6ONLY;
    break;
  case SOCKET_LINGER:
    lg.l_onoff = (u_short)(v >= 0);
    lg.l_linger = (u_short)(v >= 0 ? (v > USHRT_MAX ? USHRT_MAX : v) : 0);
    name = SO_LINGER;
    arg = (const char *)&lg;
    len = (int)sizeof lg;
    break;
  default: xb_os_net_fail(err, WSAEINVAL); return 0;
  }
  if (setsockopt((SOCKET)s, level, name, arg, len) != 0) {
    xb_os_net_fail(err, WSAGetLastError());
    return 0;
  }
  xb_os_net_ok(err);
  return 1;
}

int xb_platform_socket_address(xb_socket s, int peer, xb_sockaddr *a, xb_sock_error *err) {
  SOCKADDR_STORAGE st;
  int len = (int)sizeof st;
  struct sockaddr *sa = (struct sockaddr *)&st;
  if ((peer ? getpeername((SOCKET)s, sa, &len) : getsockname((SOCKET)s, sa, &len)) != 0) {
    xb_os_net_fail(err, WSAGetLastError());
    return 0;
  }
  memcpy(a->bytes, &st, (size_t)len);
  a->len = (uint32_t)len;
  xb_os_net_ok(err);
  return 1;
}

int xb_os_socket_wait(xb_socket s, int write, int64_t ns, xb_sock_error *err) {
  int64_t until = ns < 0 ? -1 : xb_platform_monotonic_ns() + ns;
  for (;;) {
    fd_set ready, failed;
    FD_ZERO(&ready);
    FD_ZERO(&failed);
    FD_SET((SOCKET)s, &ready);
    FD_SET((SOCKET)s, &failed); /* a connection that failed shows here */
    struct timeval tv, *limit = NULL;
    if (until >= 0) {
      int64_t left = until - xb_platform_monotonic_ns();
      if (left < 0) left = 0;
      int64_t us = left / XB_NS_PER_US;
      tv.tv_sec = (long)(us / 1000000 > LONG_MAX ? LONG_MAX : us / 1000000);
      tv.tv_usec = (long)(us % 1000000);
      limit = &tv;
    }
    int r = select(0, write ? NULL : &ready, write ? &ready : NULL, &failed, limit);
    if (r > 0) break; /* ready, or an error the operation reports */
    if (r == 0) {
      xb_os_net_ok(err);
      return 0;
    }
    int e = WSAGetLastError();
    if (e != WSAEINTR) {
      xb_os_net_fail(err, e);
      return -1;
    }
  }
  xb_os_net_ok(err);
  return 1;
}

int xb_os_resolve(const char *host, int family, int kind, xb_sockaddr *out, uint32_t max, uint32_t *count,
                  xb_sock_error *err) {
  *count = 0;
  if (!xb_os_net_start()) {
    xb_os_net_fail(err, WSASYSNOTREADY);
    return 0;
  }
  int units = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, host, -1, NULL, 0);
  wchar_t *wide = units > 0 ? malloc((size_t)units * sizeof *wide) : NULL;
  if (!wide) {
    err->code = units > 0 ? SOCKET_ENOMEM : SOCKET_ENAME;
    err->sys = 0;
    return 0;
  }
  MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, host, -1, wide, units);
  ADDRINFOW hints, *list = NULL;
  memset(&hints, 0, sizeof hints);
  hints.ai_family = family == SOCKET_IPV4 ? AF_INET : family == SOCKET_IPV6 ? AF_INET6 : AF_UNSPEC;
  hints.ai_socktype = kind == SOCKET_DATAGRAM ? SOCK_DGRAM : SOCK_STREAM;
  hints.ai_flags = AI_ADDRCONFIG;
  int r = GetAddrInfoW(wide, NULL, &hints, &list);
  free(wide);
  if (r != 0) {
    err->code = r == WSA_NOT_ENOUGH_MEMORY ? SOCKET_ENOMEM
                : r == WSAEAFNOSUPPORT     ? SOCKET_EUNSUPPORTED
                : r == WSATRY_AGAIN        ? SOCKET_ETIMEOUT /* the name servers did not answer: it may resolve later */
                                           : SOCKET_ENAME;
    err->sys = r;
    return 0;
  }
  for (ADDRINFOW *p = list; p && *count < max; p = p->ai_next)
    xb_os_address_take(out, count, p->ai_addr, p->ai_addrlen);
  FreeAddrInfoW(list);
  if (!*count) {
    err->code = SOCKET_ENAME;
    err->sys = 0;
    return 0;
  }
  xb_os_net_ok(err);
  return 1;
}

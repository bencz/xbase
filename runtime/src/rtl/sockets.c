/* The primitives of the runtime's sockets (docs/concurrency.md#sockets; the Socket class, rtl/socket.prg, is written
 * in xBase over them). A socket of the system lives in an object of the runtime class SOCKETHANDLE, whose variables no
 * message reaches: the system's socket, the operations that use it now, whether it closes, its family and kind, and
 * the error of its last operation. An operation counts itself among its uses while it runs (it may wait, and another
 * flow may close the socket meanwhile); a close shuts the socket down first (a wait on it ends) and the system's socket
 * goes when its last use ends, so that no operation ever reaches a number the system gave to another socket since.
 * The destructor closes a socket the program no longer reaches. Waits run through the platform's blocking wait
 * (xb_sleeping_run): the worker's place goes to another task meanwhile. */
#include "rtl/flows.h"

#include "core/text.h"
#include "platform/platform.h"
#include "socket.ch"

#include <stdlib.h>
#include <string.h>

enum { S_SOCKET, S_USES, S_CLOSING, S_FAMILY, S_KIND, S_ERROR, S_SYSERROR, S_COUNT_ };
static const xb_class_var handle_vars[] = {{"(SOCKET)", XB_VAR_ANY}, {"(USES)", XB_VAR_ANY},
                                           {"(CLOSING)", XB_VAR_ANY}, {"(FAMILY)", XB_VAR_ANY},
                                           {"(KIND)", XB_VAR_ANY},    {"(ERROR)", XB_VAR_ANY},
                                           {"(SYSERROR)", XB_VAR_ANY}};
_Static_assert(XB_TABLE_SIZE(handle_vars) == S_COUNT_, "one S_ index per SocketHandle variable");

/* The most bytes one receive asks for: a larger request is this one. A wait looks whether the socket was closed every
 * WAIT_SLICE_MS (a close ends a wait on its own only where shutting the socket down wakes it: not a listener's on
 * macOS or Windows). */
enum { RECEIVE_MOST = 16 * 1024 * 1024, WAIT_SLICE_MS = 100 };

/* The system's socket, taken out (once) and closed. */
static void close_now(const xb_item *h) {
  const uint64_t none = (uint64_t)(int64_t)XB_SOCKET_NONE;
  uint64_t *word = xb_object_word64(h, S_SOCKET), s = xb_atomic_load64(word, XB_SEQ_CST);
  while (s != none && !xb_atomic_cas64(word, &s, none, XB_SEQ_CST)) {
  }
  if (s != none) xb_platform_socket_close((xb_socket)(int64_t)s);
}

/* A use of the socket begun: its socket, XB_SOCKET_NONE when it is closed (or closing). The uses and the close each
 * change their own word, then read the other's: sequentially consistent, so that one of them sees the other (a use
 * never keeps a socket a close let go of). */
static xb_socket use(const xb_item *h) {
  xb_atomic_add32(xb_object_word(h, S_USES), 1, XB_SEQ_CST);
  if (xb_atomic_load32(xb_object_word(h, S_CLOSING), XB_SEQ_CST)) {
    if (xb_atomic_add32(xb_object_word(h, S_USES), (uint32_t)-1, XB_SEQ_CST) == 1) close_now(h);
    return XB_SOCKET_NONE;
  }
  return (xb_socket)(int64_t)xb_atomic_load64(xb_object_word64(h, S_SOCKET), XB_SEQ_CST);
}

/* A use ended: the last one of a socket closing closes it. */
static void unuse(const xb_item *h) {
  if (xb_atomic_add32(xb_object_word(h, S_USES), (uint32_t)-1, XB_SEQ_CST) == 1 &&
      xb_atomic_load32(xb_object_word(h, S_CLOSING), XB_SEQ_CST))
    close_now(h);
}

/* The socket closed: shut down at once under a use of its own (a wait on it ends where that wakes it), the system's
 * socket gone when no operation uses it (the last use closes it). */
static void close_handle(const xb_item *h) {
  uint32_t none = 0;
  if (!xb_atomic_cas32(xb_object_word(h, S_CLOSING), &none, 1, XB_SEQ_CST)) return;
  xb_atomic_add32(xb_object_word(h, S_USES), 1, XB_SEQ_CST);
  xb_socket s = (xb_socket)(int64_t)xb_atomic_load64(xb_object_word64(h, S_SOCKET), XB_SEQ_CST);
  if (s != XB_SOCKET_NONE) {
    xb_sock_error ignored;
    xb_platform_socket_shutdown(s, SOCKET_SHUT_BOTH, &ignored);
  }
  unuse(h);
}

/* The error of the handle's last operation. */
static void set_error(const xb_item *h, const xb_sock_error *e) {
  xb_object *o = h->v.p;
  xb_set_int(&o->vars[S_ERROR], e->code);
  xb_set_int(&o->vars[S_SYSERROR], e->sys);
}

static void set_code(const xb_item *h, int32_t code) {
  xb_sock_error e = {code, 0};
  set_error(h, &e);
}

static void handle_destroy(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(r);
  XB_UNUSED(argc);
  close_handle(&argv[0]);
}

static const xb_class handle_class = {"SOCKETHANDLE", S_COUNT_, handle_vars, NULL, 0, NULL, handle_destroy, NULL};

static int is_handle(const xb_item *v) {
  return v->type == XB_T_OBJECT && ((const xb_object *)v->v.p)->cls == &handle_class;
}

/* A new handle of socket `s` (XB_SOCKET_NONE: one that failed to open, its error `e`), into `out` (a root). */
static void handle_new(xb_item *out, xb_socket s, int family, int kind, const xb_sock_error *e) {
  xb_object *o = xb_object_new(&handle_class);
  xb_set_int(&o->vars[S_SOCKET], (int64_t)s);              /* a 64-bit word (xb_object_word64) */
  xb_set_logical(&o->vars[S_USES], 0);                     /* 32-bit words (xb_object_word): the half it reads */
  xb_set_logical(&o->vars[S_CLOSING], s == XB_SOCKET_NONE);
  xb_set_int(&o->vars[S_FAMILY], family);
  xb_set_int(&o->vars[S_KIND], kind);
  xb_set_object(out, o);
  set_error(out, e);
  if (s != XB_SOCKET_NONE) xb_gc_finalizable(o);
}

static int int_arg(uint32_t argc, const xb_item *argv, uint32_t k, int64_t none, int64_t *out) {
  *out = none;
  if (k >= argc || argv[k].type == XB_T_NIL) return 1;
  if (!xb_is_number(&argv[k])) return 0;
  *out = xb_num_to_i64(&argv[k]);
  return 1;
}

/* A time limit in milliseconds (NIL or negative: none) as nanoseconds (< 0: none). */
static int64_t limit_arg(uint32_t argc, const xb_item *argv, uint32_t k) {
  int64_t ms;
  if (!int_arg(argc, argv, k, -1, &ms) || ms < 0) return -1;
  return ms > INT64_MAX / XB_NS_PER_MS ? INT64_MAX : ms * XB_NS_PER_MS;
}

/* The text of string argument `k` into `out` (`max` bytes and the NUL); NIL is "". 0 for another value or a longer
 * text. */
static int text_arg(uint32_t argc, const xb_item *argv, uint32_t k, char *out, size_t max) {
  out[0] = '\0';
  if (k >= argc || argv[k].type == XB_T_NIL) return 1;
  if (argv[k].type != XB_T_STRING || argv[k].v.s->len >= max) return 0;
  memcpy(out, xb_str_data(argv[k].v.s), argv[k].v.s->len);
  out[argv[k].v.s->len] = '\0';
  return 1;
}

/* An address of the socket's family from a numeric text and a port ("": any address of the family). */
static int address_of(const xb_item *h, const char *text, int64_t port, xb_sockaddr *a) {
  if (port < 0 || port > UINT16_MAX) return 0;
  int family = (int)((xb_object *)h->v.p)->vars[S_FAMILY].v.i;
  const char *any = family == SOCKET_IPV6 ? "::" : "0.0.0.0";
  return xb_platform_address_parse(*text ? text : any, (uint16_t)port, a) == family;
}

/* __SocketOpen( nFamily, nKind ): a new socket's handle (one that failed to open says why: __SocketError()). */
void xbf___SOCKETOPEN(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  int64_t family = SOCKET_IPV4, kind = SOCKET_STREAM;
  xb_sock_error e = {SOCKET_EINVALID, 0};
  xb_socket s = XB_SOCKET_NONE;
  if (int_arg(argc, argv, 0, SOCKET_IPV4, &family) && int_arg(argc, argv, 1, SOCKET_STREAM, &kind))
    xb_platform_socket_open((int)family, (int)kind, &s, &e);
  handle_new(ret, s, (int)family, (int)kind, &e);
}

/* __SocketError( hSocket ): { nError, nSystemError } of its last operation. */
void xbf___SOCKETERROR(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  xb_array *a = xb_array_alloc(2);
  xb_set_array(ret, a);
  if (argc && is_handle(&argv[0])) {
    xb_object *o = argv[0].v.p;
    xb_array_put(a, 0, &o->vars[S_ERROR]);
    xb_array_put(a, 1, &o->vars[S_SYSERROR]);
  } else {
    xb_item zero;
    xb_set_int(&zero, 0);
    xb_array_put(a, 0, &zero);
    xb_array_put(a, 1, &zero);
  }
}

/* __SocketBind( hSocket, cAddress, nPort ): whether it was bound ("" or NIL: any address of its family). */
void xbf___SOCKETBIND(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  char text[XB_SOCKADDR_TEXT];
  int64_t port;
  xb_sockaddr a;
  xb_set_logical(ret, 0);
  if (!argc || !is_handle(&argv[0])) return;
  if (!text_arg(argc, argv, 1, text, sizeof text) || !int_arg(argc, argv, 2, 0, &port) ||
      !address_of(&argv[0], text, port, &a)) {
    set_code(&argv[0], SOCKET_EINVALID);
    return;
  }
  xb_socket s = use(&argv[0]);
  xb_sock_error e = {SOCKET_EINVALID, 0};
  int ok = s != XB_SOCKET_NONE && xb_platform_socket_bind(s, &a, &e);
  if (s != XB_SOCKET_NONE) unuse(&argv[0]);
  set_error(&argv[0], &e);
  xb_set_logical(ret, ok);
}

/* __SocketListen( hSocket, [nBacklog] ): whether it listens. */
void xbf___SOCKETLISTEN(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  int64_t backlog;
  xb_set_logical(ret, 0);
  if (!argc || !is_handle(&argv[0])) return;
  if (!int_arg(argc, argv, 1, 0, &backlog) || backlog < 0 || backlog > INT32_MAX) {
    set_code(&argv[0], SOCKET_EINVALID);
    return;
  }
  xb_socket s = use(&argv[0]);
  xb_sock_error e = {SOCKET_EINVALID, 0};
  int ok = s != XB_SOCKET_NONE && xb_platform_socket_listen(s, (int)backlog, &e);
  if (s != XB_SOCKET_NONE) unuse(&argv[0]);
  set_error(&argv[0], &e);
  xb_set_logical(ret, ok);
}

/* Waits for the socket of `h` (in use) to be readable or writable, up to `until` (< 0: no limit), in slices that each
 * look whether it was closed: 1, 0 after the limit, a close (SOCKET_EINVALID) or an error (kept in `*e`). */
static int wait_ready(const xb_item *h, xb_socket s, int write, int64_t until, xb_sock_error *e) {
  for (;;) {
    int64_t slice = WAIT_SLICE_MS * XB_NS_PER_MS, ns = slice;
    if (until >= 0) {
      ns = until - xb_platform_monotonic_ns();
      if (ns < 0) ns = 0;
      if (ns > slice) ns = slice;
    }
    int r = xb_platform_socket_wait(s, write, ns, e);
    if (xb_atomic_load32(xb_object_word(h, S_CLOSING), XB_SEQ_CST)) { /* closed meanwhile */
      e->code = SOCKET_EINVALID;
      e->sys = 0;
      return 0;
    }
    if (r != 0) return r > 0;
    if (until >= 0 && xb_platform_monotonic_ns() >= until) {
      e->code = SOCKET_ETIMEOUT;
      e->sys = 0;
      return 0;
    }
  }
}

static int64_t deadline_of(int64_t ns) { return ns < 0 ? -1 : xb_platform_monotonic_ns() + ns; }

/* __SocketAccept( hSocket, [nTimeoutMs] ): the next connection's socket, NIL after an error or the limit. */
void xbf___SOCKETACCEPT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  xb_set_nil(ret);
  if (!argc || !is_handle(&argv[0])) return;
  int64_t until = deadline_of(limit_arg(argc, argv, 1));
  xb_socket s = use(&argv[0]), got = XB_SOCKET_NONE;
  xb_sock_error e = {SOCKET_EINVALID, 0};
  if (s != XB_SOCKET_NONE) {
    while (!xb_platform_socket_accept(s, &got, &e) && e.code == SOCKET_EAGAIN &&
           wait_ready(&argv[0], s, 0, until, &e)) {
    }
    unuse(&argv[0]);
  }
  set_error(&argv[0], &e);
  if (got != XB_SOCKET_NONE) {
    xb_object *o = argv[0].v.p;
    handle_new(ret, got, (int)o->vars[S_FAMILY].v.i, (int)o->vars[S_KIND].v.i, &e);
  }
}

/* __SocketConnect( hSocket, cAddress, nPort, [nTimeoutMs] ): whether it connected to the numeric address. */
void xbf___SOCKETCONNECT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  char text[XB_SOCKADDR_TEXT];
  int64_t port;
  xb_sockaddr a;
  xb_set_logical(ret, 0);
  if (!argc || !is_handle(&argv[0])) return;
  if (!text_arg(argc, argv, 1, text, sizeof text) || !*text || !int_arg(argc, argv, 2, 0, &port) ||
      !address_of(&argv[0], text, port, &a)) {
    set_code(&argv[0], SOCKET_EINVALID);
    return;
  }
  int64_t until = deadline_of(limit_arg(argc, argv, 3));
  xb_socket s = use(&argv[0]);
  xb_sock_error e = {SOCKET_EINVALID, 0};
  int ok = 0;
  if (s != XB_SOCKET_NONE) {
    ok = xb_platform_socket_connect(s, &a, &e);
    if (!ok && e.code == SOCKET_EAGAIN && wait_ready(&argv[0], s, 1, until, &e))
      ok = xb_platform_socket_connected(s, &e);
    unuse(&argv[0]);
  }
  set_error(&argv[0], &e);
  xb_set_logical(ret, ok);
}

/* __SocketReceive( hSocket, nMax, [nTimeoutMs], [@cAddress], [@nPort] ): up to nMax bytes once some are there ("":
 * the other side ended the stream; a datagram's sender into cAddress and nPort when they are given; a datagram longer
 * than nMax its first bytes, its error SOCKET_ETRUNCATED), NIL after an error or the limit. */
void xbf___SOCKETRECEIVE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  int64_t max;
  xb_set_nil(ret);
  if (!argc || !is_handle(&argv[0])) return;
  if (!int_arg(argc, argv, 1, 0, &max) || max <= 0) {
    set_code(&argv[0], SOCKET_EINVALID);
    return;
  }
  if (max > RECEIVE_MOST) max = RECEIVE_MOST;
  int datagram = ((xb_object *)argv[0].v.p)->vars[S_KIND].v.i == SOCKET_DATAGRAM;
  int wantFrom = argc > 3 && (argv[3].type == XB_T_CELL || argv[3].type == XB_T_REF);
  int64_t until = deadline_of(limit_arg(argc, argv, 2));
  char *buf = malloc((size_t)max);
  if (!buf) xb_gc_fatal("out of memory");
  xb_socket s = use(&argv[0]);
  xb_sock_error e = {SOCKET_EINVALID, 0};
  xb_sockaddr from;
  memset(&from, 0, sizeof from);
  int64_t got = -1;
  if (s != XB_SOCKET_NONE) {
    while ((got = xb_platform_socket_recv(s, buf, (size_t)max, datagram ? &from : NULL, &e)) < 0 &&
           e.code == SOCKET_EAGAIN && wait_ready(&argv[0], s, 0, until, &e)) {
    }
    unuse(&argv[0]);
  }
  set_error(&argv[0], &e);
  if (got >= 0) {
    xb_set_bytes(ret, buf, (size_t)got);
    if (wantFrom) {
      char text[XB_SOCKADDR_TEXT];
      uint16_t port = 0;
      xb_item v;
      xb_set_nil(&v);
      xb_gc_root_push(ctx, &v);
      if (!xb_platform_address_text(&from, text, sizeof text, &port)) text[0] = '\0';
      xb_set_text(&v, text);
      xb_ref_set(ctx, &argv[3], &v);
      if (argc > 4 && (argv[4].type == XB_T_CELL || argv[4].type == XB_T_REF)) {
        xb_set_int(&v, port);
        xb_ref_set(ctx, &argv[4], &v);
      }
      xb_gc_root_pop(ctx, 1);
    }
  }
  free(buf);
}

/* __SocketSend( hSocket, cData, [nTimeoutMs], [cAddress], [nPort] ): the bytes sent (all of a stream's unless an error
 * or the limit stopped it, the error then kept; a datagram whole, to cAddress and nPort when they are given, an empty
 * one too), -1 after an error before any. */
void xbf___SOCKETSEND(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  xb_set_int(ret, -1);
  if (!argc || !is_handle(&argv[0])) return;
  if (argc < 2 || argv[1].type != XB_T_STRING) {
    set_code(&argv[0], SOCKET_EINVALID);
    return;
  }
  xb_sockaddr to;
  int hasTo = argc > 3 && argv[3].type != XB_T_NIL;
  if (hasTo) {
    char text[XB_SOCKADDR_TEXT];
    int64_t port;
    if (!text_arg(argc, argv, 3, text, sizeof text) || !*text || !int_arg(argc, argv, 4, 0, &port) ||
        !address_of(&argv[0], text, port, &to)) {
      set_code(&argv[0], SOCKET_EINVALID);
      return;
    }
  }
  int64_t until = deadline_of(limit_arg(argc, argv, 2));
  xb_socket s = use(&argv[0]);
  xb_sock_error e = {SOCKET_EINVALID, 0};
  int datagram = ((xb_object *)argv[0].v.p)->vars[S_KIND].v.i == SOCKET_DATAGRAM;
  int64_t done = 0;
  int failed = s == XB_SOCKET_NONE;
  while (!failed) {
    size_t len = argv[1].v.s->len; /* the string read again after each wait: a collection may move it */
    if (!datagram && done >= (int64_t)len) break; /* a stream's: all sent (nothing, for "") */
    int64_t sent = xb_platform_socket_send(s, xb_str_data(argv[1].v.s) + done, len - (size_t)done, hasTo ? &to : NULL,
                                           &e);
    if (sent >= 0) {
      done += sent;
      if (datagram) break; /* a datagram goes whole, or not at all */
    } else if (e.code != SOCKET_EAGAIN || !wait_ready(&argv[0], s, 1, until, &e)) {
      failed = 1;
    }
  }
  if (s != XB_SOCKET_NONE) unuse(&argv[0]);
  set_error(&argv[0], &e);
  xb_set_int(ret, failed && !done ? -1 : done);
}

/* __SocketShutdown( hSocket, nHow ): whether it was shut down (SOCKET_SHUT_*). */
void xbf___SOCKETSHUTDOWN(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  int64_t how;
  xb_set_logical(ret, 0);
  if (!argc || !is_handle(&argv[0])) return;
  if (!int_arg(argc, argv, 1, SOCKET_SHUT_BOTH, &how) || how < SOCKET_SHUT_READ || how > SOCKET_SHUT_BOTH) {
    set_code(&argv[0], SOCKET_EINVALID);
    return;
  }
  xb_socket s = use(&argv[0]);
  xb_sock_error e = {SOCKET_EINVALID, 0};
  int ok = s != XB_SOCKET_NONE && xb_platform_socket_shutdown(s, (int)how, &e);
  if (s != XB_SOCKET_NONE) unuse(&argv[0]);
  set_error(&argv[0], &e);
  xb_set_logical(ret, ok);
}

/* __SocketClose( hSocket ): closed (an operation waiting on it ends with SOCKET_EINVALID); a second close is
 * nothing. */
void xbf___SOCKETCLOSE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  xb_set_nil(ret);
  if (argc && is_handle(&argv[0])) close_handle(&argv[0]);
}

/* __SocketIsOpen( hSocket ): whether it is open (not closed nor closing). */
void xbf___SOCKETISOPEN(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  xb_set_logical(ret,
                 argc && is_handle(&argv[0]) && !xb_atomic_load32(xb_object_word(&argv[0], S_CLOSING), XB_ACQUIRE));
}

/* __SocketOption( hSocket, nOption, xValue ): whether it was set (a logical as 1 or 0; SOCKET_LINGER's .F. as -1:
 * off, its .T. no time: invalid). */
void xbf___SOCKETOPTION(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  int64_t option, value = 0;
  xb_set_logical(ret, 0);
  if (!argc || !is_handle(&argv[0])) return;
  int valid = int_arg(argc, argv, 1, 0, &option);
  if (valid && argc > 2 && argv[2].type == XB_T_LOGICAL) {
    value = option == SOCKET_LINGER ? -1 : argv[2].v.l;
    valid = option != SOCKET_LINGER || !argv[2].v.l;
  }
  else if (valid) valid = argc > 2 && int_arg(argc, argv, 2, 0, &value);
  if (!valid) {
    set_code(&argv[0], SOCKET_EINVALID);
    return;
  }
  xb_socket s = use(&argv[0]);
  xb_sock_error e = {SOCKET_EINVALID, 0};
  int ok = s != XB_SOCKET_NONE && xb_platform_socket_set(s, (int)option, value, &e);
  if (s != XB_SOCKET_NONE) unuse(&argv[0]);
  set_error(&argv[0], &e);
  xb_set_logical(ret, ok);
}

/* { cAddress, nPort } of address `a` into `ret`, NIL for none. */
static void address_item(xb_ctx *ctx, xb_item *ret, const xb_sockaddr *a) {
  char text[XB_SOCKADDR_TEXT];
  uint16_t port = 0;
  xb_set_nil(ret);
  if (!xb_platform_address_text(a, text, sizeof text, &port)) return;
  xb_array *pair = xb_array_alloc(2);
  xb_set_array(ret, pair);
  xb_item v;
  xb_set_nil(&v);
  xb_gc_root_push(ctx, &v);
  xb_set_text(&v, text);
  xb_array_put(pair, 0, &v);
  xb_set_int(&v, port);
  xb_array_put(pair, 1, &v);
  xb_gc_root_pop(ctx, 1);
}

/* __SocketAddress( hSocket, [lPeer] ): { cAddress, nPort } of its own end (the other's with lPeer), NIL for none. */
void xbf___SOCKETADDRESS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_nil(ret);
  if (!argc || !is_handle(&argv[0])) return;
  int peer = argc > 1 && argv[1].type == XB_T_LOGICAL && argv[1].v.l;
  xb_socket s = use(&argv[0]);
  xb_sock_error e = {SOCKET_EINVALID, 0};
  xb_sockaddr a;
  int ok = s != XB_SOCKET_NONE && xb_platform_socket_address(s, peer, &a, &e);
  if (s != XB_SOCKET_NONE) unuse(&argv[0]);
  set_error(&argv[0], &e);
  if (ok) address_item(ctx, ret, &a);
}

/* The most addresses a name resolves to that __SocketResolve() gives. */
enum { RESOLVE_MOST = 32 };

/* __SocketResolve( cHost, [nFamily], [nKind], [@aError] ): the addresses of a host name, { { cAddress, nFamily }, ...
 * } in the system's order (a numeric address: itself, resolved by no one), NIL when it has none (aError { nError,
 * nSystemError }). */
void xbf___SOCKETRESOLVE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  char host[256];
  int64_t family, kind;
  xb_sock_error e = {SOCKET_EINVALID, 0};
  xb_sockaddr found[RESOLVE_MOST];
  uint32_t n = 0;
  xb_set_nil(ret);
  if (text_arg(argc, argv, 0, host, sizeof host) && *host && int_arg(argc, argv, 1, SOCKET_ANY, &family) &&
      int_arg(argc, argv, 2, SOCKET_STREAM, &kind)) {
    int numeric = xb_platform_address_parse(host, 0, &found[0]); /* itself, whatever addresses the host has */
    if (numeric && (family == SOCKET_ANY || numeric == family)) n = 1;
    else if (numeric) e.code = SOCKET_ENAME;
    else xb_platform_resolve(host, (int)family, (int)kind, found, RESOLVE_MOST, &n, &e);
  }
  if (n) {
    xb_array *list = xb_array_alloc(n);
    xb_set_array(ret, list);
    xb_item pair, v;
    xb_set_nil(&pair);
    xb_set_nil(&v);
    xb_gc_root_push(ctx, &pair);
    xb_gc_root_push(ctx, &v);
    for (uint32_t i = 0; i < n; ++i) {
      char text[XB_SOCKADDR_TEXT];
      uint16_t port;
      int fam = xb_platform_address_text(&found[i], text, sizeof text, &port);
      xb_set_array(&pair, xb_array_alloc(2));
      xb_set_text(&v, fam ? text : "");
      xb_array_put(pair.v.p, 0, &v);
      xb_set_int(&v, fam);
      xb_array_put(pair.v.p, 1, &v);
      xb_array_put(ret->v.p, i, &pair);
    }
    xb_gc_root_pop(ctx, 2);
  }
  if (argc > 3 && (argv[3].type == XB_T_CELL || argv[3].type == XB_T_REF)) {
    xb_item err, v;
    xb_set_nil(&err);
    xb_set_nil(&v);
    xb_gc_root_push(ctx, &err);
    xb_set_array(&err, xb_array_alloc(2));
    xb_set_int(&v, n ? SOCKET_OK : e.code);
    xb_array_put(err.v.p, 0, &v);
    xb_set_int(&v, n ? 0 : e.sys);
    xb_array_put(err.v.p, 1, &v);
    xb_ref_set(ctx, &argv[3], &err);
    xb_gc_root_pop(ctx, 1);
  }
}

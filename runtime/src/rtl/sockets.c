/* The primitives of the runtime's sockets (docs/concurrency.md#sockets; the Socket class, rtl/socket.prg, is written
 * in xBase over them). A socket of the system lives in an object of the runtime class SOCKETHANDLE, whose variables no
 * message reaches: the system's socket, the operations that use it now, whether it closes, its family and kind, and
 * the error of its last operation. An operation counts itself among its uses while it runs (it may wait, and another
 * flow may close the socket meanwhile); a close shuts the socket down first (a wait on it ends) and the system's socket
 * goes when its last use ends, so that no operation ever reaches a number the system gave to another socket since.
 * The destructor closes a socket the program no longer reaches. Waits run through the platform's blocking wait
 * (xb_sleeping_run): the worker's place goes to another task meanwhile.
 *
 * An asynchronous operation (the ...Async primitives) is tried at once, and completes its task then when it can; else
 * it waits in the I/O reactor (io/io.c), keeping its use of the socket, and is tried again each time the poller says
 * the socket is ready. Its task is claimed for each try (xb_task_claim), so that a token that cancels it meanwhile
 * never loses what a try took (bytes received, a connection accepted). With a completion poller (platform.h) the try
 * runs in its line's slot: it starts the system's operation, or takes the result of the one that ended there; a result
 * a canceled receive or accept leaves in its slot goes to the next one, blocking or not. A close ends the operations
 * that wait with SOCKET_EINVALID, as it ends a blocking wait. */
#include "rtl/flows.h"

#include "core/text.h"
#include "io/io.h"
#include "platform/platform.h"
#include "socket.ch"

#include <stdlib.h>
#include <string.h>

/* S_IO: the reactor's socket (xb_io_sock), a 64-bit word: 0 until an operation first waits. */
enum { S_SOCKET, S_USES, S_CLOSING, S_FAMILY, S_KIND, S_ERROR, S_SYSERROR, S_IO, S_COUNT_ };
static const xb_class_var handle_vars[] = {{"(SOCKET)", XB_VAR_ANY}, {"(USES)", XB_VAR_ANY},
                                           {"(CLOSING)", XB_VAR_ANY}, {"(FAMILY)", XB_VAR_ANY},
                                           {"(KIND)", XB_VAR_ANY},    {"(ERROR)", XB_VAR_ANY},
                                           {"(SYSERROR)", XB_VAR_ANY}, {"(IO)", XB_VAR_ANY}};
_Static_assert(XB_TABLE_SIZE(handle_vars) == S_COUNT_, "one S_ index per SocketHandle variable");

/* The most bytes one receive asks for: a larger request is this one. A wait looks whether the socket was closed every
 * WAIT_SLICE_MS (a close ends a wait on its own only where shutting the socket down wakes it: not a listener's on
 * macOS or Windows). */
enum { RECEIVE_MOST = 16 * 1024 * 1024, WAIT_SLICE_MS = 100 };

/* The system's socket, taken out (once) and closed, its reactor memory given back (no use is left that reaches it). */
static void close_now(const xb_item *h) {
  const uint64_t none = (uint64_t)(int64_t)XB_SOCKET_NONE;
  uint64_t *word = xb_object_word64(h, S_SOCKET), s = xb_atomic_load64(word, XB_SEQ_CST);
  while (s != none && !xb_atomic_cas64(word, &s, none, XB_SEQ_CST)) {
  }
  if (s == none) return;
  if (!xb_io_close_socket((xb_socket)(int64_t)s)) xb_platform_socket_close((xb_socket)(int64_t)s);
  uint64_t io = xb_atomic_load64(xb_object_word64(h, S_IO), XB_SEQ_CST); /* no use can make one any more */
  xb_atomic_store64(xb_object_word64(h, S_IO), 0, XB_SEQ_CST);
  if (io) xb_io_free((xb_io_sock *)(uintptr_t)io);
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

/* The reactor's socket of `h`, NULL when no operation waited yet: read under a use of the socket, which keeps it. */
static xb_io_sock *io_word(const xb_item *h) {
  return (xb_io_sock *)(uintptr_t)xb_atomic_load64(xb_object_word64(h, S_IO), XB_SEQ_CST);
}

/* The socket closed: shut down at once under a use of its own, taken before the close is said (so that no other use
 * ends the socket while the close reaches its reactor memory), the operations waiting in the reactor ended first (a
 * wait on it ends where that wakes it); the system's socket gone when no operation uses it (the last use closes it).
 * The close sets its word, then reads the reactor's; an operation sets that, then reads the close's (async_start): one
 * of the two sees the other. */
static void close_handle(xb_ctx *ctx, const xb_item *h) {
  uint32_t none = 0;
  xb_atomic_add32(xb_object_word(h, S_USES), 1, XB_SEQ_CST);
  if (xb_atomic_cas32(xb_object_word(h, S_CLOSING), &none, 1, XB_SEQ_CST)) {
    xb_io_sock *io = io_word(h);
    if (io) xb_io_close(ctx, io);
    xb_socket s = (xb_socket)(int64_t)xb_atomic_load64(xb_object_word64(h, S_SOCKET), XB_SEQ_CST);
    if (s != XB_SOCKET_NONE) {
      xb_sock_error ignored;
      xb_platform_socket_shutdown(s, SOCKET_SHUT_BOTH, &ignored);
    }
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
  XB_UNUSED(r);
  XB_UNUSED(argc);
  close_handle(ctx, &argv[0]); /* no operation waits: each keeps its handle */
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
  xb_set_int(&o->vars[S_IO], 0);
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
 * look whether it was closed: 1, 0 after the limit, a close (SOCKET_EINVALID) or an error (kept in `*e`). While the
 * read slot of `io` (NULL: none) is owed what a canceled operation left (xb_io_owed), which comes before what the
 * socket has, the wait is for that instead (xb_io_wait_owed), after which the caller looks at the slot again. */
static int wait_ready(const xb_item *h, xb_socket s, xb_io_sock *io, int write, int64_t until, xb_sock_error *e) {
  for (;;) {
    int owed = io && xb_io_owed(io, XB_POLL_READ);
    int64_t slice = WAIT_SLICE_MS * XB_NS_PER_MS, ns = slice;
    if (until >= 0) {
      ns = until - xb_platform_monotonic_ns();
      if (ns < 0) ns = 0;
      if (ns > slice) ns = slice;
    }
    int r = 0;
    if (owed) xb_io_wait_owed(io, XB_POLL_READ, ns);
    else r = xb_platform_socket_wait(s, write, ns, e);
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
    if (owed) return 1; /* the slot looked at again */
  }
}

static int64_t deadline_of(int64_t ns) { return ns < 0 ? -1 : xb_platform_monotonic_ns() + ns; }

/* The operations that may wait, blocking or asynchronous: their arguments in an xb_io_op (its kind, count, address,
 * data and handle). A try (`tries`, by kind) runs with the socket in use, in its line's slot (NULL: none, the
 * socket's own call): 1 when the operation ended, its result in `*value` (a root) and its error in `*e`; 0 when the
 * socket is not ready, or the operation is under way in the slot (it would wait). */
enum { OP_ACCEPT, OP_CONNECT, OP_RECEIVE, OP_RECEIVE_FROM, OP_SEND, OP_KINDS_ };

typedef int (*op_try)(xb_ctx *ctx, xb_socket s, xb_io_op *op, xb_poll_slot *slot, xb_item *value, xb_sock_error *e);

static int try_accept(xb_ctx *ctx, xb_socket s, xb_io_op *op, xb_poll_slot *slot, xb_item *value, xb_sock_error *e) {
  XB_UNUSED(ctx);
  xb_socket got = XB_SOCKET_NONE;
  if (!xb_platform_io_accept(slot, s, &got, e) && e->code == SOCKET_EAGAIN) return 0;
  if (got != XB_SOCKET_NONE) {
    xb_object *o = op->handle.v.p;
    handle_new(value, got, (int)o->vars[S_FAMILY].v.i, (int)o->vars[S_KIND].v.i, e);
  }
  return 1;
}

/* A connection under way: made (.T.), failed (.F.), or still under way (a wake that came early, an operation under
 * way in the slot: 0; a slot's result is final). */
static int try_connect(xb_ctx *ctx, xb_socket s, xb_io_op *op, xb_poll_slot *slot, xb_item *value, xb_sock_error *e) {
  XB_UNUSED(ctx);
  XB_UNUSED(op);
  xb_sockaddr peer;
  int ok = xb_platform_io_connected(slot, s, e);
  if (!ok && slot && e->code == SOCKET_EAGAIN) return 0;
  if (ok && !xb_platform_socket_address(s, 1, &peer, e)) {
    if (e->code == SOCKET_ENOTCONN && !slot) return 0;
    ok = 0;
  }
  xb_set_logical(value, ok);
  return 1;
}

/* A datagram's sender, { cData, cAddress, nPort }, into `*value` (a root, holding cData). */
static void with_sender(xb_ctx *ctx, xb_item *value, const xb_sockaddr *from) {
  char text[XB_SOCKADDR_TEXT];
  uint16_t port = 0;
  if (!xb_platform_address_text(from, text, sizeof text, &port)) text[0] = '\0';
  xb_item v;
  xb_set_nil(&v);
  xb_gc_root_push(ctx, &v);
  xb_array *a = xb_array_alloc(3);
  xb_array_put(a, 0, value);
  xb_set_array(value, a);
  xb_set_text(&v, text);
  xb_array_put(value->v.p, 1, &v);
  xb_set_int(&v, port);
  xb_array_put(value->v.p, 2, &v);
  xb_gc_root_pop(ctx, 1);
}

static int try_receive(xb_ctx *ctx, xb_socket s, xb_io_op *op, xb_poll_slot *slot, xb_item *value, xb_sock_error *e) {
  int from = op->kind == OP_RECEIVE_FROM;
  char *buf = malloc((size_t)op->count);
  if (!buf) xb_gc_fatal("out of memory");
  xb_sockaddr sender;
  memset(&sender, 0, sizeof sender);
  int datagram = ((xb_object *)op->handle.v.p)->vars[S_KIND].v.i == SOCKET_DATAGRAM;
  int64_t got = xb_platform_io_recv(slot, s, buf, (size_t)op->count, datagram ? &sender : NULL, e);
  if (got < 0 && e->code == SOCKET_EAGAIN) {
    free(buf);
    return 0;
  }
  if (got >= 0) {
    xb_set_bytes(value, buf, (size_t)got);
    if (from) with_sender(ctx, value, &sender);
  }
  free(buf);
  return 1;
}

/* Whether socket `s` is connected to address `a`. */
static int connected_to(xb_socket s, const xb_sockaddr *a) {
  xb_sockaddr peer;
  xb_sock_error ignored;
  char want[XB_SOCKADDR_TEXT], have[XB_SOCKADDR_TEXT];
  uint16_t wantPort = 0, havePort = 0;
  if (!xb_platform_socket_address(s, 1, &peer, &ignored)) return 0;
  return xb_platform_address_text(a, want, sizeof want, &wantPort) &&
         xb_platform_address_text(&peer, have, sizeof have, &havePort) && wantPort == havePort && !strcmp(want, have);
}

/* A connection begun in the write slot (NULL: the socket's own call): 1 when it ended, made or failed (`*e`), 0 when
 * it is under way. A socket connected already to the address asked (by an earlier connection that was canceled, which
 * the system made all the same) is made. */
static int connect_begun(xb_poll_slot *slot, xb_socket s, const xb_sockaddr *a, xb_sock_error *e) {
  if (xb_platform_io_connect(slot, s, a, e)) return 1;
  if (e->code == SOCKET_EAGAIN) return 0;
  if (e->code == SOCKET_EINVALID && connected_to(s, a)) {
    e->code = SOCKET_OK;
    e->sys = 0;
  }
  return 1;
}

/* What a send gives: the bytes sent, -1 after an error before any. */
static void sent_value(xb_item *value, int64_t done, int failed) { xb_set_int(value, failed && !done ? -1 : done); }

static int try_send(xb_ctx *ctx, xb_socket s, xb_io_op *op, xb_poll_slot *slot, xb_item *value, xb_sock_error *e) {
  XB_UNUSED(ctx);
  int datagram = ((xb_object *)op->handle.v.p)->vars[S_KIND].v.i == SOCKET_DATAGRAM;
  int hasTo = op->addr.len != 0;
  for (;;) {
    size_t len = op->data.v.s->len;
    if (!datagram && op->count >= (int64_t)len) break; /* a stream's: all sent (nothing, for "") */
    int64_t sent = xb_platform_io_send(slot, s, xb_str_data(op->data.v.s) + op->count, len - (size_t)op->count,
                                       hasTo ? &op->addr : NULL, e);
    if (sent < 0) {
      if (e->code == SOCKET_EAGAIN) return 0;
      sent_value(value, op->count, 1);
      return 1;
    }
    op->count += sent;
    if (datagram) break; /* a datagram goes whole, or not at all */
  }
  sent_value(value, op->count, 0);
  return 1;
}

static const op_try tries[OP_KINDS_] = {try_accept, try_connect, try_receive, try_receive, try_send};

/* What an operation that failed while it waited gives (its socket closed, its time up, the reactor unavailable). */
static void failed_value(const xb_io_op *op, xb_item *value) {
  switch (op->kind) {
    case OP_CONNECT: xb_set_logical(value, 0); break;
    case OP_SEND: sent_value(value, op->count, 1); break;
    default: xb_set_nil(value); break;
  }
}

/* An operation that ended while its socket was being closed: an error, or the end of a stream (the close's own
 * shutdown), is the close's, SOCKET_EINVALID, as a wait the close ends. */
static void close_wins(const xb_item *h, const xb_io_op *op, xb_item *value, xb_sock_error *e) {
  if (!xb_atomic_load32(xb_object_word(h, S_CLOSING), XB_SEQ_CST)) return;
  int stream = ((xb_object *)h->v.p)->vars[S_KIND].v.i == SOCKET_STREAM;
  int ended = (e->code != SOCKET_OK && e->code != SOCKET_ETRUNCATED) ||
              (stream && op->kind == OP_RECEIVE && value->type == XB_T_STRING && value->v.s->len == 0);
  if (!ended) return;
  failed_value(op, value);
  e->code = SOCKET_EINVALID;
  e->sys = 0;
}

static void op_init(xb_io_op *op, int kind, const xb_item *h) {
  memset(op, 0, sizeof *op);
  op->kind = kind;
  op->want = kind == OP_CONNECT || kind == OP_SEND ? XB_POLL_WRITE : XB_POLL_READ;
  xb_set_nil(&op->task);
  op->handle = *h;
  xb_set_nil(&op->data);
}

/* Operation `op` of handle `h` run, waiting for its socket up to `until` (< 0: no limit): its result into `*value` (a
 * root), its error kept. A connection is begun first. A receive or an accept takes first what a canceled asynchronous
 * one left in its slot (xb_io_result): the order of the bytes and connections is kept. */
static void run_blocking(xb_ctx *ctx, const xb_item *h, xb_io_op *op, int64_t until, xb_item *value) {
  xb_gc_root_push(ctx, &op->handle); /* a collection during a wait may move them */
  xb_gc_root_push(ctx, &op->data);
  xb_socket s = use(h);
  xb_sock_error e = {SOCKET_EINVALID, 0};
  if (s == XB_SOCKET_NONE) {
    failed_value(op, value);
  } else if (op->kind == OP_CONNECT && connect_begun(NULL, s, &op->addr, &e)) {
    xb_set_logical(value, e.code == SOCKET_OK);
  } else {
    xb_io_sock *io = op->want == XB_POLL_READ ? io_word(h) : NULL;
    for (;;) {
      int owed = 0;
      xb_poll_slot *slot = io ? xb_io_result(ctx, io, op->want, &owed) : NULL;
      int done = owed ? 0 : tries[op->kind](ctx, s, op, slot, value, &e);
      if (slot) {
        xb_io_end(ctx, io, op->want);
        if (!done) continue; /* the result there was no one's: the socket's own call now */
      }
      if (done) break;
      if (!wait_ready(h, s, io, op->want == XB_POLL_WRITE, until, &e)) {
        failed_value(op, value);
        break;
      }
    }
    close_wins(h, op, value, &e);
  }
  if (s != XB_SOCKET_NONE) unuse(h);
  set_error(h, &e);
  xb_gc_root_pop(ctx, 2);
}

/* __SocketAccept( hSocket, [nTimeoutMs] ): the next connection's socket, NIL after an error or the limit. */
void xbf___SOCKETACCEPT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_io_op op;
  xb_set_nil(ret);
  if (!argc || !is_handle(&argv[0])) return;
  op_init(&op, OP_ACCEPT, &argv[0]);
  run_blocking(ctx, &argv[0], &op, deadline_of(limit_arg(argc, argv, 1)), ret);
}

/* The address argument `k` (and the port after it) of an operation into `op->addr`: 0 (SOCKET_EINVALID kept) when it
 * is no numeric address of the socket's family. */
static int address_arg(const xb_item *h, uint32_t argc, const xb_item *argv, uint32_t k, xb_io_op *op) {
  char text[XB_SOCKADDR_TEXT];
  int64_t port;
  if (text_arg(argc, argv, k, text, sizeof text) && *text && int_arg(argc, argv, k + 1, 0, &port) &&
      address_of(h, text, port, &op->addr))
    return 1;
  set_code(h, SOCKET_EINVALID);
  return 0;
}

/* __SocketConnect( hSocket, cAddress, nPort, [nTimeoutMs] ): whether it connected to the numeric address. */
void xbf___SOCKETCONNECT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_io_op op;
  xb_set_logical(ret, 0);
  if (!argc || !is_handle(&argv[0])) return;
  op_init(&op, OP_CONNECT, &argv[0]);
  if (address_arg(&argv[0], argc, argv, 1, &op))
    run_blocking(ctx, &argv[0], &op, deadline_of(limit_arg(argc, argv, 3)), ret);
}

/* The receive's most bytes, argument `k`, into `op->count`: 0 (SOCKET_EINVALID kept) when it is no positive number. */
static int receive_arg(const xb_item *h, uint32_t argc, const xb_item *argv, uint32_t k, xb_io_op *op) {
  int64_t max;
  if (!int_arg(argc, argv, k, 0, &max) || max <= 0) {
    set_code(h, SOCKET_EINVALID);
    return 0;
  }
  op->count = max > RECEIVE_MOST ? RECEIVE_MOST : max;
  return 1;
}

/* __SocketReceive( hSocket, nMax, [nTimeoutMs], [@cAddress], [@nPort] ): up to nMax bytes once some are there ("":
 * the other side ended the stream; a datagram's sender into cAddress and nPort when they are given; a datagram longer
 * than nMax its first bytes, its error SOCKET_ETRUNCATED), NIL after an error or the limit. */
void xbf___SOCKETRECEIVE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_io_op op;
  xb_set_nil(ret);
  if (!argc || !is_handle(&argv[0])) return;
  int wantFrom = argc > 3 && (argv[3].type == XB_T_CELL || argv[3].type == XB_T_REF);
  op_init(&op, wantFrom ? OP_RECEIVE_FROM : OP_RECEIVE, &argv[0]);
  if (!receive_arg(&argv[0], argc, argv, 1, &op)) return;
  run_blocking(ctx, &argv[0], &op, deadline_of(limit_arg(argc, argv, 2)), ret);
  if (wantFrom && ret->type == XB_T_ARRAY) { /* { cData, cAddress, nPort }: the sender by reference */
    xb_item got;
    xb_set_nil(&got);
    xb_gc_root_push(ctx, &got);
    xb_array_get(ret->v.p, 1, &got);
    xb_ref_set(ctx, &argv[3], &got);
    if (argc > 4 && (argv[4].type == XB_T_CELL || argv[4].type == XB_T_REF)) {
      xb_array_get(ret->v.p, 2, &got);
      xb_ref_set(ctx, &argv[4], &got);
    }
    xb_array_get(ret->v.p, 0, &got);
    *ret = got;
    xb_gc_root_pop(ctx, 1);
  }
}

/* The data argument (a string, kept in `op->data`) and the address after it (NIL: none) of a send: 0 (SOCKET_EINVALID
 * kept) when they are wrong. */
static int send_args(const xb_item *h, uint32_t argc, const xb_item *argv, uint32_t addressArg, xb_io_op *op) {
  if (argc < 2 || argv[1].type != XB_T_STRING) {
    set_code(h, SOCKET_EINVALID);
    return 0;
  }
  op->data = argv[1];
  return argc <= addressArg || argv[addressArg].type == XB_T_NIL || address_arg(h, argc, argv, addressArg, op);
}

/* __SocketSend( hSocket, cData, [nTimeoutMs], [cAddress], [nPort] ): the bytes sent (all of a stream's unless an error
 * or the limit stopped it, the error then kept; a datagram whole, to cAddress and nPort when they are given, an empty
 * one too), -1 after an error before any. */
void xbf___SOCKETSEND(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_io_op op;
  xb_set_int(ret, -1);
  if (!argc || !is_handle(&argv[0])) return;
  op_init(&op, OP_SEND, &argv[0]);
  if (send_args(&argv[0], argc, argv, 3, &op))
    run_blocking(ctx, &argv[0], &op, deadline_of(limit_arg(argc, argv, 2)), ret);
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
  xb_set_nil(ret);
  if (argc && is_handle(&argv[0])) close_handle(ctx, &argv[0]);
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

static xb_socket socket_of(const xb_item *h) {
  return (xb_socket)(int64_t)xb_atomic_load64(xb_object_word64(h, S_SOCKET), XB_SEQ_CST);
}

/* The reactor's try of a waiting operation (io.h). */
static int op_attempt(xb_ctx *ctx, xb_io_op *op, xb_poll_slot *slot) {
  if (!xb_task_claim(&op->task)) { /* canceled meanwhile */
    if (slot) xb_io_abandon(slot);
    unuse(&op->handle);
    return 1;
  }
  xb_item value;
  xb_set_nil(&value);
  xb_gc_root_push(ctx, &value);
  xb_sock_error e = {SOCKET_EINVALID, 0};
  int done = tries[op->kind](ctx, socket_of(&op->handle), op, slot, &value, &e);
  if (!done && xb_task_unclaim(&op->task)) {
    xb_gc_root_pop(ctx, 1);
    return 0;
  }
  if (done) {
    close_wins(&op->handle, op, &value, &e);
    set_error(&op->handle, &e);
    xb_task_settle_claimed(ctx, &op->task, 1, &value);
  } else {
    if (slot) xb_io_abandon(slot);
    xb_task_cancel_claimed(ctx, &op->task); /* its token canceled it while it was claimed */
  }
  xb_gc_root_pop(ctx, 1);
  unuse(&op->handle);
  return 1;
}

/* The reactor's end of an operation it cannot try (io.h): the socket closed (SOCKET_EINVALID), or the poller could not
 * start (SOCKET_ENOMEM). */
static void op_fail(xb_ctx *ctx, xb_io_op *op) {
  if (xb_task_claim(&op->task)) {
    xb_item value;
    xb_set_nil(&value);
    xb_gc_root_push(ctx, &value);
    failed_value(op, &value);
    set_code(&op->handle,
             xb_atomic_load32(xb_object_word(&op->handle, S_CLOSING), XB_SEQ_CST) ? SOCKET_EINVALID : SOCKET_ENOMEM);
    xb_task_settle_claimed(ctx, &op->task, 1, &value);
    xb_gc_root_pop(ctx, 1);
  }
  unuse(&op->handle);
}

/* The reactor's socket of `h` (whose socket `s` is in use), made by its first operation that waits. */
static xb_io_sock *io_of(const xb_item *h, xb_socket s) {
  xb_io_sock *io = io_word(h);
  if (io) return io;
  io = xb_io_sock_new(s);
  uint64_t none = 0;
  if (xb_atomic_cas64(xb_object_word64(h, S_IO), &none, (uint64_t)(uintptr_t)io, XB_SEQ_CST)) return io;
  xb_io_free(io); /* another operation made it first; the poller never knew this one */
  return (xb_io_sock *)(uintptr_t)none;
}

/* Starts operation `op` (filled by op_init and the arguments) of handle argv[0], its task into `ret`, canceled by
 * argument `tokenArg` (NIL: none). It is tried at once when nothing waits in its line of the socket (holding the line
 * meanwhile, its task claimed), else it waits behind the others. */
static void async_start(xb_ctx *ctx, xb_item *ret, const char *what, uint32_t tokenArg, uint32_t argc, xb_item *argv,
                        xb_io_op *op) {
  xb_item nil, value;
  xb_set_nil(&nil);
  xb_set_nil(&value);
  const xb_item *token = tokenArg < argc ? &argv[tokenArg] : &nil;
  if (!xb_task_token_ok(token)) {
    xb_flow_arg_error(ctx, XB_CODE_TASK, what, argc, argv);
    return;
  }
  op->attempt = op_attempt;
  op->fail = op_fail;
  xb_gc_root_push(ctx, &value);
  xb_sock_error e = {SOCKET_EINVALID, 0};
  xb_socket s = use(&argv[0]);
  if (s == XB_SOCKET_NONE) {
    failed_value(op, &value);
    set_error(&argv[0], &e);
    xb_task_completed(ctx, ret, &value);
    xb_gc_root_pop(ctx, 1);
    return;
  }
  int promised = token->type != XB_T_NIL; /* a token: the task first, to see it canceled already */
  if (promised && (!xb_task_promise(ctx, ret, token, what, argc, argv) || xb_task_is_final(ret))) {
    unuse(&argv[0]);
    xb_gc_root_pop(ctx, 1);
    return;
  }
  xb_io_sock *io = io_of(&argv[0], s);
  if (xb_atomic_load32(xb_object_word(&argv[0], S_CLOSING), XB_SEQ_CST)) xb_io_close(ctx, io); /* close_handle */
  int held = xb_io_begin(io, op->want);
  if (held && promised && !xb_task_claim(ret)) { /* canceled meanwhile */
    xb_io_end(ctx, io, op->want);
    unuse(&argv[0]);
    xb_gc_root_pop(ctx, 1);
    return;
  }
  if (held) {
    op->handle = argv[0]; /* again: a collection may have moved them */
    if (op->kind == OP_SEND) op->data = argv[1];
    xb_poll_slot *slot = xb_io_slot(io, op->want);
    int done;
    if (op->kind == OP_CONNECT) {
      done = connect_begun(slot, s, &op->addr, &e);
      xb_set_logical(&value, e.code == SOCKET_OK);
    } else {
      done = tries[op->kind](ctx, s, op, slot, &value, &e);
    }
    if (done) {
      close_wins(&argv[0], op, &value, &e);
      set_error(&argv[0], &e);
      xb_io_end(ctx, io, op->want);
      unuse(&argv[0]);
      if (promised) xb_task_settle_claimed(ctx, ret, 1, &value);
      else xb_task_completed(ctx, ret, &value);
      xb_gc_root_pop(ctx, 1);
      return;
    }
    if (promised && !xb_task_unclaim(ret)) { /* its token canceled it while it was claimed */
      if (slot) xb_io_abandon(slot);
      xb_task_cancel_claimed(ctx, ret);
      xb_io_end(ctx, io, op->want);
      unuse(&argv[0]);
      xb_gc_root_pop(ctx, 1);
      return;
    }
  }
  if (!promised) xb_task_promise(ctx, ret, &nil, what, argc, argv);
  xb_gc_root_pop(ctx, 1);
  xb_io_op *waits = malloc(sizeof *waits);
  if (!waits) xb_gc_fatal("out of memory");
  *waits = *op; /* nothing allocates from here to its line, where the collector sees its items */
  waits->task = *ret;
  waits->handle = argv[0];
  if (op->kind == OP_SEND) waits->data = argv[1];
  if (!xb_io_wait(ctx, io, waits, held)) {
    xb_gc_root_push(ctx, &waits->task);
    xb_gc_root_push(ctx, &waits->handle);
    xb_gc_root_push(ctx, &waits->data);
    op_fail(ctx, waits);
    xb_gc_root_pop(ctx, 3);
    free(waits);
  }
}

/* An asynchronous operation whose arguments are wrong (its error SOCKET_EINVALID kept): a task completed with what
 * the operation gives after an error. */
static void async_refused(xb_ctx *ctx, xb_item *ret, const xb_io_op *op) {
  xb_item value;
  xb_set_nil(&value);
  xb_gc_root_push(ctx, &value);
  failed_value(op, &value);
  xb_task_completed(ctx, ret, &value);
  xb_gc_root_pop(ctx, 1);
}

/* __SocketAcceptAsync( hSocket, [oToken] ): a task of the next connection's socket (NIL after an error). */
void xbf___SOCKETACCEPTASYNC(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_io_op op;
  xb_set_nil(ret);
  if (!argc || !is_handle(&argv[0])) return;
  op_init(&op, OP_ACCEPT, &argv[0]);
  async_start(ctx, ret, "SOCKET:ACCEPTASYNC", 1, argc, argv, &op);
}

/* __SocketConnectAsync( hSocket, cAddress, nPort, [oToken] ): a task of whether it connected to the numeric address. */
void xbf___SOCKETCONNECTASYNC(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_io_op op;
  xb_set_nil(ret);
  if (!argc || !is_handle(&argv[0])) return;
  op_init(&op, OP_CONNECT, &argv[0]);
  if (address_arg(&argv[0], argc, argv, 1, &op)) async_start(ctx, ret, "SOCKET:CONNECTASYNC", 3, argc, argv, &op);
  else async_refused(ctx, ret, &op);
}

/* __SocketReceiveAsync( hSocket, nMax, [oToken], [lFrom] ): a task of up to nMax bytes once some are there ("": the
 * other side ended the stream; a datagram longer than nMax its first bytes, SOCKET_ETRUNCATED), NIL after an error;
 * with lFrom, a datagram's { cData, cAddress, nPort }. */
void xbf___SOCKETRECEIVEASYNC(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_io_op op;
  xb_set_nil(ret);
  if (!argc || !is_handle(&argv[0])) return;
  int from = argc > 3 && argv[3].type == XB_T_LOGICAL && argv[3].v.l;
  op_init(&op, from ? OP_RECEIVE_FROM : OP_RECEIVE, &argv[0]);
  if (receive_arg(&argv[0], argc, argv, 1, &op)) async_start(ctx, ret, "SOCKET:RECEIVEASYNC", 2, argc, argv, &op);
  else async_refused(ctx, ret, &op);
}

/* __SocketSendAsync( hSocket, cData, [oToken], [cAddress], [nPort] ): a task of the bytes sent (all of a stream's
 * unless an error stopped it; a datagram whole, to cAddress and nPort when they are given), -1 after an error before
 * any. */
void xbf___SOCKETSENDASYNC(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_io_op op;
  xb_set_nil(ret);
  if (!argc || !is_handle(&argv[0])) return;
  op_init(&op, OP_SEND, &argv[0]);
  if (send_args(&argv[0], argc, argv, 3, &op)) async_start(ctx, ret, "SOCKET:SENDASYNC", 2, argc, argv, &op);
  else async_refused(ctx, ret, &op);
}

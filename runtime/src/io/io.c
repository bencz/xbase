/* The I/O reactor (io.h, docs/concurrency.md#io-reactor). Each socket an operation waits on has two lines, its
 * readers' and its writers', under a word lock held for the lines alone (nothing allocates under it: a collection may
 * stop the world meanwhile). A line is served by one flow at a time, which holds it (`busy`): the poller's owner trying
 * the operation at its head, or a new operation tried at once because nothing waited in its line; the others wait
 * behind, so that the operations of a line take their turns in the order they came. The poller's interest is armed one
 * shot, under the lock, with what the lines no one holds wait for, so that an event never comes for a line no one
 * waits on and none is lost between an operation's try and its queueing (armed after the operation is queued, the
 * poller reports a socket ready already); a flow that gives a line back arms it again. An event takes the operations
 * of its ready lines one at a time (rooted while they are tried). A socket closed is forgotten by the poller, its
 * operations failed; once no operation uses it (the socket's last use, which every caller here holds) it is retired:
 * its memory freed at the next wait of the poller's, after which no event names it (at once when the poller never knew
 * it). */
#include "io/io.h"

#include "core/sched.h"
#include "core/sync.h"
#include "rtl/flows.h"

#include <stdlib.h>

typedef struct io_line {
  xb_io_op *head, *tail;
  int busy; /* a flow serves it */
} io_line;

struct xb_io_sock {
  xb_socket s;
  uint32_t lock;        /* xb_word_lock: the lines, `added`, `closed` */
  io_line line[2];      /* by line_of(): the readers', the writers' */
  int added;            /* the poller knows the socket */
  int closed;
  xb_io_sock *prev, *next; /* the sockets the reactor knows (listLock), which the collector walks */
};

/* A system's socket whose close was left by the reactor's own thread (it may wait: a linger), closed by a worker. */
typedef struct io_closing {
  xb_socket s;
  struct io_closing *next;
} io_closing;

static xb_poller poller;
static uint32_t started;     /* 1 once the poller is open, 2 when it could not open */
static uint32_t startLock;
static uint32_t listLock;    /* `all` and `retired` */
static xb_io_sock *all;
static xb_io_sock *retired;  /* closed: freed at the next wait */
static uint32_t waiting;     /* operations queued */
static void *closings;       /* io_closing, pushed and taken whole with compare-and-swap */
static XB_THREAD_LOCAL int reacting; /* the thread serves the poller or sweeps */

static int line_of(uint32_t want) { return want == XB_POLL_WRITE; }

/* The poller, opened at the first operation that waits: NULL when it cannot open. */
static xb_poller opened(void) {
  uint32_t s = xb_atomic_load32(&started, XB_ACQUIRE);
  if (s) return s == 1 ? poller : NULL;
  xb_word_lock(&startLock);
  if (!started) xb_atomic_store32(&started, xb_platform_poller_open(&poller) ? 1 : 2, XB_RELEASE);
  xb_word_unlock(&startLock);
  return xb_atomic_load32(&started, XB_ACQUIRE) == 1 ? poller : NULL;
}

xb_io_sock *xb_io_sock_new(xb_socket s) {
  xb_io_sock *io = calloc(1, sizeof *io);
  if (!io) xb_gc_fatal("out of memory");
  io->s = s;
  xb_word_lock(&listLock);
  io->next = all;
  if (all) all->prev = io;
  all = io;
  xb_word_unlock(&listLock);
  return io;
}

/* What the lines no one holds wait for (the lock held). */
static uint32_t wanted(const xb_io_sock *io) {
  const io_line *rd = &io->line[0], *wr = &io->line[1];
  return (rd->head && !rd->busy ? XB_POLL_READ : 0u) | (wr->head && !wr->busy ? XB_POLL_WRITE : 0u);
}

/* The poller armed with what the lines wait for (the lock held): 0 when it could not be. */
static int arm(xb_io_sock *io) {
  uint32_t want = wanted(io);
  return !want || xb_platform_poller_arm(poller, io->s, io, want, &io->added);
}

static void push_back(io_line *l, xb_io_op *op) {
  op->next = NULL;
  if (l->tail) l->tail->next = op;
  else l->head = op;
  l->tail = op;
}

static void push_front(io_line *l, xb_io_op *op) {
  op->next = l->head;
  l->head = op;
  if (!l->tail) l->tail = op;
}

static xb_io_op *pop_front(io_line *l) {
  xb_io_op *op = l->head;
  if (op) {
    l->head = op->next;
    if (!l->head) l->tail = NULL;
    op->next = NULL;
  }
  return op;
}

/* `op` taken out of its line, wherever it is in it. */
static void unlink_op(io_line *l, xb_io_op *op) {
  xb_io_op *prev = NULL;
  for (xb_io_op *p = l->head; p; prev = p, p = p->next)
    if (p == op) {
      if (prev) prev->next = op->next;
      else l->head = op->next;
      if (l->tail == op) l->tail = prev;
      op->next = NULL;
      return;
    }
}

/* A line's operations moved to `*gone` (the lock held), to be failed after it: those whose tasks ended (canceled), or
 * all of them. */
static void purge(io_line *l, int everyone, xb_io_op **gone) {
  io_line keep = {NULL, NULL, l->busy};
  xb_io_op *op;
  while ((op = pop_front(l)) != NULL) {
    if (everyone || xb_task_is_final(&op->task)) {
      op->next = *gone;
      *gone = op;
    } else {
      push_back(&keep, op);
    }
  }
  *l = keep;
}

static void root_op(xb_ctx *ctx, xb_io_op *op) {
  xb_gc_root_push(ctx, &op->task);
  xb_gc_root_push(ctx, &op->handle);
  xb_gc_root_push(ctx, &op->data);
}

/* An operation out of its line, its items rooted by the caller, ended: failed first when `fail`, then freed. */
static void ended(xb_ctx *ctx, xb_io_op *op, int fail) {
  if (fail) op->fail(ctx, op);
  free(op);
  xb_atomic_add32(&waiting, (uint32_t)-1, XB_ACQ_REL);
}

/* The operations of a list out of their lines, failed: all rooted while any fails (failing one may collect), freed
 * after. */
static void ended_all(xb_ctx *ctx, xb_io_op *list) {
  uint32_t n = 0;
  for (xb_io_op *op = list; op; op = op->next, ++n) root_op(ctx, op);
  for (xb_io_op *op = list; op; op = op->next) op->fail(ctx, op);
  xb_gc_root_pop(ctx, 3 * n);
  while (list) {
    xb_io_op *next = list->next;
    ended(ctx, list, 0);
    list = next;
  }
}

int xb_io_begin(xb_io_sock *io, uint32_t want) {
  io_line *l = &io->line[line_of(want)];
  xb_word_lock(&io->lock);
  int mine = !io->closed && !l->busy && !l->head;
  if (mine) l->busy = 1;
  xb_word_unlock(&io->lock);
  return mine;
}

void xb_io_end(xb_ctx *ctx, xb_io_sock *io, uint32_t want) {
  xb_io_op *gone = NULL;
  xb_word_lock(&io->lock);
  io->line[line_of(want)].busy = 0;
  if (!io->closed && !arm(io)) { /* what waited behind it: the poller refused the socket, they end */
    purge(&io->line[0], 1, &gone);
    purge(&io->line[1], 1, &gone);
  }
  xb_word_unlock(&io->lock);
  ended_all(ctx, gone);
}

int xb_io_wait(xb_ctx *ctx, xb_io_sock *io, xb_io_op *op, int held) {
  io_line *l = &io->line[line_of(op->want)];
  xb_io_op *gone = NULL;
  xb_word_lock(&io->lock);
  if (held) l->busy = 0;
  int ok = !io->closed && opened();
  if (ok) {
    purge(&io->line[0], 0, &gone); /* the canceled ones go here, so that a socket idle for long keeps none */
    purge(&io->line[1], 0, &gone);
    if (held) push_front(l, op); /* it came before those that waited behind it */
    else push_back(l, op);
    xb_atomic_add32(&waiting, 1, XB_ACQ_REL); /* before the poller can end it */
    if (!arm(io)) { /* the poller refused the socket: every operation leaves, this one by its caller */
      unlink_op(l, op);
      xb_atomic_add32(&waiting, (uint32_t)-1, XB_ACQ_REL);
      purge(&io->line[0], 1, &gone);
      purge(&io->line[1], 1, &gone);
      ok = 0;
    }
  }
  xb_word_unlock(&io->lock);
  if (!ok) root_op(ctx, op); /* the caller's again, and failing the others may collect */
  ended_all(ctx, gone);
  if (!ok) xb_gc_root_pop(ctx, 3);
  if (ok) xb_sched_io_interest();
  return ok;
}

void xb_io_close(xb_ctx *ctx, xb_io_sock *io) {
  xb_io_op *gone = NULL;
  xb_word_lock(&io->lock);
  int first = !io->closed;
  io->closed = 1;
  purge(&io->line[0], 1, &gone);
  purge(&io->line[1], 1, &gone);
  int added = io->added;
  xb_word_unlock(&io->lock);
  if (first && added) xb_platform_poller_forget(poller, io->s);
  ended_all(ctx, gone);
}

void xb_io_free(xb_io_sock *io) {
  xb_word_lock(&listLock);
  if (io->prev) io->prev->next = io->next;
  else all = io->next;
  if (io->next) io->next->prev = io->prev;
  if (io->added) {
    io->next = retired;
    retired = io;
  }
  xb_word_unlock(&listLock);
  if (!io->added) free(io);
}

void xb_io_sweep(xb_ctx *ctx) {
  xb_io_op *gone = NULL;
  xb_word_lock(&listLock);
  for (xb_io_sock *io = all; io; io = io->next) {
    xb_word_lock(&io->lock);
    purge(&io->line[0], 0, &gone);
    purge(&io->line[1], 0, &gone);
    xb_word_unlock(&io->lock);
  }
  xb_word_unlock(&listLock);
  reacting = 1;
  ended_all(ctx, gone);
  reacting = 0;
}

int xb_io_waiting(void) { return xb_atomic_load32(&waiting, XB_ACQUIRE) != 0; }

void xb_io_wake(void) {
  if (xb_atomic_load32(&started, XB_ACQUIRE) == 1) xb_platform_poller_wake(poller);
}

/* The operations of a line of `io` tried while the socket is ready, the line held meanwhile: until one finds it not
 * ready (back at the line's head), or none is left. */
static void serve(xb_ctx *ctx, xb_io_sock *io, int write) {
  io_line *l = &io->line[write];
  for (;;) {
    xb_word_lock(&io->lock);
    xb_io_op *op = io->closed || l->busy ? NULL : pop_front(l);
    if (op) l->busy = 1;
    xb_word_unlock(&io->lock);
    if (!op) return;
    root_op(ctx, op);
    int done = op->attempt(ctx, op);
    xb_word_lock(&io->lock);
    l->busy = 0;
    int closed = io->closed;
    if (!done && !closed) push_front(l, op);
    xb_word_unlock(&io->lock);
    if (done || closed) ended(ctx, op, !done);
    xb_gc_root_pop(ctx, 3);
    if (!done) return;
  }
}

int xb_io_poll(xb_ctx *ctx, int64_t ns) {
  if (xb_atomic_load32(&started, XB_ACQUIRE) != 1) return 0;
  xb_word_lock(&listLock); /* the sockets retired before: no event names them any more */
  xb_io_sock *old = retired;
  retired = NULL;
  xb_word_unlock(&listLock);
  while (old) {
    xb_io_sock *next = old->next;
    free(old);
    old = next;
  }
  xb_poll_event events[XB_POLL_EVENTS];
  int n = xb_platform_poller_wait(poller, events, XB_POLL_EVENTS, ns);
  reacting = 1;
  for (int i = 0; i < n; ++i) {
    xb_io_sock *io = events[i].key;
    if (events[i].ready & XB_POLL_READ) serve(ctx, io, 0);
    if (events[i].ready & XB_POLL_WRITE) serve(ctx, io, 1);
    xb_io_op *gone = NULL;
    xb_word_lock(&io->lock);
    if (!io->closed && !arm(io)) { /* what still waits (one shot); refused, it ends */
      purge(&io->line[0], 1, &gone);
      purge(&io->line[1], 1, &gone);
    }
    xb_word_unlock(&io->lock);
    ended_all(ctx, gone);
  }
  reacting = 0;
  return n;
}

int xb_io_close_socket(xb_socket s) {
  if (!reacting) return 0;
  io_closing *c = malloc(sizeof *c);
  if (!c) return 0; /* closed at once, then */
  c->s = s;
  void *head = xb_atomic_loadptr(&closings, XB_ACQUIRE);
  do {
    c->next = head;
  } while (!xb_atomic_casptr(&closings, &head, c, XB_ACQ_REL));
  return 1;
}

int xb_io_closes_pending(void) { return xb_atomic_loadptr(&closings, XB_ACQUIRE) != NULL; }

void xb_io_closes(void) {
  if (!xb_io_closes_pending()) return;
  io_closing *c = xb_atomic_xchgptr(&closings, NULL, XB_ACQ_REL);
  while (c) {
    io_closing *next = c->next;
    xb_platform_socket_close(c->s);
    free(c);
    c = next;
  }
}

void xb_io_mark(int (*mark)(xb_item *)) {
  for (xb_io_sock *io = all; io; io = io->next)
    for (int k = 0; k < 2; ++k)
      for (xb_io_op *op = io->line[k].head; op; op = op->next) {
        mark(&op->task);
        mark(&op->handle);
        mark(&op->data);
      }
}

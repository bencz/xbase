/* The I/O reactor (io.h, docs/concurrency.md#io-reactor). Each socket an operation waits on has two lines, its readers'
 * and its writers', under a word lock held for the lines alone (nothing allocates from the collector under it: a
 * collection may stop the world meanwhile). A line is served by one flow at a time, which holds it (`busy`): the
 * poller's owner trying the operation at its head, or a new operation tried at once because nothing waited in its line;
 * the others wait behind, so that the operations of a line take their turns in the order they came. The poller's
 * interest is armed one shot, under the lock, with what the lines no one holds wait for, so that an event never comes
 * for a line no one waits on and none is lost between an operation's try and its queueing (armed after the operation is
 * queued, the poller reports a socket ready already); a flow that gives a line back arms it again. An event takes the
 * operations of its ready lines one at a time (rooted while they are tried). A completion poller (platform.h) runs each
 * line's operation in the line's slot instead, and arms nothing: its event is the completion of the operation under way
 * at the line's head; a line that waits with no operation under way in its slot (one that ended in the call, or whose
 * completion came while its line was held) is served at once by the flow that sees it, as it gives the lock back, so
 * that the waiting operations never wait for an event that does not come. An operation that leaves the head of its line
 * before it took its slot's result (canceled, failed) abandons the slot. A socket closed is forgotten by the poller,
 * its operations failed; once no operation uses it (the socket's last use, which every caller here holds) it is
 * retired: its slots given back, its memory freed at the next wait of the poller's, after which no event names it (at
 * once when the poller never knew it). */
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
  uint32_t lock;         /* xb_word_lock: the lines, `slot`, `added`, `closed`, `attached`, `refused` */
  io_line line[2];       /* by line_of(): the readers', the writers' */
  xb_poll_slot *slot[2]; /* by line_of(): a completion poller's slots (NULL: a readiness poller's socket) */
  int added;             /* the poller knows the socket */
  int closed;
  int attached;          /* given to the poller (its slots) */
  int refused;           /* the poller could not open, or refused it */
  uint32_t ended[2];     /* by line_of(): the slot's completions taken, and the close (blocking waits park on it) */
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
static uint32_t want_of(int line) { return line ? XB_POLL_WRITE : XB_POLL_READ; }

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

/* The socket given to the poller, once (the lock held): its slots, or refused when the poller cannot take it. A
 * readiness poller needs it only once an operation waits (`waits`), so that the poller opens then; a completion
 * poller, before the first try. */
static void attach(xb_io_sock *io, int waits) {
  if (io->attached || (!waits && !xb_platform_poller_completes())) return;
  io->attached = 1;
  xb_poller p = opened();
  io->refused = !p || !xb_platform_poller_attach(p, io->s, io, io->slot);
  if (!io->refused && io->slot[0]) io->added = 1; /* its slots' completions name it */
}

/* Whether line `k`'s slot has no operation under way (the lock held): a completion poller's line whose head no event
 * serves. */
static int unserved(const xb_io_sock *io, int k) {
  return io->slot[k] && xb_platform_poller_slot_state(io->slot[k]) != XB_SLOT_UNDER_WAY;
}

/* The poller armed with what the lines wait for (the lock held): 0 when it could not be. `*now`: the lines to serve
 * at once, after the lock (unserved: no event would come for them). */
static int arm(xb_io_sock *io, uint32_t *now) {
  uint32_t want = wanted(io);
  *now = 0;
  for (int k = 0; k < 2; ++k)
    if ((want & want_of(k)) && unserved(io, k)) *now |= want_of(k);
  want &= ~*now;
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

/* Line `k`'s operations moved to `*gone` (the lock held), to be failed after it: those whose tasks ended (canceled),
 * or all of them. The head of a line no one holds that leaves abandons its slot (its operation under way there). */
static void purge(xb_io_sock *io, int k, int everyone, xb_io_op **gone) {
  io_line *l = &io->line[k];
  io_line keep = {NULL, NULL, l->busy};
  int head = !l->busy;
  xb_io_op *op;
  while ((op = pop_front(l)) != NULL) {
    if (everyone || xb_task_is_final(&op->task)) {
      if (head && io->slot[k]) xb_platform_poller_abandon(io->slot[k]);
      op->next = *gone;
      *gone = op;
    } else {
      push_back(&keep, op);
    }
    head = 0;
  }
  *l = keep;
}

static void purge_both(xb_io_sock *io, int everyone, xb_io_op **gone) {
  purge(io, 0, everyone, gone);
  purge(io, 1, everyone, gone);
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

static void serve(xb_ctx *ctx, xb_io_sock *io, int write);

/* A worker found for the poller while completions are owed (an operation abandoned under way, whose completion
 * nothing else may wait for). */
static void owed_served(void) {
  if (xb_atomic_load32(&started, XB_ACQUIRE) == 1 && xb_platform_poller_owed(poller)) xb_sched_io_interest();
}

/* The lines `now` of `io` served (arm). */
static void serve_now(xb_ctx *ctx, xb_io_sock *io, uint32_t now) {
  if (now & XB_POLL_READ) serve(ctx, io, 0);
  if (now & XB_POLL_WRITE) serve(ctx, io, 1);
  owed_served();
}

void xb_io_abandon(xb_poll_slot *slot) {
  xb_platform_poller_abandon(slot);
  owed_served();
}

/* The poller armed again for what waits on `io` (the lock held, released here): the operations that wait end when it
 * refuses the socket; the lines it would not serve are served. */
static void rearm_unlock(xb_ctx *ctx, xb_io_sock *io) {
  xb_io_op *gone = NULL;
  uint32_t now = 0;
  if (!io->closed && !arm(io, &now)) purge_both(io, 1, &gone); /* refused: they end */
  xb_word_unlock(&io->lock);
  ended_all(ctx, gone);
  serve_now(ctx, io, now);
}

int xb_io_begin(xb_io_sock *io, uint32_t want) {
  io_line *l = &io->line[line_of(want)];
  xb_word_lock(&io->lock);
  attach(io, 0);
  int mine = !io->closed && !l->busy && !l->head;
  if (mine) l->busy = 1;
  xb_word_unlock(&io->lock);
  return mine;
}

xb_poll_slot *xb_io_slot(xb_io_sock *io, uint32_t want) {
  xb_word_lock(&io->lock);
  xb_poll_slot *slot = io->slot[line_of(want)];
  xb_word_unlock(&io->lock);
  return slot;
}

xb_poll_slot *xb_io_result(xb_ctx *ctx, xb_io_sock *io, uint32_t want, int *owed) {
  int k = line_of(want);
  io_line *l = &io->line[k];
  xb_io_op *gone = NULL;
  *owed = 0;
  xb_word_lock(&io->lock);
  xb_poll_slot *slot = io->slot[k];
  if (!slot) { /* a readiness poller's socket, or one no operation waited on yet */
    xb_word_unlock(&io->lock);
    return NULL;
  }
  purge(io, k, 0, &gone); /* a canceled operation at the head abandons the slot: what it took is owed */
  int none = io->closed || l->busy || l->head || xb_platform_poller_slot_state(slot) == XB_SLOT_FREE;
  int mine = !none && xb_platform_poller_slot_state(slot) == XB_SLOT_DONE;
  *owed = !none && !mine;
  if (mine) {
    l->busy = 1;
    xb_platform_poller_take_only(slot, 1); /* its result, or nothing: a blocking operation starts none there */
  }
  rearm_unlock(ctx, io); /* what waits behind the canceled ones */
  ended_all(ctx, gone);
  return mine ? slot : NULL;
}

/* The state of line `k`'s slot when what is there is an abandoned operation's (no operation at the line's head or
 * holding it); else XB_SLOT_FREE. */
static int owed_state(xb_io_sock *io, int k) {
  const io_line *l = &io->line[k];
  xb_word_lock(&io->lock);
  xb_poll_slot *slot = io->slot[k];
  int st = slot && !io->closed && !l->busy && !l->head ? xb_platform_poller_slot_state(slot) : XB_SLOT_FREE;
  xb_word_unlock(&io->lock);
  return st;
}

int xb_io_owed(xb_io_sock *io, uint32_t want) { return owed_state(io, line_of(want)) != XB_SLOT_FREE; }

void xb_io_wait_owed(xb_io_sock *io, uint32_t want, int64_t ns) {
  int k = line_of(want);
  /* read before the state: a completion taken after that changes it, so the park does not miss it */
  uint32_t seen = xb_atomic_load32(&io->ended[k], XB_SEQ_CST);
  if (owed_state(io, k) == XB_SLOT_UNDER_WAY) xb_park_wait_blocking(&io->ended[k], seen, ns);
}

/* The blocking operations parked on lines `lines` of `io` (a completion poller's) woken: a completion was taken
 * there, or the socket closed. */
static void parked_wake(xb_io_sock *io, uint32_t lines) {
  for (int k = 0; k < 2; ++k)
    if (lines & want_of(k)) {
      xb_atomic_add32(&io->ended[k], 1, XB_SEQ_CST);
      xb_park_wake(&io->ended[k], 1);
    }
}

void xb_io_end(xb_ctx *ctx, xb_io_sock *io, uint32_t want) {
  int k = line_of(want);
  xb_word_lock(&io->lock);
  io->line[k].busy = 0;
  if (io->slot[k]) xb_platform_poller_take_only(io->slot[k], 0);
  rearm_unlock(ctx, io); /* what waited behind it */
}

int xb_io_wait(xb_ctx *ctx, xb_io_sock *io, xb_io_op *op, int held) {
  int k = line_of(op->want);
  io_line *l = &io->line[k];
  xb_io_op *gone = NULL;
  uint32_t now = 0;
  xb_word_lock(&io->lock);
  attach(io, 1);
  int ok = !io->closed && !io->refused;
  if (ok) {
    purge_both(io, 0, &gone); /* the canceled ones go here, so that a socket idle for long keeps none */
    if (held) { /* given back after the purge: the slot is this one's, abandoned by none of those */
      l->busy = 0;
      push_front(l, op); /* it came before those that waited behind it */
    } else {
      push_back(l, op);
    }
    xb_atomic_add32(&waiting, 1, XB_ACQ_REL); /* before the poller can end it */
    if (!arm(io, &now)) { /* the poller refused the socket: every operation leaves, this one by its caller */
      unlink_op(l, op);
      xb_atomic_add32(&waiting, (uint32_t)-1, XB_ACQ_REL);
      purge_both(io, 1, &gone);
      now = 0;
      ok = 0;
    }
  }
  if (!ok && held) {
    l->busy = 0;
    if (io->slot[k]) xb_platform_poller_abandon(io->slot[k]); /* what it started there is no one's */
  }
  xb_word_unlock(&io->lock);
  if (!ok) root_op(ctx, op); /* the caller's again, and failing the others may collect */
  ended_all(ctx, gone);
  if (!ok) xb_gc_root_pop(ctx, 3);
  if (ok) xb_sched_io_interest();
  serve_now(ctx, io, now);
  return ok;
}

void xb_io_close(xb_ctx *ctx, xb_io_sock *io) {
  xb_io_op *gone = NULL;
  xb_word_lock(&io->lock);
  int first = !io->closed;
  io->closed = 1;
  purge_both(io, 1, &gone);
  int added = io->added;
  uint32_t parked = io->slot[0] ? XB_POLL_READ | XB_POLL_WRITE : 0u;
  xb_word_unlock(&io->lock);
  if (first && added) xb_platform_poller_forget(poller, io->s);
  parked_wake(io, parked);
  ended_all(ctx, gone);
  owed_served();
}

void xb_io_free(xb_io_sock *io) {
  for (int k = 0; k < 2; ++k)
    if (io->slot[k]) xb_platform_poller_detach(io->slot[k]);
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
    purge_both(io, 0, &gone);
    xb_word_unlock(&io->lock);
  }
  xb_word_unlock(&listLock);
  reacting = 1;
  ended_all(ctx, gone);
  reacting = 0;
  owed_served();
}

int xb_io_waiting(void) {
  return xb_atomic_load32(&waiting, XB_ACQUIRE) != 0 ||
         (xb_atomic_load32(&started, XB_ACQUIRE) == 1 && xb_platform_poller_owed(poller));
}

void xb_io_wake(void) {
  if (xb_atomic_load32(&started, XB_ACQUIRE) == 1) xb_platform_poller_wake(poller);
}

/* The operations of a line of `io` tried while the socket is ready, the line held meanwhile: until one finds it not
 * ready (back at the line's head), or none is left. One that waits for its slot's completion is tried again at once
 * when the completion came while the line was held (its event found the line held and left it). */
static void serve(xb_ctx *ctx, xb_io_sock *io, int write) {
  io_line *l = &io->line[write];
  for (;;) {
    xb_word_lock(&io->lock);
    xb_io_op *op = io->closed || l->busy ? NULL : pop_front(l);
    if (op) l->busy = 1;
    xb_poll_slot *slot = io->slot[write];
    xb_word_unlock(&io->lock);
    if (!op) return;
    root_op(ctx, op);
    int done = op->attempt(ctx, op, slot);
    xb_word_lock(&io->lock);
    l->busy = 0;
    int closed = io->closed;
    if (!done && !closed) push_front(l, op);
    int again = !done && !closed && unserved(io, write);
    if (!done && closed && slot) xb_platform_poller_abandon(slot); /* what it started there is no one's */
    xb_word_unlock(&io->lock);
    if (done || closed) ended(ctx, op, !done);
    xb_gc_root_pop(ctx, 3);
    if (!done && !again) return;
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
    if (xb_platform_poller_completes()) parked_wake(io, events[i].ready);
    serve_now(ctx, io, events[i].ready);
    xb_word_lock(&io->lock);
    rearm_unlock(ctx, io); /* what still waits (one shot); refused, it ends */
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

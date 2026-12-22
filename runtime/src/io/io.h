/* The I/O reactor (docs/concurrency.md#io-reactor): one poller for the process, served by the worker about to park
 * (core/sched.c), on which asynchronous operations of sockets wait to be ready. */
#ifndef XB_IO_H
#define XB_IO_H

#include "xbrt_int.h"

#include "platform/platform.h"

/* An operation waiting for its socket (malloc'ed by its maker, freed here once it ended). attempt() tries it, with
 * its socket in use (the maker counted a use) and its line's slot (a completion poller's, platform.h; else NULL): 1
 * when it ended (its task settled, the use given back; the slot abandoned when it did not take its result), 0 when
 * the socket is not ready after all, or its operation is under way in the slot (it waits again). fail() ends it
 * without trying (its socket closed, its task canceled meanwhile): its task given what the operation gives after an
 * error (unless canceled), its use given back. Its items are roots of the collector while it waits (xb_io_mark) and
 * while it is tried. */
typedef struct xb_io_op {
  int (*attempt)(xb_ctx *ctx, struct xb_io_op *op, xb_poll_slot *slot);
  void (*fail)(xb_ctx *ctx, struct xb_io_op *op);
  uint32_t want;     /* XB_POLL_READ or XB_POLL_WRITE */
  int kind;          /* the maker's: which operation it is */
  xb_item task;      /* the task the operation completes */
  xb_item handle;    /* the socket's handle */
  xb_item data;      /* what it sends (NIL: nothing) */
  int64_t count;     /* the maker's: the bytes asked for, or sent so far */
  xb_sockaddr addr;  /* the maker's: an address to connect or send to */
  struct xb_io_op *next;
} xb_io_op;

/* A socket the poller may wait on (the reactor's own memory, which the poller's events name). */
typedef struct xb_io_sock xb_io_sock;

xb_io_sock *xb_io_sock_new(xb_socket s);
/* The line of `want` (XB_POLL_READ or XB_POLL_WRITE) taken by a new operation to try at once: 1 when nothing waits in
 * it and no one serves it (the caller holds it, and gives it back with xb_io_end, or with xb_io_wait when its operation
 * waits after all), 0 when the operation is to wait behind the others (xb_io_wait). */
int xb_io_begin(xb_io_sock *io, uint32_t want);
void xb_io_end(xb_ctx *ctx, xb_io_sock *io, uint32_t want);
/* The slot of the line of `want` (NULL: none), which a new operation holding its line (xb_io_begin) tries in. */
xb_poll_slot *xb_io_slot(xb_io_sock *io, uint32_t want);
/* For a blocking operation, which takes no place in the lines: the canceled operations of the line of `want` gone
 * first (one at its head abandons the slot), then the line held when nothing waits in it and its slot keeps the result
 * of an operation that ended without its owner (a receive or an accept canceled after it took something): the slot,
 * which the caller takes the result from (its operations then take a result there is but start none:
 * xb_platform_poller_take_only), then gives the line back (xb_io_end); else NULL, `*owed` set when such an operation is
 * still under way there, whose result comes before what the caller would take itself: it waits for it
 * (xb_io_wait_owed). xb_io_owed: whether nothing waits in the line and its slot has such a result or such an operation
 * (looked at without holding the line). */
xb_poll_slot *xb_io_result(xb_ctx *ctx, xb_io_sock *io, uint32_t want, int *owed);
int xb_io_owed(xb_io_sock *io, uint32_t want);
/* Waits up to `ns` nanoseconds (< 0: no limit) while an abandoned operation is under way in the slot of the line of
 * `want` (xb_io_owed): until the reactor takes its completion, or the socket closes (it blocks: xb_sleeping_run). It
 * may end early: the caller looks again. */
void xb_io_wait_owed(xb_io_sock *io, uint32_t want, int64_t ns);
/* The slot's operation abandoned (xb_platform_poller_abandon), a worker found to take its completion. */
void xb_io_abandon(xb_poll_slot *slot);
/* `op` waits on `io` until it is ready (queued, the poller armed; `held`: at the head of its line, which the caller
 * held, given back): 0 when it could not (the poller could not start, or the socket closed): the caller ends it, its
 * items as they were (rooted meanwhile). */
int xb_io_wait(xb_ctx *ctx, xb_io_sock *io, xb_io_op *op, int held);
/* The socket closing (before the system's socket closes): forgotten by the poller, every operation waiting on it
 * failed; nothing waits on it any more. A second close is nothing. */
void xb_io_close(xb_ctx *ctx, xb_io_sock *io);
/* The socket's reactor memory given back, closed already and used by no one (its socket's last use ended): freed once
 * no event of the poller's can name it. */
void xb_io_free(xb_io_sock *io);
/* The operations whose tasks ended meanwhile (canceled by their tokens) taken out of their lines and ended: the
 * scheduler's monitor does it every XB_IO_SWEEP_NS while operations wait, so that a canceled one on a socket that stays
 * quiet keeps neither its socket nor its task. */
#define XB_IO_SWEEP_NS (1000 * XB_NS_PER_MS)
void xb_io_sweep(xb_ctx *ctx);
/* Whether operations wait, or completions the poller owes are still to come (the scheduler then serves the poller). */
int xb_io_waiting(void);
/* One wait at the poller (`ns` < 0: no limit; 0: a look), its events' operations tried: the events taken. A wait ends
 * early with xb_io_wake(). One flow at a time serves the poller (the scheduler sees to it). */
int xb_io_poll(xb_ctx *ctx, int64_t ns);
void xb_io_wake(void);
/* A system's socket whose last use ended on the reactor's own thread (the poller's owner trying an operation, the
 * monitor's sweep), which must not wait for its close (a linger): 1 when the reactor took it, closed later by a worker
 * (xb_io_closes, after it served the poller or before it parks); 0 on any other thread: the caller closes it. */
int xb_io_close_socket(xb_socket s);
int xb_io_closes_pending(void);
void xb_io_closes(void);
void xb_io_mark(int (*mark)(xb_item *));

#endif

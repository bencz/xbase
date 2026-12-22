/* The scheduler of tasks (core/sched.c, docs/concurrency.md#scheduler): a pool of worker threads that run the tasks
 * submitted to it (rtl/tasks.c runs each one: xb_task_run). */
#ifndef XB_SCHED_H
#define XB_SCHED_H

#include "core/context.h"

/* Where xb_sched_submit puts a task: */
enum {
  XB_SUBMIT_QUEUE, /* on the calling worker's queue (the pool's from another thread) */
  XB_SUBMIT_NEXT,  /* the next the calling worker runs; others woken as for any submission (the caller goes on) */
  XB_SUBMIT_CONTINUE /* the next the calling worker runs, a continuation a completion readied: with nothing displaced,
                        no worker is woken (the completer usually ends or suspends at once, and one woken would only
                        search), the monitor only, so that a completer that goes on hands it over once it runs long */
};

/* Schedules `task` (an object of the Task class, shared, its state scheduled), as `how` says (XB_SUBMIT_*); workers are
 * woken or started as the work needs. */
void xb_sched_submit(xb_object *task, int how);

/* Whether the calling thread is a worker running a task. */
int xb_sched_in_worker(void);

/* How a worker running a task enters an operation that may block it, or leaves it (xb_sched_blocking): */
enum {
  XB_BLOCK_LEAVE, /* the operation returned */
  XB_BLOCK_MAY,   /* one that usually returns at once (a file's I/O): its place goes to another worker only once the
                     monitor finds it in the same operation at two of its looks, while work waits */
  XB_BLOCK_WAITS  /* one that waits (a park, a pause, a command): when work waits, another takes its place at once */
};

/* xb_blocking_run's and xb_sleeping_run's (blocking handoff). */
void xb_sched_blocking(int how);
/* The places workers handed over to others so far (blocking handoff, tasks that run long): for tests. */
uint32_t xb_sched_handoffs(void);

/* The program ends (xb_quit_all): the workers and the timers' thread stop. xb_sched_end, once they ended
 * (xb_threads_end): the timers left fire as the program ends them (xb_task_timer), the tasks that never started are
 * canceled (xb_task_cancel), and the pool and the timers may start again. */
void xb_sched_stop(void);
void xb_sched_end(xb_ctx *ctx);

/* A timer: at the monotonic time `deadline`, the timers' thread fires `target` (an object of the Task class:
 * xb_task_timer). */
void xb_timer_add(xb_object *target, int64_t deadline);
/* A timer's target ended before the timer's deadline: the timer is dead, dropped once enough are (xb_timer_add's
 * heap compacted when they reach half of it), so tasks that end long before their deadlines are not kept. */
void xb_timer_dropped(void);

/* A thread that is no worker ends: its feeder (the queue its submissions went to) serves another thread. */
void xb_sched_thread_end(void);

/* The number of workers that run tasks at once (//WORKERS:n; 0: one per processor the program may run on). */
void xb_sched_set_workers(unsigned n);
/* The workers alive now, the number that run tasks at once (the target) and the most there may be (TaskWorkers()). */
void xb_sched_workers(uint32_t *alive, uint32_t *runAtOnce, uint32_t *most);

/* The tasks the queues hold, for the collector (every other thread stopped): `mark` may move them. */
void xb_sched_mark(int (*mark)(xb_item *));
/* An operation waits on the poller (io/io.c): the pool made, and a worker woken (or started) to serve the poller
 * unless one serves it. */
void xb_sched_io_interest(void);

/* rtl/tasks.c: runs the task in `*task` (rooted) on `ctx` when it is still to start, else nothing; cancels one that
 * will never run. */
void xb_task_run(xb_ctx *ctx, xb_item *task);
void xb_task_cancel(xb_ctx *ctx, xb_item *task);

/* rtl/tasks.c: the timer of `*target` (rooted) set for `deadline` is due; with `ending`, the program ends first: a
 * delay or a timeout is canceled, a cancellation source canceled. xb_task_timer_dead: whether a timer for `target`
 * (under the timers' lock, no safepoint) is needed no more: its target settled, or a later CancelAfter replaced it. */
void xb_task_timer(xb_ctx *ctx, xb_item *target, int64_t deadline, int ending);
int xb_task_timer_dead(void *target, int64_t deadline);

/* The program's start procedure returned `*value`: a Task (an asynchronous start procedure's) is waited for, and its
 * failure or cancellation raised as Result raises them (the default error handler reports an error and ends the
 * program). */
void xb_task_await_start(xb_ctx *ctx, const xb_item *value);

#endif

/* The process's first thread (core/firstthread.h): it waits while the program runs on a thread of
 * its own (core/main.c), or runs a function a driver asked it to, then waits for the program's end. Apart from
 * main.c, so that what asks for it does not bring a program's main() in. */
#include "xbrt_int.h"

#include "core/firstthread.h"
#include "core/sync.h"
#include "platform/atomic.h"

enum { FIRST_WAITS, FIRST_ASKED, FIRST_OVER, FIRST_BUSY };
static uint32_t firstState = FIRST_WAITS;
static void (*firstRuns)(void);

/* The first thread's state from FIRST_WAITS to `to`; whether it was FIRST_WAITS. */
static int first_leaves_wait(uint32_t to) {
  uint32_t waits = FIRST_WAITS;
  if (!xb_atomic_cas32(&firstState, &waits, to, XB_SEQ_CST)) return 0;
  xb_park_wake(&firstState, 1);
  return 1;
}

int xb_first_thread_run(void (*fn)(void)) {
  firstRuns = fn; /* published by the state's change */
  return first_leaves_wait(FIRST_ASKED);
}

void xb_first_thread_over(void) { first_leaves_wait(FIRST_OVER); }

void xb_first_thread_busy(void) { xb_atomic_store32(&firstState, FIRST_BUSY, XB_SEQ_CST); }

void xb_first_thread_wait(xb_thread program) {
  for (uint32_t seen; (seen = xb_atomic_load32(&firstState, XB_SEQ_CST)) == FIRST_WAITS;)
    xb_park_wait(&firstState, seen, -1);
  if (xb_atomic_load32(&firstState, XB_SEQ_CST) == FIRST_ASKED) firstRuns();
  xb_thread_join(program);
}

/* The process's first thread (core/firstthread.c). */
#ifndef XB_CORE_FIRSTTHREAD_H
#define XB_CORE_FIRSTTHREAD_H

#include "platform/platform.h"

/* The process's first thread, which waits while the program runs on a thread of its own, runs `fn` instead (a
 * terminal driver's main loop, which some window systems run there alone), then waits for the program's end; 0 when
 * it cannot (the program runs on the first thread itself: its own thread could not start). Once. */
int xb_first_thread_run(void (*fn)(void));
/* core/main.c's: the program's thread ended; the program runs on the first thread itself; the first thread's wait,
 * until the program's thread `program` ended (running what a driver asked first). */
void xb_first_thread_over(void);
void xb_first_thread_busy(void);
void xb_first_thread_wait(xb_thread program);

#endif

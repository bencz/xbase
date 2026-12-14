/* A wake of every waiter wakes those that wait when it begins, once each, and ends: 64 threads that wait again at once
 * on a value that never changes (as waiters do when a QUIT is raised over contexts without one, or a Condition's
 * NotifyAll sends them back) keep coming back while it wakes them; each of 200 wakes ends within a second, having
 * woken at most the 64. */
#include "check.h"
#include "core/sync.h"

#define WAITERS 64
#define WAKES 200

static uint32_t word, stop, started;

static void waiter(void *arg) {
  (void)arg;
  xb_atomic_add32(&started, 1, XB_RELEASE);
  while (!xb_atomic_load32(&stop, XB_ACQUIRE)) xb_park_wait(&word, 0, -1);
}

int main(void) {
  xb_platform_init();
  xb_thread threads[WAITERS];
  for (size_t k = 0; k < WAITERS; ++k) CHECK(xb_thread_start(&threads[k], 0, waiter, NULL));
  while (xb_atomic_load32(&started, XB_ACQUIRE) < WAITERS) xb_platform_sleep_ms(1);
  xb_platform_sleep_ms(50); /* most of them asleep by now */
  int64_t longest = 0;
  for (int i = 0; i < WAKES; ++i) {
    int64_t before = xb_platform_monotonic_ns();
    CHECK(xb_park_wake(&word, 1) <= WAITERS);
    int64_t took = xb_platform_monotonic_ns() - before;
    if (took > longest) longest = took;
  }
  CHECK(longest < 1000 * XB_NS_PER_MS);
  xb_atomic_store32(&stop, 1, XB_RELEASE);
  xb_atomic_store32(&word, 1, XB_RELEASE); /* a wait that begins now returns at once */
  xb_park_wake(&word, 1);
  for (size_t k = 0; k < WAITERS; ++k) xb_thread_join(threads[k]);
  printf("park_wake_all ok (longest wake %.2f ms)\n", (double)longest / XB_NS_PER_MS);
  return 0;
}

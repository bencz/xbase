#include "core/sync.h"

#include <stdlib.h>

static _Alignas(8) uint64_t lastNumber;
static XB_THREAD_LOCAL uint64_t threadNumber;
static XB_THREAD_LOCAL xb_flow *innermost;

static uint64_t number_new(void) { return xb_atomic_add64(&lastNumber, 1, XB_RELAXED) + 1; /* from 1: 0 is no owner */ }

uint64_t xb_thread_self(void) {
  if (!threadNumber) threadNumber = number_new();
  return threadNumber;
}

uint64_t xb_flow_self(void) {
  if (!innermost) return xb_thread_self();
  if (!innermost->number) innermost->number = number_new(); /* most flows take no lock: numbered when one does */
  return innermost->number;
}

void xb_flow_enter(xb_flow *flow) {
  flow->outer = innermost;
  innermost = flow;
}

void xb_flow_leave(xb_flow *flow) { innermost = flow->outer; }

int xb_flow_outer(uint64_t owner) {
  if (!owner || !innermost) return 0; /* the thread's own flow runs inside none */
  if (owner == threadNumber) return 1;
  for (const xb_flow *f = innermost->outer; f; f = f->outer)
    if (f->number == owner) return 1;
  return 0;
}

/* The parking lot: a waiter queues in the bucket of its address, in arrival order, and sleeps on a word of its own
 * (`woken`, through the system's wait on an address: XB_PLATFORM_ADDR_WAIT) or else on a condition of its own, so that
 * a wake reaches exactly the waiters it marks. With the wait on an address, the waker takes the waiters it wakes off
 * the list and marks them under the bucket's lock, and makes the system's wakes after it, so that no system call holds
 * the lock; a waiter that finds itself marked is off the list and leaves at once, and one its deadline woke takes the
 * lock again, to leave the list unless it was marked meanwhile. The waiter's record, on its stack, may be gone when the
 * waker's system call comes: a wake on that address then, for whatever waits there, is one of the waits' wakes for no
 * reason (the system's wait keys on the address alone). A wake of every waiter takes PARK_WAKES at a time, each pass
 * under the lock, and only those that came before it began (their tickets, the order in which they came): a waiter it
 * woke that waits again is not woken twice. On conditions, the waker marks and signals under the lock, which the
 * waiter takes again before it leaves. Buckets are made when first used (a bucket's state: 0 none, 1 being made, 2
 * ready), since the lot serves xb_once itself. */
#define PARK_BUCKETS 256u
#define PARK_YIELDS 64u /* tries that yield before those that sleep, while another thread makes a bucket */
#define PARK_WAKES 32u  /* waiters a wake takes off the list before it wakes them, out of the lock */

typedef struct parked {
  const uint32_t *addr;
#if !XB_PLATFORM_ADDR_WAIT
  xb_cond wake;
#endif
  uint32_t woken;  /* 1 once woken (atomic where the waiter sleeps on it) */
  uint32_t ticket; /* the bucket's count of arrivals when it came */
  struct parked *next;
} parked;

typedef struct bucket {
  uint32_t state;
  uint32_t waiting;  /* threads parked (or about to) in it: a wake that finds none takes no lock */
  uint32_t arrivals; /* waiters that came, wrapping: their tickets (under the lock) */
  xb_mutex lock;
  parked *head, *tail;
} bucket;

static bucket buckets[PARK_BUCKETS];

static bucket *bucket_of(const uint32_t *addr) {
  uintptr_t h = (uintptr_t)addr / sizeof *addr;
  h ^= h >> 7;
  bucket *b = &buckets[h % PARK_BUCKETS];
  uint32_t state = xb_atomic_load32(&b->state, XB_ACQUIRE);
  for (uint32_t tries = 0; state != 2; ++tries) {
    uint32_t none = 0;
    if (state == 0 && xb_atomic_cas32(&b->state, &none, 1, XB_ACQ_REL)) {
      if (!xb_mutex_init(&b->lock)) abort(); /* no system objects left: nothing can wait */
      xb_atomic_store32(&b->state, 2, XB_RELEASE);
    } else {
      xb_platform_sleep_ms(tries < PARK_YIELDS ? 0 : 1); /* another thread is making it */
    }
    state = xb_atomic_load32(&b->state, XB_ACQUIRE);
  }
  return b;
}

/* Waiter `w` off the list of `b`, after `prev` (null: the first), under the bucket's lock. */
static void unlink_parked(bucket *b, parked *prev, parked *w) {
  if (prev) prev->next = w->next;
  else b->head = w->next;
  if (b->tail == w) b->tail = prev;
}

/* xb_park_wait, also not sleeping when the word at `stop` (if any) has a bit of `mask`: tested under the bucket's lock,
 * after the waiter counted itself, so a thread that sets the bit and then wakes `addr` never misses the waiter. */
static int park_wait(const uint32_t *addr, uint32_t expected, const uint32_t *stop, uint32_t mask, int64_t ns) {
  bucket *b = bucket_of(addr);
  int64_t deadline = ns < 0 ? 0 : xb_platform_monotonic_ns() + (ns < XB_WAIT_NS_MAX ? ns : XB_WAIT_NS_MAX);
  parked me;
  me.addr = addr;
  me.woken = 0;
  me.next = NULL;
#if !XB_PLATFORM_ADDR_WAIT
  if (!xb_cond_init(&me.wake)) abort();
#endif
  xb_mutex_lock(&b->lock);
  xb_atomic_add32(&b->waiting, 1, XB_SEQ_CST); /* before the value is read: a waker that changed it sees this */
  if (xb_atomic_load32(addr, XB_SEQ_CST) != expected || (stop && (xb_atomic_load32(stop, XB_SEQ_CST) & mask))) {
    xb_atomic_add32(&b->waiting, (uint32_t)-1, XB_RELAXED);
    xb_mutex_unlock(&b->lock);
#if !XB_PLATFORM_ADDR_WAIT
    xb_cond_destroy(&me.wake);
#endif
    return 1;
  }
  me.ticket = b->arrivals++;
  if (b->tail) b->tail->next = &me;
  else b->head = &me;
  b->tail = &me;
  int64_t left = 1;
#if XB_PLATFORM_ADDR_WAIT
  xb_mutex_unlock(&b->lock);
  while (!xb_atomic_load32(&me.woken, XB_ACQUIRE) && left > 0) { /* the deadline decides, as below */
    if (ns >= 0) left = deadline - xb_platform_monotonic_ns();
    if (left > 0) xb_platform_addr_wait(&me.woken, 0, ns < 0 ? -1 : left);
  }
  if (xb_atomic_load32(&me.woken, XB_ACQUIRE)) return 1; /* off the list: the waker took it */
  xb_mutex_lock(&b->lock);
  if (xb_atomic_load32(&me.woken, XB_RELAXED)) { /* marked meanwhile, under the lock: off the list */
    xb_mutex_unlock(&b->lock);
    return 1;
  }
#else
  while (!me.woken && left > 0) { /* the deadline decides, not what a timed wait reports */
    if (ns < 0) {
      xb_cond_wait(&me.wake, &b->lock);
    } else {
      left = deadline - xb_platform_monotonic_ns();
      if (left > 0) xb_cond_wait_ns(&me.wake, &b->lock, left);
    }
  }
#endif
  parked *prev = NULL;
  for (parked *w = b->head; w != &me; w = w->next) prev = w;
  unlink_parked(b, prev, &me);
  xb_atomic_add32(&b->waiting, (uint32_t)-1, XB_RELAXED);
  xb_mutex_unlock(&b->lock);
#if !XB_PLATFORM_ADDR_WAIT
  xb_cond_destroy(&me.wake);
#endif
  return me.woken || left > 0;
}

int xb_park_wait(const uint32_t *addr, uint32_t expected, int64_t ns) { return park_wait(addr, expected, NULL, 0, ns); }

uint32_t xb_park_wake(const uint32_t *addr, int all) {
  bucket *b = bucket_of(addr);
  xb_atomic_fence(XB_SEQ_CST); /* the value the caller changed, before the count is read: see xb_park_wait */
  if (!xb_atomic_load32(&b->waiting, XB_SEQ_CST)) return 0;
  uint32_t n = 0;
#if XB_PLATFORM_ADDR_WAIT
  uint32_t *words[PARK_WAKES], taken, before = 0;
  int first = 1;
  do { /* PARK_WAKES at a time, each off the list and marked under the lock, woken out of it */
    taken = 0;
    xb_mutex_lock(&b->lock);
    if (first) before = b->arrivals; /* the waiters there when the wake began: tickets below it */
    first = 0;
    parked *prev = NULL;
    for (parked *w = b->head; w && taken < PARK_WAKES && (all || n + taken == 0);) {
      parked *next = w->next; /* read before the mark: the waiter may leave once marked */
      if (w->addr != addr || (int32_t)(w->ticket - before) >= 0) {
        prev = w;
      } else {
        unlink_parked(b, prev, w);
        xb_atomic_add32(&b->waiting, (uint32_t)-1, XB_RELAXED);
        words[taken++] = &w->woken;
        xb_atomic_store32(&w->woken, 1, XB_RELEASE);
      }
      w = next;
    }
    xb_mutex_unlock(&b->lock);
    for (uint32_t k = 0; k < taken; ++k) xb_platform_addr_wake(words[k]);
    n += taken;
  } while (all && taken == PARK_WAKES);
#else
  xb_mutex_lock(&b->lock);
  for (parked *w = b->head; w && (all || !n); w = w->next) {
    if (w->addr != addr || w->woken) continue;
    w->woken = 1;
    xb_cond_signal(&w->wake);
    ++n;
  }
  xb_mutex_unlock(&b->lock);
#endif
  return n;
}

typedef struct park_args {
  const uint32_t *addr, *stop;
  uint32_t expected, mask;
  int64_t ns;
} park_args;

static void park(void *p) {
  const park_args *a = p;
  park_wait(a->addr, a->expected, a->stop, a->mask, a->ns);
}

void xb_park_wait_blocking(const uint32_t *addr, uint32_t expected, int64_t ns) {
  park_args a = {addr, NULL, expected, 0, ns};
  xb_sleeping_run(park, &a);
}

void xb_park_wait_blocking_stop(const uint32_t *addr, uint32_t expected, const uint32_t *stop, uint32_t mask,
                                int64_t ns) {
  park_args a = {addr, stop, expected, mask, ns};
  xb_sleeping_run(park, &a);
}

void xb_park_wait_short(const uint32_t *addr, uint32_t expected, int64_t ns) {
  park_args a = {addr, NULL, expected, 0, ns};
  xb_waiting_run(park, &a);
}

void xb_word_lock(uint32_t *w) {
  uint32_t free_state = 0;
  if (xb_atomic_cas32(w, &free_state, 1, XB_ACQUIRE)) return;
  for (uint32_t spin = 0; spin < XB_LOCK_SPINS; ++spin) { /* loads until it looks free: the holder's work is short */
    if (xb_atomic_load32(w, XB_RELAXED)) continue;
    free_state = 0;
    if (xb_atomic_cas32(w, &free_state, 1, XB_ACQUIRE)) return;
  }
  while (xb_atomic_xchg32(w, 2, XB_ACQUIRE) != 0) /* the address again after each wait */
    xb_park_wait_short(w, 2, -1);
}

void xb_word_unlock(uint32_t *w) {
  if (xb_atomic_xchg32(w, 0, XB_RELEASE) == 2) xb_park_wake(w, 0);
}

/* The holder's number is written only by the holder, so a caller that reads its own there holds the lock. */
static void hold(const xb_rwords *w, uint64_t self) {
  xb_atomic_store64(w->owner, self, XB_RELAXED);
  *w->depth = 1;
}

int xb_rwords_try(const xb_rwords *w, uint64_t self) {
  if (xb_atomic_load64(w->owner, XB_RELAXED) == self) {
    ++*w->depth;
    return 1;
  }
  uint32_t free_state = 0;
  if (!xb_atomic_cas32(w->state, &free_state, 1, XB_SEQ_CST)) return 0;
  hold(w, self);
  return 1;
}

int xb_rwords_claim(const xb_rwords *w, uint64_t self) {
  if (xb_atomic_xchg32(w->state, 2, XB_SEQ_CST) != 0) return 0;
  hold(w, self);
  return 1;
}

int xb_rwords_release(const xb_rwords *w, uint64_t self) {
  if (xb_atomic_load64(w->owner, XB_RELAXED) != self) return 0;
  if (--*w->depth) return 1;
  xb_atomic_store64(w->owner, 0, XB_RELAXED);
  if (xb_atomic_xchg32(w->state, 0, XB_SEQ_CST) == 2) xb_park_wake(w->state, 0);
  return 1;
}

static xb_rwords rlock_words(xb_rlock *l) { return (xb_rwords){&l->state, &l->owner, &l->depth}; }

void xb_rlock_lock(xb_rlock *l) {
  xb_rwords w = rlock_words(l);
  uint64_t self = xb_thread_self();
  if (xb_rwords_try(&w, self)) return;
  while (!xb_rwords_claim(&w, self)) xb_park_wait_blocking(&l->state, 2, -1); /* its holder may wait for a collection */
}

void xb_rlock_unlock(xb_rlock *l) {
  xb_rwords w = rlock_words(l);
  if (!xb_rwords_release(&w, xb_thread_self())) abort(); /* only its holder releases it */
}

void xb_once(xb_once_flag *flag, void (*fn)(void)) {
  uint32_t state = xb_atomic_load32(&flag->state, XB_ACQUIRE);
  if (state == 2) return;
  uint32_t none = 0;
  if (state == 0 && xb_atomic_cas32(&flag->state, &none, 1, XB_ACQ_REL)) {
    fn();
    xb_atomic_store32(&flag->state, 2, XB_RELEASE);
    xb_park_wake(&flag->state, 1);
    return;
  }
  while (xb_atomic_load32(&flag->state, XB_ACQUIRE) != 2) xb_park_wait(&flag->state, 1, -1);
}

static xb_mutex output;
static xb_once_flag outputMade = XB_ONCE_INIT;

static void make_output_lock(void) {
  if (!xb_mutex_init(&output)) abort();
}

void xb_output_lock(void) {
  xb_once(&outputMade, make_output_lock);
  xb_mutex_lock(&output);
}

void xb_output_unlock(void) { xb_mutex_unlock(&output); }

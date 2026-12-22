/* The pages and the lock of an index file (rdd/ifile.h). */
#include "rdd/ifile.h"

#include "xbrt_int.h"

#include <stdlib.h>

void xb_ifile_init(xb_ifile *f, const xb_ifile_ops *ops, void *owner, xb_shared *s, int shared, uint32_t max,
                   size_t pageSize, const xb_ifile_locks *locks) {
  f->ops = ops;
  f->pageSize = pageSize;
  f->owner = owner;
  f->s = s;
  f->f = xb_shared_handle(s);
  f->locks = *locks;
  f->shared = shared;
  f->held = 0;
  f->heldOk = f->heldWrote = f->wrote = f->raised = f->outerOk = 0;
  f->raisedAt = 0;
  f->locked = XB_LOCK_NONE;
  xb_pages_init(&f->pages, max);
  f->cache = calloc(max, sizeof *f->cache);
  if (!f->cache) xb_gc_fatal("out of memory");
}

void xb_ifile_free(xb_ifile *f) {
  for (uint32_t i = 0; i < f->pages.count; ++i) free(f->cache[i]);
  free(f->cache);
  f->cache = NULL;
  xb_pages_free(&f->pages);
}

xb_ipage *xb_ifile_kept(xb_ifile *f, uint32_t offset) {
  uint16_t s = xb_pages_find(&f->pages, offset);
  return s ? f->cache[s - 1] : NULL;
}

xb_ipage *xb_ifile_find(xb_ifile *f, uint32_t offset) {
  xb_ipage *p = xb_ifile_kept(f, offset);
  if (p) xb_ifile_use(f, p);
  return p;
}

void xb_ifile_use(xb_ifile *f, xb_ipage *p) { xb_pages_use(&f->pages, p->self); }

void xb_ifile_place(xb_ifile *f, xb_ipage *p, uint32_t offset) {
  p->offset = offset;
  xb_pages_place(&f->pages, p->self, offset);
  if (offset) xb_pages_use(&f->pages, p->self);
}

static int write_page(xb_ifile *f, xb_ipage *p, int32_t *err) {
  if (!f->ops->write(f, p, err)) return 0;
  p->dirty = 0;
  return 1;
}

xb_ipage *xb_ifile_victim(xb_ifile *f, int32_t *err) {
  const xb_ifile_ops *ops = f->ops;
  int grow = f->pages.count < ops->min                             ? XB_PAGES_NEED
             : !ops->byteCap || f->pages.bytes < ops->byteCap ? XB_PAGES_GROW
                                                               : XB_PAGES_KEEP;
  uint16_t s = xb_pages_spare(&f->pages, grow, f->pageSize);
  if (s && !f->cache[s - 1]) {
    xb_ipage *p = calloc(1, f->pageSize);
    if (!p) xb_gc_fatal("out of memory");
    p->self = s;
    f->cache[s - 1] = p;
    return p;
  }
  if (!s) {
    s = xb_pages_oldest(&f->pages);
    while (s && f->cache[s - 1]->pins) s = xb_pages_newer(&f->pages, s);
  }
  if (!s) { /* every page held: an operation never holds that many */
    *err = XB_FERR_FAILURE;
    return NULL;
  }
  xb_ipage *p = f->cache[s - 1];
  if (p->offset && p->dirty && !write_page(f, p, err)) return NULL;
  xb_ifile_place(f, p, 0);
  if (ops->leave) ops->leave(p);
  return p;
}

void xb_ifile_touch(xb_ifile *f, xb_ipage *p) {
  p->dirty = 1;
  f->wrote = 1;
}

int xb_ifile_write_all(xb_ifile *f, int32_t *err) {
  for (uint32_t i = 0; i < f->pages.count; ++i) {
    xb_ipage *p = f->cache[i];
    if (p->offset && p->dirty && !write_page(f, p, err)) return 0;
  }
  return 1;
}

void xb_ifile_forget(xb_ifile *f) {
  for (uint32_t i = 0; i < f->pages.count; ++i) {
    xb_ipage *p = f->cache[i];
    xb_ifile_place(f, p, 0);
    p->dirty = 0;
    if (f->ops->leave) f->ops->leave(p);
  }
}

/* Lets go of the lock held (`ok`: the operation's result so far, which an error here makes 0, the first error kept).
 * Every byte held is let go, whatever an earlier release gave: a writer's gate is never left held. */
static int unlock(xb_ifile *f, int ok, int32_t *err) {
  int32_t first = 0, e = 0;
  int done;
  if (f->locked == XB_LOCK_READ) {
    done = xb_shared_unlock(f->s, f->locks.readPos, 1, &first);
  } else {
    done = xb_shared_unlock(f->s, f->locks.writePos, f->locks.writeLen, &first);
    if (f->locks.writeGate && !xb_shared_unlock(f->s, f->locks.writeGate, 1, &e) && done) {
      done = 0;
      first = e;
    }
  }
  f->locked = XB_LOCK_NONE;
  if (!done && ok) {
    *err = first;
    ok = 0;
  }
  return ok;
}

/* The lock of an operation of kind `kind`, waiting for other users (`wait`). */
static int lock(xb_ifile *f, int kind, int wait, int32_t *err) {
  if (kind == XB_LOCK_READ) {
    if (!xb_shared_lock(f->s, f->locks.readPos, 1, XB_LOCK_READ, wait, err)) return 0;
  } else {
    if (f->locks.writeGate && !xb_shared_lock(f->s, f->locks.writeGate, 1, XB_LOCK_WRITE, wait, err)) return 0;
    if (!xb_shared_lock(f->s, f->locks.writePos, f->locks.writeLen, XB_LOCK_WRITE, wait, err)) {
      int32_t ignored;
      if (f->locks.writeGate) xb_shared_unlock(f->s, f->locks.writeGate, 1, &ignored);
      return 0;
    }
  }
  f->locked = kind;
  return 1;
}

/* The write lock in place of a read hold's read lock is tried this many times, after growing pauses (about half a
 * second in all), never waited for: another holder of the file's read lock may be waiting for this one's in turn. */
#define RAISE_TRIES 12
#define RAISE_PAUSE_MOST 63

/* Writes what the operations under the write lock changed (or drops it, `ok` 0) and lets the lock go. */
static int end_write(xb_ifile *f, int ok, int wrote, int32_t *err) {
  wrote = wrote || f->wrote;
  f->wrote = 0;
  if (ok && wrote) ok = f->ops->commit(f, err);
  if (!ok && wrote) f->ops->abandon(f); /* nothing half done is written later */
  return unlock(f, ok, err);
}

/* A read hold's lock back after a change inside it, or a raise that failed: what changed meanwhile read again. A hold
 * left without its lock (this failed) lets no operation run until it is let go. */
static int lower_lock(xb_ifile *f, int32_t *err) {
  f->raised = 0;
  f->raisedAt = 0;
  return lock(f, XB_LOCK_READ, 1, err) && f->ops->refresh(f, err);
}

/* A change inside a read hold: the write lock in place of the read lock (tried, RAISE_TRIES), what the format keeps
 * read again; when it cannot be had, the read lock back and 0 with 33. */
static int raise_lock(xb_ifile *f, int32_t *err) {
  int32_t ignored;
  int had = unlock(f, 1, err);
  uint32_t pause = 1;
  for (uint32_t tries = 1; had && !lock(f, XB_LOCK_WRITE, 0, err); ++tries) {
    if (*err != XB_FERR_LOCKED || tries == RAISE_TRIES) had = 0;
    else xb_shared_pause(pause);
    pause = pause < RAISE_PAUSE_MOST / 2 ? pause * 2 + 1 : RAISE_PAUSE_MOST;
  }
  if (had) {
    f->wrote = 0;
    if (f->ops->refresh(f, err)) {
      f->raised = 1;
      return 1;
    }
    unlock(f, 1, &ignored);
  }
  int32_t lost = *err;
  lower_lock(f, &ignored);
  *err = lost;
  return 0;
}

int xb_ifile_begin(xb_ifile *f, int kind, int32_t *err) {
  if (!f->shared) return 1;
  if (f->held && f->locked == XB_LOCK_NONE) { /* its lock was lost (lower_lock) */
    *err = XB_FERR_FAILURE;
    return 0;
  }
  if (f->held) return kind == XB_LOCK_READ || f->locked != XB_LOCK_READ || raise_lock(f, err);
  if (!lock(f, kind, 1, err)) return 0;
  f->wrote = 0;
  return f->ops->refresh(f, err) || unlock(f, 0, err);
}

int xb_ifile_finish(xb_ifile *f, int ok, int wrote, int32_t *err) {
  if (f->held && (!f->raised || f->raisedAt)) { /* the hold ends it */
    f->heldOk = f->heldOk && ok;
    f->heldWrote = f->heldWrote || wrote;
    return ok;
  }
  if (!f->shared) return ok;
  ok = end_write(f, ok, wrote, err);
  if (!f->raised) return ok;
  int32_t e = 0; /* one operation's change inside a read hold: the read lock back */
  if (lower_lock(f, &e)) return ok;
  if (ok) *err = e;
  return 0;
}

int xb_ifile_busy(xb_ifile *f, int32_t *err) {
  if (!f->shared || f->held) return 0;
  if (!lock(f, XB_LOCK_WRITE, 0, err)) return *err == XB_FERR_LOCKED;
  unlock(f, 1, err);
  return 0;
}

int xb_ifile_hold(xb_ifile *f, int write, int32_t *err) {
  if (f->held) {
    if (write && f->shared && f->locked == XB_LOCK_READ) { /* a change of several operations inside a read hold */
      if (!raise_lock(f, err)) return 0;
      f->raisedAt = f->held;
      f->outerOk = f->heldOk;
      f->heldOk = 1;
      f->heldWrote = 0;
    }
    ++f->held;
    return 1;
  }
  if (!xb_ifile_begin(f, write ? XB_LOCK_WRITE : XB_LOCK_READ, err)) return 0;
  f->held = 1;
  f->heldOk = 1;
  f->heldWrote = 0;
  return 1;
}

int xb_ifile_let_go(xb_ifile *f, int32_t *err) {
  if (--f->held && (!f->raised || f->held != f->raisedAt)) return 1;
  if (f->held) { /* the change's hold ends: written whole (or dropped), the read hold's lock back */
    int ok = end_write(f, f->heldOk, f->heldWrote, err);
    f->heldOk = f->outerOk;
    f->heldWrote = 0;
    int32_t e = 0;
    if (lower_lock(f, &e)) return ok;
    if (ok) *err = e;
    return 0;
  }
  return xb_ifile_finish(f, f->heldOk, f->heldWrote, err);
}

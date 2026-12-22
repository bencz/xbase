/* What the index formats (rdd/ntx.c, rdd/ndx.c, rdd/cdx.c, rdd/mdx.c, rdd/nsx.c) share of an index file: the pages
 * kept in memory, in the slots of rdd/pages.h, and the lock of a shared file held across an operation (docs/rdd.md,
 * Sharing). A format's page structure starts with an xb_ipage; the format reads, decodes and encodes its pages, this
 * layer finds them, gives up the one used longest ago that no operation holds, and writes the changed ones back through
 * the format. */
#ifndef XB_RDD_IFILE_H
#define XB_RDD_IFILE_H

#include "rdd/pages.h"

#include "core/shared_file.h"

/* The pages an NTX, NDX, MDX or NSX file keeps (rdd/pages.h, made as pages come): exclusive; shared (other programs'
 * changes drop them, and each change writes them back); whatever the process's budget (more than an operation
 * holds). */
#define XB_IFILE_CACHE 4096
#define XB_IFILE_CACHE_SHARED 512
#define XB_IFILE_CACHE_MIN 256

typedef struct xb_ipage {
  uint32_t offset; /* its offset in the file (0: the slot holds no page) */
  uint16_t self;   /* its slot (rdd/pages.h) */
  uint32_t pins;   /* uses in progress: never given up then */
  int dirty;
} xb_ipage;

typedef struct xb_ifile xb_ifile;

/* Shared, the locks of an operation: a reader's read lock on readPos; a writer's write lock on writeGate (when not 0),
 * then on the writeLen bytes at writePos, which hold the readers' bytes. */
typedef struct xb_ifile_locks {
  uint64_t readPos, writeGate, writePos, writeLen;
} xb_ifile_locks;

/* A format's part. */
typedef struct xb_ifile_ops {
  uint32_t min;     /* slots made whatever the process's budget (rdd/pages.h) */
  size_t byteCap;   /* past `min`, slots are made only while the pages take less than this (0: no such cap) */
  /* Writes a changed page. */
  int (*write)(xb_ifile *f, xb_ipage *p, int32_t *err);
  /* A page leaves its slot (NULL: nothing to do). */
  void (*leave)(xb_ipage *p);
  /* Shared, the lock just taken: the file's header read again, the pages kept forgotten when another program
   * changed the file. */
  int (*refresh)(xb_ifile *f, int32_t *err);
  /* Shared, a change done under the lock: the pages and the header written. */
  int (*commit)(xb_ifile *f, int32_t *err);
  /* Shared, a change that failed half way: nothing of it is written later (the pages are read again). */
  void (*abandon)(xb_ifile *f);
} xb_ifile_ops;

struct xb_ifile {
  const xb_ifile_ops *ops;
  void *owner;       /* the format's state */
  xb_shared *s;
  xb_file f;         /* s's handle */
  xb_ifile_locks locks; /* its table's lock scheme's (rdd.h) */
  int shared;        /* each operation under the lock */
  xb_pages pages;
  xb_ipage **cache;  /* each slot's page, by its number - 1 (NULL until the slot is made) */
  size_t pageSize;   /* the bytes of the format's page structure (a new slot's, zeros) */
  uint32_t held;     /* holds of the lock across operations; their result so far */
  int heldOk, heldWrote;
  int wrote;         /* the file changed since the lock was taken */
  int locked;        /* the kind of the lock held (XB_LOCK_READ, XB_LOCK_WRITE; XB_LOCK_NONE) */
  int raised;        /* a change inside a read hold (sx_ROXLock()): the write lock in its place until it ends */
  uint32_t raisedAt; /* the hold level whose write hold raised it, the change of several operations (0: one) */
  int outerOk;       /* the read hold's heldOk, back when that change ends */
};

/* At most `max` slots, of `pageSize` bytes each; `locks` the file's shared locks, its table's lock scheme's (rdd.h). */
void xb_ifile_init(xb_ifile *f, const xb_ifile_ops *ops, void *owner, xb_shared *s, int shared, uint32_t max,
                   size_t pageSize, const xb_ifile_locks *locks);
/* Frees the pages (written or not). */
void xb_ifile_free(xb_ifile *f);

/* The page kept at `offset`, or NULL: as it is, or used now (xb_ifile_find; not pinned). */
xb_ipage *xb_ifile_kept(xb_ifile *f, uint32_t offset);
xb_ipage *xb_ifile_find(xb_ifile *f, uint32_t offset);
/* The page is used now: the last the cache gives up. */
void xb_ifile_use(xb_ifile *f, xb_ipage *p);
/* A slot for a page, holding none: a free one, else a new one as the budgets allow, else the one used longest ago
 * that no operation holds (written first when it changed). NULL after an error. */
xb_ipage *xb_ifile_victim(xb_ifile *f, int32_t *err);
/* Gives the slot page `offset` (0: none, the slot free), used now. */
void xb_ifile_place(xb_ifile *f, xb_ipage *p, uint32_t offset);
/* The page changed. */
void xb_ifile_touch(xb_ifile *f, xb_ipage *p);
/* Writes the pages that changed. */
int xb_ifile_write_all(xb_ifile *f, int32_t *err);
/* Forgets the pages kept, written or not. */
void xb_ifile_forget(xb_ifile *f);

/* An operation on the file: shared, under its lock (XB_LOCK_READ or XB_LOCK_WRITE, waiting), the format refreshing
 * what it keeps; ended by xb_ifile_finish (`wrote`: it changed the file, written now). A hold keeps the lock across
 * several operations, which take it no more themselves, until let go; nested holds count. A change inside a read hold
 * (the program's sx_ROXLock()), one operation or a write hold's, takes the write lock in its place and ends written
 * whole, the read lock taken back; that write lock is tried for about half a second, never waited for (two holders
 * would wait for each other): 0 with 33 when it cannot be had. 0 after an error. */
int xb_ifile_begin(xb_ifile *f, int kind, int32_t *err);
int xb_ifile_finish(xb_ifile *f, int ok, int wrote, int32_t *err);
int xb_ifile_hold(xb_ifile *f, int write, int32_t *err);
int xb_ifile_let_go(xb_ifile *f, int32_t *err);
/* Whether another user (in the process or not) holds the file's lock now: a writer's cannot be had at once. 0 for a
 * file open exclusive, or while this user holds it. */
int xb_ifile_busy(xb_ifile *f, int32_t *err);

#endif

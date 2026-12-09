/* The lock schemes a shared table and its order files follow (rdd.h, SET DBFLOCKSCHEME; docs/rdd.md#the-file-protocol),
 * by the numbers dbinfo.ch names DB_DBFLOCK_*. */
#include "rdd/rdd.h"

#include "rdd/ifile.h"
#include "rdd/index.h"

static const xb_lock_scheme schemes[XB_LOCK_SCHEME_MOST] = {
    {1, XB_LOCKS_CLIPPER, XB_DB_LOCK, XB_DB_LOCK, XB_DB_LOCK, 0},               /* Clipper's (DBFNTX, DBFNDX) */
    {2, XB_LOCKS_CLIPPER, XB_DB_LOCK, XB_DB_LOCK, XB_CDX_GATE, XB_CDX_READERS}, /* Clipper 5.3's DBFCDX */
    {3, XB_LOCKS_FOXPRO, 0, 0, XB_FOX_HIGH_LOCK, 0},                            /* FoxPro's */
    {4, XB_LOCKS_CLIPPER, XB_HIGH_LOCK, XB_HIGH_FILE, XB_CDX_GATE, XB_CDX_READERS},
    {5, XB_LOCKS_CLIPPER, XB_WIDE_LOCK, XB_WIDE_FILE, XB_WIDE_INDEX, XB_CDX_READERS},
    {6, XB_LOCKS_CLIPPER, XB_HIGH_LOCK, XB_HIGH_FILE, XB_DB_LOCK, 0},
    {7, XB_LOCKS_DBASE, 0, 0, XB_DBASE_LOCK, 0}, /* dBASE IV's (DBFMDX) */
};

const xb_lock_scheme *xb_lock_scheme_of(int64_t number) {
  return number >= 1 && number <= XB_LOCK_SCHEME_MOST ? &schemes[number - 1] : NULL;
}

int xb_lock_scheme_default(const xb_rdd *rdd) {
  if (rdd->lockScheme == XB_LOCKS_FOXPRO) return 3;
  if (rdd->lockScheme == XB_LOCKS_DBASE) return 7;
  return rdd->index ? rdd->index->lockScheme : 1;
}

void xb_lock_scheme_index(const xb_lock_scheme *s, xb_ifile_locks *l) {
  if (!s->pool) {
    l->readPos = l->writePos = s->indexPos;
    l->writeGate = 0;
    l->writeLen = 1;
    return;
  }
  l->readPos = l->writePos = s->indexPos + 1u;
  l->writeGate = s->indexPos;
  l->writeLen = s->pool;
}

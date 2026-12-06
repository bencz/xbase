/* Clipper 5.3's FlexFile drivers: DBFBLOB, a DBV file alone (no table: values by pointer and the root, rdd/info.c),
 * and DBFMEMO, a DBF driver whose memos are DBV files, over the driver MemoSetSuper() names (its orders and locks). */
#include "rdd/rdd.h"

#include "rdd/memo.h"

#include "core/sync.h"
#include "core/text.h"

#include <stdlib.h>
#include <string.h>

#define BLOB_BLOCK 1 /* a DBFBLOB file's block size, whatever SET MBLOCKSIZE says */

/* An area's state: the file, and its path as opened (malloc'ed). */
typedef struct blob {
  xb_memo *memo;
  char *path;
} blob;

static xb_memo *blob_memo(const xb_area *a) { return ((const blob *)a->state)->memo; }

/* No structure is kept: dbCreate() takes any (none too). */
static int blob_check(xb_ctx *ctx, const xb_rdd *rdd, xb_field_info *fields, uint32_t count) {
  XB_UNUSED(ctx);
  XB_UNUSED(rdd);
  XB_UNUSED(fields);
  XB_UNUSED(count);
  return 1;
}

static int blob_create(xb_ctx *ctx, const xb_rdd *rdd, const char *path, const xb_field_info *fields, uint32_t count,
                       int32_t *err) {
  XB_UNUSED(ctx);
  XB_UNUSED(fields);
  XB_UNUSED(count);
  return rdd->memo->create(path, BLOB_BLOCK, err);
}

static int blob_open(xb_ctx *ctx, xb_area *a, const char *path, int readonly, int exclusive, xb_open_failure *why) {
  XB_UNUSED(ctx);
  xb_memo *m;
  if (!a->rdd->memo->open(path, readonly, exclusive, &m, &why->oscode)) {
    why->subcode = 0; /* Clipper's DBFBLOB/0 Open error */
    return 0;
  }
  blob *b = malloc(sizeof *b);
  if (!b) xb_gc_fatal("out of memory");
  *b = (blob){m, xb_text_dup(path, strlen(path))};
  a->state = b;
  a->fields = NULL;
  a->nfields = 0;
  return 1;
}

static int blob_close(xb_ctx *ctx, xb_area *a, int32_t *err) {
  XB_UNUSED(ctx);
  blob *b = a->state;
  int ok = a->rdd->memo->close(b->memo, err);
  free(b->path);
  free(b);
  a->state = NULL;
  return ok;
}

/* A table operation the file has no table for: the driver's Operation not supported, raised here. */
static int unsupported(xb_ctx *ctx, const xb_area *a) {
  xb_error_of(ctx, a->rdd->name, EG_UNSUPPORTED, 0, "", NULL, 0, 0, 0, NULL, 0, NULL);
  return 0;
}

static uint32_t blob_lastrec(xb_ctx *ctx, xb_area *a, uint32_t upTo) {
  XB_UNUSED(ctx);
  XB_UNUSED(a);
  XB_UNUSED(upTo);
  return 0;
}

static int blob_done(xb_ctx *ctx, xb_area *a, int32_t *err) {
  XB_UNUSED(ctx);
  XB_UNUSED(a);
  XB_UNUSED(err);
  return 1;
}

static int blob_go(xb_ctx *ctx, xb_area *a, uint32_t recno, int32_t *err) {
  XB_UNUSED(recno);
  return blob_done(ctx, a, err);
}

static int blob_flush(xb_ctx *ctx, xb_area *a, int header, int32_t *err) {
  XB_UNUSED(header);
  return blob_done(ctx, a, err);
}

static int blob_sync(xb_ctx *ctx, xb_area *a, int32_t *err) {
  XB_UNUSED(ctx);
  return a->readonly || a->rdd->memo->sync(blob_memo(a), err);
}

static int blob_append(xb_ctx *ctx, xb_area *a, uint32_t *recno, int32_t *err) {
  XB_UNUSED(recno);
  XB_UNUSED(err);
  return unsupported(ctx, a);
}

/* No record to lock: the root's lock is BLOBRootLock()'s. */
static int blob_lock(xb_ctx *ctx, xb_area *a, uint32_t recno, int on, int32_t *err) {
  XB_UNUSED(recno);
  XB_UNUSED(on);
  return blob_done(ctx, a, err);
}

static int blob_field(xb_ctx *ctx, xb_area *a, uint32_t field, xb_item *r, int32_t *err) {
  XB_UNUSED(field);
  xb_set_nil(r);
  return blob_done(ctx, a, err);
}

static int blob_put(xb_ctx *ctx, xb_area *a, uint32_t field, const xb_item *v, int32_t *err) {
  XB_UNUSED(ctx);
  XB_UNUSED(a);
  XB_UNUSED(field);
  XB_UNUSED(v);
  XB_UNUSED(err);
  return XB_PUT_OK;
}

static const unsigned char no_bytes[1];

static const unsigned char *blob_field_bytes(xb_ctx *ctx, xb_area *a, uint32_t field) {
  XB_UNUSED(ctx);
  XB_UNUSED(a);
  XB_UNUSED(field);
  return no_bytes;
}

static const unsigned char *blob_record_bytes(xb_ctx *ctx, xb_area *a) {
  XB_UNUSED(ctx);
  XB_UNUSED(a);
  return no_bytes;
}

static int blob_put_record_bytes(xb_ctx *ctx, xb_area *a, const unsigned char *bytes, int32_t *err) {
  XB_UNUSED(bytes);
  return blob_done(ctx, a, err);
}

static void blob_refresh(xb_ctx *ctx, xb_area *a) {
  XB_UNUSED(ctx);
  XB_UNUSED(a);
}

static int blob_deleted(xb_ctx *ctx, xb_area *a) {
  XB_UNUSED(ctx);
  XB_UNUSED(a);
  return 0;
}

static void blob_set_deleted(xb_ctx *ctx, xb_area *a, int deleted) {
  XB_UNUSED(ctx);
  XB_UNUSED(a);
  XB_UNUSED(deleted);
}

static int blob_shrink(xb_ctx *ctx, xb_area *a, int32_t *err) {
  XB_UNUSED(err);
  return unsupported(ctx, a);
}

static uint32_t blob_size(xb_ctx *ctx, xb_area *a) {
  XB_UNUSED(ctx);
  XB_UNUSED(a);
  return 0;
}

static int64_t blob_last_update(xb_ctx *ctx, xb_area *a) {
  XB_UNUSED(ctx);
  XB_UNUSED(a);
  return 0;
}

static int blob_set_production(xb_ctx *ctx, xb_area *a, int on, int32_t *err) {
  XB_UNUSED(on);
  return blob_done(ctx, a, err);
}

const xb_rdd xb_rdd_dbfblob = {
    .name = "DBFBLOB",
    .ext = ".dbv",
    .memo = &xb_memo_dbv,
    .lockScheme = XB_LOCKS_CLIPPER,
    .check = blob_check,
    .create = blob_create,
    .open = blob_open,
    .close = blob_close,
    .lastrec = blob_lastrec,
    .go = blob_go,
    .flush = blob_flush,
    .sync = blob_sync,
    .append = blob_append,
    .lock = blob_lock,
    .get = blob_field,
    .put = blob_put,
    .field_bytes = blob_field_bytes,
    .record_bytes = blob_record_bytes,
    .put_record_bytes = blob_put_record_bytes,
    .load = blob_done,
    .refresh = blob_refresh,
    .deleted = blob_deleted,
    .set_deleted = blob_set_deleted,
    .pack = blob_shrink,
    .zap = blob_shrink,
    .header_size = blob_size,
    .record_size = blob_size,
    .last_update = blob_last_update,
    .set_production = blob_set_production,
};

int xb_blob_facts_of(const xb_area *a, xb_dbf_facts *f) {
  if (a->rdd->open != blob_open) return 0;
  const xb_memo_format *mf = a->rdd->memo;
  memset(f, 0, sizeof *f);
  f->memoExt = mf->ext;
  f->hasMemo = 1;
  f->memo = blob_memo(a);
  f->memoPath = ((const blob *)a->state)->path;
  f->memoFormat = mf;
  f->memoHandle = mf->handle(f->memo);
  f->memoBlock = mf->block_size(f->memo);
  return 1;
}

/* DBFMEMO over another driver than DBFNTX: a copy of it with DBV memos, made once and kept for the run. */
typedef struct variant {
  const xb_rdd *super;
  xb_rdd rdd;
  struct variant *next;
} variant;

static uint32_t superLock;
static const xb_rdd *superDriver = &xb_rdd_dbf; /* under superLock, as `superSet` and `variants` */
static int superSet;                             /* MemoSetSuper() named it: it stays for the run */
static variant *variants;

/* The DBFMEMO driver over `super` (superLock held). */
static const xb_rdd *over(const xb_rdd *super) {
  if (super == &xb_rdd_dbf) return &xb_rdd_dbfmemo;
  for (variant *v = variants; v; v = v->next)
    if (v->super == super) return &v->rdd;
  variant *v = malloc(sizeof *v);
  if (!v) xb_gc_fatal("out of memory");
  v->super = super;
  v->rdd = *super;
  v->rdd.name = xb_rdd_dbfmemo.name;
  v->rdd.memo = xb_rdd_dbfmemo.memo;
  v->next = variants;
  variants = v;
  return &v->rdd;
}

const xb_rdd *xb_rdd_dbfmemo_now(const xb_rdd *rdd) {
  if (rdd != &xb_rdd_dbfmemo) return rdd;
  xb_word_lock(&superLock);
  const xb_rdd *now = over(superDriver);
  xb_word_unlock(&superLock);
  return now;
}

/* MemoSetSuper( [cDriver] ): the name of DBFMEMO's super driver before the call ("DBFNTX" until one is set); the first
 * cDriver given is the super driver of the tables DBFMEMO opens from then on, for the run (their orders and locks),
 * and a later one changes nothing, as Clipper's chain is set once. A name that is no DBF driver's (or DBFMEMO's own)
 * is DBCMD/1015 Argument error, which sets nothing (Clipper's takes it, and fails when DBFMEMO is used). */
void xbf_MEMOSETSUPER(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_word_lock(&superLock);
  const xb_rdd *before = superDriver;
  xb_word_unlock(&superLock);
  xb_set_str(ret, xb_str_new(before->name, strlen(before->name)));
  if (argc < 1 || argv[0].type != XB_T_STRING) return;
  const xb_rdd *super = xb_rdd_find(xb_str_data(argv[0].v.s), argv[0].v.s->len);
  if (!super || super->open != xb_rdd_dbf.open || super->memo == xb_rdd_dbfmemo.memo) {
    xb_error_of(ctx, XB_DBCMD, EG_ARG, 1015, "MEMOSETSUPER", NULL, 0, 0, argc, argv, 0, NULL);
    return;
  }
  xb_word_lock(&superLock);
  if (!superSet) superDriver = super;
  superSet = 1;
  xb_word_unlock(&superLock);
}

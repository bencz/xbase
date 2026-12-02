/* A database driver written in C against xbrt.h alone (rdd_c_driver.prg): SQUARES, a read-only table of `n` records
 * (its path's number), field N the record's number and field SQUARE its square, registered by a library's INIT
 * procedure (rdd_c_driver.rt). */
#include "xbrt.h"

#include <stdlib.h>
#include <string.h>

typedef struct squares {
  uint32_t count;
  uint32_t current;
  unsigned char record[1 + 5 + 10]; /* the deleted mark, N, SQUARE as DBF stores them */
} squares;

static int sq_check(xb_ctx *ctx, const xb_rdd *rdd, xb_field_info *fields, uint32_t count) {
  (void)ctx, (void)rdd, (void)fields, (void)count;
  return 0; /* it makes no table */
}

static int sq_create(xb_ctx *ctx, const xb_rdd *rdd, const char *path, const xb_field_info *fields, uint32_t count,
                     int32_t *err) {
  (void)ctx, (void)rdd, (void)path, (void)fields, (void)count;
  *err = 0;
  return 0;
}

static int sq_open(xb_ctx *ctx, xb_area *a, const char *path, int readonly, int exclusive, xb_open_failure *why) {
  (void)ctx, (void)readonly, (void)exclusive;
  long n = strtol(path, NULL, 10);
  if (n <= 0) {
    why->oscode = 2;
    return 0;
  }
  squares *s = calloc(1, sizeof *s);
  xb_field_info *fields = calloc(2, sizeof *fields);
  if (!s || !fields) abort();
  s->count = (uint32_t)n;
  strcpy(fields[0].name, "N");
  fields[0].type = 'N';
  fields[0].len = 5;
  fields[0].offset = 1;
  strcpy(fields[1].name, "SQUARE");
  fields[1].type = 'N';
  fields[1].len = 10;
  fields[1].offset = 6;
  xb_area_set_state(a, s);
  xb_area_set_fields(a, fields, 2);
  return 1;
}

static int sq_close(xb_ctx *ctx, xb_area *a, int32_t *err) {
  (void)ctx;
  free(xb_area_state(a));
  free(xb_area_fields(a));
  xb_area_set_fields(a, NULL, 0);
  *err = 0;
  return 1;
}

static uint32_t sq_lastrec(xb_ctx *ctx, xb_area *a, uint32_t upTo) {
  (void)ctx, (void)upTo;
  return ((squares *)xb_area_state(a))->count;
}

static int sq_go(xb_ctx *ctx, xb_area *a, uint32_t recno, int32_t *err) {
  (void)ctx;
  squares *s = xb_area_state(a);
  s->current = recno >= 1 && recno <= s->count ? recno : 0;
  *err = 0;
  return 1;
}

static int sq_done(xb_ctx *ctx, xb_area *a, int32_t *err) {
  (void)ctx, (void)a;
  *err = 0;
  return 1;
}

static int sq_flush(xb_ctx *ctx, xb_area *a, int header, int32_t *err) {
  (void)header;
  return sq_done(ctx, a, err);
}

static int sq_refused(xb_ctx *ctx, xb_area *a, int32_t *err) {
  (void)ctx, (void)a;
  *err = 5; /* access denied: a read-only table */
  return 0;
}

static int sq_append(xb_ctx *ctx, xb_area *a, uint32_t *recno, int32_t *err) {
  *recno = 0;
  return sq_refused(ctx, a, err);
}

static int sq_lock(xb_ctx *ctx, xb_area *a, uint32_t recno, int on, int32_t *err) {
  (void)recno, (void)on;
  return sq_done(ctx, a, err);
}

static int sq_get(xb_ctx *ctx, xb_area *a, uint32_t field, xb_item *r, int32_t *err) {
  (void)ctx;
  uint32_t n = ((squares *)xb_area_state(a))->current;
  xb_set_int(r, field == 0 ? n : (int64_t)n * n);
  *err = 0;
  return 1;
}

static int sq_put(xb_ctx *ctx, xb_area *a, uint32_t field, const xb_item *v, int32_t *err) {
  (void)field, (void)v;
  sq_refused(ctx, a, err);
  return XB_PUT_FAILED;
}

/* A field's bytes, right-aligned digits as DBF stores a number. */
static const unsigned char *sq_record(xb_ctx *ctx, xb_area *a) {
  (void)ctx;
  squares *s = xb_area_state(a);
  uint64_t values[2] = {s->current, (uint64_t)s->current * s->current};
  uint32_t lens[2] = {5, 10}, at = 1;
  memset(s->record, ' ', sizeof s->record);
  for (int k = 0; k < 2; ++k) {
    uint64_t v = values[k];
    for (uint32_t i = lens[k]; i-- > 0 && (v || i == lens[k] - 1);) {
      s->record[at + i] = (unsigned char)('0' + v % 10);
      v /= 10;
    }
    at += lens[k];
  }
  return s->record + 1;
}

static const unsigned char *sq_field_bytes(xb_ctx *ctx, xb_area *a, uint32_t field) {
  return sq_record(ctx, a) + (field == 0 ? 0 : 5);
}

static int sq_put_record(xb_ctx *ctx, xb_area *a, const unsigned char *bytes, int32_t *err) {
  (void)bytes;
  return sq_refused(ctx, a, err);
}

static void sq_refresh(xb_ctx *ctx, xb_area *a) { (void)ctx, (void)a; }
static int sq_deleted(xb_ctx *ctx, xb_area *a) { return (void)ctx, (void)a, 0; }
static void sq_set_deleted(xb_ctx *ctx, xb_area *a, int deleted) { (void)ctx, (void)a, (void)deleted; }
static uint32_t sq_header_size(xb_ctx *ctx, xb_area *a) { return (void)ctx, (void)a, 0; }
static uint32_t sq_record_size(xb_ctx *ctx, xb_area *a) { return (void)ctx, (void)a, 16; }
static int64_t sq_last_update(xb_ctx *ctx, xb_area *a) { return (void)ctx, (void)a, 0; }

static int sq_set_production(xb_ctx *ctx, xb_area *a, int on, int32_t *err) {
  (void)on;
  return sq_done(ctx, a, err);
}

static const xb_rdd kSquares = {.name = "SQUARES",
                                .ext = "",
                                .check = sq_check,
                                .create = sq_create,
                                .open = sq_open,
                                .close = sq_close,
                                .lastrec = sq_lastrec,
                                .go = sq_go,
                                .flush = sq_flush,
                                .sync = sq_done,
                                .append = sq_append,
                                .lock = sq_lock,
                                .get = sq_get,
                                .put = sq_put,
                                .field_bytes = sq_field_bytes,
                                .record_bytes = sq_record,
                                .put_record_bytes = sq_put_record,
                                .load = sq_done,
                                .refresh = sq_refresh,
                                .deleted = sq_deleted,
                                .set_deleted = sq_set_deleted,
                                .pack = sq_refused,
                                .zap = sq_refused,
                                .header_size = sq_header_size,
                                .record_size = sq_record_size,
                                .last_update = sq_last_update,
                                .set_production = sq_set_production};

void xbf_SQUARESREGISTER(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  (void)ctx, (void)argc, (void)argv;
  xb_rdd_register(&kSquares, 0, 0);
  xb_set_nil(ret);
}

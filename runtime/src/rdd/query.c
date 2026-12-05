/* What the DBF engine of the data layer (rdd/tables.prg, docs/data.md#the-common-layer) does in C: the areas it opens
 * for itself, a record as a row, values checked against the fields, a table's files erased. */
#include "rdd/rdd.h"

#include "core/file.h"
#include "rdd/index.h"
#include "rdd/memo.h"
#include "rtl/rows.h"

#include <stdlib.h>
#include <string.h>

/* __dbOpenOwn( cFile, cDriver, lReadonly, lExclusive ): the number of the area where the table is open without an alias
 * (xb_area_open_own: the current area stays current); 0 after an error (raised: an Open error, BASE/0 for a driver of
 * no name). */
void xbf___DBOPENOWN(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_int(ret, 0);
  const xb_str *name = xb_db_str_arg(argc, argv, 0);
  const xb_rdd *rdd = xb_db_driver_arg(ctx, argc, argv, 1);
  if (!rdd || rdd->text || !name) {
    if (!xb_pending(ctx)) xb_fn_arg_error(ctx, ret, 0, "__DBOPENOWN", argc, argv);
    return;
  }
  char *path = xb_file_found_path(ctx, xb_str_data(name), name->len, rdd->ext);
  xb_set_int(ret, xb_area_open_own(ctx, path, rdd, xb_db_logical_arg(argc, argv, 2), xb_db_logical_arg(argc, argv, 3),
                                   NULL));
  free(path);
}

/* __dbRow( oTemplate ): the current record of the current area as a row of oTemplate's columns, which are its fields
 * in order (its first ones when the template has fewer); NIL without an area. */
void xbf___DBROW(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_nil(ret);
  xb_area *a = xb_db_record(ctx, "__DBROW");
  xb_object *o = a && argc > 0 ? xb_row_like(&argv[0]) : NULL;
  if (!a) return;
  if (!o) {
    xb_fn_arg_error(ctx, ret, 0, "__DBROW", argc, argv);
    return;
  }
  xb_set_ptr(ret, XB_T_OBJECT, o); /* rooted there while the fields are read */
  for (uint32_t k = 0; k < o->nvars && k < a->nfields; ++k) {
    xb_item v;
    xb_set_nil(&v);
    xb_gc_root_push(ctx, &v);
    int ok = xb_area_field_get(ctx, a, k, &v);
    if (ok) xb_object_put_shared(o, k, &v);
    xb_gc_root_pop(ctx, 1);
    if (!ok || (a = xb_area_current(ctx)) == NULL) return;
  }
}

/* __dbFieldsFit( hValues ): whether every key of hValues names a field of the current area that takes its value, as
 * FieldPut() would (a name of no field is BASE/1003, a value the field refuses DBFNTX/1020 or 1021: the errors of a
 * field's read and write, raised; nothing written). */
void xbf___DBFIELDSFIT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_logical(ret, 0);
  xb_area *a = xb_db_used(ctx, "__DBFIELDSFIT");
  if (!a) return;
  if (argc < 1 || argv[0].type != XB_T_HASH) {
    xb_fn_arg_error(ctx, ret, 0, "__DBFIELDSFIT", argc, argv);
    return;
  }
  xb_hash *h = argv[0].v.p;
  for (uint32_t k = 0; k < xb_hash_length(h); ++k) {
    xb_item key, value;
    if (!xb_hash_entry(h, (int64_t)k + 1, &key, &value) || key.type != XB_T_STRING) {
      xb_fn_arg_error(ctx, ret, 0, "__DBFIELDSFIT", argc, argv);
      return;
    }
    int64_t field = xb_area_field_index(a, xb_str_data(key.v.s), key.v.s->len);
    if (field < 0) { /* the error of reading a field of no such name */
      xb_item ignored;
      xb_field_cache cache = {0};
      xb_set_nil(&ignored);
      xb_field_get(ctx, &ignored, NULL, NULL, xb_item_cstr(&key), &cache);
      return;
    }
    if (!xb_area_field_check(ctx, a, (uint32_t)field, &value) || (a = xb_area_current(ctx)) == NULL) return;
  }
  xb_set_logical(ret, 1);
}

/* Erases `base` (a path without its extension) with `ext`, when it is there: 0 after an error other than its absence
 * (the FError() code in `err`). */
static int erase_with(const char *base, size_t len, const char *ext, int32_t *err) {
  char *path = xb_file_path_with_ext(base, len, ext);
  int32_t e = 0;
  int ok = xb_platform_file_erase(path, &e) || e == 2;
  free(path);
  if (!ok) *err = e;
  return ok;
}

/* __dbDrop( cFile, [cDriver] ): erases the table (found as USE finds it: core/file.h) and its memo file and production
 * order file of the driver's formats (cDriver's, the default's without it); .T. when the table was there and is gone,
 * which sets FError() to 0. */
void xbf___DBDROP(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_logical(ret, 0);
  const xb_str *name = xb_db_str_arg(argc, argv, 0);
  const xb_rdd *rdd = xb_db_driver_arg(ctx, argc, argv, 1);
  if (!name || !rdd) {
    if (!xb_pending(ctx)) xb_fn_arg_error(ctx, ret, 0, "__DBDROP", argc, argv);
    return;
  }
  char *table = xb_file_found_path(ctx, xb_str_data(name), name->len, rdd->ext);
  size_t start, ext;
  xb_file_name_parts(table, strlen(table), &start, &ext);
  int32_t err = 0;
  int gone = xb_platform_file_erase(table, &err);
  if (gone && rdd->memo) gone = erase_with(table, ext, rdd->memo->ext, &err);
  if (gone && rdd->index && rdd->index->tagged) gone = erase_with(table, ext, rdd->index->ext, &err);
  free(table);
  ctx->env->file_error = gone ? 0 : err;
  xb_set_logical(ret, gone);
}

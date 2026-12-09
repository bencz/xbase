/* What the DBF engine of the data layer (rdd/tables.prg, docs/data.md#the-common-layer) does in C: the areas it opens
 * for itself, a record as a row, values checked against the fields. */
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

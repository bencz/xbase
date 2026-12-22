/* The database functions of the language over the work areas (rdd/rdd.h). On an area with no table open, the
 * functions that only tell something give their neutral value (RecNo() 0, Eof() .T., FieldGet() NIL, ...); those that
 * move or change are "Workarea not in use" (DBCMD/2001). */
#include "rdd/rdd.h"

#include "core/file.h"
#include "rdd/order.h"
#include "rdd/six.h"

#include "rddsys.ch"

#include <stdlib.h>
#include <string.h>

const xb_str *xb_db_str_arg(uint32_t argc, const xb_item *argv, uint32_t k) {
  return argc > k && argv[k].type == XB_T_STRING ? argv[k].v.s : NULL;
}

int xb_db_logical_arg(uint32_t argc, const xb_item *argv, uint32_t k) {
  return argc > k && argv[k].type == XB_T_LOGICAL && argv[k].v.l;
}

xb_area *xb_db_used(xb_ctx *ctx, const char *fn) {
  xb_area *a = xb_area_current(ctx);
  if (!a) xb_area_unused_error(ctx, fn);
  return a;
}

xb_area *xb_db_record(xb_ctx *ctx, const char *fn) {
  xb_area *a = xb_db_used(ctx, fn);
  return a ? xb_area_record(ctx) : NULL;
}

/* The alias a table gets by default: its file name without directories and extension. */
static void default_alias(const xb_str *name, const char **p, size_t *len) {
  size_t start, ext;
  xb_file_name_parts(xb_str_data(name), name->len, &start, &ext);
  *p = xb_str_data(name) + start;
  *len = ext - start;
}

/* The driver `name` names (NULL or "": the default), NULL for a name of none. */
static const xb_rdd *driver_named(xb_ctx *ctx, const xb_str *name) {
  return name && name->len ? xb_rdd_find(xb_str_data(name), name->len) : xb_rdd_default(ctx);
}

const xb_rdd *xb_db_driver_arg(xb_ctx *ctx, uint32_t argc, const xb_item *argv, uint32_t k) {
  return driver_named(ctx, xb_db_str_arg(argc, argv, k));
}

int xb_db_place_name(xb_ctx *ctx, const xb_str *name, const xb_str *driver, int table, int write, xb_db_place *p) {
  p->name = name;
  p->readonly = 0;
  if (table) p->rdd = driver_named(ctx, driver);
  size_t start, ext;
  if (!name || !name->len || (driver && driver->len) || ctx->env->database.type != XB_T_OBJECT) return 1;
  xb_file_name_parts(xb_str_data(name), name->len, &start, &ext);
  if (start > 0) return 1; /* a directory of its own */
  xb_item db = ctx->env->database, args[2], r;
  xb_set_nil(&args[0]);
  xb_set_nil(&r);
  xb_set_logical(&args[1], write);
  xb_gc_root_push(ctx, &db);
  xb_gc_root_push(ctx, &args[0]);
  xb_gc_root_push(ctx, &r);
  xb_set_str(&args[0], xb_str_new(xb_str_data(name), name->len));
  xb_set_nil(&ctx->env->database); /* the commands AreaFile() may use name the files' own places */
  xb_object_send(ctx, &r, &db, "PLACED", 2, args);
  ctx->env->database = db;
  const xb_array *a = !xb_pending(ctx) && r.type == XB_T_ARRAY ? r.v.p : NULL;
  const xb_item *it = a && a->len >= 3 ? xb_array_items(a) : NULL;
  int ok = it && it[0].type == XB_T_STRING && it[1].type == XB_T_STRING && it[2].type == XB_T_LOGICAL;
  if (ok) { /* else Placed()'s error, raised (its handler's value is no place) */
    p->held = it[1];
    p->name = p->held.v.s;
    p->readonly = it[2].v.l;
    if (table) p->rdd = xb_rdd_find(xb_str_data(it[0].v.s), it[0].v.s->len);
  }
  xb_gc_root_pop(ctx, 3);
  return ok;
}

/* Opens table `name` (the driver's extension added when it has none) in the lowest free area (`newArea`, which becomes
 * current even when the table cannot be opened) or the current one, under `alias` (NULL or empty: the file name
 * without directories and extension). Returns 1, or 0 after the error (raised). */
static int open_table(xb_ctx *ctx, int newArea, const xb_rdd *rdd, const xb_str *name, const xb_str *alias,
                       int readonly, int exclusive, int placed) {
  if (newArea) ctx->env->areaCurrent = xb_area_free(ctx);
  const char *aliasText;
  size_t aliasLen;
  if (alias && alias->len) {
    aliasText = xb_str_data(alias);
    aliasLen = alias->len;
  } else {
    default_alias(name, &aliasText, &aliasLen);
  }
  /* What the area has open goes first (its trigger may keep it); then sx_SetTrigger()'s pending trigger, whose PREUSE
   * event may refuse the opening or name another file. */
  if (!xb_area_close_asked(ctx, ctx->env->areaCurrent)) return 0;
  xb_six_opening opening;
  xb_item given;
  xb_set_str(&given, (xb_str *)name);
  xb_gc_root_push(ctx, &given);
  if (!xb_six_preuse(ctx, rdd, &opening, &given)) {
    xb_gc_root_pop(ctx, 1);
    return 0;
  }
  char *path = xb_file_found_path(ctx, xb_str_data(given.v.s), given.v.s->len, rdd->ext);
  xb_gc_root_pop(ctx, 1);
  int ok = xb_area_open(ctx, ctx->env->areaCurrent, rdd, path, aliasText, aliasLen, readonly, exclusive);
  xb_area *a = ok ? xb_area_at(ctx, ctx->env->areaCurrent) : NULL;
  if (a && placed) {
    size_t start, ext;
    xb_file_name_parts(path, strlen(path), &start, &ext);
    a->placedDir = xb_text_dup(path, start);
  }
  free(path);
  xb_six_opened(ctx, &opening, a);
  return ok;
}

/* dbUseArea( [lNewArea], [cDriver], cName, [cAlias], [lShared], [lReadOnly] ): lShared defaults to SET EXCLUSIVE
 * OFF; the table placed as SET DATABASE says (xb_db_place_name). */
void xbf_DBUSEAREA(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  xb_db_place p;
  xb_set_nil(&p.held);
  xb_gc_root_push(ctx, &p.held);
  ctx->env->netErr = 0;
  int placed = xb_db_place_name(ctx, xb_db_str_arg(argc, argv, 2), xb_db_str_arg(argc, argv, 1), 1, 0, &p);
  if (!placed || !p.name || !p.rdd) {
    if (xb_db_logical_arg(argc, argv, 0)) ctx->env->areaCurrent = xb_area_free(ctx);
    if (placed) xb_fn_arg_error(ctx, NULL, 1005, "DBUSEAREA", argc, argv);
    xb_gc_root_pop(ctx, 1);
    return;
  }
  int shared = argc > 4 && argv[4].type == XB_T_LOGICAL ? argv[4].v.l != 0 : ctx->env->settings->set_shared;
  open_table(ctx, xb_db_logical_arg(argc, argv, 0), p.rdd, p.name, xb_db_str_arg(argc, argv, 3),
             xb_db_logical_arg(argc, argv, 5) || p.readonly, !shared, p.held.type == XB_T_STRING);
  xb_gc_root_pop(ctx, 1);
}

void xbf_DBCLOSEAREA(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_area_close_asked(ctx, ctx->env->areaCurrent);
}

void xbf_DBCLOSEALL(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  for (uint32_t n = 1; n <= ctx->env->areaCap; ++n) xb_area_close_asked(ctx, n); /* triggers may keep some */
  ctx->env->areaCurrent = 1;
}

/* dbSelectArea( nArea | cArea ): a number, or a string as xb_area_named reads it; 0 is the lowest free area. A
 * string that names no area is BASE/1002, which may be tried again. */
void xbf_DBSELECTAREA(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  const xb_str *alias = xb_db_str_arg(argc, argv, 0);
  int64_t n = xb_num_arg(argc, argv, 0, -1);
  for (uint16_t tries = 1; alias && (n = xb_area_named(ctx, xb_str_data(alias), alias->len)) < 0; ++tries) {
    const char *name = xb_item_cstr(&argv[0]); /* the error's operation */
    if (xb_error_of(ctx, NULL, EG_NOALIAS, 1002, name, NULL, 0, XB_ERR_RETRY, 0, NULL, tries, NULL) != 2) return;
    alias = argv[0].v.s; /* the item's string now (xb_item_cstr) */
  }
  if (n == 0) ctx->env->areaCurrent = xb_area_free(ctx);
  else if (xb_area_number(n)) ctx->env->areaCurrent = xb_area_number(n);
}

/* dbSelectAr(): dbSelectArea() under the name Clipper documents (its first 10 characters, which Clipper keeps). */
void xbf_DBSELECTAR(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xbf_DBSELECTAREA(ctx, ret, argc, argv);
}

/* Select( [cAlias] ): the current area's number, or the one a name gives as xb_area_named reads it (0 for none). */
void xbf_SELECT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  const xb_str *alias = xb_db_str_arg(argc, argv, 0);
  int64_t n = alias ? xb_area_named(ctx, xb_str_data(alias), alias->len) : ctx->env->areaCurrent;
  xb_set_int(ret, n > 0 ? n : 0);
}

/* Alias( [nArea] ): the alias of the area (the current one), "" when none is open there. */
void xbf_ALIAS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  int64_t n = xb_num_arg(argc, argv, 0, 0);
  const xb_area *a = n > 0 && n <= UINT32_MAX ? xb_area_at(ctx, (uint32_t)n) : xb_area_current(ctx);
  xb_set_str(ret, a ? xb_str_new(a->alias, strlen(a->alias)) : xb_str_empty());
}

void xbf_USED(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_set_logical(ret, xb_area_current(ctx) != NULL);
}

void xbf_DBGOTO(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  xb_area *a = xb_db_used(ctx, "DBGOTO");
  int64_t n = xb_num_arg(argc, argv, 0, 0);
  if (a) xb_area_goto(ctx, a, n < 1 || n > UINT32_MAX ? 0 : (uint32_t)n);
}

void xbf_DBGOTOP(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_area *a = xb_db_used(ctx, "DBGOTOP");
  if (a) xb_area_top(ctx, a);
}

void xbf_DBGOBOTTOM(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_area *a = xb_db_used(ctx, "DBGOBOTTOM");
  if (a) xb_area_bottom(ctx, a);
}

void xbf_DBSKIP(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  xb_area *a = xb_db_used(ctx, "DBSKIP");
  if (a) xb_area_skip(ctx, a, xb_num_arg(argc, argv, 0, 1));
}

void xbf_BOF(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  const xb_area *a = xb_area_record(ctx);
  xb_set_logical(ret, !a || a->bof);
}

void xbf_EOF(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  const xb_area *a = xb_area_record(ctx);
  xb_set_logical(ret, !a || xb_area_eof_shown(a));
}

void xbf_FOUND(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  const xb_area *a = xb_area_record(ctx);
  xb_set_logical(ret, a && a->found);
}

/* RecNo()'s display width: Clipper's record number shows in 7 columns (LastRec() and the others in the default 10). */
#define RECNO_WIDTH 7

void xbf_RECNO(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  const xb_area *a = xb_area_record(ctx);
  xb_put(ret, xb_header_word(XB_T_INT, RECNO_WIDTH, 0), (uint64_t)(a ? a->recno : 0));
}

static void lastrec(xb_ctx *ctx, xb_item *ret) {
  xb_area *a = xb_area_current(ctx);
  xb_set_int(ret, a ? a->rdd->lastrec(ctx, a, XB_LASTREC_FRESH) : 0);
}
void xbf_LASTREC(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  lastrec(ctx, ret);
}
void xbf_RECCOUNT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  lastrec(ctx, ret);
}

void xbf_FCOUNT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  const xb_area *a = xb_area_current(ctx);
  xb_set_int(ret, a ? a->nfields : 0);
}

/* The 0-based field of argument `k` (1-based in the language), or -1. */
static int64_t field_arg(const xb_area *a, uint32_t argc, const xb_item *argv, uint32_t k) {
  int64_t n = xb_num_arg(argc, argv, k, 0);
  return a && n >= 1 && n <= a->nfields ? n - 1 : -1;
}

void xbf_FIELDGET(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_area *a = xb_area_record(ctx);
  int64_t f = field_arg(a, argc, argv, 0);
  if (f >= 0) xb_area_field_get(ctx, a, (uint32_t)f, ret);
}

/* FieldPut( nField, xValue ): the value written, NIL when nothing was (NIL itself writes nothing). */
void xbf_FIELDPUT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_area *a = xb_area_record(ctx);
  int64_t f = field_arg(a, argc, argv, 0);
  if (f < 0 || argc < 2 || argv[1].type == XB_T_NIL) return;
  if (xb_area_field_put(ctx, a, (uint32_t)f, &argv[1])) *ret = argv[1];
}

void xbf_FIELDPOS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  const xb_area *a = xb_area_current(ctx);
  const xb_str *name = xb_db_str_arg(argc, argv, 0);
  xb_set_int(ret, a && name ? xb_area_field_index(a, xb_str_data(name), name->len) + 1 : 0);
}

void xbf_FIELDNAME(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  const xb_area *a = xb_area_current(ctx);
  int64_t f = field_arg(a, argc, argv, 0);
  xb_set_str(ret, f >= 0 ? xb_str_new(a->fields[f].name, strlen(a->fields[f].name)) : xb_str_empty());
}

/* The field a number or a name designates in the current area, or NULL. */
static const xb_field_info *field_named(const xb_area *a, uint32_t argc, const xb_item *argv) {
  const xb_str *name = argc && argv[0].type == XB_T_STRING ? argv[0].v.s : NULL;
  int64_t f = name ? (a ? xb_area_field_index(a, xb_str_data(name), name->len) : -1) : field_arg(a, argc, argv, 0);
  return f >= 0 ? &a->fields[f] : NULL;
}

/* FieldLen( nField | cField ), FieldDec(), FieldType(): the field's length, decimals and type letter; 0, 0 and ""
 * for no such field (or no table). */
void xbf_FIELDLEN(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  const xb_field_info *fi = field_named(xb_area_current(ctx), argc, argv);
  xb_set_int(ret, fi ? fi->len : 0);
}

void xbf_FIELDDEC(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  const xb_field_info *fi = field_named(xb_area_current(ctx), argc, argv);
  xb_set_int(ret, fi ? fi->dec : 0);
}

void xbf_FIELDTYPE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  const xb_field_info *fi = field_named(xb_area_current(ctx), argc, argv);
  xb_set_str(ret, fi ? xb_str_new(&fi->type, 1) : xb_str_empty());
}

void xb_db_struct_list(xb_item *r, const xb_field_info *fields, uint32_t n) {
  xb_array *list = xb_array_alloc(n);
  xb_set_array(r, list);
  for (uint32_t k = 0; k < n; ++k) {
    xb_array *row = xb_array_alloc(4);
    xb_set_array(&xb_array_items(list)[k], row);
    xb_gc_write_item(list, k);
    const xb_field_info *fi = &fields[k];
    xb_item *cols = xb_array_items(row);
    xb_set_str(&cols[0], xb_str_new(fi->name, strlen(fi->name)));
    xb_gc_write_item(row, 0);
    xb_set_str(&cols[1], xb_str_new(&fi->type, 1));
    xb_gc_write_item(row, 1);
    xb_set_int(&cols[2], fi->len);
    xb_set_int(&cols[3], fi->dec);
  }
}

/* dbStruct(): { cName, cType, nLength, nDecimals } for each field, {} with no table. */
void xbf_DBSTRUCT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  const xb_area *a = xb_area_current(ctx);
  xb_db_struct_list(ret, a ? a->fields : NULL, a ? a->nfields : 0);
}

int xb_db_struct(const xb_item *spec, xb_field_info **out, uint32_t *count) {
  const xb_array *list = spec && spec->type == XB_T_ARRAY ? spec->v.p : NULL;
  size_t n = list ? list->len : 0;
  int ok = list && n == (uint32_t)n; /* no field: the driver's check decides (DBFBLOB keeps none) */
  xb_field_info *fields = calloc(n ? n : 1, sizeof *fields);
  if (!fields) xb_gc_fatal("out of memory");
  for (size_t k = 0; ok && k < n; ++k) {
    const xb_item *it = &xb_array_items(list)[k];
    const xb_array *row = it->type == XB_T_ARRAY ? it->v.p : NULL;
    const xb_item *cols = row ? xb_array_items(row) : NULL;
    ok = row && row->len >= 3 && cols[0].type == XB_T_STRING && cols[1].type == XB_T_STRING && cols[1].v.s->len > 0 &&
         xb_is_number(&cols[2]);
    if (!ok) break;
    xb_field_info *fi = &fields[k];
    const xb_str *fname = cols[0].v.s;
    const char *name = xb_str_data(fname);
    size_t from = 0, to = fname->len; /* the blanks around the name left out, as Clipper's */
    while (from < to && name[from] == ' ') ++from;
    while (to > from && name[to - 1] == ' ') --to;
    for (size_t i = 0; from + i < to && i < XB_FIELD_NAME_SIZE - 1; ++i) fi->name[i] = xb_ascii_upper(name[from + i]);
    fi->type = xb_ascii_upper(xb_str_data(cols[1].v.s)[0]);
    int64_t len = xb_num_to_i64(&cols[2]);
    int64_t dec = row->len > 3 && xb_is_number(&cols[3]) ? xb_num_to_i64(&cols[3]) : 0;
    ok = fi->name[0] && len >= 0 && len <= UINT32_MAX && dec >= 0 && dec <= UINT32_MAX;
    fi->len = ok ? (uint32_t)len : 0;
    fi->dec = ok ? (uint32_t)dec : 0;
    for (size_t j = 0; ok && j < k; ++j) ok = strcmp(fields[j].name, fi->name) != 0; /* names are unique */
  }
  if (!ok) {
    free(fields);
    return 0;
  }
  *out = fields;
  *count = (uint32_t)n;
  return 1;
}

int xb_db_create(xb_ctx *ctx, const xb_rdd *rdd, const char *path, const xb_field_info *fields, uint32_t count) {
  for (uint16_t tries = 1;; ++tries) {
    int32_t err = 0;
    if (rdd->create(ctx, rdd, path, fields, count, &err)) return 1;
    if (xb_pending(ctx)) return 0; /* the driver raised its own (one written in xBase) */
    if (xb_error_of(ctx, rdd->name, EG_CREATE, 1004, "", path, err, XB_ERR_RETRY | XB_ERR_DEFAULT, 0, NULL, tries,
                    NULL) != 2)
      return 0;
  }
}

/* dbCreate()'s work on its table placed (xb_db_place_name). */
static void create_table(xb_ctx *ctx, const xb_db_place *p, uint32_t argc, xb_item *argv) {
  xb_field_info *fields = NULL;
  uint32_t n = 0;
  const xb_rdd *rdd = p->rdd;
  if (!p->name || !rdd || !xb_db_struct(argc > 1 ? &argv[1] : NULL, &fields, &n) || !rdd->check(ctx, rdd, fields, n)) {
    free(fields);
    xb_error_of(ctx, XB_DBCMD, EG_ARG, 1014, "DBCREATE", NULL, 0, 0, argc, argv, 0, NULL);
    return;
  }
  char *path = xb_file_new_path(ctx, xb_str_data(p->name), p->name->len, rdd->ext);
  int opens = argc > 3 && argv[3].type == XB_T_LOGICAL;
  int created = xb_db_create(ctx, rdd, path, fields, n) && xb_six_created(ctx, rdd, path, opens);
  free(path);
  free(fields);
  if (!created || !opens) return;
  uint32_t before = ctx->env->areaCurrent;
  if (!open_table(ctx, argv[3].v.l, rdd, p->name, xb_db_str_arg(argc, argv, 4), p->readonly,
                  !ctx->env->settings->set_shared, p->held.type == XB_T_STRING)) {
    ctx->env->areaCurrent = before; /* unlike dbUseArea(), the area current before stays */
    xb_six_created(ctx, rdd, NULL, 0); /* a pending password the opening did not take goes */
  }
}

/* dbCreate( cFile, aStruct, [cDriver], [lNewArea], [cAlias] ): creates the table (the driver's extension added to a
 * name without one); with lNewArea (.T. a new area, .F. the current one) opens it; when it cannot, the area current
 * before stays current. A structure that is not one, or one the driver cannot make, is DBCMD/1014. */
void xbf_DBCREATE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  xb_db_place p;
  xb_set_nil(&p.held);
  xb_gc_root_push(ctx, &p.held);
  if (xb_db_place_name(ctx, xb_db_str_arg(argc, argv, 0), xb_db_str_arg(argc, argv, 2), 1, 1, &p))
    create_table(ctx, &p, argc, argv);
  xb_gc_root_pop(ctx, 1);
}

void xbf_DBAPPEND(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_area *a = xb_db_used(ctx, "DBAPPEND");
  if (!a || !xb_area_writable(ctx, a)) return;
  ctx->env->netErr = 0;
  a->found = 0;
  xb_area_append(ctx, a, !(argc > 0 && argv[0].type == XB_T_LOGICAL && !argv[0].v.l));
}

static void mark_deleted(xb_ctx *ctx, const char *fn, int deleted) {
  xb_area *a = xb_db_record(ctx, fn);
  if (!a) return;
  xb_area_pin(a);
  if (xb_six_trigger(ctx, a, deleted ? EVENT_DELETE : EVENT_RECALL, 0, NULL) && !a->eof &&
      xb_area_record_writable(ctx, a) && xb_area_hot(ctx, a, 0) && !a->closed && xb_area_load(ctx, a) && !a->closed) {
    a->rdd->set_deleted(ctx, a, deleted);
    a->touched = 1;
  }
  xb_area_unpin(a);
}
void xbf_DBDELETE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  mark_deleted(ctx, "DBDELETE", 1);
}
void xbf_DBRECALL(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  mark_deleted(ctx, "DBRECALL", 0);
}

void xbf_DELETED(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_area *a = xb_area_record(ctx);
  xb_set_logical(ret, a && xb_area_load(ctx, a) && xb_area_current(ctx) == a && a->rdd->deleted(ctx, a));
}

/* __dbShown(): whether the current record is one the navigation stops on: a record (not the blank one after the last)
 * that SET DELETED and the filter let show. */
void xbf___DBSHOWN(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_area *a = xb_area_record(ctx);
  int shown = 0;
  if (a && !a->eof) {
    xb_area_pin(a);
    shown = xb_area_visible(ctx, a) > 0 && !a->closed;
    xb_area_unpin(a);
  }
  xb_set_logical(ret, shown);
}

/* __dbPack(), __dbZap(): the deleted records, or all of them, go; then the first record. */
static void shrink(xb_ctx *ctx, const char *fn, int all) {
  xb_area *a = xb_db_record(ctx, fn);
  if (!a || !xb_area_writable(ctx, a) || !xb_area_exclusive(ctx, a)) return;
  int32_t err = 0;
  xb_area_pin(a);
  int cold = xb_six_trigger(ctx, a, all ? EVENT_ZAP : EVENT_PACK, 0, NULL) && xb_area_cold(ctx, a) && !a->closed;
  xb_area_unpin(a);
  if (!cold) return;
  ++a->packs; /* a pack that fails part way may have renumbered records already */
  xb_area_map_drop(a);
  if (!(all ? a->rdd->zap(ctx, a, &err) : a->rdd->pack(ctx, a, &err))) {
    a->recno = a->rdd->lastrec(ctx, a, XB_LASTREC_FRESH) + 1; /* where the driver is left */
    a->bof = a->eof = 1;
    xb_area_left(a);
    xb_area_error(ctx, a, EG_WRITE, 1011, "", err);
    return;
  }
  xb_area_pin(a);
  xb_area_orders_rebuild(ctx, a, NULL, 0);
  if (!a->closed) xb_area_top(ctx, a);
  xb_area_unpin(a);
}
void xbf___DBPACK(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  shrink(ctx, "__DBPACK", 0);
}
void xbf___DBZAP(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  shrink(ctx, "__DBZAP", 1);
}

static void commit(xb_ctx *ctx, xb_area *a) {
  int32_t err = 0;
  xb_area_pin(a);
  if (xb_area_cold(ctx, a) && !a->closed && xb_area_orders_commit(ctx, a) &&
      (!a->rdd->flush(ctx, a, 1, &err) || (ctx->env->settings->db.hardCommit && !a->rdd->sync(ctx, a, &err))))
    xb_area_error(ctx, a, EG_WRITE, 1011, "", err);
  xb_area_unpin(a);
}
void xbf_DBCOMMIT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_area *a = xb_db_used(ctx, "DBCOMMIT");
  if (a) commit(ctx, a);
}
void xbf_DBCOMMITALL(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  for (uint32_t n = 1; n <= ctx->env->areaCap; ++n)
    if (xb_area_at(ctx, n)) commit(ctx, xb_area_at(ctx, n));
}

void xbf_HEADER(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_area *a = xb_area_current(ctx);
  xb_set_int(ret, a ? a->rdd->header_size(ctx, a) : 0);
}

void xbf_RECSIZE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_area *a = xb_area_current(ctx);
  xb_set_int(ret, a ? a->rdd->record_size(ctx, a) : 0);
}

void xbf_LUPDATE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_area *a = xb_area_current(ctx);
  xb_set_date(ret, a ? a->rdd->last_update(ctx, a) : 0);
}

/* dbSetFilter( bCondition, [cText] ), dbClearFilter(), dbFilter(): the records the block rejects do not show; setting
 * or clearing the filter drops hs_Filter()'s record map. */
void xbf_DBSETFILTER(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  xb_area *a = xb_db_record(ctx, "DBSETFILTER");
  if (!a) return;
  xb_area_map_drop(a);
  if (argc > 0 && argv[0].type == XB_T_BLOCK) a->filter = argv[0];
  else xb_set_nil(&a->filter);
  if (xb_db_str_arg(argc, argv, 1)) a->filter_text = argv[1];
  else xb_set_str(&a->filter_text, xb_str_empty());
}

void xbf_DBCLEARFILTER(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_area *a = xb_area_record(ctx);
  if (!a) return;
  xb_area_map_drop(a);
  xb_set_nil(&a->filter);
  xb_set_str(&a->filter_text, xb_str_empty());
}

/* dbClearFil(): dbClearFilter() under the name Clipper documents (its first 10 characters, which Clipper keeps). */
void xbf_DBCLEARFIL(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xbf_DBCLEARFILTER(ctx, ret, argc, argv);
}

void xbf_DBFILTER(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  const xb_area *a = xb_area_current(ctx);
  if (a) *ret = a->filter_text;
  else xb_set_str(ret, xb_str_empty());
}

/* Evaluates `block` (no arguments): whether it gave .T.; -1 after an error. */
static int test(xb_ctx *ctx, const xb_item *block) {
  if (block->type != XB_T_BLOCK) return 1;
  xb_item r;
  xb_set_nil(&r);
  xb_gc_root_push(ctx, &r);
  xb_block_call(ctx, &r, block, 0, &r);
  xb_gc_root_pop(ctx, 1);
  if (xb_pending_get(ctx) && xb_pending(ctx)) return -1;
  return r.type == XB_T_LOGICAL && r.v.l;
}

int xb_db_scope(xb_ctx *ctx, xb_area *a, uint32_t argc, const xb_item *argv, uint32_t k,
                int (*visit)(xb_ctx *, xb_area *, void *), void *arg) {
  const xb_item *forBlock = argc > k ? &argv[k] : NULL, *whileBlock = argc > k + 1 ? &argv[k + 1] : NULL;
  int hasWhile = whileBlock && whileBlock->type == XB_T_BLOCK;
  int hasNext = argc > k + 2 && xb_is_number(&argv[k + 2]);
  int64_t next = xb_num_arg(argc, argv, k + 2, 0), record = xb_num_arg(argc, argv, k + 3, 0);
  int rest = xb_db_logical_arg(argc, argv, k + 4);
  if (record > 0) {
    if (!xb_area_goto(ctx, a, record > UINT32_MAX ? 0 : (uint32_t)record)) return 0;
    if (a->eof) return 1;
    int t = forBlock ? test(ctx, forBlock) : 1;
    if (t < 0 || a->closed) return 0;
    return t ? visit(ctx, a, arg) >= 0 && !a->closed : 1;
  }
  if (!hasWhile && !hasNext && !rest && !xb_area_top(ctx, a)) return 0;
  for (int64_t done = 0; !xb_area_eof_shown(a) && (!hasNext || done < next);) { /* the hidden end is visited */
    if (hasWhile) {
      int w = test(ctx, whileBlock);
      if (w <= 0 || a->closed) return w == 0 && !a->closed;
    }
    int t = forBlock ? test(ctx, forBlock) : 1;
    if (t < 0 || a->closed) return 0;
    if (t) {
      int v = visit(ctx, a, arg);
      if (a->closed) return 0;
      if (v <= 0) return v == 0;
    }
    if (hasNext && ++done >= next) break;
    if (!xb_area_skip(ctx, a, 1)) return 0;
  }
  return 1;
}

static int stop_here(xb_ctx *ctx, xb_area *a, void *arg) {
  XB_UNUSED(ctx);
  a->found = 1;
  *(int *)arg = 1;
  return 0;
}

/* __dbLocate( [bFor], [bWhile], [nNext], [nRecord], [lRest] ): moves to the first record of the scope the FOR block
 * takes (Found() .T.), else to the end of the scope (Found() .F.); __dbContinue() goes on from the next record. */
void xbf___DBLOCATE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  xb_area *a = xb_db_record(ctx, "__DBLOCATE");
  if (!a) return;
  if (argc > 0) a->locate = argv[0];
  int hit = 0;
  xb_area_pin(a);
  xb_db_scope(ctx, a, argc, argv, 0, stop_here, &hit);
  a->found = hit;
  xb_area_unpin(a);
}

void xbf___DBCONTINUE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_area *a = xb_db_record(ctx, "__DBCONTINUE");
  if (!a || a->locate.type != XB_T_BLOCK) return;
  xb_item scope[5] = {a->locate}; /* rooted: the block may LOCATE again */
  for (int k = 1; k < 5; ++k) xb_set_nil(&scope[k]);
  xb_set_logical(&scope[4], 1); /* the rest of the table */
  xb_gc_root_push(ctx, &scope[0]);
  int hit = 0;
  xb_area_pin(a);
  if (xb_area_skip(ctx, a, 1) && !a->closed) xb_db_scope(ctx, a, 5, scope, 0, stop_here, &hit);
  a->found = hit;
  xb_area_unpin(a);
  xb_gc_root_pop(ctx, 1);
}

static int eval_block(xb_ctx *ctx, xb_area *a, void *arg) {
  XB_UNUSED(a);
  xb_item r;
  xb_set_nil(&r);
  xb_gc_root_push(ctx, &r);
  xb_block_call(ctx, &r, (const xb_item *)arg, 0, &r);
  xb_gc_root_pop(ctx, 1);
  return xb_pending_get(ctx) && xb_pending(ctx) ? -1 : 1;
}

/* dbEval( bBlock, [bFor], [bWhile], [nNext], [nRecord], [lRest] ): evaluates bBlock on each record of the scope. */
void xbf_DBEVAL(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  xb_area *a = xb_db_record(ctx, "DBEVAL");
  if (!a || argc < 1 || argv[0].type != XB_T_BLOCK) return;
  xb_area_pin(a);
  xb_db_scope(ctx, a, argc, argv, 1, eval_block, &argv[0]);
  xb_area_unpin(a);
}

/* RLock() (Lock()): the current record's lock, the area's other record locks released; dbRLock( [nRecord] ): a
 * record's lock with the others kept (none given: as RLock()); FLock(): the file lock. .T. when had (an exclusive
 * table: always). */
void xbf_RLOCK(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_set_logical(ret, 0);
  xb_area *a = xb_db_record(ctx, "RLOCK");
  if (a) xb_set_logical(ret, xb_area_lock(ctx, a, a->recno, 0));
}

void xbf_LOCK(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { xbf_RLOCK(ctx, ret, argc, argv); }

void xbf_DBRLOCK(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_logical(ret, 0);
  xb_area *a = xb_db_record(ctx, "DBRLOCK");
  if (!a) return;
  int64_t n = xb_num_arg(argc, argv, 0, 0);
  int given = n > 0 && n <= UINT32_MAX;
  xb_set_logical(ret, xb_area_lock(ctx, a, given ? (uint32_t)n : a->recno, given)); /* none given: as RLock() */
}

void xbf_FLOCK(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_set_logical(ret, 0);
  xb_area *a = xb_db_record(ctx, "FLOCK");
  if (a) xb_set_logical(ret, xb_area_lock(ctx, a, 0, 0));
}

/* dbRUnlock( [nRecord] ): releases a record's lock (none given: every record lock); dbUnlock() (UNLOCK): every lock
 * of the area; dbUnlockAll() (UNLOCK ALL): every lock of every area. A change of the current record is written
 * first. */
void xbf_DBRUNLOCK(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  xb_area *a = xb_db_used(ctx, "DBRUNLOCK");
  if (!a) return;
  int64_t n = xb_num_arg(argc, argv, 0, 0);
  if (n > 0 && n <= UINT32_MAX) xb_area_unlock(ctx, a, (uint32_t)n);
  else if (n == 0) xb_area_unlock_records(ctx, a);
}

void xbf_DBUNLOCK(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_area *a = xb_db_used(ctx, "DBUNLOCK");
  if (a) xb_area_unlock(ctx, a, 0);
}

void xbf_DBUNLOCKALL(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  for (uint32_t n = 1; n <= ctx->env->areaCap; ++n)
    if (xb_area_at(ctx, n)) xb_area_unlock(ctx, xb_area_at(ctx, n), 0);
}

/* dbRLockList(): the record locks the area holds, in the order they were taken (none for an exclusive table, or
 * under the file lock). */
void xb_db_lock_list(xb_item *r, const xb_area *a) {
  uint32_t n = a ? a->nlocks : 0;
  xb_array *list = xb_array_alloc(n);
  xb_set_array(r, list);
  for (uint32_t k = 0; k < n; ++k) xb_set_int(&xb_array_items(list)[k], a->locks[k]);
}

void xbf_DBRLOCKLIST(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_db_lock_list(ret, xb_area_current(ctx));
}

/* NetErr( [lNew] ): whether the last USE or APPEND failed for another user's lock; lNew sets it. */
void xbf_NETERR(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_logical(ret, ctx->env->netErr);
  if (argc > 0 && argv[0].type == XB_T_LOGICAL) ctx->env->netErr = argv[0].v.l != 0;
}

/* RddSetDefault( [cDriver] ), dbSetDriver( [cDriver] ): the default driver's name before the call; a string names
 * the new default, and one that names no driver (or none) is DBCMD/1015, which changes nothing; another value is
 * not looked at. */
static void set_default(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv, const char *fn) {
  const xb_rdd *now = xb_rdd_default(ctx);
  xb_set_str(ret, xb_str_new(now->name, strlen(now->name)));
  const xb_str *name = xb_db_str_arg(argc, argv, 0);
  if (!name) return;
  const xb_rdd *chosen = xb_rdd_find(xb_str_data(name), name->len);
  if (chosen) xb_settings_own(ctx)->rddDefault = chosen;
  else xb_error_of(ctx, XB_DBCMD, EG_ARG, 1015, fn, NULL, 0, 0, argc, argv, 0, NULL);
}

void xbf_RDDSETDEFAULT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  set_default(ctx, ret, argc, argv, "RDDSETDEFAULT");
}

void xbf_DBSETDRIVER(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  set_default(ctx, ret, argc, argv, "DBSETDRIVER");
}

/* __dbStructFits( aStruct, [cDriver] ): whether a table of the driver can have the fields aStruct gives (dbStruct()'s
 * form, as dbCreate() takes it: names without the blanks around them, cut to 10 letters, unique; checked as DBF checks
 * them), each named as a variable is (letters, digits and _, not first a digit); when they fit, each field's name,
 * length and decimals in aStruct become those the table keeps (the name in upper case, cut; a date's 8, a logical's
 * 1, a memo's 10, a character field's decimals 0). */
void xbf___DBSTRUCTFITS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_field_info *fields = NULL;
  uint32_t n = 0;
  const xb_rdd *rdd = xb_db_driver_arg(ctx, argc, argv, 1);
  int ok = rdd && argc > 0 && xb_db_struct(&argv[0], &fields, &n) && xb_dbf_check(ctx, rdd, fields, n);
  for (uint32_t k = 0; ok && k < n; ++k) ok = xb_area_name_legal(fields[k].name, strlen(fields[k].name));
  for (uint32_t k = 0; ok && k < n; ++k) {
    xb_array *row = xb_array_items(argv[0].v.p)[k].v.p; /* xb_db_struct checked: an array of three or more */
    xb_item size;
    xb_set_str(&size, xb_str_new(fields[k].name, strlen(fields[k].name)));
    xb_array_put(row, 0, &size);
    row = xb_array_items(argv[0].v.p)[k].v.p; /* where it is after the string's allocation */
    xb_set_int(&size, fields[k].len);
    xb_array_put(row, 2, &size);
    xb_set_int(&size, fields[k].dec);
    if (row->len > 3) xb_array_put(row, 3, &size);
  }
  free(fields);
  xb_set_logical(ret, ok);
}

/* __dbFieldHeld( xValue, cType, nLength, nDecimals, [cDriver] ): what a field of the type and size (as the driver's
 * table has it, checked as DBF checks one: a date's size is 8 whatever is given) holds of xValue (NIL: its blank; a
 * number too wide: 0, as its stars read back), as xb_field_store() writes it; NIL for a value of another type or a
 * field no table has. */
void xbf___DBFIELDHELD(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_nil(ret);
  const xb_str *type = xb_db_str_arg(argc, argv, 1);
  const xb_rdd *rdd = xb_db_driver_arg(ctx, argc, argv, 4);
  int64_t len = xb_num_arg(argc, argv, 2, 0), dec = xb_num_arg(argc, argv, 3, 0);
  if (!type || type->len == 0 || !rdd || len < 0 || len > UINT16_MAX || dec < 0 || dec > UINT16_MAX) return;
  xb_field_info fi = {0};
  fi.type = xb_ascii_upper(xb_str_data(type)[0]);
  fi.len = (uint32_t)len;
  fi.dec = (uint32_t)dec;
  if (!xb_dbf_check(ctx, rdd, &fi, 1)) return;
  int nil = argc == 0 || argv[0].type == XB_T_NIL;
  if (fi.type == 'M') {
    if (nil) xb_set_str(ret, xb_str_empty());
    else if (argv[0].type == XB_T_STRING) *ret = argv[0];
    return;
  }
  char *bytes = malloc(fi.len);
  if (!bytes) xb_gc_fatal("out of memory");
  memset(bytes, ' ', fi.len);
  if (nil || xb_field_store(&fi, bytes, &argv[0]) != XB_PUT_TYPE) xb_field_decode(&fi, bytes, ret);
  free(bytes);
}

/* rddRegister( cDriver, [nType] ): Clipper's registration of a driver it links. Every driver here registers itself as
 * the program starts, so a name the registry has needs nothing (NIL); another name, or none, is DBCMD/1015, as
 * RddSetDefault()'s, where Clipper ends the program (its internal errors 9001 and 9002). */
void xbf_RDDREGISTER(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_nil(ret);
  const xb_str *name = xb_db_str_arg(argc, argv, 0);
  if (!name || !xb_rdd_find(xb_str_data(name), name->len))
    xb_error_of(ctx, XB_DBCMD, EG_ARG, 1015, "RDDREGISTER", NULL, 0, 0, argc, argv, 0, NULL);
}

/* rddList( [nType] ): the names of the drivers (rddsys.ch: RDT_FULL those that open tables, RDT_TRANSFER the text
 * files' of the copies, SDF and DELIM; 0 or none: all), in the registry's order. */
void xbf_RDDLIST(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  int64_t type = xb_num_arg(argc, argv, 0, 0);
  size_t n = xb_rdd_list(NULL, 0);
  xb_registered *list = NULL;
  while (n) { /* drivers may register meanwhile */
    list = realloc(list, n * sizeof *list);
    if (!list) xb_gc_fatal("out of memory");
    size_t now = xb_rdd_list(list, n);
    if (now <= n) {
      n = now;
      break;
    }
    n = now;
  }
  size_t m = 0;
  for (size_t k = 0; k < n; ++k) {
    const xb_rdd *rdd = list[k].driver;
    if (type == 0 || (type == RDT_FULL && !rdd->text) || (type == RDT_TRANSFER && rdd->text)) list[m++] = list[k];
  }
  xb_array *names = xb_array_alloc(m);
  xb_set_array(ret, names);
  for (size_t k = 0; k < m; ++k) {
    xb_set_str(&xb_array_items(names)[k], xb_str_new(list[k].name, strlen(list[k].name)));
    xb_gc_write_item(names, k);
  }
  free(list);
}

/* Dbf(): Alias(), as Clipper's compatibility function. */
void xbf_DBF(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xbf_ALIAS(ctx, ret, 0, NULL);
}

void xbf_RDDNAME(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  const xb_area *a = xb_db_used(ctx, "RDDNAME");
  if (a) xb_set_str(ret, xb_str_new(a->rdd->name, strlen(a->rdd->name)));
}

/* DBFNTX(), DBFNDX(), DBFCDX(), _DBFCDX(), DBFMDX(), DBFMEMO(), DBFBLOB(), DBFFPT(), DBFDBT(), DBFSMT(), DBFNSX(),
 * SIXCDX(), _DBF(), SDF(), DELIM(): the drivers' names as functions, which REQUEST links in as Clipper's programs do;
 * they do nothing (every driver is always there). */
void xbf_DBFNTX(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(ret);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
}

void xbf_DBFNDX(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { xbf_DBFNTX(ctx, ret, argc, argv); }
void xbf_DBFCDX(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { xbf_DBFNTX(ctx, ret, argc, argv); }
void xbf_DBFMDX(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { xbf_DBFNTX(ctx, ret, argc, argv); }
void xbf__DBFCDX(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { xbf_DBFNTX(ctx, ret, argc, argv); }
void xbf_DBFMEMO(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { xbf_DBFNTX(ctx, ret, argc, argv); }
void xbf_DBFBLOB(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { xbf_DBFNTX(ctx, ret, argc, argv); }
void xbf_DBFFPT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { xbf_DBFNTX(ctx, ret, argc, argv); }
void xbf_DBFDBT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { xbf_DBFNTX(ctx, ret, argc, argv); }
void xbf_DBFSMT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { xbf_DBFNTX(ctx, ret, argc, argv); }
void xbf_DBFNSX(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { xbf_DBFNTX(ctx, ret, argc, argv); }
void xbf_SIXCDX(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { xbf_DBFNTX(ctx, ret, argc, argv); }
void xbf__DBF(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { xbf_DBFNTX(ctx, ret, argc, argv); }
/* RDDSYS(): Clipper's module that sets the default driver when a program starts; a program's ANNOUNCE RDDSYS with an
 * INIT procedure of its own takes its place there, and here it does nothing. */
void xbf_RDDSYS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { xbf_DBFNTX(ctx, ret, argc, argv); }
void xbf_SDF(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { xbf_DBFNTX(ctx, ret, argc, argv); }
void xbf_DELIM(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { xbf_DBFNTX(ctx, ret, argc, argv); }

/* dbTableExt( [cDriver] ): the extension of the tables of the current area's driver (none open: the default driver's);
 * with cDriver (xbase's), of that driver's ("" for a name of none). */
void xbf_DBTABLEEXT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  const xb_area *a = xb_area_current(ctx);
  const xb_rdd *rdd = argc > 0 && argv[0].type == XB_T_STRING ? xb_db_driver_arg(ctx, argc, argv, 0)
                      : a                                     ? a->rdd
                                                              : xb_rdd_default(ctx);
  const char *ext = rdd ? rdd->ext : "";
  xb_set_str(ret, xb_str_new(ext, strlen(ext)));
}

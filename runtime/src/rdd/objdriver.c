/* Database drivers written in xBase (rdd/drivers.prg, docs/rdd.md#drivers-written-in-xbase): a DatabaseDriver object
 * registered by name (__RddRegister) is a driver whose operations are messages: to the driver (Create, Open) and to
 * the table object its Open() gives (Fields, LastRec, GoTo, Get, Put, Append, Deleted, SetDeleted, Flush, Sync, Lock,
 * Pack, Zap, LastUpdate, Close). Its tables' fields are DBF's kinds, checked as DBF checks them; a field holds what a
 * DBF field would, and its bytes, which copies and orders read, are that value encoded as a DBF field. A message that
 * raises an error leaves it pending: the operation fails, and the work area raises nothing more. */
#include "rdd/rdd.h"

#include "core/text.h"
#include "rdd/index.h"

#include <stdlib.h>
#include <string.h>

typedef struct object_rdd {
  xb_rdd rdd; /* first: the area's rdd is this */
  char *name;
  xb_item self; /* the DatabaseDriver object, a root for the run */
} object_rdd;

/* An open table: its object (marked through the driver's mark), a record's bytes as DBF would store them, the record
 * count it last gave, and whether the area is on no record of it (the blank record, whose values the adapter gives). */
typedef struct object_table {
  xb_item table;
  unsigned char *record;
  uint32_t size; /* the deleted mark and the fields */
  uint32_t last;
  int blank;
} object_table;

static const object_rdd *driver_of(const xb_rdd *rdd) { return (const object_rdd *)rdd; }
static object_table *table_of(const xb_area *a) { return xb_area_state(a); }

static int send(xb_ctx *ctx, const xb_item *receiver, const char *message, xb_item *r, uint32_t argc,
                const xb_item *args);

int xb_obj_table_send(xb_ctx *ctx, xb_area *a, const char *message, xb_item *r, uint32_t argc, const xb_item *args) {
  return send(ctx, &table_of(a)->table, message, r, argc, args);
}

/* Sends `message` to `receiver`, its value into `r` (rooted by the caller): 1 when no error is pending after it. */
static int send(xb_ctx *ctx, const xb_item *receiver, const char *message, xb_item *r, uint32_t argc,
                const xb_item *args) {
  xb_object_send(ctx, r, receiver, message, argc, args);
  return !xb_pending(ctx);
}

int xb_obj_table_done(xb_ctx *ctx, xb_area *a, const char *message, uint32_t argc, const xb_item *args) {
  xb_item r;
  xb_set_nil(&r);
  xb_gc_root_push(ctx, &r);
  int ok = send(ctx, &table_of(a)->table, message, &r, argc, args) && !(r.type == XB_T_LOGICAL && !r.v.l);
  xb_gc_root_pop(ctx, 1);
  return ok;
}

/* A message to the area's table whose value is a number: it, or 0 (and `*ok` 0 after an error). */
static int64_t number(xb_ctx *ctx, xb_area *a, const char *message, int *ok) {
  xb_item r;
  xb_set_nil(&r);
  xb_gc_root_push(ctx, &r);
  *ok = send(ctx, &table_of(a)->table, message, &r, 0, NULL);
  xb_gc_root_pop(ctx, 1);
  return xb_is_number(&r) ? xb_num_to_i64(&r) : 0;
}

/* A record count or number: number()'s, from 0. */
static uint32_t count(int64_t n) {
  return n < 0 ? 0 : n > (int64_t)UINT32_MAX - 1 ? UINT32_MAX - 1 : (uint32_t)n;
}

/* Sends Close() to a table object whatever is pending (an error's unwinding, a QUIT, as CLOSE ALL goes on after an
 * area's error): it runs, and an error it raises replaces what was pending. Whether it closed. */
static int close_object(xb_ctx *ctx, const xb_item *table) {
  xb_item held = *table, r, value;
  xb_set_nil(&r);
  xb_set_nil(&value);
  xb_gc_root_push(ctx, &held);
  xb_gc_root_push(ctx, &r);
  xb_gc_root_push(ctx, &value);
  uint32_t requests = xb_seq_suspend(ctx);
  xb_seq_value(ctx, &value);
  int ok = send(ctx, &held, "CLOSE", &r, 0, NULL) && !(r.type == XB_T_LOGICAL && !r.v.l);
  xb_seq_resume(ctx, requests, &value);
  xb_gc_root_pop(ctx, 3);
  return ok;
}

static int obj_check(xb_ctx *ctx, const xb_rdd *rdd, xb_field_info *fields, uint32_t count) {
  return xb_dbf_check(ctx, rdd, fields, count);
}

static int obj_create(xb_ctx *ctx, const xb_rdd *rdd, const char *path, const xb_field_info *fields, uint32_t count,
                      int32_t *err) {
  xb_item args[2], r;
  xb_set_nil(&args[1]);
  xb_set_nil(&r);
  xb_gc_root_push(ctx, &args[0]);
  xb_gc_root_push(ctx, &args[1]);
  xb_gc_root_push(ctx, &r);
  xb_set_str(&args[0], xb_str_new(path, strlen(path)));
  xb_db_struct_list(&args[1], fields, count);
  int ok = send(ctx, &driver_of(rdd)->self, "CREATE", &r, 2, args) && r.type == XB_T_LOGICAL && r.v.l;
  xb_gc_root_pop(ctx, 3);
  *err = 0;
  return ok;
}

/* The fields the table's Fields() gives (dbStruct()'s form), checked as DBF checks a structure, with their offsets:
 * malloc'ed, or NULL when they are none. */
static xb_field_info *fields_of(xb_ctx *ctx, const xb_rdd *rdd, const xb_item *list, uint32_t *count) {
  xb_field_info *fields = NULL;
  uint32_t n = 0;
  if (!xb_db_struct(list, &fields, &n) || !xb_dbf_check(ctx, rdd, fields, n)) {
    free(fields);
    return NULL;
  }
  uint32_t offset = 1;
  for (uint32_t k = 0; k < n; ++k) {
    fields[k].offset = offset;
    offset += fields[k].len;
  }
  *count = n;
  return fields;
}

static int obj_open(xb_ctx *ctx, xb_area *a, const char *path, int readonly, int exclusive, xb_open_failure *why) {
  xb_item args[3], table, list;
  xb_set_nil(&table);
  xb_set_nil(&list);
  xb_gc_root_push(ctx, &args[0]);
  xb_gc_root_push(ctx, &table);
  xb_gc_root_push(ctx, &list);
  xb_set_str(&args[0], xb_str_new(path, strlen(path)));
  xb_set_logical(&args[1], readonly);
  xb_set_logical(&args[2], exclusive);
  int ok = send(ctx, &driver_of(a->rdd)->self, "OPEN", &table, 3, args) && table.type == XB_T_OBJECT;
  ok = ok && send(ctx, &table, "FIELDS", &list, 0, NULL);
  uint32_t n = 0;
  xb_field_info *fields = ok ? fields_of(ctx, a->rdd, &list, &n) : NULL;
  if (!fields && table.type == XB_T_OBJECT) close_object(ctx, &table);
  xb_gc_root_pop(ctx, 3);
  if (!fields) {
    if (ok) why->gencode = EG_CORRUPTION; /* a structure no table has */
    why->oscode = 0;
    return 0;
  }
  object_table *t = calloc(1, sizeof *t);
  if (!t) xb_gc_fatal("out of memory");
  t->table = table;
  t->size = n ? fields[n - 1].offset + fields[n - 1].len : 1;
  t->record = malloc(t->size);
  if (!t->record) xb_gc_fatal("out of memory");
  memset(t->record, ' ', t->size);
  t->blank = 1;
  xb_area_set_state(a, t);
  xb_area_set_fields(a, fields, n);
  return 1;
}

static int obj_close(xb_ctx *ctx, xb_area *a, int32_t *err) {
  object_table *t = table_of(a);
  int ok = close_object(ctx, &t->table);
  free(t->record);
  free(t);
  free(a->fields);
  xb_area_set_state(a, NULL);
  xb_area_set_fields(a, NULL, 0);
  *err = 0;
  return ok;
}

/* LastRec() asked again only when the count known is below `upTo` (the contract of xb_rdd.lastrec): a move to a record
 * known to exist sends nothing. */
static uint32_t obj_lastrec(xb_ctx *ctx, xb_area *a, uint32_t upTo) {
  object_table *t = table_of(a);
  if (upTo != XB_LASTREC_FRESH && t->last >= upTo) return t->last;
  int ok;
  t->last = count(number(ctx, a, "LASTREC", &ok));
  return t->last;
}

/* The area moves to `recno`; outside 1 .. the count, or when GoTo() fails, it is on the blank record. */
static int obj_go(xb_ctx *ctx, xb_area *a, uint32_t recno, int32_t *err) {
  xb_item arg;
  xb_set_int(&arg, recno);
  int ok = xb_obj_table_done(ctx, a, "GOTO", 1, &arg);
  object_table *t = table_of(a);
  t->blank = !ok || recno < 1 || recno > t->last;
  *err = 0;
  return ok;
}

static int obj_flush(xb_ctx *ctx, xb_area *a, int header, int32_t *err) {
  xb_item arg;
  xb_set_logical(&arg, header);
  *err = 0;
  return xb_obj_table_done(ctx, a, "FLUSH", 1, &arg);
}

static int obj_sync(xb_ctx *ctx, xb_area *a, int32_t *err) {
  *err = 0;
  return xb_obj_table_done(ctx, a, "SYNC", 0, NULL);
}

/* Append() answering what the table's AppendLocked() gives is the conflict a DBF table's append lock meets (a shared
 * area's EG_APPENDLOCK). */
static int obj_append(xb_ctx *ctx, xb_area *a, uint32_t *recno, int32_t *err) {
  int ok, asked = 0;
  int64_t n = number(ctx, a, "APPEND", &ok);
  *recno = count(n);
  *err = ok && n < 0 && n == number(ctx, a, "APPENDLOCKED", &asked) && asked ? XB_FERR_LOCKED : 0;
  if (!ok || !*recno) return 0;
  object_table *t = table_of(a);
  t->blank = 0;
  if (*recno > t->last) t->last = *recno;
  return 1;
}

static int obj_lock(xb_ctx *ctx, xb_area *a, uint32_t recno, int on, int32_t *err) {
  xb_item args[2];
  xb_set_int(&args[0], recno);
  xb_set_logical(&args[1], on);
  int ok = xb_obj_table_done(ctx, a, "LOCK", 2, args);
  *err = ok || xb_pending(ctx) ? 0 : XB_FERR_LOCKED; /* held by another user */
  return ok;
}

static int obj_get(xb_ctx *ctx, xb_area *a, uint32_t field, xb_item *r, int32_t *err) {
  const xb_field_info *fi = &a->fields[field];
  object_table *t = table_of(a);
  *err = 0;
  if (!t->blank) {
    xb_item arg;
    xb_set_int(&arg, field + 1);
    return send(ctx, &t->table, "GET", r, 1, &arg);
  }
  if (fi->type == 'M') {
    xb_set_str(r, xb_str_empty());
  } else {
    memset(t->record + fi->offset, ' ', fi->len);
    xb_field_decode(fi, (const char *)t->record + fi->offset, r);
  }
  return 1;
}

/* Put() takes what a DBF field would hold of the value (a memo: the string), after the check DBF makes. */
static int obj_put(xb_ctx *ctx, xb_area *a, uint32_t field, const xb_item *v, int32_t *err) {
  const xb_field_info *fi = &a->fields[field];
  object_table *t = table_of(a);
  char *bytes = (char *)t->record + fi->offset;
  int r = xb_field_store(fi, bytes, v);
  *err = 0;
  if (r == XB_PUT_TYPE) return r;
  xb_item args[2];
  xb_set_int(&args[0], field + 1);
  if (fi->type == 'M') args[1] = *v;
  else xb_field_decode(fi, bytes, &args[1]);
  xb_gc_root_push(ctx, &args[1]);
  int ok = xb_obj_table_done(ctx, a, "PUT", 2, args);
  xb_gc_root_pop(ctx, 1);
  return ok ? r : XB_PUT_FAILED;
}

/* The current record's fields encoded as DBF stores them, into the record's bytes (a memo's: blanks). */
static int encode_record(xb_ctx *ctx, xb_area *a, uint32_t from, uint32_t to) {
  object_table *t = table_of(a);
  for (uint32_t k = from; k < to; ++k) {
    const xb_field_info *fi = &a->fields[k];
    memset(t->record + fi->offset, ' ', fi->len);
    if (t->blank || fi->type == 'M') continue;
    xb_item v;
    int32_t err;
    xb_set_nil(&v);
    xb_gc_root_push(ctx, &v);
    int ok = obj_get(ctx, a, k, &v, &err);
    if (ok) xb_field_encode(fi, (char *)t->record + fi->offset, &v);
    xb_gc_root_pop(ctx, 1);
    if (!ok) return 0;
  }
  return 1;
}

static const unsigned char *obj_field_bytes(xb_ctx *ctx, xb_area *a, uint32_t field) {
  encode_record(ctx, a, field, field + 1);
  return table_of(a)->record + a->fields[field].offset;
}

static const unsigned char *obj_record_bytes(xb_ctx *ctx, xb_area *a) {
  encode_record(ctx, a, 0, a->nfields);
  return table_of(a)->record + 1;
}

static int obj_put_record_bytes(xb_ctx *ctx, xb_area *a, const unsigned char *bytes, int32_t *err) {
  *err = 0;
  for (uint32_t k = 0; k < a->nfields; ++k) {
    const xb_field_info *fi = &a->fields[k];
    if (fi->type == 'M') continue;
    xb_item v;
    xb_set_nil(&v);
    xb_field_decode(fi, (const char *)bytes + fi->offset - 1, &v);
    xb_gc_root_push(ctx, &v);
    int r = obj_put(ctx, a, k, &v, err);
    xb_gc_root_pop(ctx, 1);
    if (r == XB_PUT_FAILED) return 0;
  }
  return 1;
}

static int obj_load(xb_ctx *ctx, xb_area *a, int32_t *err) {
  XB_UNUSED(ctx);
  XB_UNUSED(a);
  *err = 0;
  return 1;
}

static void obj_refresh(xb_ctx *ctx, xb_area *a) {
  XB_UNUSED(ctx);
  XB_UNUSED(a);
}

static int obj_deleted(xb_ctx *ctx, xb_area *a) {
  if (table_of(a)->blank) return 0;
  xb_item r;
  xb_set_nil(&r);
  xb_gc_root_push(ctx, &r);
  int ok = send(ctx, &table_of(a)->table, "DELETED", &r, 0, NULL);
  xb_gc_root_pop(ctx, 1);
  return ok && r.type == XB_T_LOGICAL && r.v.l;
}

static void obj_set_deleted(xb_ctx *ctx, xb_area *a, int deleted) {
  xb_item arg;
  xb_set_logical(&arg, deleted);
  xb_obj_table_done(ctx, a, "SETDELETED", 1, &arg);
}

/* PACK and ZAP change the count: the one known is asked again at the next move. */
static int obj_pack(xb_ctx *ctx, xb_area *a, int32_t *err) {
  *err = 0;
  table_of(a)->last = 0;
  return xb_obj_table_done(ctx, a, "PACK", 0, NULL);
}

static int obj_zap(xb_ctx *ctx, xb_area *a, int32_t *err) {
  *err = 0;
  table_of(a)->last = 0;
  return xb_obj_table_done(ctx, a, "ZAP", 0, NULL);
}

static uint32_t obj_header_size(xb_ctx *ctx, xb_area *a) {
  XB_UNUSED(ctx);
  XB_UNUSED(a);
  return 0;
}

static uint32_t obj_record_size(xb_ctx *ctx, xb_area *a) {
  XB_UNUSED(ctx);
  return table_of(a)->size;
}

static int64_t obj_last_update(xb_ctx *ctx, xb_area *a) {
  xb_item r;
  xb_set_nil(&r);
  xb_gc_root_push(ctx, &r);
  int ok = send(ctx, &table_of(a)->table, "LASTUPDATE", &r, 0, NULL);
  xb_gc_root_pop(ctx, 1);
  return ok && r.type == XB_T_DATE ? r.v.i : 0;
}

static int obj_set_production(xb_ctx *ctx, xb_area *a, int on, int32_t *err) {
  XB_UNUSED(ctx);
  XB_UNUSED(a);
  XB_UNUSED(on);
  *err = 0;
  return 1;
}

static void obj_mark(xb_area *a, int (*mark)(xb_item *)) {
  object_table *t = table_of(a);
  if (t) mark(&t->table);
}

/* __RddRegister( oDriver, cName, lDefault, lKeep ): registers the object as the driver of the name (xb_rdd_register):
 * whether it was (not, with lKeep, when another driver has the name). */
void xbf___RDDREGISTER(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  if (argc < 2 || argv[0].type != XB_T_OBJECT || argv[1].type != XB_T_STRING || argv[1].v.s->len == 0) {
    xb_fn_arg_error(ctx, ret, 0, "__RDDREGISTER", argc, argv);
    return;
  }
  object_rdd *od = calloc(1, sizeof *od);
  if (!od) xb_gc_fatal("out of memory");
  od->name = xb_upper_dup(xb_str_data(argv[1].v.s), argv[1].v.s->len);
  od->self = argv[0];
  xb_share(&od->self); /* every thread's work areas reach it */
  xb_gc_add_root(&od->self, 1);
  xb_item orders;
  xb_set_nil(&orders);
  int sent = send(ctx, &od->self, "ORDERS", &orders, 0, NULL); /* its tables keep orders: rdd/objindex.c */
  od->rdd = (xb_rdd){.name = od->name,
                     .ext = "",
                     .lockScheme = XB_LOCKS_CLIPPER,
                     .check = obj_check,
                     .create = obj_create,
                     .open = obj_open,
                     .close = obj_close,
                     .lastrec = obj_lastrec,
                     .go = obj_go,
                     .flush = obj_flush,
                     .sync = obj_sync,
                     .append = obj_append,
                     .lock = obj_lock,
                     .get = obj_get,
                     .put = obj_put,
                     .field_bytes = obj_field_bytes,
                     .record_bytes = obj_record_bytes,
                     .put_record_bytes = obj_put_record_bytes,
                     .load = obj_load,
                     .refresh = obj_refresh,
                     .deleted = obj_deleted,
                     .set_deleted = obj_set_deleted,
                     .pack = obj_pack,
                     .zap = obj_zap,
                     .header_size = obj_header_size,
                     .record_size = obj_record_size,
                     .last_update = obj_last_update,
                     .set_production = obj_set_production,
                     .mark = obj_mark,
                     .index = sent && orders.type == XB_T_LOGICAL && orders.v.l ? &xb_index_object : NULL};
  int registered =
      xb_rdd_register(&od->rdd, xb_db_logical_arg(argc, argv, 2), xb_db_logical_arg(argc, argv, 3));
  if (!registered) xb_set_nil(&od->self); /* not registered: no longer kept for the program */
  xb_set_logical(ret, registered);
}

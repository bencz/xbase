/* The orders of drivers written in xBase (docs/rdd.md#drivers-written-in-xbase, docs/data.md#sql-engines): an order
 * format whose bags and tags are the driver's, every operation a message to the area's table object (its Order...
 * methods, dborder.ch), so that a work area does with such an order all it does with a file's (INDEX ON, SEEK, an
 * ordered SKIP, scopes, relations). The driver keeps its orders (an SQL engine: its indexes, a catalog of their
 * definitions); this side keeps a bag's name and its tags' numbers (no root of the collector) and each tag's cursor:
 * its entry's key and record number. Keys are CDX's (xb_index_double_*: a string's bytes padded, a number's and a
 * date's ordered bytes, a logical's T or F), compared byte by byte, equal keys by record number; the driver sees a
 * key's bytes in hexadecimal (their order the key's), whatever its type. A message that raises an error leaves it
 * pending: the operation fails, and the work area raises nothing more. */
#include "rdd/rdd.h"

#include "dborder.ch"
#include "core/text.h"
#include "platform/platform.h"
#include "rdd/index.h"
#include "rdd/order.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

struct xb_tag {
  xb_bag *bag;
  int64_t handle;     /* the driver's number of the order */
  xb_index_info info;
  char name[XB_INDEX_NAME_MAX + 1];
  int on;             /* the cursor is on an entry */
  uint32_t recno;     /* the entry's record number */
  unsigned char key[XB_INDEX_KEY_MAX];
};

struct xb_bag {
  xb_area *area;      /* the work area whose table keeps the orders */
  char *name;         /* the bag's name: its path's last part */
  xb_tag **tags;
  uint32_t ntags;
  xb_tag **retired;   /* orders made again or the bag's made anew: the work area's orders may still name them */
  uint32_t nretired;
};

/* The most arguments a message of a tag's gets after the order's number. */
enum { TAG_ARGS = 3 };

/* The bag's name in `path`: its last part (after what the work area put before it: the database's name, SET
 * DEFAULT's directory). */
static const char *bag_name(const char *path) {
  const char *name = path;
  for (const char *p = path; *p; ++p)
    if (*p == '/' || *p == '\\' || *p == ':') name = p + 1;
  return name;
}

static void set_text(xb_item *it, const char *s, size_t len) { xb_set_str(it, xb_str_new(s, len)); }

static int is_true(const xb_item *v) { return v->type == XB_T_LOGICAL && v->v.l; }

/* `len` bytes from `key` in hexadecimal into `out`: upper case, as SQL's hex() writes them (a driver compares them as
 * text with its own). */
static void hex_into(const unsigned char *key, size_t len, char *out) {
  for (size_t i = 0; i < len; ++i) {
    out[2 * i] = xb_hex_char(key[i] >> 4, 1);
    out[2 * i + 1] = xb_hex_char(key[i] & 0xF, 1);
  }
}

/* `len` bytes of `key` as the driver sees them: in hexadecimal. */
static void key_item(const unsigned char *key, size_t len, xb_item *out) {
  char *hex = malloc(2 * len + 1);
  if (!hex) xb_gc_fatal("out of memory");
  hex_into(key, len, hex);
  set_text(out, hex, 2 * len);
  free(hex);
}

/* The key the driver gave (its bytes in hexadecimal) into the cursor's: whether it is one of the order's. */
static int key_from(xb_tag *t, const xb_item *v) {
  if (v->type != XB_T_STRING || v->v.s->len != 2 * (size_t)t->info.keyLen) return 0;
  const char *hex = xb_str_data(v->v.s);
  for (uint32_t i = 0; i < t->info.keyLen; ++i) {
    int high = xb_hex_digit(hex[2 * i]), low = xb_hex_digit(hex[2 * i + 1]);
    if (high < 0 || low < 0) return 0;
    t->key[i] = (unsigned char)(high << 4 | low);
  }
  return 1;
}

/* Sends `message` about the tag (its number, then `argc` arguments) to the area's table, its value into `r` (rooted
 * by the caller): 1 when no error is pending after it; with `r` NULL, whether it did (xb_obj_table_done()). 0 when the
 * area is closed after it (an error handler closed it): the tag and its bag may be gone. */
static int tag_send(xb_ctx *ctx, const xb_tag *t, const char *message, uint32_t argc, const xb_item *args, xb_item *r) {
  xb_area *a = t->bag->area;
  if (a->closed) return 0;
  xb_item call[TAG_ARGS + 1];
  xb_set_int(&call[0], t->handle);
  for (uint32_t i = 0; i < argc; ++i) call[i + 1] = args[i];
  for (uint32_t i = 0; i <= argc; ++i) xb_gc_root_push(ctx, &call[i]);
  int ok = r ? xb_obj_table_send(ctx, a, message, r, argc + 1, call)
             : xb_obj_table_done(ctx, a, message, argc + 1, call);
  xb_gc_root_pop(ctx, argc + 1);
  return ok && !a->closed;
}

/* An answer of the driver's about bag `b` that is none of the protocol's (dborder.ch): "Corruption detected". */
static void bad_answer(xb_ctx *ctx, const xb_bag *b) {
  xb_error_of(ctx, b->area->rdd->name, EG_CORRUPTION, 1012, "", b->name, 0, 0, 0, NULL, 0, NULL);
}

/* A cursor's answer (dborder.ch's ORDER_ENTRY_*) into the cursor: 1 on an entry, 0 for none, -1 for an answer that
 * is none of the protocol's; `*marked` whether it says records of the order are marked. */
static int entry_from(xb_tag *t, const xb_item *r, int *marked, uint32_t *recno) {
  *marked = 0;
  t->on = 0;
  if (r->type == XB_T_NIL) return 0;
  const xb_array *entry = r->type == XB_T_ARRAY ? r->v.p : NULL;
  if (!entry || entry->len < ORDER_ENTRY_KEY || entry->len > ORDER_ENTRY_MARKED) return -1;
  const xb_item *f = xb_array_items(entry);
  if (entry->len == ORDER_ENTRY_MARKED) {
    if (f[ORDER_ENTRY_MARKED - 1].type != XB_T_LOGICAL) return -1;
    *marked = is_true(&f[ORDER_ENTRY_MARKED - 1]);
    if (f[ORDER_ENTRY_RECNO - 1].type == XB_T_NIL && f[ORDER_ENTRY_KEY - 1].type == XB_T_NIL) return 0;
  }
  int64_t n = xb_is_number(&f[ORDER_ENTRY_RECNO - 1]) ? xb_num_to_i64(&f[ORDER_ENTRY_RECNO - 1]) : 0;
  if (n < 1 || n > UINT32_MAX - 1 || !key_from(t, &f[ORDER_ENTRY_KEY - 1])) return -1;
  t->on = 1;
  t->recno = (uint32_t)n;
  *recno = t->recno;
  return 1;
}

/* Sends a message of the cursor's or a count's (its arguments rooted here) until its answer says no records of the
 * order are marked (each time the work area gives them their keys: xb_order_settle_marks()), at most XB_MARK_ROUNDS
 * times, then takes the answer as it stands: through `take`, whose result it gives (-1 for an answer of another shape:
 * "Corruption detected"). -1 after an error (raised; *err XB_INDEX_RAISED). */
static int settled(xb_ctx *ctx, xb_tag *t, const char *message, uint32_t argc, xb_item *args, int32_t *err,
                   int (*take)(xb_tag *t, const xb_item *r, int *marked, void *out), void *out) {
  xb_area *a = t->bag->area;
  xb_item r;
  xb_set_nil(&r);
  for (uint32_t i = 0; i < argc; ++i) xb_gc_root_push(ctx, &args[i]);
  xb_gc_root_push(ctx, &r);
  *err = XB_INDEX_RAISED;
  int got = -1;
  for (int round = 0;; ++round) {
    xb_set_nil(&r);
    if (!tag_send(ctx, t, message, argc, args, &r)) break; /* raised, or the area closed: `t` may be gone */
    int marked;
    got = take(t, &r, &marked, out);
    if (got < 0) {
      bad_answer(ctx, t->bag);
      break;
    }
    if (!marked || round == XB_MARK_ROUNDS) {
      *err = 0;
      break;
    }
    int settle = xb_order_settle_marks(ctx, a, t);
    got = -1;
    if (settle < 0 || a->closed) break;
    if (settle == 0) { /* nothing to do: the answer as it stands */
      got = take(t, &r, &marked, out);
      *err = 0;
      break;
    }
  }
  xb_gc_root_pop(ctx, argc + 1);
  return got;
}

static int take_entry(xb_tag *t, const xb_item *r, int *marked, void *out) {
  return entry_from(t, r, marked, out);
}

/* A message of the cursor's: the cursor on the driver's entry (1), on none (0); after an error (raised) -1. */
static int cursor(xb_ctx *ctx, xb_tag *t, const char *message, uint32_t argc, xb_item *args, uint32_t *recno,
                  int32_t *err) {
  return settled(ctx, t, message, argc, args, err, take_entry, recno);
}

/* The cursor's entry as the driver's arguments: its key and record number (NIL and 0 when it is on none). */
static void entry_items(const xb_tag *t, xb_item *key, xb_item *recno) {
  if (t->on) {
    key_item(t->key, t->info.keyLen, key);
    xb_set_int(recno, t->recno);
  } else {
    xb_set_nil(key);
    xb_set_int(recno, 0);
  }
}

static int move(xb_ctx *ctx, xb_tag *t, int how, uint32_t *recno, int32_t *err) {
  xb_item args[3];
  xb_set_int(&args[0], how);
  xb_set_nil(&args[1]);
  xb_set_int(&args[2], 0);
  if (how == ORDER_MOVE_NEXT || how == ORDER_MOVE_PREV) {
    if (!t->on) {
      *err = 0;
      return 0;
    }
    entry_items(t, &args[1], &args[2]);
  }
  return cursor(ctx, t, "ORDERMOVE", 3, args, recno, err);
}

static int obj_first(xb_ctx *ctx, xb_tag *t, uint32_t *recno, int32_t *err) {
  return move(ctx, t, ORDER_MOVE_FIRST, recno, err);
}
static int obj_last(xb_ctx *ctx, xb_tag *t, uint32_t *recno, int32_t *err) {
  return move(ctx, t, ORDER_MOVE_LAST, recno, err);
}
static int obj_next(xb_ctx *ctx, xb_tag *t, uint32_t *recno, int32_t *err) {
  return move(ctx, t, ORDER_MOVE_NEXT, recno, err);
}
static int obj_prev(xb_ctx *ctx, xb_tag *t, uint32_t *recno, int32_t *err) {
  return move(ctx, t, ORDER_MOVE_PREV, recno, err);
}

static int obj_seek(xb_ctx *ctx, xb_tag *t, const unsigned char *key, size_t len, int last, uint32_t *recno,
                    int32_t *err) {
  xb_item args[3];
  key_item(key, len, &args[0]);
  xb_set_int(&args[1], (int64_t)len);
  xb_set_logical(&args[2], last);
  return cursor(ctx, t, "ORDERSEEK", 3, args, recno, err);
}

static int obj_find(xb_ctx *ctx, xb_tag *t, const unsigned char *key, uint32_t recno, uint32_t *found, int32_t *err) {
  xb_item args[2];
  key_item(key, t->info.keyLen, &args[0]);
  xb_set_int(&args[1], recno);
  return cursor(ctx, t, "ORDERFIND", 2, args, found, err);
}

/* A bound as the driver's argument (dborder.ch's ORDER_BOUND_*), NIL for none. */
static void bound_item(xb_ctx *ctx, const xb_tag *t, const xb_index_bound *b, xb_item *out) {
  xb_set_nil(out);
  if (!b) return;
  xb_array *a = xb_array_alloc(ORDER_BOUND_SIZE);
  xb_set_array(out, a); /* rooted where the caller roots `out` */
  xb_item v;
  xb_set_nil(&v);
  xb_gc_root_push(ctx, &v);
  size_t len = b->whole ? t->info.keyLen : b->len;
  key_item(b->key, len, &v);
  xb_array_put(a, ORDER_BOUND_KEY - 1, &v);
  xb_set_int(&v, (int64_t)len);
  xb_array_put(a, ORDER_BOUND_LEN - 1, &v);
  xb_set_int(&v, b->recno);
  xb_array_put(a, ORDER_BOUND_RECNO - 1, &v);
  xb_set_logical(&v, b->whole);
  xb_array_put(a, ORDER_BOUND_WHOLE - 1, &v);
  xb_set_logical(&v, b->past);
  xb_array_put(a, ORDER_BOUND_PAST - 1, &v);
  xb_gc_root_pop(ctx, 1);
}

/* A count's answer (dborder.ch's ORDER_COUNT_*): 1, -1 for an answer of another shape. */
static int take_count(xb_tag *t, const xb_item *r, int *marked, void *out) {
  XB_UNUSED(t);
  const xb_item *value = r;
  *marked = 0;
  if (r->type == XB_T_ARRAY) {
    const xb_array *pair = r->v.p;
    if (pair->len != ORDER_COUNT_MARKED || xb_array_items(pair)[ORDER_COUNT_MARKED - 1].type != XB_T_LOGICAL)
      return -1;
    value = &xb_array_items(pair)[ORDER_COUNT_VALUE - 1];
    *marked = is_true(&xb_array_items(pair)[ORDER_COUNT_MARKED - 1]);
  }
  if (!xb_is_number(value)) return -1;
  int64_t got = xb_num_to_i64(value);
  *(uint64_t *)out = got > 0 ? (uint64_t)got : 0;
  return 1;
}

/* A count the driver gives for `message`: 1, 0 after an error (raised). */
static int counted(xb_ctx *ctx, xb_tag *t, const char *message, uint32_t argc, xb_item *args, uint64_t *n,
                   int32_t *err) {
  *n = 0;
  return settled(ctx, t, message, argc, args, err, take_count, n) > 0;
}

static int obj_count(xb_ctx *ctx, xb_tag *t, const xb_index_bound *lo, const xb_index_bound *hi, uint64_t *n,
                     int32_t *err) {
  xb_item args[2];
  xb_set_nil(&args[0]);
  xb_set_nil(&args[1]);
  xb_gc_root_push(ctx, &args[0]);
  xb_gc_root_push(ctx, &args[1]);
  bound_item(ctx, t, lo, &args[0]);
  bound_item(ctx, t, hi, &args[1]);
  int ok = counted(ctx, t, "ORDERCOUNT", 2, args, n, err);
  xb_gc_root_pop(ctx, 2);
  return ok;
}

static int obj_count_before(xb_ctx *ctx, xb_tag *t, const xb_index_bound *lo, uint64_t *n, int32_t *err) {
  xb_item args[3];
  for (int i = 0; i < 3; ++i) xb_set_nil(&args[i]);
  for (int i = 0; i < 3; ++i) xb_gc_root_push(ctx, &args[i]);
  bound_item(ctx, t, lo, &args[0]);
  entry_items(t, &args[1], &args[2]);
  int ok = counted(ctx, t, "ORDERCOUNTBEFORE", 3, args, n, err);
  xb_gc_root_pop(ctx, 3);
  return ok;
}

static int obj_select(xb_ctx *ctx, xb_tag *t, const xb_index_bound *lo, uint64_t k, uint32_t *recno, int32_t *err) {
  xb_item args[2];
  xb_set_nil(&args[0]);
  xb_gc_root_push(ctx, &args[0]);
  bound_item(ctx, t, lo, &args[0]);
  xb_set_int(&args[1], (int64_t)k);
  int r = cursor(ctx, t, "ORDERSELECT", 2, args, recno, err);
  xb_gc_root_pop(ctx, 1);
  return r;
}

static const unsigned char *obj_key(xb_tag *t) { return t->on ? t->key : NULL; }
static int obj_at(const xb_tag *t, uint32_t recno) { return t->on && t->recno == recno; }

/* A record's entry changes (the work area says so before the order is read again): OrderKey( nHandle, nRecno, cKey )
 * makes the order see it, its new key cKey (NIL: none, a record its FOR leaves out). */
static int obj_replace(xb_ctx *ctx, xb_tag *t, const unsigned char *old, const unsigned char *key, uint32_t recno,
                       int32_t *err) {
  XB_UNUSED(old);
  t->on = 0;
  *err = 0;
  xb_item args[2];
  xb_set_int(&args[0], recno);
  xb_set_nil(&args[1]);
  xb_gc_root_push(ctx, &args[1]);
  if (key) key_item(key, t->info.keyLen, &args[1]);
  int ok = tag_send(ctx, t, "ORDERKEY", 2, args, NULL);
  xb_gc_root_pop(ctx, 1);
  if (!ok) *err = XB_INDEX_RAISED;
  return ok;
}

static xb_bag *bag_new(xb_area *a, const char *path) {
  xb_bag *b = calloc(1, sizeof *b);
  if (!b) xb_gc_fatal("out of memory");
  b->area = a;
  b->name = xb_text_dup(bag_name(path), strlen(bag_name(path)));
  return b;
}

/* The bag's memory freed, with its orders'. */
static void obj_close_bag(xb_bag *b) {
  for (uint32_t i = 0; i < b->ntags; ++i) free(b->tags[i]);
  for (uint32_t i = 0; i < b->nretired; ++i) free(b->retired[i]);
  free(b->tags);
  free(b->retired);
  free(b->name);
  free(b);
}

/* An order out of the bag's list, kept until the bag closes. */
static void tag_retire(xb_bag *b, xb_tag *t) {
  xb_tag **grown = realloc(b->retired, (b->nretired + 1) * sizeof *grown);
  if (!grown) xb_gc_fatal("out of memory");
  b->retired = grown;
  b->retired[b->nretired++] = t;
}

/* An order of the bag: one of its name made again in its place (the same memory, which the work area's order names),
 * else after the others, in the memory of a retired one of the name if there is one (the retired ones stay as many as
 * the names the bag had). */
static xb_tag *tag_add(xb_bag *b, int64_t handle, const xb_index_info *info, const char *name) {
  xb_tag *t = NULL;
  for (uint32_t i = 0; !t && i < b->ntags; ++i)
    if (strcmp(b->tags[i]->name, name) == 0) t = b->tags[i];
  for (uint32_t i = 0; !t && i < b->nretired; ++i)
    if (strcmp(b->retired[i]->name, name) == 0) {
      t = b->retired[i];
      b->retired[i] = b->retired[--b->nretired];
    }
  int listed = 0;
  for (uint32_t i = 0; t && i < b->ntags; ++i) listed |= b->tags[i] == t;
  if (!t) {
    t = calloc(1, sizeof *t);
    if (!t) xb_gc_fatal("out of memory");
  }
  if (!listed) {
    xb_tag **grown = realloc(b->tags, (b->ntags + 1) * sizeof *grown);
    if (!grown) xb_gc_fatal("out of memory");
    b->tags = grown;
    b->tags[b->ntags++] = t;
  }
  memset(t, 0, sizeof *t);
  t->bag = b;
  t->handle = handle;
  t->info = *info;
  snprintf(t->name, sizeof t->name, "%s", name);
  return t;
}

/* A text of the driver's into `out` (`max` bytes and the NUL), "" for another value. */
static void text_into(const xb_item *v, char *out, size_t max) {
  size_t len = v->type == XB_T_STRING ? v->v.s->len : 0;
  if (len > max) len = max;
  if (len) memcpy(out, xb_str_data(v->v.s), len);
  out[len] = '\0';
}

/* An order of OrderBag()'s answer (dborder.ch's ORDER_*) added to the bag: 0 for an array that is none. */
static int tag_from(xb_bag *b, const xb_item *it) {
  const xb_array *d = it->type == XB_T_ARRAY ? it->v.p : NULL;
  if (!d || d->len != ORDER_SIZE) return 0;
  const xb_item *f = xb_array_items(d);
  int64_t len = xb_is_number(&f[ORDER_KEYLEN - 1]) ? xb_num_to_i64(&f[ORDER_KEYLEN - 1]) : 0;
  int64_t dec = xb_is_number(&f[ORDER_KEYDEC - 1]) ? xb_num_to_i64(&f[ORDER_KEYDEC - 1]) : -1;
  if (!xb_is_number(&f[ORDER_HANDLE - 1]) || f[ORDER_TAG - 1].type != XB_T_STRING || len <= 0 ||
      len > XB_INDEX_KEY_MAX || dec < 0 || dec > len)
    return 0;
  xb_index_info info;
  memset(&info, 0, sizeof info);
  char name[XB_INDEX_NAME_MAX + 1];
  text_into(&f[ORDER_TAG - 1], name, XB_INDEX_NAME_MAX);
  text_into(&f[ORDER_KEY - 1], info.key, XB_INDEX_KEY_MAX);
  text_into(&f[ORDER_FOR - 1], info.cond, XB_INDEX_KEY_MAX);
  info.unique = is_true(&f[ORDER_UNIQUE - 1]);
  info.descend = is_true(&f[ORDER_DESCEND - 1]);
  info.keyLen = (uint32_t)len;
  info.keyDec = (uint32_t)dec;
  tag_add(b, xb_num_to_i64(&f[ORDER_HANDLE - 1]), &info, name);
  return 1;
}

/* The bag of `path`: the driver's orders of that name (OrderBag( cBag ), each tag_from()'s; NIL when it has none of
 * the name: the file-not-found of an order file). */
static int obj_open(xb_ctx *ctx, xb_area *a, const char *path, int readonly, int exclusive,
                    const struct xb_ifile_locks *locks, xb_bag **out, int32_t *err) {
  XB_UNUSED(readonly);
  XB_UNUSED(exclusive);
  XB_UNUSED(locks);
  *err = 0;
  xb_bag *b = bag_new(a, path);
  xb_item arg, r;
  xb_set_nil(&arg);
  xb_set_nil(&r);
  xb_gc_root_push(ctx, &arg);
  xb_gc_root_push(ctx, &r);
  set_text(&arg, b->name, strlen(b->name));
  int ok = xb_obj_table_send(ctx, a, "ORDERBAG", &r, 1, &arg) && !a->closed;
  if (ok && r.type == XB_T_NIL) {
    *err = XB_FERR_NOT_FOUND;
    ok = 0;
  } else if (ok) {
    const xb_array *list = r.type == XB_T_ARRAY ? r.v.p : NULL;
    for (size_t i = 0; ok && list && i < list->len; ++i) ok = tag_from(b, &xb_array_items(list)[i]);
    if (!list || !ok) {
      bad_answer(ctx, b);
      ok = 0;
    }
  }
  xb_gc_root_pop(ctx, 2);
  if (!ok) {
    if (*err != XB_FERR_NOT_FOUND) *err = XB_INDEX_RAISED;
    obj_close_bag(b);
    return 0;
  }
  *out = b;
  return 1;
}

static uint32_t obj_tag_count(const xb_bag *b) { return b->ntags; }

static xb_tag *obj_tag_at(xb_bag *b, uint32_t i, xb_index_info *info, const char **name) {
  xb_tag *t = b->tags[i];
  *info = t->info;
  *name = t->name;
  return t;
}

/* Makes order `name` of the bag (OrderCreate( cBag, cTag, cKey, cFor, lUnique, lDescending, lFresh, cKeys, aRecnos,
 * nKeyLen, nKeyDec, lWhole ): its nHandle): its keys those given (cKeys: each one's bytes in hexadecimal, one after
 * the other, of the records aRecnos), lWhole when every record was offered to the build (no scope stopped it). */
static int obj_build(xb_ctx *ctx, xb_area *a, xb_bag **bag, const char *path, const char *name, int fresh,
                     const xb_index_info *info, const unsigned char *keys, const uint32_t *recnos, uint32_t count,
                     uint32_t records, int readonly, int exclusive, const struct xb_ifile_locks *locks, xb_tag **tag,
                     int32_t *err) {
  XB_UNUSED(records);
  XB_UNUSED(readonly);
  XB_UNUSED(exclusive);
  XB_UNUSED(locks);
  *err = 0;
  xb_bag *b = *bag ? *bag : bag_new(a, path);
  size_t len = info->keyLen;
  enum { NARGS = 12 };
  xb_item args[NARGS], r;
  for (int i = 0; i < NARGS; ++i) xb_set_nil(&args[i]);
  xb_set_nil(&r);
  for (int i = 0; i < NARGS; ++i) xb_gc_root_push(ctx, &args[i]);
  xb_gc_root_push(ctx, &r);
  set_text(&args[0], b->name, strlen(b->name));
  set_text(&args[1], name, strlen(name));
  set_text(&args[2], info->key, strlen(info->key));
  set_text(&args[3], info->cond, strlen(info->cond));
  xb_set_logical(&args[4], info->unique);
  xb_set_logical(&args[5], info->descend);
  xb_set_logical(&args[6], fresh);
  char *hex = malloc(2 * len * count + 1);
  if (!hex) xb_gc_fatal("out of memory");
  hex_into(keys, len * count, hex);
  set_text(&args[7], hex, 2 * len * count);
  free(hex);
  xb_array *list = xb_array_alloc(count);
  xb_set_array(&args[8], list);
  for (uint32_t i = 0; i < count; ++i) xb_set_int(&xb_array_items(list)[i], recnos[i]);
  xb_set_int(&args[9], (int64_t)len);
  xb_set_int(&args[10], (int64_t)info->keyDec);
  xb_set_logical(&args[11], info->whole);
  int sent = xb_obj_table_send(ctx, a, "ORDERCREATE", &r, NARGS, args) && !a->closed;
  int ok = sent && xb_is_number(&r);
  if (sent && !ok) bad_answer(ctx, b);
  if (!ok) *err = XB_INDEX_RAISED;
  if (ok && fresh) { /* the bag made anew: its other orders went */
    for (uint32_t i = 0; i < b->ntags; ++i) tag_retire(b, b->tags[i]);
    b->ntags = 0;
  }
  if (ok) *tag = tag_add(b, xb_num_to_i64(&r), info, name);
  xb_gc_root_pop(ctx, NARGS + 1);
  if (!*bag && ok) *bag = b;
  if (!*bag && !ok) obj_close_bag(b);
  return ok;
}

static int obj_remove(xb_ctx *ctx, xb_bag *b, xb_tag *t, int32_t *err) {
  *err = 0;
  if (!tag_send(ctx, t, "ORDERREMOVE", 0, NULL, NULL)) {
    *err = XB_INDEX_RAISED;
    return 0;
  }
  for (uint32_t i = 0; i < b->ntags; ++i)
    if (b->tags[i] == t) {
      memmove(&b->tags[i], &b->tags[i + 1], (b->ntags - i - 1) * sizeof *b->tags);
      --b->ntags;
      break;
    }
  free(t);
  return 1;
}

static void obj_set_type(xb_tag *t, char type) { t->info.type = type; }

/* The driver keeps its orders' state: holding, writing and syncing a bag are nothing here. */
static int obj_hold(xb_ctx *ctx, xb_bag *b, int write, int32_t *err) {
  XB_UNUSED(ctx);
  XB_UNUSED(b);
  XB_UNUSED(write);
  *err = 0;
  return 1;
}
static int obj_bag_nothing(xb_ctx *ctx, xb_bag *b, int32_t *err) {
  XB_UNUSED(ctx);
  XB_UNUSED(b);
  *err = 0;
  return 1;
}

static int obj_close(xb_ctx *ctx, xb_bag *b, int32_t *err) {
  XB_UNUSED(ctx);
  obj_close_bag(b);
  *err = 0;
  return 1;
}

/* OrderMarked( nHandle ): the records whose entries others changed, { nRecno, ... } (NIL: none). */
static int obj_marked(xb_ctx *ctx, xb_tag *t, uint32_t **recnos, uint32_t *n, int32_t *err) {
  *err = 0;
  *recnos = NULL;
  *n = 0;
  xb_area *a = t->bag->area;
  xb_item r;
  xb_set_nil(&r);
  xb_gc_root_push(ctx, &r);
  int sent = tag_send(ctx, t, "ORDERMARKED", 0, NULL, &r);
  const xb_array *list = sent && r.type == XB_T_ARRAY ? r.v.p : NULL;
  int ok = sent && (list || r.type == XB_T_NIL);
  if (ok && list && list->len) {
    uint32_t *out = malloc(list->len * sizeof *out);
    if (!out) xb_gc_fatal("out of memory");
    for (size_t i = 0; ok && i < list->len; ++i) {
      const xb_item *it = &xb_array_items(list)[i];
      int64_t recno = xb_is_number(it) ? xb_num_to_i64(it) : 0;
      ok = recno >= 1 && recno <= UINT32_MAX - 1;
      out[i] = (uint32_t)recno;
    }
    if (ok) {
      *recnos = out;
      *n = (uint32_t)list->len;
    } else {
      free(out);
    }
  }
  if (sent && !ok) bad_answer(ctx, t->bag); /* sent: the area is open, the tag there */
  xb_gc_root_pop(ctx, 1);
  return ok && !a->closed;
}

static xb_file obj_handle(const xb_bag *b) {
  XB_UNUSED(b);
  return -1;
}

const xb_index_format xb_index_object = {
    .ext = "",
    .lockScheme = 1, /* Clipper's, as NTX's: its orders take no file locks, the area needs one */
    .tagged = 1,
    .keyMax = XB_INDEX_KEY_MAX,
    .tiesByRecord = 1,
    .custom = 0,
    .noFiles = 1,
    .key_shape = xb_index_double_key_shape,
    .value_key = xb_index_double_value_key,
    .key_value = xb_index_double_key_value,
    .compare = xb_index_bytes_compare,
    .stored_descending = xb_index_stored_ascending,
    .open = obj_open,
    .tag_count = obj_tag_count,
    .tag_at = obj_tag_at,
    .build = obj_build,
    .remove = obj_remove,
    .set_custom = NULL,
    .set_type = obj_set_type,
    .hold = obj_hold,
    .let_go = obj_bag_nothing,
    .flush = obj_bag_nothing,
    .sync = obj_bag_nothing,
    .close = obj_close,
    .handle = obj_handle,
    .first = obj_first,
    .last = obj_last,
    .next = obj_next,
    .prev = obj_prev,
    .seek = obj_seek,
    .find = obj_find,
    .count = obj_count,
    .count_before = obj_count_before,
    .select = obj_select,
    .key = obj_key,
    .at = obj_at,
    .replace = obj_replace,
    .marked = obj_marked,
};

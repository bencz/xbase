/* Orders of a work area (rdd/order.h): keys made, kept up to date and searched in the order's file (rdd/index.h). */
#include "rdd/order.h"

#include "core/file.h"
#include "core/numeric.h"
#include "core/text.h"
#include "rdd/ifile.h"
#include "rdd/six.h"

#include <stdlib.h>
#include <string.h>

/* The locks of the area's order files, its lock scheme's (rdd.h), in `*l`. */
static const xb_ifile_locks *scheme_locks(const xb_area *a, xb_ifile_locks *l) {
  xb_lock_scheme_index(a->scheme, l);
  return l;
}

static char type_of(const xb_item *v) {
  switch (v->type) {
  case XB_T_STRING: return 'C';
  case XB_T_INT:
  case XB_T_UINT:
  case XB_T_DOUBLE: return 'N';
  case XB_T_DATE: return 'D';
  case XB_T_LOGICAL: return 'L';
  default: return 0;
  }
}

/* The type of an order's key of value `v`: 0 for a value no key of its format has (NDX and MDX keep no logical). */
static char key_type(const xb_order *o, const xb_item *v) {
  char t = type_of(v);
  return t && o->format->types && !strchr(o->format->types, t) ? 0 : t;
}

int xb_order_value_key(const xb_order *o, const xb_item *v, unsigned char *out, size_t *used) {
  return o->format->value_key(&o->info, v, out, used);
}

/* A key of a type order `o` cannot have, its format's subcode. */
static void key_type_error(xb_ctx *ctx, xb_area *a, const xb_order *o) {
  int32_t subcode = o->format->typeError ? o->format->typeError : 1026;
  xb_error_of(ctx, a->rdd->name, EG_DATATYPE, subcode, "", NULL, 0, 0, 0, NULL, 0, NULL);
}

/* xb_area_eval of a key, condition or scope block: while it runs, the area's orders may not change (`keying`;
 * ordcmd.c refuses it). */
static int eval_in(xb_ctx *ctx, xb_area *a, const xb_item *block, xb_item *r) {
  ++a->keying;
  int ok = xb_area_eval(ctx, a, block, r);
  --a->keying;
  return ok;
}

/* The key of the current record: 1 with it in `out` and in `*in` whether the record has an entry (the condition's),
 * 0 after an error (raised), or when the evaluation closed the area. */
static int record_key(xb_ctx *ctx, xb_area *a, xb_order *o, unsigned char *out, int *in) {
  if (o->field >= 0) { /* a character field's bytes */
    if (!xb_area_load(ctx, a) || a->closed) return 0;
    memcpy(out, a->rdd->field_bytes(ctx, a, (uint32_t)o->field), o->info.keyLen);
    *in = 1;
    if (o->cond.type != XB_T_BLOCK) return 1;
  }
  xb_item r;
  xb_set_nil(&r);
  xb_gc_root_push(ctx, &r);
  int ok = 1, met = 1;
  if (o->cond.type == XB_T_BLOCK) {
    ok = eval_in(ctx, a, &o->cond, &r) && !a->closed; /* closed: `o` and `in` may be gone */
    met = ok && r.type == XB_T_LOGICAL && r.v.l;
  }
  if (ok && o->field < 0) {
    ok = eval_in(ctx, a, &o->key, &r) && !a->closed;
    size_t used;
    if (ok && !xb_order_value_key(o, &r, out, &used)) {
      key_type_error(ctx, a, o);
      ok = 0;
    }
  }
  xb_gc_root_pop(ctx, 1);
  if (ok) *in = met;
  return ok;
}

static void order_error(xb_ctx *ctx, xb_area *a, const xb_order *o, int32_t gencode, int32_t subcode, int32_t err) {
  if (a->closed || xb_pending(ctx) || err == XB_INDEX_RAISED) return; /* closed: `o` may be gone */
  xb_error_of(ctx, a->rdd->name, gencode, subcode, "", o->bag->path, err, 0, 0, NULL, 0, NULL);
}

/* An order's name from `len` bytes of text: upper case, its first XB_INDEX_NAME_MAX characters, without trailing
 * blanks (malloc'ed). */
static size_t name_into(const char *text, size_t len, char out[XB_INDEX_NAME_MAX + 1]) {
  if (len > XB_INDEX_NAME_MAX) len = XB_INDEX_NAME_MAX;
  while (len && text[len - 1] == ' ') --len;
  for (size_t i = 0; i < len; ++i) out[i] = xb_ascii_upper(text[i]);
  out[len] = '\0';
  return len;
}

static char *order_name(const char *text, size_t len) {
  char n[XB_INDEX_NAME_MAX + 1];
  size_t got = name_into(text, len, n);
  char *copy = malloc(got + 1);
  if (!copy) xb_gc_fatal("out of memory");
  memcpy(copy, n, got + 1);
  return copy;
}

uint32_t xb_area_order_named(const xb_area *a, const char *name, size_t len, const xb_order_bag *bag) {
  char n[XB_INDEX_NAME_MAX + 1];
  name_into(name, len, n);
  for (uint32_t i = 0; i < a->norders; ++i)
    if (strcmp(a->orders[i]->name, n) == 0 && (!bag || a->orders[i]->bag == bag)) return i + 1;
  return 0;
}

/* The name of a file's order: the file's name without directories and extension. */
static char *file_order_name(const char *path) {
  size_t start, ext;
  xb_file_name_parts(path, strlen(path), &start, &ext);
  return order_name(path + start, ext - start);
}

void xb_db_block_of(xb_ctx *ctx, const char *text, size_t n, xb_item *r) {
  char *src = malloc(n + 8);
  if (!src) xb_gc_fatal("out of memory");
  memcpy(src, "{|| ", 4);
  memcpy(src + 4, text, n);
  memcpy(src + 4 + n, " }", 3);
  xb_item t;
  xb_set_str(&t, xb_str_new(src, n + 6));
  free(src);
  xb_gc_root_push(ctx, &t);
  xb_macro_get(ctx, r, &t);
  xb_gc_root_pop(ctx, 1);
  if (r->type != XB_T_BLOCK) xb_set_nil(r);
}

/* The field a key expression is when it is a character field's name alone (-1 otherwise). */
static int64_t key_field(xb_area *a, const char *text, uint32_t keyLen) {
  size_t start = 0, end = strlen(text);
  while (start < end && text[start] == ' ') ++start;
  while (end > start && text[end - 1] == ' ') --end;
  for (size_t i = start; i < end; ++i) {
    char c = xb_ascii_upper(text[i]);
    if (!((c >= 'A' && c <= 'Z') || c == '_' || (i > start && c >= '0' && c <= '9'))) return -1;
  }
  int64_t k = end > start ? xb_area_field_index(a, text + start, end - start) : -1;
  if (k < 0 || a->fields[k].type != 'C' || a->fields[k].len != keyLen) return -1;
  return k;
}

/* An order of bag `bag` (counted there already), named `name` (order_name(), which it keeps). */
static xb_order *order_new(xb_order_bag *bag, char *name) {
  xb_order *o = calloc(1, sizeof *o);
  if (!o) xb_gc_fatal("out of memory");
  o->bag = bag;
  o->format = bag->format;
  o->name = name;
  xb_set_nil(&o->key);
  xb_set_nil(&o->cond);
  o->field = -1;
  return o;
}

static int bag_release(xb_ctx *ctx, xb_order_bag *b, int32_t *err);

/* Frees the order and gives up its place in its bag. 0 after the bag's close error (in `err`). */
static int order_free(xb_ctx *ctx, xb_order *o, int32_t *err) {
  int ok = bag_release(ctx, o->bag, err);
  free(o->name);
  free(o);
  return ok;
}

/* The key entries a build collects: keyLen bytes each, the record numbers beside them. */
typedef struct collected {
  unsigned char *keys;
  uint32_t *recnos;
  uint32_t n, cap;
} collected;

/* A sort entry: the key's first 8 bytes as a number (in the order's order), its place in the collection. */
typedef struct sorting {
  uint64_t prefix;
  uint32_t at;
} sorting;

/* What a sort compares: the collection, the order's format and its stored order. */
typedef struct sorting_by {
  const collected *c;
  const xb_index_format *format;
  const xb_index_info *info; /* descend: as the file stores entries */
} sorting_by;

/* Whether entry a comes before entry b: by key, then by record number or, as NTX does, in the order collected (a
 * build that walks another order keeps its order among equal keys, and UNIQUE its first). */
static int sorts_before(const sorting *a, const sorting *b, const sorting_by *by) {
  if (a->prefix != b->prefix) return a->prefix < b->prefix;
  uint32_t len = by->info->keyLen;
  const collected *c = by->c;
  if (len > 8) { /* the whole keys, through the format (MDX's numbers compare by value, not by their bytes) */
    int d = by->format->compare(by->info, c->keys + (size_t)a->at * len, c->keys + (size_t)b->at * len, len);
    if (d) return d < 0;
  }
  return by->format->tiesByRecord ? c->recnos[a->at] < c->recnos[b->at] : a->at < b->at;
}

#define SORT_RUN 16 /* entries sorted by insertion before the merges */

/* Sorts the entries: runs by insertion, then merges of runs twice as long each pass. */
static void sort_entries(sorting *v, uint32_t n, const sorting_by *by) {
  for (uint32_t lo = 0; lo < n; lo += SORT_RUN) {
    uint32_t hi = lo + SORT_RUN < n ? lo + SORT_RUN : n;
    for (uint32_t i = lo + 1; i < hi; ++i) {
      sorting e = v[i];
      uint32_t j = i;
      for (; j > lo && sorts_before(&e, &v[j - 1], by); --j) v[j] = v[j - 1];
      v[j] = e;
    }
  }
  if (n <= SORT_RUN) return;
  sorting *tmp = malloc((size_t)n * sizeof *tmp), *src = v, *dst = tmp;
  if (!tmp) xb_gc_fatal("out of memory");
  for (uint32_t width = SORT_RUN; width < n; width *= 2) {
    for (uint32_t lo = 0; lo < n; lo += 2 * width) {
      uint32_t mid = lo + width < n ? lo + width : n, hi = lo + 2 * width < n ? lo + 2 * width : n;
      uint32_t i = lo, j = mid, k = lo;
      while (i < mid && j < hi) dst[k++] = sorts_before(&src[j], &src[i], by) ? src[j++] : src[i++];
      while (i < mid) dst[k++] = src[i++];
      while (j < hi) dst[k++] = src[j++];
    }
    sorting *t = src;
    src = dst;
    dst = t;
    if (width > UINT32_MAX / 2) break;
  }
  if (src != v) memcpy(v, src, (size_t)n * sizeof *v);
  free(tmp);
}

/* Writes the collected entries, sorted as the file stores them (unique: the first of equal keys), as the order's tag
 * (`fresh`: in a file made anew): 1, 0 after a failure of the file (in `err`), -1 when no memory holds the sort. */
static int write_sorted(xb_ctx *ctx, xb_area *a, xb_order *o, collected *c, int fresh, int32_t *err) {
  xb_index_info stored = o->info;
  stored.descend = o->format->stored_descending(&o->info);
  const xb_index_info *info = &stored;
  sorting_by by = {c, o->format, info};
  uint32_t len = info->keyLen;
  sorting *order = malloc((size_t)(c->n ? c->n : 1) * sizeof *order);
  unsigned char *keys = malloc((size_t)(c->n ? c->n : 1) * len);
  uint32_t *recnos = malloc((size_t)(c->n ? c->n : 1) * sizeof *recnos);
  if (!order || !keys || !recnos) {
    free(order);
    free(keys);
    free(recnos);
    return -1;
  }
  for (uint32_t i = 0; i < c->n; ++i) {
    const unsigned char *k = c->keys + (size_t)i * len;
    uint64_t p = 0;
    for (uint32_t j = 0; j < 8; ++j) p = p << 8 | (j < len ? k[j] : 0);
    order[i].prefix = info->descend ? ~p : p;
    order[i].at = i;
  }
  /* NDX takes the entries in the order collected: sorted only to find the first of equal keys */
  int inOrder = o->format->dbase3;
  if (!inOrder || info->unique) sort_entries(order, c->n, &by);
  uint32_t n = 0;
  for (uint32_t i = 0; i < c->n; ++i) {
    const unsigned char *k = c->keys + (size_t)order[i].at * len;
    if (info->unique && n > 0 && memcmp(keys + (size_t)(n - 1) * len, k, len) == 0) continue;
    memcpy(keys + (size_t)n * len, k, len);
    recnos[n] = c->recnos[order[i].at];
    order[n++].at = order[i].at;
  }
  if (inOrder && info->unique) { /* the entries kept, back in the order collected */
    unsigned char *kept = calloc(c->n ? c->n : 1, 1);
    if (!kept) {
      free(order);
      free(keys);
      free(recnos);
      return -1;
    }
    for (uint32_t i = 0; i < n; ++i) kept[order[i].at] = 1;
    n = 0;
    for (uint32_t at = 0; at < c->n; ++at) {
      if (!kept[at]) continue;
      memcpy(keys + (size_t)n * len, c->keys + (size_t)at * len, len);
      recnos[n++] = c->recnos[at];
    }
    free(kept);
  }
  xb_ifile_locks locks;
  int ok = o->format->build(ctx, a, &o->bag->bag, o->bag->path, o->name, fresh, &o->info, keys, recnos, n,
                            a->rdd->lastrec(ctx, a, XB_LASTREC_FRESH), a->readonly, !a->shared, scheme_locks(a, &locks),
                            &o->tag, err);
  free(order);
  free(keys);
  free(recnos);
  return ok;
}

/* The key's type and length from the current record's key (the blank record's when there is none), and whether it
 * is a character field's bytes. 0 after an error (raised). */
static int key_shape(xb_ctx *ctx, xb_area *a, xb_order *o) {
  xb_item v;
  xb_set_nil(&v);
  xb_gc_root_push(ctx, &v);
  int ok = eval_in(ctx, a, &o->key, &v) && !a->closed;
  o->info.type = ok ? key_type(o, &v) : 0;
  if (ok && !o->info.type) key_type_error(ctx, a, o);
  if (o->info.type) o->format->key_shape(&v, o->info.type, &o->info.keyLen, &o->info.keyDec);
  if (o->info.type == 'C' && o->info.keyLen > o->format->keyMax) o->info.keyLen = o->format->keyMax;
  xb_gc_root_pop(ctx, 1);
  if (!o->info.type) return 0;
  if (o->info.keyLen == 0 || o->info.keyLen > o->format->keyMax) {
    xb_error_of(ctx, a->rdd->name, EG_DATAWIDTH, 1021, "", o->bag->path, 0, 0, 0, NULL, 0, NULL);
    return 0;
  }
  o->field = key_field(a, o->info.key, o->info.keyLen);
  return 1;
}

/* Adds the current record's entry when it has one; 0 after an error (raised: Memory low when no memory holds the
 * entries, a size the table chose). */
static int collect_record(xb_ctx *ctx, xb_area *a, xb_order *o, collected *c) {
  unsigned char key[XB_INDEX_KEY_MAX];
  int in;
  if (!record_key(ctx, a, o, key, &in)) return 0;
  if (!in) return 1;
  if (!c->keys || c->n == c->cap) { /* room for lastrec entries at first, more when the blocks append records */
    uint32_t cap = c->cap;
    if (c->keys || !cap) cap = cap < 1024 ? 1024 : cap <= UINT32_MAX / 2 ? cap * 2 : UINT32_MAX;
    unsigned char *keys = NULL;
    uint32_t *recnos = NULL;
    /* the keys, sorted and not, and their records: within what an address reaches */
    if (c->n < cap && (uint64_t)cap * (2u * o->info.keyLen + sizeof(uint32_t) * 2 + sizeof(sorting)) <= SIZE_MAX) {
      keys = realloc(c->keys, (size_t)cap * o->info.keyLen);
      if (keys) c->keys = keys;
      recnos = realloc(c->recnos, (size_t)cap * sizeof *c->recnos);
      if (recnos) c->recnos = recnos;
    }
    if (!keys || !recnos) {
      xb_area_memory_error(ctx, "ORDCREATE");
      return 0;
    }
    c->cap = cap;
  }
  memcpy(c->keys + (size_t)c->n * o->info.keyLen, key, o->info.keyLen);
  c->recnos[c->n++] = a->recno;
  a->keysIncluded = c->n;
  return 1;
}

/* Whether a WHILE or EVAL block lets the build go on: a logical true. -1 after an error (raised). */
static int block_true(xb_ctx *ctx, xb_area *a, const xb_item *block) {
  xb_item r;
  xb_set_nil(&r);
  xb_gc_root_push(ctx, &r);
  int ok = eval_in(ctx, a, block, &r) && !a->closed;
  xb_gc_root_pop(ctx, 1);
  return ok ? r.type == XB_T_LOGICAL && r.v.l : -1;
}

/* A record number from a number argument: 0 (no record) outside 1 .. 2^32-1. */
/* The records of a new order, as ordCondSet() asked (xb_order_conditions): RECORD the one record; NEXT, REST and
 * WHILE from the start record (the current one by default); USECURRENT from the controlling order's first record in
 * its scope; else every record in the record order. Those that start somewhere walk the controlling order (the
 * record order without one). The walk is raw: the filter and SET DELETED do not apply. WHILE ends it at a record it
 * rejects; the EVAL block runs after the first record and then after every `every` more (not after NEXT's last one),
 * and ends the build, keeping what it has, when it returns anything but true. Records the blocks append are not
 * taken; in record order, the blocks moving the record do not change which records are taken. 0 after an error
 * (raised). */
static int collect(xb_ctx *ctx, xb_area *a, xb_order *o, const xb_order_conditions *cond, collected *c) {
  uint32_t last = c->cap = a->rdd->lastrec(ctx, a, XB_LASTREC_FRESH);
  int hasWhile = cond->whileBlock.type == XB_T_BLOCK;
  int walk = cond->record > 0 || cond->next > 0 || cond->rest || hasWhile || cond->current;
  int64_t next = cond->record > 0 ? 1 : cond->next > 0 ? cond->next : 0;
  int ok;
  if (cond->record > 0) ok = xb_area_goto(ctx, a, xb_recno_of(cond->record));
  else if (cond->next > 0 || cond->rest || hasWhile)
    ok = cond->start <= 0 || xb_area_goto(ctx, a, xb_recno_of(cond->start));
  else if (cond->current) ok = xb_area_edge_raw(ctx, a, 1) >= 0;
  else ok = xb_area_goto(ctx, a, 1); /* the blank record when there is none: it gives the key's type */
  if (!ok || a->closed || (!o->info.type && !key_shape(ctx, a, o))) return 0; /* a rebuild keeps the file's shape */
  if (o->info.custom && cond->custom) return 1; /* a custom order is made empty (REINDEX fills it as any other) */
  uint32_t taken = 1; /* in record order, the records go on from the last taken, wherever the blocks move */
  for (int64_t step = cond->every; !a->eof;) {
    if (a->recno > last) { /* appended by the blocks while the build ran: not taken */
      if (!walk) break;
      if (xb_area_step_raw(ctx, a, 1) < 0 || a->closed) return 0;
      continue;
    }
    if (hasWhile) {
      int go = block_true(ctx, a, &cond->whileBlock);
      if (go <= 0) return go == 0;
    }
    if (!collect_record(ctx, a, o, c)) return 0;
    if (next > 0 && --next == 0) break;
    if (cond->evalBlock.type == XB_T_BLOCK) {
      if (step >= cond->every) {
        step = 0;
        int go = block_true(ctx, a, &cond->evalBlock);
        if (go <= 0) return go == 0;
      }
      ++step;
    }
    ok = walk ? xb_area_step_raw(ctx, a, 1) >= 0 : xb_area_goto(ctx, a, ++taken);
    if (!ok || a->closed) return 0;
  }
  o->info.whole = !walk && a->eof; /* every record offered: no scope, no stop, none appended meanwhile */
  return 1;
}

/* The bag's identity, as its file is now (made anew by a build, it may be another one). */
static void bag_identify(xb_order_bag *b) {
  int32_t err = 0;
  b->known = !b->format->noFiles && xb_platform_path_id(b->path, &b->id, &err);
}

/* Builds the order's file from the records `cond` selects (collect()). */
static int build(xb_ctx *ctx, xb_area *a, xb_order *o, const xb_order_conditions *cond, int fresh) {
  collected c = {NULL, NULL, 0, 0};
  o->info.partial = cond->whileBlock.type == XB_T_BLOCK || cond->next > 0 || cond->record > 0 || cond->rest ||
                    cond->current;
  o->info.whole = 0;
  o->chill = 0;
  xb_area_pin(a);
  a->making = o;
  a->makingEvery = cond->every;
  int ok = collect(ctx, a, o, cond, &c) && !a->closed;
  a->keysIncluded = 0;
  a->making = NULL;
  int32_t err = 0;
  int written = ok ? write_sorted(ctx, a, o, &c, fresh, &err) : 1;
  if (written < 0) xb_area_memory_error(ctx, "ORDCREATE");
  else if (!written) order_error(ctx, a, o, EG_CREATE, 1004, err);
  else bag_identify(o->bag);
  ok = ok && written > 0;
  xb_area_unpin(a);
  free(c.keys);
  free(c.recnos);
  return ok;
}

void xb_bag_name_of(xb_bag_name *n, const char *path) {
  int32_t err = 0;
  n->path = path;
  n->known = xb_platform_path_id(path, &n->id, &err);
}

int xb_bag_is(const xb_order_bag *b, const xb_bag_name *n) {
  return strcmp(b->path, n->path) == 0 || (b->known && n->known && xb_file_id_same(&b->id, &n->id));
}

xb_order_bag *xb_area_bag_named(const xb_area *a, const xb_bag_name *n) {
  for (uint32_t i = 0; i < a->norders; ++i)
    if (xb_bag_is(a->orders[i]->bag, n)) return a->orders[i]->bag;
  return NULL;
}

/* Whether bag `b` is the table's production order file. */
static int production_bag(const xb_area *a, const xb_order_bag *b) {
  if (!a->production) return 0;
  xb_bag_name n;
  xb_bag_name_of(&n, a->production);
  return xb_bag_is(b, &n);
}

static xb_order_bag *bag_new(const xb_area *a, const char *path) {
  xb_order_bag *b = calloc(1, sizeof *b);
  if (!b) xb_gc_fatal("out of memory");
  b->path = malloc(strlen(path) + 1);
  if (!b->path) xb_gc_fatal("out of memory");
  strcpy(b->path, path);
  b->format = a->rdd->index;
  bag_identify(b);
  b->production = production_bag(a, b);
  return b;
}

/* Closes the bag's file, the holds of sx_ROXLock() let go first (what changed under them written). 0 after an error (in
 * `err`). */
static int bag_close(xb_ctx *ctx, xb_order_bag *b, int32_t *err) {
  int ok = 1;
  for (; b->bag && b->rox; --b->rox) ok = b->format->let_go(ctx, b->bag, err) && ok;
  int32_t closeErr = 0;
  if (b->bag && !b->format->close(ctx, b->bag, &closeErr) && ok) {
    *err = closeErr;
    ok = 0;
  }
  b->rox = 0;
  return ok;
}

/* One order less in the bag: the file closes with the last. 0 after a close error (in `err`). */
static int bag_release(xb_ctx *ctx, xb_order_bag *b, int32_t *err) {
  if (--b->orders) return 1;
  int ok = bag_close(ctx, b, err);
  free(b->path);
  free(b);
  return ok;
}

/* A bag no order took: its file closed (a failure to close is not the caller's to raise). */
static void bag_drop(xb_ctx *ctx, xb_order_bag *b) {
  int32_t ignored = 0;
  if (b->bag) b->format->close(ctx, b->bag, &ignored);
  free(b->path);
  free(b);
}

/* The key's type of an order of a file: its key's value on the current record; its key, condition and field. 0 after
 * the error (raised: Corruption detected when the key's type is none a key has). */
static int order_ready(xb_ctx *ctx, xb_area *a, xb_order *o) {
  xb_gc_root_push(ctx, &o->key);
  xb_gc_root_push(ctx, &o->cond);
  xb_db_block_of(ctx, o->info.key, strlen(o->info.key), &o->key);
  if (o->info.cond[0]) xb_db_block_of(ctx, o->info.cond, strlen(o->info.cond), &o->cond);
  xb_item v;
  xb_set_nil(&v);
  xb_gc_root_push(ctx, &v);
  int ok = o->key.type == XB_T_BLOCK && (!o->info.cond[0] || o->cond.type == XB_T_BLOCK) &&
           eval_in(ctx, a, &o->key, &v);
  o->info.type = ok ? key_type(o, &v) : 0;
  xb_gc_root_pop(ctx, 3);
  if (!o->info.type) {
    if (ok) xb_error_of(ctx, a->rdd->name, EG_CORRUPTION, 1012, "", o->bag->path, 0, 0, 0, NULL, 0, NULL);
    return 0;
  }
  o->format->set_type(o->tag, o->info.type);
  o->field = key_field(a, o->info.key, o->info.keyLen);
  return 1;
}

int xb_order_conditions_taken(xb_ctx *ctx, const xb_area *a) {
  const xb_order_conditions *c = &a->pending;
  if (!a->rdd->index->dbase3 || (c->cond.type != XB_T_BLOCK && c->whileBlock.type != XB_T_BLOCK && c->next <= 0 &&
                                 c->record <= 0 && !c->rest && !c->descend))
    return 1;
  xb_error_of(ctx, a->rdd->name, EG_UNSUPPORTED, 0, "", NULL, 0, 0, 0, NULL, 0, NULL);
  return 0;
}

xb_order *xb_order_create(xb_ctx *ctx, xb_area *a, const char *path, const char *name, int fresh,
                          const xb_str *keyText, const xb_item *keyBlock, int unique) {
  xb_bag_name named;
  xb_bag_name_of(&named, path);
  xb_order_bag *bag = xb_area_bag_named(a, &named);
  if (!bag) bag = bag_new(a, path);
  ++bag->orders;
  xb_order *o = order_new(bag, name ? order_name(name, strlen(name)) : file_order_name(path));
  size_t n = keyText->len < XB_INDEX_KEY_MAX ? keyText->len : XB_INDEX_KEY_MAX;
  memcpy(o->info.key, xb_str_data(keyText), n);
  o->info.unique = unique;
  o->info.production = bag->production;
  o->info.descend = a->pending.descend;
  o->info.custom = a->pending.custom && o->format->custom;
  if (a->pending.cond.type == XB_T_BLOCK) {
    o->cond = a->pending.cond;
    const xb_str *t = a->pending.condText.type == XB_T_STRING ? a->pending.condText.v.s : NULL;
    size_t m = t ? (t->len < XB_INDEX_KEY_MAX ? t->len : XB_INDEX_KEY_MAX) : 0;
    if (t) memcpy(o->info.cond, xb_str_data(t), m);
  }
  if (keyBlock && keyBlock->type == XB_T_BLOCK) o->key = *keyBlock;
  else xb_db_block_of(ctx, o->info.key, strlen(o->info.key), &o->key);
  xb_gc_root_push(ctx, &o->key);
  xb_gc_root_push(ctx, &o->cond);
  int ok = o->key.type == XB_T_BLOCK && build(ctx, a, o, &a->pending, fresh);
  xb_gc_root_pop(ctx, 2);
  if (!ok) {
    int32_t ignored;
    order_free(ctx, o, &ignored);
    return NULL;
  }
  return o;
}

/* xb_order_open(); `quiet`: a bag of no files that is missing is no error (none opens); `*opened` (when given) whether
 * the file opened. */
static uint32_t order_open(xb_ctx *ctx, xb_area *a, const char *path, int quiet, xb_order ***out, int *opened) {
  const xb_index_format *format = a->rdd->index;
  xb_bag *file = NULL;
  xb_ifile_locks locks;
  for (uint16_t tries = 1;; ++tries) {
    int32_t err = 0;
    if (format->open(ctx, a, path, a->readonly, !a->shared, scheme_locks(a, &locks), &file, &err)) {
      if (opened) *opened = 1;
      break;
    }
    if (a->closed || xb_pending(ctx) || err == XB_INDEX_RAISED ||
        (quiet && format->noFiles && err == XB_FERR_NOT_FOUND) ||
        xb_error_of(ctx, a->rdd->name, EG_OPEN, 1003, "", path, err, XB_ERR_RETRY | XB_ERR_DEFAULT, 0, NULL, tries,
                    NULL) != 2)
      return 0;
  }
  xb_order_bag *bag = bag_new(a, path);
  bag->bag = file;
  uint32_t n = format->tag_count(file), made = 0;
  if (!n) { /* a file of no order */
    bag_drop(ctx, bag);
    return 0;
  }
  xb_order **list = malloc((n ? n : 1) * sizeof *list);
  if (!list) xb_gc_fatal("out of memory");
  int ok = 1;
  for (uint32_t i = 0; ok && i < n && !a->closed; ++i) {
    const char *name;
    xb_index_info info;
    xb_tag *tag = format->tag_at(file, i, &info, &name);
    ++bag->orders;
    xb_order *o = order_new(bag, name ? order_name(name, strlen(name)) : file_order_name(path));
    o->tag = tag;
    o->info = info;
    list[made++] = o;
    xb_gc_root_push(ctx, &o->key); /* in no area's list yet, while the others' keys and builds run code */
    xb_gc_root_push(ctx, &o->cond);
    ok = order_ready(ctx, a, o);
  }
  xb_gc_root_pop(ctx, 2 * made);
  if (!ok || a->closed) { /* the last order freed closes the file; none made (the area closed meanwhile: an error
                            * handler of the opening did it), it is closed here */
    int32_t ignored;
    for (uint32_t i = 0; i < made; ++i) order_free(ctx, list[i], &ignored);
    if (!made) bag_drop(ctx, bag);
    free(list);
    return 0;
  }
  *out = list;
  return made;
}

uint32_t xb_order_open(xb_ctx *ctx, xb_area *a, const char *path, xb_order ***out) {
  return order_open(ctx, a, path, 0, out, NULL);
}

/* Builds an order again from the records: an untagged format's file made anew; a tagged one's file made anew with
 * its first order (`first`), the others added after it in their order. 0 (the order with no file) after the
 * error. */
static int rebuild(xb_ctx *ctx, xb_area *a, xb_order *o, const xb_order_conditions *cond, int first) {
  int32_t err = 0;
  if (o->format->tagged) return build(ctx, a, o, cond, first);
  int ok = bag_close(ctx, o->bag, &err);
  o->bag->bag = NULL;
  o->tag = NULL;
  if (!ok) order_error(ctx, a, o, EG_WRITE, 1011, err);
  return ok && build(ctx, a, o, cond, 1);
}

/* Closes the area's orders of bag `b` from position `from` (from 0) on (out of the list first: handlers may close the
 * area). */
static void close_bag_orders(xb_ctx *ctx, xb_area *a, xb_order_bag *b, uint32_t from) {
  xb_order **gone = malloc((a->norders ? a->norders : 1) * sizeof *gone);
  if (!gone) xb_gc_fatal("out of memory");
  uint32_t kept = 0, n = 0;
  for (uint32_t i = 0; i < a->norders; ++i) {
    if (i < from || a->orders[i]->bag != b) {
      if (a->order == i + 1) a->order = kept + 1;
      a->orders[kept++] = a->orders[i];
    } else {
      if (a->order == i + 1) a->order = 0;
      gone[n++] = a->orders[i];
    }
  }
  a->norders = kept;
  for (uint32_t i = 0; i < n; ++i) xb_order_close(ctx, a, gone[i]);
  free(gone);
}

int xb_area_orders_rebuild(xb_ctx *ctx, xb_area *a, const xb_item *evalBlock, int64_t every) {
  xb_order_conditions cond;
  xb_order_conditions_clear(&cond);
  if (evalBlock) cond.evalBlock = *evalBlock;
  cond.every = every;
  xb_gc_root_push(ctx, &cond.evalBlock);
  xb_area_pin(a);
  ++a->remaking;
  int ok = 1;
  for (uint32_t k = 0; k < a->norders && !a->closed; ++k) {
    /* While its file is made again the order is out of the area's list (blocks that run meanwhile see it closed),
     * its items rooted here. */
    xb_order *o = a->orders[k];
    int first = 1;
    for (uint32_t j = 0; j < k && first; ++j) first = a->orders[j]->bag != o->bag;
    uint32_t focus = a->order;
    memmove(&a->orders[k], &a->orders[k + 1], (a->norders - k - 1) * sizeof *a->orders);
    --a->norders;
    a->order = focus == k + 1 ? 0 : focus > k + 1 ? focus - 1 : focus;
    xb_gc_root_push(ctx, &o->key);
    xb_gc_root_push(ctx, &o->cond);
    xb_gc_root_push(ctx, &o->scope[0].value);
    xb_gc_root_push(ctx, &o->scope[1].value);
    int built = rebuild(ctx, a, o, &cond, first);
    xb_gc_root_pop(ctx, 4);
    if (!built || a->closed) { /* not made again: closed; the ones after it stay as they were but in its file */
      ok = built;
      if (o->format->tagged && !a->closed) close_bag_orders(ctx, a, o->bag, k); /* not made again: their tags went */
      xb_order_close(ctx, a, o);
      break;
    }
    memmove(&a->orders[k + 1], &a->orders[k], (a->norders - k) * sizeof *a->orders);
    a->orders[k] = o;
    ++a->norders;
    a->order = focus;
  }
  --a->remaking;
  ok = ok && !a->closed;
  xb_area_unpin(a);
  xb_gc_root_pop(ctx, 1);
  return ok;
}

int xb_order_close(xb_ctx *ctx, xb_area *a, xb_order *o) {
  int32_t err = 0;
  char *path = malloc(strlen(o->bag->path) + 1); /* for the error: the bag may go with the order */
  if (!path) xb_gc_fatal("out of memory");
  strcpy(path, o->bag->path);
  int ok = order_free(ctx, o, &err);
  if (!ok) xb_error_of(ctx, a->rdd->name, EG_WRITE, 1011, "", path, err, 0, 0, NULL, 0, NULL);
  free(path);
  return ok;
}

int xb_order_destroy(xb_ctx *ctx, xb_area *a, xb_order *o) {
  int32_t err = 0;
  xb_order_bag *b = o->bag;
  if (!o->format->remove(ctx, b->bag, o->tag, &err)) {
    if (a->closed) return 0; /* a format of no files ran code that closed it: `o` may be gone */
    order_error(ctx, a, o, EG_WRITE, 1011, err);
    xb_order_close(ctx, a, o);
    return 0;
  }
  int erase = !o->format->noFiles && (!o->format->tagged || !o->format->tag_count(b->bag));
  int production = b->production, erased;
  char *path = malloc(strlen(b->path) + 1);
  if (!path) xb_gc_fatal("out of memory");
  strcpy(path, b->path);
  int ok = xb_order_close(ctx, a, o);
  if (ok && erase) ok = xb_order_file_erase(ctx, a, path, production, &erased);
  free(path);
  return ok;
}

int xb_order_file_erase(xb_ctx *ctx, xb_area *a, const char *path, int production, int *erased) {
  int32_t err = 0;
  *erased = xb_platform_file_erase(path, &err); /* closed: a file another user still has open stays */
  if (production && !a->closed && !a->rdd->set_production(ctx, a, 0, &err)) {
    xb_area_error(ctx, a, EG_WRITE, 1011, "", err);
    return 0;
  }
  return 1;
}

int xb_area_orders_clear(xb_ctx *ctx, xb_area *a, const xb_order_bag *keep) {
  int ok = xb_area_cold(ctx, a);
  if (a->closed) return 0;
  xb_order **gone = malloc((a->norders ? a->norders : 1) * sizeof *gone);
  if (!gone) xb_gc_fatal("out of memory");
  uint32_t kept = 0, n = 0;
  for (uint32_t i = 0; i < a->norders; ++i) {
    xb_order *o = a->orders[i];
    if (o->bag->production || o->bag == keep) a->orders[kept++] = o;
    else gone[n++] = o;
  }
  a->norders = kept;
  a->order = 0;
  for (uint32_t i = 0; i < n; ++i) ok = xb_order_close(ctx, a, gone[i]) && ok; /* out of the list first: */
  free(gone);                                                                  /* handlers may close the area */
  return ok;
}

uint32_t xb_area_add_order(xb_area *a, xb_order *o) { return xb_area_add_order_at(a, o, UINT32_MAX); }

uint32_t xb_area_add_order_at(xb_area *a, xb_order *o, uint32_t rank) {
  uint32_t at = o->bag->production ? 0 : a->norders, seen = 0;
  for (uint32_t i = 0; i < a->norders; ++i) {
    if (a->orders[i]->bag != o->bag) continue;
    if (seen++ == rank) {
      at = i;
      break;
    }
    at = i + 1;
  }
  xb_order **grown = realloc(a->orders, (a->norders + 1) * sizeof *grown);
  if (!grown) xb_gc_fatal("out of memory");
  a->orders = grown;
  memmove(&a->orders[at + 1], &a->orders[at], (a->norders - at) * sizeof *a->orders);
  a->orders[at] = o;
  ++a->norders;
  if (a->order > at) ++a->order;
  return at + 1;
}

int xb_area_production_open(const xb_area *a) {
  for (uint32_t i = 0; i < a->norders; ++i)
    if (a->orders[i]->bag->production) return 1;
  return 0;
}

int xb_area_open_production(xb_ctx *ctx, xb_area *a) {
  xb_file_id id;
  int32_t err = 0;
  const xb_db_settings *db = &ctx->env->settings->db;
  int always = a->rdd->index && a->rdd->index->alwaysOpens;
  const xb_index_format *f = a->rdd->index;
  xb_dbf_facts facts;
  if (!a->production) return 1;
  int strict = db->strictStruct && xb_dbf_facts_of(ctx, a, &facts), opened = 0;
  if (strict) { /* the header decides: a file it names must be there */
    if (!facts.hasProduction) return 1;
  } else if ((!db->autoOpen && !always) ||
             (!f->noFiles && !xb_platform_path_id(a->production, &id, &err))) { /* no files: opens if it is there */
    return 1;
  }
  int64_t focus = always ? 0 : db->autoOrder;
  xb_order **list = NULL;
  uint32_t n = order_open(ctx, a, a->production, 1, &list, &opened);
  for (uint32_t i = 0; i < n; ++i) {
    if (a->closed) xb_order_close(ctx, a, list[i]);
    else xb_area_add_order(a, list[i]);
  }
  free(list);
  if (!a->closed && focus >= 1 && focus <= a->norders) a->order = (uint32_t)focus;
  return opened || !strict;
}

/* The cursor's operations (rdd/index.h) in the order navigation walks: the file's, or the other way round while SET
 * DESCENDING turned the order (`flip`). Turned, a bound is the same key on the other side of its matches. */
static int cur_edge(xb_ctx *ctx, xb_order *o, int dir, uint32_t *recno, int32_t *err) {
  return (dir > 0) != o->flip ? o->format->first(ctx, o->tag, recno, err) : o->format->last(ctx, o->tag, recno, err);
}

static int cur_step(xb_ctx *ctx, xb_order *o, int dir, uint32_t *recno, int32_t *err) {
  return (dir > 0) != o->flip ? o->format->next(ctx, o->tag, recno, err) : o->format->prev(ctx, o->tag, recno, err);
}

static int cur_seek(xb_ctx *ctx, xb_order *o, const unsigned char *key, size_t len, int last, uint32_t *recno,
                    int32_t *err) {
  return o->format->seek(ctx, o->tag, key, len, last != o->flip, recno, err);
}

/* Turned: the entry, else the file's entry before where it would be. */
static int cur_find(xb_ctx *ctx, xb_order *o, const unsigned char *key, uint32_t recno, uint32_t *found, int32_t *err) {
  int r = o->format->find(ctx, o->tag, key, recno, found, err);
  if (r < 0 || !o->flip) return r; /* failed first: a format of no files may have closed the area, `o` with it */
  const unsigned char *k = r > 0 ? o->format->key(o->tag) : NULL;
  if (k && *found == recno && o->format->compare(&o->info, k, key, o->info.keyLen) == 0) return 1;
  return r > 0 ? o->format->prev(ctx, o->tag, found, err) : o->format->last(ctx, o->tag, found, err);
}

static const xb_index_bound *turned(const xb_index_bound *b, xb_index_bound *t) {
  if (!b) return NULL;
  *t = *b;
  t->past = !b->past;
  return t;
}

static int cur_count(xb_ctx *ctx, xb_order *o, const xb_index_bound *lo, const xb_index_bound *hi, uint64_t *n,
                     int32_t *err) {
  xb_index_bound l, h;
  return o->flip ? o->format->count(ctx, o->tag, turned(hi, &l), turned(lo, &h), n, err)
                 : o->format->count(ctx, o->tag, lo, hi, n, err);
}

/* Lets go of the bag's read hold taken for two operations that must see the file as one (shared: another program
 * may change it between them); `r` the result so far, which an error of the let go makes `bad`. */
static int let_go(xb_ctx *ctx, xb_order *o, int r, int bad, int32_t *err) {
  int32_t letGo = 0;
  if (o->format->let_go(ctx, o->bag->bag, &letGo) || r == bad) return r;
  *err = letGo;
  return bad;
}

/* Turned: the file's entries after the cursor's and before the bound's place. */
static int cur_count_before(xb_ctx *ctx, xb_area *a, xb_order *o, const xb_index_bound *lo, uint64_t *n,
                            int32_t *err) {
  if (!o->flip) return o->format->count_before(ctx, o->tag, lo, n, err);
  uint64_t before, upTo;
  xb_index_bound h;
  if (!o->format->hold(ctx, o->bag->bag, 0, err)) return 0;
  int ok = o->format->count_before(ctx, o->tag, NULL, &before, err) &&
           o->format->count(ctx, o->tag, NULL, turned(lo, &h), &upTo, err);
  if (a->closed) return 0; /* a format of no files ran code that closed it: `o` may be gone */
  if (ok) *n = upTo > before ? upTo - before - 1 : 0;
  return let_go(ctx, o, ok, 0, err);
}

/* Turned: the k-th from the bound's place back. */
static int cur_select(xb_ctx *ctx, xb_area *a, xb_order *o, const xb_index_bound *lo, uint64_t k, uint32_t *recno,
                      int32_t *err) {
  if (!o->flip) return o->format->select(ctx, o->tag, lo, k, recno, err);
  uint64_t n;
  xb_index_bound h;
  if (!o->format->hold(ctx, o->bag->bag, 0, err)) return -1;
  int r = o->format->count(ctx, o->tag, NULL, turned(lo, &h), &n, err) ? 0 : -1;
  if (r == 0 && k < n) r = o->format->select(ctx, o->tag, NULL, n - 1 - k, recno, err);
  if (a->closed) return -1;
  return let_go(ctx, o, r, -1, err);
}

/* Keys compared in the order navigation walks. */
static int cur_compare(const xb_order *o, const unsigned char *a, const unsigned char *b, size_t len) {
  int c = o->format->compare(&o->info, a, b, len);
  return o->flip ? -c : c;
}

/* Puts the cursor on the current record's entry, or on the first after where it would be (its record in `found`):
 * 1, 0 when there is none after it, -1 after an error (raised). */
static int sync(xb_ctx *ctx, xb_area *a, xb_order *o, uint32_t *found) {
  *found = a->recno;
  int at = o->format->at(o->tag, a->recno);
  if (at && (!a->shared || o->info.custom)) return 1; /* a custom order's keys do not follow the record's */
  if (a->shared) a->rdd->refresh(ctx, a); /* the key as the record is now */
  unsigned char key[XB_INDEX_KEY_MAX];
  int in;
  if (!record_key(ctx, a, o, key, &in)) return -1;
  const unsigned char *k = at ? o->format->key(o->tag) : NULL; /* shared: another program may have changed the key */
  if (k && o->format->compare(&o->info, k, key, o->info.keyLen) == 0) return 1;
  int32_t err = 0;
  int r = cur_find(ctx, o, key, a->recno, found, &err);
  if (r >= 0 && o->info.custom && (r == 0 || *found != a->recno)) { /* the program's entry may have any key */
    uint32_t rec;
    int w = o->format->first(ctx, o->tag, &rec, &err);
    while (w > 0 && rec != a->recno) w = o->format->next(ctx, o->tag, &rec, &err);
    if (w > 0) *found = rec;
    r = w != 0 ? w : cur_find(ctx, o, key, a->recno, found, &err); /* none: where its key would be */
  }
  if (r < 0) order_error(ctx, a, o, EG_READ, 1010, err);
  return r;
}

/* Where the entry the cursor is on stands against the order's scope: -1 before its top, 1 after its bottom, 0 in it.
 * A bound compares as many bytes as it has, in the order's order. */
static int scope_place(xb_order *o) {
  const unsigned char *k = o->format->key(o->tag);
  if (!k) return 0;
  if (o->scope[0].set && cur_compare(o, k, o->scope[0].key, o->scope[0].used) < 0) return -1;
  if (o->scope[1].set && cur_compare(o, k, o->scope[1].key, o->scope[1].used) > 0) return 1;
  return 0;
}

/* A bound's key from a value (a codeblock's: from what it returns); a value of another type than the key's leaves
 * the bound off. 0 after an error in the block (raised). */
static int scope_key(xb_ctx *ctx, xb_area *a, xb_order *o, xb_order_scope *sc) {
  xb_item r = sc->value;
  xb_gc_root_push(ctx, &r);
  int ok = r.type != XB_T_BLOCK || (eval_in(ctx, a, &sc->value, &r) && !a->closed);
  if (ok) sc->set = r.type != XB_T_NIL && xb_order_value_key(o, &r, sc->key, &sc->used); /* else `o` may be gone */
  xb_gc_root_pop(ctx, 1);
  return ok;
}

int xb_order_set_scope(xb_ctx *ctx, xb_area *a, xb_order *o, int bound, const xb_item *v) {
  xb_order_scope *sc = &o->scope[bound];
  xb_item before = sc->value;
  xb_gc_root_push(ctx, &before);
  sc->value = *v;
  int ok = scope_key(ctx, a, o, sc);
  xb_gc_root_pop(ctx, 1);
  if (!ok) {
    if (!a->closed) sc->value = before; /* the block failed: the bound stays as it was */
    return 0;
  }
  if (!sc->set && v->type != XB_T_BLOCK) xb_set_nil(&sc->value); /* not a value of the key's type: no bound */
  return 1;
}

/* A format of no files' records whose entries others changed (format->marked): their entries made again from the
 * records as a change of each makes them, the area back where it was (its relations' children left alone), batch
 * after batch while there are any, at most XB_MARK_ROUNDS of them (others may mark records again meanwhile: the order
 * is then read as it stands). 1 when it did, 0 when there was nothing to do (a read-only area uses the order as it
 * is), -1 after an error (raised). */
static int marked_keys(xb_ctx *ctx, xb_area *a, xb_order *o) {
  if (!o->format->marked || a->readonly) return 0;
  for (int round = 0; round < XB_MARK_ROUNDS; ++round) {
    int32_t err = 0;
    uint32_t *recnos, n;
    if (!o->format->marked(ctx, o->tag, &recnos, &n, &err)) return -1; /* raised by the format */
    if (!n) break;
    uint32_t at = a->recno;
    int bof = a->bof, eof = a->eof, found = a->found, endHidden = a->endHidden, ok = 1;
    for (uint32_t i = 0; ok && i < n; ++i) {
      unsigned char key[XB_INDEX_KEY_MAX];
      int in = 0;
      ok = xb_area_visit(ctx, a, recnos[i]) && !a->closed && record_key(ctx, a, o, key, &in) && !a->closed;
      if (ok && !o->format->replace(ctx, o->tag, NULL, in && !a->eof ? key : NULL, recnos[i], &err)) {
        order_error(ctx, a, o, EG_WRITE, 1011, err);
        ok = 0;
      }
    }
    free(recnos);
    if (a->closed || !xb_area_visit(ctx, a, at) || a->closed) return -1;
    a->bof = bof;
    a->eof = eof;
    a->found = found;
    a->endHidden = endHidden;
    if (!ok) return -1;
  }
  return 1;
}

int xb_order_settle_marks(xb_ctx *ctx, xb_area *a, const xb_tag *t) {
  for (uint32_t i = 0; i < a->norders; ++i)
    if (a->orders[i]->tag == t) return marked_keys(ctx, a, a->orders[i]);
  return 0;
}

/* Bounds given as codeblocks are evaluated again before each navigation. 0 after an error (raised). */
static int refresh_scope(xb_ctx *ctx, xb_area *a, xb_order *o) {
  for (int k = 0; k < 2; ++k)
    if (o->scope[k].value.type == XB_T_BLOCK && !scope_key(ctx, a, o, &o->scope[k])) return 0;
  return 1;
}

/* A bound for the format's searches from a scope bound: before its first match (`past`: after its last). */
static const xb_index_bound *scope_bound(const xb_order_scope *sc, int past, xb_index_bound *b) {
  if (!sc->set) return NULL;
  b->key = sc->key;
  b->len = sc->used;
  b->recno = 0;
  b->whole = 0;
  b->past = past;
  return b;
}

/* xb_order_edge with the bounds as they are. */
static int edge(xb_ctx *ctx, xb_area *a, xb_order *o, int dir, uint32_t *recno) {
  int32_t err = 0;
  const xb_order_scope *sc = &o->scope[dir > 0 ? 0 : 1];
  int r = sc->set ? cur_seek(ctx, o, sc->key, sc->used, dir < 0, recno, &err) : cur_edge(ctx, o, dir, recno, &err);
  if (r < 0) order_error(ctx, a, o, EG_READ, 1010, err);
  return r > 0 && scope_place(o) ? 0 : r;
}

int xb_order_edge(xb_ctx *ctx, xb_area *a, xb_order *o, int dir, uint32_t *recno) {
  return refresh_scope(ctx, a, o) ? edge(ctx, a, o, dir, recno) : -1;
}

/* A step that came to an entry outside the scope: from before it, its first (last) entry; past it, none. */
static int in_scope(xb_ctx *ctx, xb_area *a, xb_order *o, int dir, uint32_t *recno) {
  int place = scope_place(o);
  if (!place) return 1;
  return place == -dir ? edge(ctx, a, o, dir, recno) : 0;
}

int xb_order_step(xb_ctx *ctx, xb_area *a, xb_order *o, int dir, uint32_t *recno) {
  if (!refresh_scope(ctx, a, o)) return -1;
  int32_t err = 0;
  if (a->eof) return dir < 0 ? edge(ctx, a, o, -1, recno) : 0;
  uint32_t found;
  int r = sync(ctx, a, o, &found);
  if (r < 0) return -1;
  if (r == 0) return dir < 0 ? edge(ctx, a, o, -1, recno) : 0; /* after every entry */
  if (found != a->recno && dir > 0) { /* the record has no entry: the cursor is on the one after it */
    *recno = found;
    return in_scope(ctx, a, o, dir, recno);
  }
  r = cur_step(ctx, o, dir, recno, &err);
  if (r < 0) order_error(ctx, a, o, EG_READ, 1010, err);
  return r > 0 ? in_scope(ctx, a, o, dir, recno) : r;
}

int xb_order_step_raw(xb_ctx *ctx, xb_area *a, xb_order *o, int dir, uint32_t *recno) {
  if (!a->eof && !o->format->at(o->tag, a->recno)) {
    uint32_t found;
    int r = sync(ctx, a, o, &found);
    if (r <= 0 || found != a->recno) return r < 0 ? -1 : 0;
  }
  return xb_order_step(ctx, a, o, dir, recno);
}

int xb_order_seek(xb_ctx *ctx, xb_area *a, xb_order *o, const unsigned char *key, size_t used, int last,
                  uint32_t *recno, int *match) {
  *match = 0;
  if (!refresh_scope(ctx, a, o)) return -1;
  int32_t err = 0;
  int r = cur_seek(ctx, o, key, used, last, recno, &err);
  if (r < 0) order_error(ctx, a, o, EG_READ, 1010, err);
  int place = r > 0 ? scope_place(o) : 0;
  if (place) return place < 0 ? edge(ctx, a, o, 1, recno) : 0; /* before the scope: its first entry; past it: none */
  *match = r > 0 && xb_order_cursor_matches(o, key, used);
  return r;
}

/* The cursor's step going `dir` in the scope: 1 on an entry (its record in `recno`), 0 for none, -1 after an error
 * (raised). */
static int scoped_step(xb_ctx *ctx, xb_area *a, xb_order *o, int dir, uint32_t *recno) {
  int32_t err = 0;
  int r = cur_step(ctx, o, dir, recno, &err);
  if (r < 0) order_error(ctx, a, o, EG_READ, 1010, err);
  return r > 0 ? in_scope(ctx, a, o, dir, recno) : r;
}

int xb_order_wild(xb_ctx *ctx, xb_area *a, xb_order *o, const char *mask, size_t maskLen, int dir, int inclusive,
                  uint32_t *recno) {
  if (!refresh_scope(ctx, a, o)) return -1;
  int r;
  if (a->eof) {
    r = dir < 0 ? edge(ctx, a, o, -1, recno) : 0;
  } else {
    uint32_t found;
    r = sync(ctx, a, o, &found);
    *recno = found;
    if (r == 0) r = dir < 0 ? edge(ctx, a, o, -1, recno) : 0; /* after every entry */
    else if (r > 0 && (found != a->recno ? dir < 0 : !inclusive)) r = scoped_step(ctx, a, o, dir, recno);
    else if (r > 0) r = in_scope(ctx, a, o, dir, recno); /* on the entry, or (forward) on the one after it */
  }
  size_t fixed = 0;
  while (fixed < maskLen && fixed < o->info.keyLen && mask[fixed] != '*' && mask[fixed] != '?') ++fixed;
  const unsigned char *lead = (const unsigned char *)mask;
  const unsigned char *k = r > 0 ? o->format->key(o->tag) : NULL;
  if (k && fixed && cur_compare(o, k, lead, fixed) * dir < 0) { /* before the keys that start so */
    int32_t err = 0;
    r = cur_seek(ctx, o, lead, fixed, dir < 0, recno, &err);
    if (r < 0) order_error(ctx, a, o, EG_READ, 1010, err);
    if (r > 0) r = in_scope(ctx, a, o, dir, recno);
  }
  while (r > 0 && (k = o->format->key(o->tag)) != NULL) {
    if (xb_wild_match((const char *)k, o->info.keyLen, mask, maskLen, XB_WILD_PREFIX)) return 1;
    if (fixed && cur_compare(o, k, lead, fixed) * dir > 0) return 0; /* past them */
    r = scoped_step(ctx, a, o, dir, recno);
  }
  return r > 0 ? 0 : r;
}

/* Keys are equal by their format's comparison: MDX keeps a number's digits as the value had them (7 and 7.00 are
 * the same key in other bytes). */
int xb_order_cursor_matches(xb_order *o, const unsigned char *key, size_t used) {
  const unsigned char *k = o->format->key(o->tag);
  return k && o->format->compare(&o->info, k, key, used) == 0;
}

void xb_order_mark(xb_order *o, int (*mark)(xb_item *)) {
  mark(&o->key);
  mark(&o->cond);
  mark(&o->scope[0].value);
  mark(&o->scope[1].value);
}

int xb_order_count(xb_ctx *ctx, xb_area *a, xb_order *o, uint64_t *n) {
  *n = 0;
  if (!refresh_scope(ctx, a, o)) return 0;
  xb_index_bound top, bottom;
  int32_t err = 0;
  if (cur_count(ctx, o, scope_bound(&o->scope[0], 0, &top), scope_bound(&o->scope[1], 1, &bottom), n, &err))
    return 1;
  order_error(ctx, a, o, EG_READ, 1010, err);
  return 0;
}

int xb_order_position(xb_ctx *ctx, xb_area *a, xb_order *o, uint64_t *n) {
  *n = 0;
  if (a->eof) return 1;
  if (!refresh_scope(ctx, a, o)) return 0;
  uint32_t found;
  int r = sync(ctx, a, o, &found);
  if (r <= 0 || found != a->recno || scope_place(o)) return r >= 0; /* no entry, or outside the scope */
  xb_index_bound top;
  int32_t err = 0;
  if (!cur_count_before(ctx, a, o, scope_bound(&o->scope[0], 0, &top), n, &err)) {
    order_error(ctx, a, o, EG_READ, 1010, err);
    return 0;
  }
  ++*n; /* the entries before it, and it */
  return 1;
}

int xb_order_nth(xb_ctx *ctx, xb_area *a, xb_order *o, uint64_t n, uint32_t *recno) {
  *recno = 0;
  if (!n) return 1;
  if (!refresh_scope(ctx, a, o)) return 0;
  xb_index_bound top;
  int32_t err = 0;
  int r = cur_select(ctx, a, o, scope_bound(&o->scope[0], 0, &top), n - 1, recno, &err);
  if (r < 0) order_error(ctx, a, o, EG_READ, 1010, err);
  if (r <= 0 || scope_place(o)) *recno = 0; /* past the scope's bottom */
  return r >= 0;
}

int xb_order_skip_unique(xb_ctx *ctx, xb_area *a, xb_order *o, int dir) {
  if (!refresh_scope(ctx, a, o)) return 0;
  int32_t err = 0;
  uint32_t recno = 0, found = 0;
  int r = a->eof ? 0 : sync(ctx, a, o, &found), out = 0;
  if (r < 0) return 0;
  if (r > 0 && found == a->recno) { /* on the record's entry: past the entries of its key */
    unsigned char key[XB_INDEX_KEY_MAX];
    const unsigned char *k = o->format->key(o->tag);
    if (k) memcpy(key, k, o->info.keyLen);
    while (k) {
      r = cur_step(ctx, o, dir, &recno, &err);
      if (r > 0 && scope_place(o)) r = 0;
      k = r > 0 ? o->format->key(o->tag) : NULL;
      if (k && o->format->compare(&o->info, k, key, o->info.keyLen) != 0) break;
    }
    if (r > 0 && !k) { /* the page under the cursor could not be read */
      r = -1;
      err = XB_FERR_FAILURE;
    }
    if (r < 0) {
      order_error(ctx, a, o, EG_READ, 1010, err);
      return 0;
    }
    out = r == 0;
  } else if (dir < 0 && a->eof) { /* back from the end: the last entry */
    r = edge(ctx, a, o, -1, &recno);
  } else {
    out = 1;
  }
  if (out) r = dir > 0 ? 0 : edge(ctx, a, o, 1, &recno); /* none: the end, or the first entry with BOF */
  if (r < 0 || a->closed || !xb_area_arrive(ctx, a, r > 0 ? recno : 0, dir > 0 || out ? 1 : -1)) return 0;
  if (dir < 0 && out && r > 0) a->bof = 1;
  if (dir > 0) a->bof = 0;
  return 1;
}

/* Whether the answer `r` of the format's find() for the entry (`key`, `recno`), on record `found`, is that entry. */
static int found_entry(const xb_order *o, int r, uint32_t found, const unsigned char *key, uint32_t recno) {
  const unsigned char *k = r > 0 ? o->format->key(o->tag) : NULL;
  return k && found == recno && o->format->compare(&o->info, k, key, o->info.keyLen) == 0;
}

int xb_order_key_change(xb_ctx *ctx, xb_area *a, xb_order *o, const xb_item *value, int add, int *done) {
  unsigned char key[XB_INDEX_KEY_MAX];
  int in = 0;
  size_t used;
  *done = add;
  if (!record_key(ctx, a, o, key, &in) || a->closed) return 0;
  if (!in || (value && !xb_order_value_key(o, value, key, &used))) return 1;
  int32_t err = 0, letGo = 0;
  uint32_t found = 0;
  if (!o->format->hold(ctx, o->bag->bag, 1, &err)) {
    order_error(ctx, a, o, EG_WRITE, 1011, err);
    return 0;
  }
  int r = o->format->find(ctx, o->tag, key, a->recno, &found, &err);
  if (a->closed) return 0; /* a format of no files ran code that closed it: `o` may be gone */
  int there = found_entry(o, r, found, key, a->recno);
  if (!add) *done = there;
  int ok = r >= 0 && (there == add || o->format->replace(ctx, o->tag, add ? NULL : key, add ? key : NULL, a->recno,
                                                         &err));
  if (a->closed) return 0;
  if (!o->format->let_go(ctx, o->bag->bag, &letGo) && ok) {
    err = letGo;
    ok = 0;
  }
  if (!ok) order_error(ctx, a, o, EG_WRITE, 1011, err);
  return ok;
}

int xb_order_record_key(xb_ctx *ctx, xb_area *a, xb_order *o, unsigned char *key, int *in) {
  return record_key(ctx, a, o, key, in);
}

void xb_order_key_value(const xb_order *o, const unsigned char *key, uint16_t dec, xb_item *r) {
  o->format->key_value(&o->info, key, dec, r);
}

/* The key a change of the record gives it in order `o`, as record_key(); a custom order's entries are the program's:
 * none moves. */
static int kept_key(xb_ctx *ctx, xb_area *a, xb_order *o, unsigned char *out, int *in) {
  if (!o->info.custom) return record_key(ctx, a, o, out, in);
  *in = 0;
  return 1;
}

/* Whether the current record has the entry (`key`, its number) in order `o`: 1, 0 for none, -1 after an error
 * (raised). */
static int has_entry(xb_ctx *ctx, xb_area *a, xb_order *o, const unsigned char *key) {
  int32_t err = 0;
  uint32_t found = 0;
  int r = o->format->find(ctx, o->tag, key, a->recno, &found, &err);
  if (a->closed) return -1; /* a format of no files ran code that closed it: `o` may be gone */
  if (r < 0) {
    order_error(ctx, a, o, EG_READ, 1010, err);
    return -1;
  }
  return found_entry(o, r, found, key, a->recno);
}

/* The key a change gives the record in order `o` (o->now, o->nowIn): a chilled order gives none to a record that had
 * no entry before. */
static int new_key(xb_ctx *ctx, xb_area *a, xb_order *o) {
  if (!kept_key(ctx, a, o, o->now, &o->nowIn)) return 0;
  if (o->chill && !o->oldIn) o->nowIn = 0;
  return 1;
}

/* The orders' entries for a record that changes: the keys before (`fresh`: a new record, which has none; in a chilled
 * order, the entry the record has, which it may lack), then, once it is written, the keys after; an entry moves only
 * when its key (or the condition) changed. */
int xb_area_hot(xb_ctx *ctx, xb_area *a, int fresh) {
  if (!a->norders || a->hot) return 1;
  xb_area_pin(a);
  int ok = 1;
  for (uint32_t k = 0; ok && k < a->norders && !a->closed; ++k) {
    xb_order *o = a->orders[k];
    o->oldIn = 0;
    if (!fresh) ok = kept_key(ctx, a, o, o->old, &o->oldIn);
    if (ok && o->chill && o->oldIn) {
      int r = has_entry(ctx, a, o, o->old);
      ok = r >= 0;
      o->oldIn = r > 0;
    }
  }
  ok = ok && !a->closed;
  if (ok) {
    a->hot = 1;
    a->hotRecno = a->recno;
  }
  xb_area_unpin(a);
  return ok;
}

/* Whether order `o`'s entry for the record changed (its key, or whether it has one). */
static int entry_changed(const xb_order *o) {
  return o->oldIn != o->nowIn || (o->nowIn && o->format->compare(&o->info, o->old, o->now, o->info.keyLen) != 0);
}

/* The orders of bag `b`, from the k-th of the area on: their entries move, under one hold of the bag's lock. */
static int apply_bag(xb_ctx *ctx, xb_area *a, uint32_t k, uint32_t evaluated, xb_order_bag *b) {
  int32_t err = 0;
  if (!b->format->hold(ctx, b->bag, 1, &err)) {
    order_error(ctx, a, a->orders[k], EG_WRITE, 1011, err);
    return 0;
  }
  xb_order *failed = NULL; /* the error is raised once the lock is let go: its handler may close the area */
  int32_t failure = 0;
  for (uint32_t j = k; !failed && j < evaluated; ++j) {
    xb_order *o = a->orders[j];
    if (o->bag != b || !entry_changed(o)) continue;
    if (!o->format->replace(ctx, o->tag, o->oldIn ? o->old : NULL, o->nowIn ? o->now : NULL, a->recno, &err)) {
      if (a->closed) return 0; /* a format of no files ran code that closed it: the orders may be gone */
      failed = o;
      failure = err;
    }
  }
  if (!b->format->let_go(ctx, b->bag, &err) && !failed) {
    failed = a->orders[k];
    failure = err;
  }
  if (failed) order_error(ctx, a, failed, EG_WRITE, 1011, failure);
  return !failed;
}

/* The keys after the change first (blocks run: no lock is held), then each bag's entries that changed, the bags in
 * the order of their first orders in the area's list. */
int xb_area_cold(xb_ctx *ctx, xb_area *a) {
  if (a->touched) { /* the trigger's UPDATE event, before the change is written; what it returns changes nothing */
    a->touched = 0;
    if (xb_six_triggered(a)) {
      uint32_t recno = a->recno;
      xb_area_pin(a);
      xb_six_trigger(ctx, a, EVENT_UPDATE, 0, NULL);
      int closed = a->closed;
      if (!closed && a->recno == recno) a->touched = 0; /* what the trigger wrote goes with this change */
      xb_area_unpin(a);
      if (closed) return 0;
    }
  }
  if (!a->hot) return 1;
  a->hot = 0;
  if (a->hotRecno != a->recno) return 1; /* the record of the change is not current: nothing to compare */
  xb_area_pin(a);
  uint32_t evaluated = 0; /* the orders whose new key is known: their entries move even when a later key failed */
  while (evaluated < a->norders && !a->closed && new_key(ctx, a, a->orders[evaluated])) ++evaluated;
  int ok = evaluated == a->norders;
  for (uint32_t k = 0; !a->closed && k < evaluated; ++k) {
    xb_order_bag *b = a->orders[k]->bag;
    int first = 1, changed = 0;
    for (uint32_t j = 0; j < k && first; ++j) first = a->orders[j]->bag != b;
    for (uint32_t j = k; first && j < evaluated && !changed; ++j) changed = a->orders[j]->bag == b &&
                                                                            entry_changed(a->orders[j]);
    if (changed && !apply_bag(ctx, a, k, evaluated, b)) { /* its handler may have changed the orders: no more */
      ok = 0;
      if (!a->closed) a->hot = 1; /* the change stays pending: the record is never written without its keys */
      break;
    }
    for (uint32_t j = k; changed && j < evaluated; ++j) { /* the bag has them: a change still pending starts there */
      xb_order *o = a->orders[j];
      if (o->bag != b) continue;
      memcpy(o->old, o->now, o->info.keyLen);
      o->oldIn = o->nowIn;
    }
  }
  ok = ok && !a->closed;
  xb_area_unpin(a);
  return ok;
}

int xb_area_orders_commit(xb_ctx *ctx, xb_area *a) {
  int hard = ctx->env->settings->db.hardCommit;
  for (uint32_t k = 0; k < a->norders; ++k) {
    int32_t err = 0;
    const xb_order *o = a->orders[k];
    if (o->bag->bag && (!o->format->flush(ctx, o->bag->bag, &err) || (hard && !o->format->sync(ctx, o->bag->bag,
                                          &err)))) {
      order_error(ctx, a, a->orders[k], EG_WRITE, 1011, err);
      return 0;
    }
  }
  return 1;
}

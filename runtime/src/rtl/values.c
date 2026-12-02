/* Values compared by what they hold (docs/data.md#queries): the one rule of Distinct, GroupBy and Join's keys
 * (ValueLookup, rtl/collections.prg). Strings by their bytes, numbers and dates as hash keys compare them
 * (xb_number_key), logicals and NIL by value; arrays element by element, hashes by their pairs whatever their order,
 * rows by their columns and values; any other object, a block, a pointer or a symbol is only itself. Nesting past
 * MAX_DEPTH levels (a value that holds itself) compares the containers themselves.
 *
 * __ValueKey( x ): a string that two values share exactly when they are equal so, for a value that holds nothing
 * compared by identity; NIL for another. __ValueEqual( x, y ): whether they are equal so. */
#include "xbrt_int.h"

#include "rtl/rows.h"

#include <stdlib.h>
#include <string.h>

#define MAX_DEPTH 64

typedef struct buf {
  unsigned char *p;
  size_t len, cap;
} buf;

static void put(buf *b, const void *p, size_t n) {
  if (b->cap - b->len < n) {
    size_t cap = b->cap ? b->cap : 64;
    while (cap - b->len < n) cap *= 2;
    unsigned char *grown = realloc(b->p, cap);
    if (!grown) xb_gc_fatal("out of memory");
    b->p = grown;
    b->cap = cap;
  }
  memcpy(b->p + b->len, p, n);
  b->len += n;
}

static void put_byte(buf *b, char c) { put(b, &c, 1); }

static void put_u64(buf *b, uint64_t v) {
  unsigned char bytes[8];
  for (int k = 0; k < 8; ++k) bytes[k] = (unsigned char)(v >> (8 * k));
  put(b, bytes, 8);
}

/* An encoded value with its length before it, as one part of a container's encoding. */
static void put_part(buf *b, const buf *part) {
  put_u64(b, part->len);
  put(b, part->p, part->len);
}

static int encode(buf *b, const xb_item *v, int depth);

/* A hash's pairs, each encoded (its key, then its value), sorted, so that the order of its entries does not matter. */
static int encode_hash(buf *b, xb_hash *h, int depth) {
  uint32_t n = xb_hash_length(h);
  buf *pairs = calloc(n ? n : 1, sizeof *pairs);
  if (!pairs) xb_gc_fatal("out of memory");
  int ok = 1;
  for (uint32_t k = 0; ok && k < n; ++k) {
    xb_item key, value;
    ok = xb_hash_entry(h, (int64_t)k + 1, &key, &value) && encode(&pairs[k], &key, depth + 1) &&
         encode(&pairs[k], &value, depth + 1);
  }
  if (ok) {
    for (uint32_t i = 1; i < n; ++i) /* insertion sort: hashes as keys are small */
      for (uint32_t j = i; j > 0; --j) {
        buf *x = &pairs[j - 1], *y = &pairs[j];
        int c = memcmp(x->p, y->p, x->len < y->len ? x->len : y->len);
        if (c < 0 || (c == 0 && x->len <= y->len)) break;
        buf t = *x;
        *x = *y;
        *y = t;
      }
    put_byte(b, 'H');
    put_u64(b, n);
    for (uint32_t k = 0; k < n; ++k) put_part(b, &pairs[k]);
  }
  for (uint32_t k = 0; k < n; ++k) free(pairs[k].p);
  free(pairs);
  return ok;
}

/* Appends `v`'s encoding: a kind byte, then a fixed-size value or a count and parts; 0 for a value compared by
 * identity, or nested too deep. */
static int encode(buf *b, const xb_item *v, int depth) {
  if (depth > MAX_DEPTH) return 0;
  uint64_t bits;
  switch (v->type) {
  case XB_T_NIL: put_byte(b, 'N'); return 1;
  case XB_T_LOGICAL: put_byte(b, v->v.l ? 'T' : 'F'); return 1;
  case XB_T_STRING:
    put_byte(b, 'S');
    put_u64(b, v->v.s->len);
    put(b, xb_str_data(v->v.s), v->v.s->len);
    return 1;
  case XB_T_DATE:
    put_byte(b, 'D');
    put_u64(b, (uint64_t)v->v.i);
    return 1;
  case XB_T_INT:
  case XB_T_UINT:
  case XB_T_DOUBLE: {
    int integral = xb_number_key(v, &bits);
    if (!integral) memcpy(&bits, &v->v.d, sizeof bits);
    put_byte(b, integral == 1 ? 'I' : integral == 2 ? 'U' : 'R');
    put_u64(b, bits);
    return 1;
  }
  case XB_T_ARRAY: {
    const xb_array *a = v->v.p;
    put_byte(b, 'A');
    put_u64(b, a->len);
    for (size_t k = 0; k < a->len; ++k) {
      buf part = {0};
      int ok = encode(&part, &xb_array_items(a)[k], depth + 1);
      if (ok) put_part(b, &part);
      free(part.p);
      if (!ok) return 0;
    }
    return 1;
  }
  case XB_T_HASH: return encode_hash(b, v->v.p, depth);
  case XB_T_OBJECT: {
    if (!xb_row_is(v)) return 0;
    const xb_object *o = v->v.p;
    put_byte(b, 'W');
    put_u64(b, o->nvars);
    for (uint32_t k = 0; k < o->nvars; ++k) {
      const char *name = o->cls->vars[k].name;
      xb_item value;
      xb_object_get_shared(o, k, &value);
      buf part = {0};
      put_u64(&part, strlen(name));
      put(&part, name, strlen(name));
      int ok = encode(&part, &value, depth + 1);
      if (ok) put_part(b, &part);
      free(part.p);
      if (!ok) return 0;
    }
    return 1;
  }
  default: return 0;
  }
}

static int equal(const xb_item *x, const xb_item *y, int depth) {
  if (xb_is_number(x) && xb_is_number(y)) {
    uint64_t i, j;
    int ix = xb_number_key(x, &i), iy = xb_number_key(y, &j);
    if (ix || iy) return ix == iy && i == j;
    return memcmp(&x->v.d, &y->v.d, sizeof x->v.d) == 0;
  }
  if (x->type != y->type) return 0;
  switch (x->type) {
  case XB_T_NIL: return 1;
  case XB_T_LOGICAL: return x->v.l == y->v.l;
  case XB_T_STRING:
    return x->v.s->len == y->v.s->len && !memcmp(xb_str_data(x->v.s), xb_str_data(y->v.s), x->v.s->len);
  case XB_T_DATE: return x->v.i == y->v.i;
  default: break;
  }
  if (x->v.p == y->v.p) return 1;
  if (depth > MAX_DEPTH) return 0;
  if (x->type == XB_T_ARRAY) {
    const xb_array *a = x->v.p, *b = y->v.p;
    if (a->len != b->len) return 0;
    for (size_t k = 0; k < a->len; ++k)
      if (!equal(&xb_array_items(a)[k], &xb_array_items(b)[k], depth + 1)) return 0;
    return 1;
  }
  if (x->type == XB_T_HASH) {
    xb_hash *a = x->v.p, *b = y->v.p;
    uint32_t n = xb_hash_length(a);
    if (n != xb_hash_length(b)) return 0;
    for (uint32_t k = 0; k < n; ++k) {
      xb_item key, value, other;
      if (!xb_hash_entry(a, (int64_t)k + 1, &key, &value) || !xb_hash_get(b, &key, &other) ||
          !equal(&value, &other, depth + 1))
        return 0;
    }
    return 1;
  }
  if (x->type == XB_T_OBJECT && xb_row_is(x) && xb_row_is(y)) {
    const xb_object *a = x->v.p, *b = y->v.p;
    if (a->cls != b->cls) return 0; /* a class per list of column names */
    for (uint32_t k = 0; k < a->nvars; ++k) {
      xb_item va, vb;
      xb_object_get_shared(a, k, &va);
      xb_object_get_shared(b, k, &vb);
      if (!equal(&va, &vb, depth + 1)) return 0;
    }
    return 1;
  }
  return 0;
}

void xbf___VALUEKEY(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  xb_set_nil(ret);
  buf b = {0};
  if (argc > 0 && encode(&b, &argv[0], 0)) xb_set_str(ret, xb_str_new((const char *)b.p, b.len));
  free(b.p);
}

void xbf___VALUEEQUAL(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  xb_item nil;
  xb_set_nil(&nil);
  xb_set_logical(ret, equal(argc > 0 ? &argv[0] : &nil, argc > 1 ? &argv[1] : &nil, 0));
}

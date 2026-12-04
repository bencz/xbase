/* Values compared by what they hold (docs/data.md#queries): the one rule of Distinct, GroupBy and Join's keys, found
 * by __ValueKeys() and __ValuePosition() below (Distinct directly, the others through ValueLookup). Strings by their
 * bytes, numbers and dates as hash keys compare them (xb_number_key), logicals and NIL by value; arrays element by
 * element, hashes by their pairs whatever their order, rows by their columns and values; any other object, a block, a
 * pointer or a symbol is only itself. Nesting past MAX_DEPTH levels (a value that holds itself) compares the
 * containers themselves.
 *
 * __ValueKey( x ): a string that two values share exactly when they are equal so, for a value that holds nothing
 * compared by identity; NIL for another. __ValueEqual( x, y ): whether they are equal so. __ValueKeys(): new keys
 * found by value; __ValuePosition( aKeys, x, lAdd ): the position x was given among them, from 1 in the order they
 * came, 0 for none (with lAdd, a new one is added at the next position). */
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

/* The parts of the keys __ValueKeys() makes, an array: the strings, numbers and dates with their positions (a hash's
 * own keys), the other values encode() takes, by their encoding, with theirs, and the values that hold something
 * compared by identity, as { value, position } pairs (one append each: threads sharing the keys never see half a
 * pair). */
enum { KEYS_OWN, KEYS_ENCODED, KEYS_OTHERS, KEYS_PARTS };

void xbf___VALUEKEYS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_array *keys = xb_array_alloc(KEYS_PARTS);
  xb_set_array(ret, keys); /* rooted there while its parts are made */
  xb_item part;
  xb_set_hash(&part, xb_hash_alloc());
  xb_array_put(keys, KEYS_OWN, &part);
  xb_set_hash(&part, xb_hash_alloc());
  xb_array_put(keys, KEYS_ENCODED, &part);
  xb_set_array(&part, xb_array_alloc(0));
  xb_array_put(keys, KEYS_OTHERS, &part);
}

/* Part `k` of `keys`, of type `type`, into `part`; 0 when `keys` is not what __ValueKeys() made. */
static int keys_part(const xb_item *keys, size_t k, xb_type type, xb_item *part) {
  return keys->type == XB_T_ARRAY && xb_array_get(keys->v.p, k, part) && part->type == type;
}

/* The position the next new key takes, one past the keys there, into `next`; 0 as keys_part. */
static int next_position(const xb_item *keys, xb_item *next) {
  xb_item own, encoded, others;
  if (!keys_part(keys, KEYS_OWN, XB_T_HASH, &own) || !keys_part(keys, KEYS_ENCODED, XB_T_HASH, &encoded) ||
      !keys_part(keys, KEYS_OTHERS, XB_T_ARRAY, &others))
    return 0;
  xb_set_int(next, (int64_t)xb_hash_length(own.v.p) + (int64_t)xb_hash_length(encoded.v.p) +
                       (int64_t)xb_array_length(others.v.p) + 1);
  return 1;
}

void xbf___VALUEPOSITION(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_item nil, part, at, next, pair;
  xb_set_nil(&nil);
  const xb_item *keys = argc > 0 ? &argv[0] : &nil, *key = argc > 1 ? &argv[1] : &nil;
  int add = argc > 2 && argv[2].type == XB_T_LOGICAL && argv[2].v.l;
  size_t in = KEYS_OWN;
  xb_set_int(ret, 0);
  if (!xb_hash_key_ok(key)) {
    buf b = {0};
    in = KEYS_OTHERS;
    if (encode(&b, key, 0)) {
      xb_set_str(ret, xb_str_new((const char *)b.p, b.len)); /* rooted there while it is looked up and stored */
      key = ret;
      in = KEYS_ENCODED;
    }
    free(b.p);
  }
  int ok = keys_part(keys, in, in == KEYS_OTHERS ? XB_T_ARRAY : XB_T_HASH, &part);
  int found = 0;
  if (ok && in != KEYS_OTHERS) {
    found = xb_hash_get(part.v.p, key, &at);
  } else if (ok) {
    size_t n = xb_array_length(part.v.p);
    for (size_t k = 0; !found && k < n; ++k)
      found = xb_array_get(part.v.p, k, &pair) && pair.type == XB_T_ARRAY && xb_array_get(pair.v.p, 0, &at) &&
              equal(&at, key, 0) && xb_array_get(pair.v.p, 1, &at);
  }
  xb_set_int(&next, 0);
  if (ok && !found && add) ok = next_position(keys, &next);
  if (!ok) {
    xb_fn_arg_error(ctx, ret, 0, "__VALUEPOSITION", argc, argv);
    return;
  }
  if (!found && add) {
    if (in != KEYS_OTHERS) {
      xb_hash_put(ctx, part.v.p, key, &next);
    } else {
      xb_set_array(&pair, xb_array_alloc(2)); /* on the stack, pinned while it is filled and appended */
      xb_array_put(pair.v.p, 0, key);
      xb_array_put(pair.v.p, 1, &next);
      xb_array_append(ctx, part.v.p, &pair);
    }
  }
  *ret = found ? at : next;
}

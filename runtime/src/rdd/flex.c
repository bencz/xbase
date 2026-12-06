/* The values of FlexFile memo files (rdd/flex.h). */
#include "rdd/flex.h"

#include "core/bytes.h"
#include "types/types.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

#define FLEX_BYTES 0        /* FoxPro's picture: its bytes */
#define FLEX_OBJECT 2       /* FoxPro's object: its bytes, as Clipper reads them */
#define FLEX_ARRAY 1002
#define FLEX_ARRAY_TOO 1004 /* read as an array, as Clipper reads it */
#define FLEX_NIL 1006
#define FLEX_TRUE 1007
#define FLEX_FALSE 1008
#define FLEX_DATE 1009
#define FLEX_CHAR 1010
#define FLEX_UCHAR 1011
#define FLEX_SHORT 1012
#define FLEX_USHORT 1013
#define FLEX_LONG 1014
#define FLEX_ULONG 1015
#define FLEX_DOUBLE 1016
#define FLEX_EXTENDED 1017

/* An array item's code. */
enum {
  ITEM_NIL = 0x00,
  ITEM_UCHAR = 0x01,
  ITEM_CHAR = 0x02,
  ITEM_SHORT = 0x03,
  ITEM_USHORT = 0x04,
  ITEM_LONG = 0x05,
  ITEM_STRING = 0x07,
  ITEM_DOUBLE = 0x09,
  ITEM_DATE = 0x0A,
  ITEM_LOGICAL = 0x0B,
  ITEM_ARRAY = 0x0C,
  ITEM_DOUBLE_LEN = 0x0F,
  ITEM_UCHAR_LEN = 0x11,
  ITEM_CHAR_LEN = 0x12,
  ITEM_SHORT_LEN = 0x13,
  ITEM_USHORT_LEN = 0x14,
  ITEM_LONG_LEN = 0x15,
  ITEM_EMPTY = 0x18,
  ITEM_TRUE = 0x19,
  ITEM_FALSE = 0x1A,
  ITEM_EXTENDED = 0x1B,
  ITEM_UCHAR_DEC = 0x1C,
  ITEM_CHAR_DEC = 0x1D,
  ITEM_SHORT_DEC = 0x1E,
  ITEM_USHORT_DEC = 0x1F,
  ITEM_LONG_DEC = 0x20,
  ITEM_ULONG_DEC = 0x21,
};

#define FLEX_COUNT_MAX UINT16_MAX  /* an array's items, a string's bytes in an array */
#define FLEX_PAYLOAD_MAX (UINT32_MAX - 8) /* a memo's bytes: its length is 32 bits, with its type and length */
#define FLEX_ITEM_MOST 11          /* an array's item of a number, the largest of a fixed size */
#define FLEX_DOUBLE_LEN 10         /* a number's width and decimals, then its double */
#define FLEX_EXTENDED_LEN 10       /* an 80-bit double's bytes */
#define FLEX_EXTENDED_BIAS 16383   /* its exponent's bias */
#define FLEX_EXTENDED_EXP 0x7FFF   /* its exponent of the infinities and NaNs */

/* The ranges Clipper picks a number's code by (the negative ends left out). */
enum { RANGE_CHAR, RANGE_UCHAR, RANGE_SHORT, RANGE_USHORT, RANGE_LONG, RANGE_ULONG, RANGE_NONE };

static int range_of(double v) {
  if (v >= -127 && v <= 127) return RANGE_CHAR;
  if (v >= 128 && v <= 255) return RANGE_UCHAR;
  if (v >= -32767 && v <= 32767) return RANGE_SHORT;
  if (v >= 32768 && v <= 65535) return RANGE_USHORT;
  if (v >= -2147483647.0 && v <= 2147483647.0) return RANGE_LONG;
  if (v >= 2147483648.0 && v <= 4294967295.0) return RANGE_ULONG;
  return RANGE_NONE;
}

/* A number's value as a double and whether it is integral (an integer, or a double that holds one). */
static double number_value(const xb_item *v, int *integral) {
  double d = v->type == XB_T_INT ? (double)v->v.i : v->type == XB_T_UINT ? (double)v->v.u : v->v.d;
  *integral = v->type != XB_T_DOUBLE || (isfinite(d) && d == floor(d));
  return d;
}

/* An array a sizing pass measured: its items' bytes (with its count) and how much deeper than it they nest. */
typedef struct sized {
  const xb_array *array;
  uint64_t bytes;
  unsigned height;
} sized;

/* A payload being measured (`counting`: nothing written, each array measured once however often it is held) or
 * written (malloc'ed bytes that grow), within `limit` bytes. */
typedef struct writer {
  unsigned char *p;
  uint64_t len;
  size_t cap;
  uint64_t limit;
  int counting;
  unsigned deepest;                      /* the deepest array reached */
  sized *seen;                           /* counting: the arrays measured, open addressing (power-of-two size) */
  size_t seenMask, seenCount;
  unsigned char scratch[FLEX_ITEM_MOST]; /* counting: where the bytes of a fixed size go */
} writer;

/* Room for `n` more bytes; their place (counting: the scratch for a fixed size, NULL for a string's bytes). */
static unsigned char *room(writer *w, size_t n) {
  if (w->counting) {
    w->len += n;
    return n <= sizeof w->scratch ? w->scratch : NULL;
  }
  if (w->cap - w->len < n) { /* only for an array another thread grew between the passes */
    size_t cap = w->cap ? w->cap : 64;
    while (cap - w->len < n) cap = cap > SIZE_MAX / 2 ? SIZE_MAX : cap * 2;
    unsigned char *grown = realloc(w->p, cap);
    if (!grown) xb_gc_fatal("out of memory");
    w->p = grown;
    w->cap = cap;
  }
  unsigned char *at = w->p + (size_t)w->len;
  w->len += n;
  return at;
}

static void put_byte(writer *w, unsigned b) { *room(w, 1) = (unsigned char)b; }

/* `n` bytes of a string's. */
static void put_bytes(writer *w, const void *p, size_t n) {
  unsigned char *at = room(w, n);
  if (!w->counting && n) memcpy(at, p, n);
}

/* The place of `a` among the arrays measured (its `array` NULL when it is not there). */
static sized *seen_slot(const writer *w, const xb_array *a) {
  size_t h = (size_t)(((uintptr_t)a >> 4) * (uintptr_t)UINT64_C(0x9E3779B97F4A7C15));
  for (size_t i = h & w->seenMask;; i = (i + 1) & w->seenMask)
    if (!w->seen[i].array || w->seen[i].array == a) return &w->seen[i];
}

static void seen_add(writer *w, const sized *s) {
  if (!w->seen || (w->seenCount + 1) * 2 > w->seenMask + 1) {
    size_t mask = w->seen ? w->seenMask * 2 + 1 : 63;
    sized *old = w->seen;
    size_t oldMask = w->seenMask;
    w->seen = calloc(mask + 1, sizeof *w->seen);
    if (!w->seen) xb_gc_fatal("out of memory");
    w->seenMask = mask;
    for (size_t i = 0; old && i <= oldMask; ++i)
      if (old[i].array) *seen_slot(w, old[i].array) = old[i];
    free(old);
  }
  *seen_slot(w, s->array) = *s;
  ++w->seenCount;
}

/* A date's Julian day as the format keeps it (32 bits): 0 for one past them. */
static int date_held(const xb_item *v) { return v->v.i >= 0 && v->v.i <= UINT32_MAX; }

/* A number's display width as an item's `len`: the whole width (with the point and decimals; 0 for the default),
 * at most a byte. */
static unsigned item_len(const xb_item *v) {
  unsigned len = v->width && v->dec ? v->width + v->dec + 1u : v->width;
  return len < UINT8_MAX ? len : UINT8_MAX;
}

/* An integral value of range `r` in its bytes (1, 2 or 4, little-endian). */
static void put_integral(writer *w, int r, int64_t i) {
  if (r <= RANGE_UCHAR) put_byte(w, (unsigned)i & 0xFF);
  else if (r <= RANGE_USHORT) xb_put_le16(room(w, 2), (uint16_t)i);
  else xb_put_le32(room(w, 4), (uint32_t)i);
}

/* An array item's number: an integer by its code with its width (up to 16 bits) or its width and decimals; a double
 * of an integral value the same way, with both; any other double as one, with both. */
static void put_number(writer *w, const xb_item *v) {
  static const unsigned char withLen[] = {ITEM_CHAR_LEN, ITEM_UCHAR_LEN, ITEM_SHORT_LEN};
  static const unsigned char withDec[] = {ITEM_CHAR_DEC, ITEM_UCHAR_DEC, ITEM_SHORT_DEC, ITEM_USHORT_DEC,
                                          ITEM_LONG_DEC, ITEM_ULONG_DEC, ITEM_DOUBLE_LEN};
  int integral;
  double d = number_value(v, &integral);
  int r = integral ? range_of(d) : RANGE_NONE;
  int lenOnly = v->type != XB_T_DOUBLE && r <= RANGE_SHORT;
  put_byte(w, lenOnly ? withLen[r] : withDec[r]);
  if (r != RANGE_NONE) put_integral(w, r, (int64_t)d);
  put_byte(w, item_len(v));
  if (lenOnly) return;
  put_byte(w, v->dec < UINT8_MAX ? v->dec : UINT8_MAX);
  if (r == RANGE_NONE) xb_put_le_double(room(w, 8), d);
}

/* The arrays being written, from the innermost out. */
typedef struct chain {
  const xb_array *array;
  const struct chain *up;
} chain;

static int put_item(writer *w, const xb_item *v, const chain *up, unsigned depth);

/* An array's count and items, each element read once: 0 when the format cannot hold it (too many items, nested too
 * deep, holding itself, an item it cannot hold, past the limit). Measured, an array held again counts what it did. */
static int put_items(writer *w, const xb_array *a, const chain *up, unsigned depth) {
  if (depth >= XB_FLEX_DEPTH) return 0;
  for (const chain *c = up; c; c = c->up)
    if (c->array == a) return 0;
  const sized *known = w->counting && w->seen ? seen_slot(w, a) : NULL;
  if (known && known->array) { /* holding none of the arrays up the chain: they would hold themselves */
    w->len += known->bytes;
    if (depth + known->height >= XB_FLEX_DEPTH || w->len > w->limit) return 0;
    if (w->deepest < depth + known->height) w->deepest = depth + known->height;
    return 1;
  }
  size_t n = xb_array_length(a);
  if (n > FLEX_COUNT_MAX) return 0;
  uint64_t start = w->len;
  unsigned deepest = w->deepest;
  w->deepest = depth;
  xb_put_le16(room(w, 2), (uint16_t)n);
  chain here = {a, up};
  for (size_t i = 0; i < n; ++i) {
    xb_item it;
    if (!xb_array_get(a, i, &it)) xb_set_nil(&it); /* an array another thread shrank meanwhile */
    if (!put_item(w, &it, &here, depth + 1)) return 0;
  }
  if (w->counting) seen_add(w, &(sized){a, w->len - start, w->deepest - depth});
  if (w->deepest < deepest) w->deepest = deepest;
  return 1;
}

static int put_item(writer *w, const xb_item *v, const chain *up, unsigned depth) {
  uint64_t need = v->type == XB_T_STRING ? 3 + (uint64_t)v->v.s->len : FLEX_ITEM_MOST;
  if (need > w->limit - w->len) return 0; /* past what the memo may take */
  switch (v->type) {
  case XB_T_STRING: {
    size_t n = v->v.s->len;
    if (n > FLEX_COUNT_MAX) return 0;
    put_byte(w, n ? ITEM_STRING : ITEM_EMPTY);
    if (!n) return 1;
    xb_put_le16(room(w, 2), (uint16_t)n);
    put_bytes(w, xb_str_data(v->v.s), n);
    return 1;
  }
  case XB_T_DATE:
    if (!date_held(v)) return 0;
    put_byte(w, ITEM_DATE);
    xb_put_le32(room(w, 4), (uint32_t)v->v.i);
    return 1;
  case XB_T_LOGICAL: put_byte(w, v->v.l ? ITEM_TRUE : ITEM_FALSE); return 1;
  case XB_T_ARRAY: put_byte(w, ITEM_ARRAY); return put_items(w, v->v.p, up, depth);
  case XB_T_INT:
  case XB_T_UINT:
  case XB_T_DOUBLE: put_number(w, v); return 1;
  default: put_byte(w, ITEM_NIL); return 1; /* NIL, and the values of no code, as Clipper stores a codeblock there */
  }
}

/* `v` measured or written by `w`: its type in *type; 0 for a value the format does not hold within the limit. */
static int put_value(writer *w, const xb_item *v, uint32_t *type) {
  static const uint32_t types[] = {FLEX_CHAR, FLEX_SHORT, FLEX_SHORT, FLEX_LONG, FLEX_LONG, FLEX_ULONG, FLEX_DOUBLE};
  switch (v->type) {
  case XB_T_STRING:
    *type = XB_FLEX_TEXT;
    if (v->v.s->len > w->limit) return 0;
    put_bytes(w, xb_str_data(v->v.s), v->v.s->len);
    return 1;
  case XB_T_NIL: *type = FLEX_NIL; return 1;
  case XB_T_LOGICAL: *type = v->v.l ? FLEX_TRUE : FLEX_FALSE; return 1;
  case XB_T_DATE:
    *type = FLEX_DATE;
    if (!date_held(v)) return 0;
    xb_put_le32(room(w, 4), (uint32_t)v->v.i);
    return 1;
  case XB_T_ARRAY: *type = FLEX_ARRAY; return put_items(w, v->v.p, NULL, 0);
  case XB_T_INT:
  case XB_T_UINT:
  case XB_T_DOUBLE: { /* by value alone, the signed codes first: 128 to 255 is a short, 32768 to 65535 a long */
    int integral;
    double d = number_value(v, &integral);
    int r = integral ? range_of(d) : RANGE_NONE;
    *type = types[r];
    if (r == RANGE_NONE) xb_put_le_double(room(w, 8), d);
    else put_integral(w, r == RANGE_UCHAR ? RANGE_SHORT : r == RANGE_USHORT ? RANGE_LONG : r, (int64_t)d);
    return 1;
  }
  default: return 0;
  }
}

int xb_flex_size(const xb_item *v, uint64_t limit, size_t *len) {
  writer w = {.limit = limit < FLEX_PAYLOAD_MAX ? limit : FLEX_PAYLOAD_MAX, .counting = 1};
  uint32_t type;
  int ok = put_value(&w, v, &type) && w.len <= w.limit && w.len <= SIZE_MAX;
  free(w.seen);
  if (ok) *len = (size_t)w.len;
  return ok;
}

int xb_flex_encode(const xb_item *v, uint64_t limit, uint32_t *type, unsigned char **bytes, size_t *len) {
  size_t n;
  if (!xb_flex_size(v, limit, &n)) return 0;
  writer w = {.p = malloc(n ? n : 1), .cap = n, .limit = limit < FLEX_PAYLOAD_MAX ? limit : FLEX_PAYLOAD_MAX};
  if (!w.p) xb_gc_fatal("out of memory");
  if (!put_value(&w, v, type)) {
    free(w.p);
    return 0;
  }
  *bytes = w.p;
  *len = (size_t)w.len;
  return 1;
}

/* The bytes a decode reads: `p` up to `end`, and the items the arrays read so far still have to come (each takes a
 * byte at least, so that an array's count is checked against the bytes the others leave). */
typedef struct cursor {
  const unsigned char *p, *end;
  size_t owed;
} cursor;

/* Whether `n` more items can come after the ones owed: then they are owed too. */
static int owe(cursor *c, size_t n) {
  size_t left = (size_t)(c->end - c->p);
  if (left < c->owed || left - c->owed < n) return 0;
  c->owed += n;
  return 1;
}

static int take(cursor *c, size_t n, const unsigned char **at) {
  if ((size_t)(c->end - c->p) < n) return 0;
  *at = c->p;
  c->p += n;
  return 1;
}

/* An 80-bit extended double (little-endian: 64 bits of mantissa with its integer bit, then the sign and 15 bits of
 * exponent) as the nearest double. */
static double extended(const unsigned char *p) {
  uint64_t mantissa = xb_get_le64(p);
  int exp = xb_get_le16(p + 8) & FLEX_EXTENDED_EXP;
  double d = exp == FLEX_EXTENDED_EXP ? (mantissa << 1 ? NAN : INFINITY)
                                      : ldexp((double)mantissa, exp - FLEX_EXTENDED_BIAS - 63);
  return p[9] & 0x80 ? -d : d;
}

/* An item's width from its `len`, which counts the point and the `dec` decimals too (item_len's inverse). */
static uint16_t width_of(unsigned len, unsigned dec) {
  return (uint16_t)(!len || !dec ? len : len > dec + 1 ? len - dec - 1 : 0);
}

/* A number of an array item: an integer of `len` columns (0: the default), or with `asDouble` a double of `dec`
 * decimals. */
static void set_number(xb_item *r, int64_t v, int asDouble, unsigned len, unsigned dec) {
  if (asDouble) xb_set_double(r, (double)v, (uint16_t)dec);
  else xb_set_int(r, v);
  r->width = width_of(len, dec);
}

/* The integer codes: their value's bytes and sign, then a width byte (codes with it) and a decimals byte (codes with
 * both, Clipper's doubles of integral values: read as doubles, so that they are written back with the same code). */
static const struct {
  unsigned char code, size, sign, len, dec;
} ints[] = {
    {ITEM_UCHAR, 1, 0, 0, 0},     {ITEM_CHAR, 1, 1, 0, 0},       {ITEM_SHORT, 2, 1, 0, 0},
    {ITEM_USHORT, 2, 0, 0, 0},    {ITEM_LONG, 4, 1, 0, 0},       {ITEM_UCHAR_LEN, 1, 0, 1, 0},
    {ITEM_CHAR_LEN, 1, 1, 1, 0},  {ITEM_SHORT_LEN, 2, 1, 1, 0},  {ITEM_USHORT_LEN, 2, 0, 1, 0},
    {ITEM_LONG_LEN, 4, 1, 1, 0},  {ITEM_UCHAR_DEC, 1, 0, 1, 1},  {ITEM_CHAR_DEC, 1, 1, 1, 1},
    {ITEM_SHORT_DEC, 2, 1, 1, 1}, {ITEM_USHORT_DEC, 2, 0, 1, 1}, {ITEM_LONG_DEC, 4, 1, 1, 1},
    {ITEM_ULONG_DEC, 4, 0, 1, 1},
};

static int get_integer(cursor *c, unsigned code, xb_item *r) {
  for (size_t k = 0; k < sizeof ints / sizeof *ints; ++k) {
    if (ints[k].code != code) continue;
    const unsigned char *at;
    unsigned size = ints[k].size;
    if (!take(c, (size_t)size + ints[k].len + ints[k].dec, &at)) return 0;
    uint32_t u = size == 1 ? at[0] : size == 2 ? xb_get_le16(at) : xb_get_le32(at);
    int64_t v = !ints[k].sign ? (int64_t)u : size == 1 ? (int8_t)u : size == 2 ? (int16_t)u : (int32_t)u;
    set_number(r, v, ints[k].dec, ints[k].len ? at[size] : 0, ints[k].dec ? at[size + 1] : 0);
    return 1;
  }
  return 0; /* a code of none (Clipper's error) */
}

static int get_items(xb_ctx *ctx, cursor *c, xb_array *a, unsigned depth);

/* An array item into element `i` of `a` (reachable): an array is put there before its items are read. */
static int get_item(xb_ctx *ctx, cursor *c, xb_array *a, size_t i, unsigned depth) {
  const unsigned char *at;
  if (!take(c, 1, &at)) return 0;
  c->owed--; /* this one */
  unsigned code = *at;
  xb_item v;
  xb_set_nil(&v);
  switch (code) {
  case ITEM_NIL: return 1;
  case ITEM_EMPTY: xb_set_str(&v, xb_str_empty()); break;
  case ITEM_TRUE:
  case ITEM_FALSE: xb_set_logical(&v, code == ITEM_TRUE); break;
  case ITEM_LOGICAL:
    if (!take(c, 1, &at)) return 0;
    xb_set_logical(&v, *at != 0);
    break;
  case ITEM_DATE:
    if (!take(c, 4, &at)) return 0;
    xb_set_date(&v, xb_get_le32(at));
    break;
  case ITEM_STRING: {
    if (!take(c, 2, &at)) return 0;
    size_t n = xb_get_le16(at);
    if (!take(c, n, &at)) return 0;
    xb_set_str(&v, xb_str_new((const char *)at, n));
    break;
  }
  case ITEM_ARRAY: {
    if (!take(c, 2, &at) || depth + 1 >= XB_FLEX_DEPTH) return 0;
    size_t n = xb_get_le16(at);
    if (!owe(c, n)) return 0;
    xb_array *inner = xb_array_alloc(n);
    xb_set_array(&v, inner);
    xb_array_put(a, i, &v);
    return get_items(ctx, c, inner, depth + 1);
  }
  case ITEM_DOUBLE:
    if (!take(c, 8, &at)) return 0;
    xb_num_default_dec(ctx, &v, xb_get_le_double(at));
    break;
  case ITEM_EXTENDED:
    if (!take(c, FLEX_EXTENDED_LEN, &at)) return 0;
    xb_num_default_dec(ctx, &v, extended(at));
    break;
  case ITEM_DOUBLE_LEN:
    if (!take(c, FLEX_DOUBLE_LEN, &at)) return 0;
    xb_set_double(&v, xb_get_le_double(at + 2), at[1]);
    v.width = width_of(at[0], at[1]);
    break;
  default:
    if (!get_integer(c, code, &v)) return 0;
    break;
  }
  xb_array_put(a, i, &v);
  return 1;
}

static int get_items(xb_ctx *ctx, cursor *c, xb_array *a, unsigned depth) {
  for (size_t i = 0, n = xb_array_length(a); i < n; ++i)
    if (!get_item(ctx, c, a, i, depth)) return 0;
  return 1;
}

int xb_flex_decode(xb_ctx *ctx, uint32_t type, const unsigned char *p, size_t n, xb_item *r) {
  cursor c = {p, p + n, 0};
  const unsigned char *at;
  xb_set_nil(r);
  switch (type) {
  case FLEX_BYTES:
  case XB_FLEX_TEXT:
  case FLEX_OBJECT: xb_set_str(r, xb_str_new((const char *)p, n)); return 1;
  case FLEX_ARRAY:
  case FLEX_ARRAY_TOO: {
    if (!take(&c, 2, &at)) return 0;
    size_t count = xb_get_le16(at);
    if (!owe(&c, count)) return 0;
    xb_array *a = xb_array_alloc(count);
    xb_set_array(r, a);
    return get_items(ctx, &c, a, 0);
  }
  case FLEX_NIL: return 1;
  case FLEX_TRUE:
  case FLEX_FALSE: xb_set_logical(r, type == FLEX_TRUE); return 1;
  case FLEX_DATE:
    if (n < 4) return 0;
    xb_set_date(r, xb_get_le32(p));
    return 1;
  case FLEX_ULONG: /* a double, as Clipper reads it */
    if (n < 4) return 0;
    xb_num_default_dec(ctx, r, (double)xb_get_le32(p));
    return 1;
  case FLEX_DOUBLE:
    if (n < 8) return 0;
    xb_num_default_dec(ctx, r, xb_get_le_double(p));
    return 1;
  case FLEX_EXTENDED:
    if (n < FLEX_EXTENDED_LEN) return 0;
    xb_num_default_dec(ctx, r, extended(p));
    return 1;
  default: break;
  }
  static const unsigned char codes[] = {ITEM_CHAR, ITEM_UCHAR, ITEM_SHORT, ITEM_USHORT, ITEM_LONG};
  if (type < FLEX_CHAR || type > FLEX_LONG || !get_integer(&c, codes[type - FLEX_CHAR], r)) return 0;
  r->width = XB_NUM_WIDTH; /* as Clipper reads them: 10 columns, stars past them */
  return 1;
}

int xb_flex_is_value(uint32_t type) {
  return type <= FLEX_OBJECT || (type >= FLEX_ARRAY && type <= FLEX_EXTENDED);
}

const char *xb_flex_type_letter(uint32_t type) {
  if (type <= FLEX_OBJECT) return "C";
  if (type == FLEX_ARRAY || type == FLEX_ARRAY_TOO) return "A";
  return type == FLEX_NIL ? "U" : "E";
}

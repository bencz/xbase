/* The values of FlexFile memo files (FPT, DBV; rdd/fpt.c) as Clipper 5.3 stores them, byte for byte: a memo's type
 * says what its bytes hold.
 *
 *   1 text, 0 and 2 bytes (FoxPro's picture and object), each a string (Clipper reads 1 and 2, and raises Corruption
 *     detected for 0);
 *   1002 an array (1004 read as one): its item count (little-endian 16 bits), then each item (below);
 *   1006 NIL, 1007 .T., 1008 .F., 1009 a date (its Julian day, little-endian 32 bits, 0 for the empty date; a date
 *     past them is not held);
 *   numbers by value, little-endian: 1010 a signed byte, 1011 an unsigned one, 1012 16 bits signed, 1013 unsigned,
 *     1014 32 bits signed, 1015 unsigned, 1016 a double, 1017 an 80-bit extended double; Clipper writes the smallest
 *     of 1010, 1012, 1014, 1015 that holds an integral value (the negative ends, -128, -32768, -2^31, left out), else
 *     1016, and keeps no width: a number read has the default width (an integer 10 columns, a double SET DECIMALS
 *     decimals).
 *
 * An array's item is a code byte and its bytes: 0x00 NIL; 0x18 ""; 0x07 a string (its length, 16 bits, then its
 * bytes); 0x19 .T., 0x1A .F., 0x0B a logical byte; 0x0A a date (32 bits); 0x0C an array (its count, then its items);
 * numbers with their display (`len`, the whole width with the point and decimals, 0 for the default; `dec`, the
 * decimals): an integer as 0x12 (signed byte, len), 0x11 (unsigned byte, len), 0x13 (16 bits, len), 0x1F (unsigned 16
 * bits, len, dec), 0x20 (32 bits, len, dec), 0x21 (unsigned 32 bits, len, dec: 2^31 to 2^32 - 1), a double of an
 * integral value as 0x1D, 0x1C, 0x1E, 0x1F, 0x20, 0x21 with len and dec, any other one as 0x0F (len, dec, the
 * double); read too: 0x01 to 0x05 (unsigned and signed bytes, 16 and 32 bits, no width), 0x14 (unsigned 16 bits,
 * len), 0x15 (32 bits, len), 0x09 (a double), 0x1B (an 80-bit double). Integers take the smallest code their value
 * fits, by the same ranges as above. */
#ifndef XB_FLEX_H
#define XB_FLEX_H

#include "xbrt_int.h"

#define XB_FLEX_TEXT 1
#define XB_FLEX_DEPTH 256            /* arrays nested deeper are not stored, nor read */
#define XB_FLEX_COUNT_MAX UINT16_MAX /* an array's items, a string's bytes in an array */
#define XB_FLEX_ITEM_MOST 11         /* the bytes of an array's item of a fixed size, at most (a number's) */

/* The writer of values in a format of values (FlexFile's, SMT's: rdd/smt.c): a payload measured first (nothing
 * written, an array held more than once measured once), then written into bytes of the size measured, within `limit`
 * bytes. A format's form writes its root value (and gives its type) and an array's item; an array's count and items go
 * through xb_flex_put_array, which refuses an array of more than XB_FLEX_COUNT_MAX items, one holding itself, one
 * nested deeper than XB_FLEX_DEPTH, and one past the limit. */
typedef struct xb_flex_writer xb_flex_writer;

/* The arrays being written, from the innermost out. */
typedef struct xb_flex_chain {
  const xb_array *array;
  const struct xb_flex_chain *up;
} xb_flex_chain;

typedef struct xb_flex_form {
  int (*root)(xb_flex_writer *w, const xb_item *v, uint32_t *type);
  int (*item)(xb_flex_writer *w, const xb_item *v, const xb_flex_chain *up, unsigned depth);
} xb_flex_form;

/* Room for `n` more bytes: their place (measuring: a scratch place for at most XB_FLEX_ITEM_MOST bytes, else NULL). */
unsigned char *xb_flex_room(xb_flex_writer *w, size_t n);
void xb_flex_put_byte(xb_flex_writer *w, unsigned b);
void xb_flex_put_bytes(xb_flex_writer *w, const void *p, size_t n);
/* An array's count (little-endian 16 bits) and its items, each element read once; 0 when it is refused. */
int xb_flex_put_array(xb_flex_writer *w, const xb_array *a, const xb_flex_chain *up, unsigned depth);
/* Whether form `f` holds `v` in at most `limit` bytes, and their count in *len. */
int xb_flex_measure(const xb_flex_form *f, const xb_item *v, uint64_t limit, size_t *len);
/* `v` by form `f` as its type and payload (malloc'ed, of the size xb_flex_measure gives); 0 for a value it does not
 * hold within `limit`. */
int xb_flex_write(const xb_flex_form *f, const xb_item *v, uint64_t limit, uint32_t *type, unsigned char **bytes,
                  size_t *len);

/* Whether the format stores `v` in at most `limit` payload bytes (what the memo file still holds), and their count in
 * *len, measured without writing them (an array held more than once measured once): a string, NIL, a logical, a date
 * of 32 bits, a number, or an array of at most 65535 items, its strings at most 65535 bytes, not holding itself,
 * nested at most XB_FLEX_DEPTH deep (its items of other types are stored as NIL, as Clipper stores a codeblock
 * there). */
int xb_flex_size(const xb_item *v, uint64_t limit, size_t *len);
/* `v` as its type and payload (malloc'ed, of the size xb_flex_size measures), each array element read once; 0 for a
 * value the format does not hold within `limit`. */
int xb_flex_encode(const xb_item *v, uint64_t limit, uint32_t *type, unsigned char **bytes, size_t *len);
/* The value of a memo of `type` from its `n` payload bytes into `r`, a root (an array is made in it): 0 for a type
 * that is no value's or bytes that are not one. */
int xb_flex_decode(xb_ctx *ctx, uint32_t type, const unsigned char *p, size_t n, xb_item *r);
/* The bytes a decode of values reads (FlexFile's, SMT's: rdd/smt.c): `p` up to `end`, and the items the arrays read so
 * far still have to come (each takes a byte at least, so that an array's count is checked against the bytes the
 * others leave). */
typedef struct xb_flex_cursor {
  const unsigned char *p, *end;
  size_t owed;
} xb_flex_cursor;

/* Whether `n` more items can come after the ones owed: then they are owed too. */
static inline int xb_flex_owe(xb_flex_cursor *c, size_t n) {
  size_t left = (size_t)(c->end - c->p);
  if (left < c->owed || left - c->owed < n) return 0;
  c->owed += n;
  return 1;
}

/* The next `n` bytes at `*at`, taken: 0 past the end. */
static inline int xb_flex_take(xb_flex_cursor *c, size_t n, const unsigned char **at) {
  if ((size_t)(c->end - c->p) < n) return 0;
  *at = c->p;
  c->p += n;
  return 1;
}

/* Whether the format holds a date's Julian day (32 bits). */
static inline int xb_flex_date_held(const xb_item *v) { return v->v.i >= 0 && v->v.i <= UINT32_MAX; }

/* A number's width (its integer columns) from the whole width `len` it is stored with, the point and the `dec`
 * decimals counted (0: the default). */
static inline uint16_t xb_flex_width_of(unsigned len, unsigned dec) {
  return (uint16_t)(!len || !dec ? len : len > dec + 1 ? len - dec - 1 : 0);
}

/* Whether `type` is a value's (a memo a record may point at; not the free list's page or a free area). */
int xb_flex_is_value(uint32_t type);
/* The type letter dbInfo( DBI_BLOB_DIRECT_TYPE ) gives for a memo of `type`, as Clipper's: "C" text, "A" an array,
 * "U" NIL, "E" any other value. */
const char *xb_flex_type_letter(uint32_t type);

#endif

/* HiPer-SEEK full-text indexes (docs/rdd.md#hiper-seek-indexes): the .hsx file, the indexes a flow has open (by
 * handle, from 0), the hs_*() functions and their CA-Clipper names, the cfts*() ones. */
#include "rdd/rdd.h"

#include "core/codepage.h"
#include "core/file.h"
#include "core/shared_file.h"

#include <stdlib.h>
#include <string.h>

/* The file: a header of HSX_HEAD bytes, then an entry per text indexed, entry n (from 1) at HSX_HEAD + (n - 1) * the
 * entry's size. The header, little-endian: the number of entries (4 bytes; readers count them from the file's size),
 * the entry's size (4: 16, 32 or 64 bytes), its base-2 logarithm (4), 1 when the index ignores case (2), the
 * character filter (2), 1 when pairs of letters take their bits from letter_pair_bits (4); from HSX_KEY_AT the key
 * expression's text, NUL-ended, at most HSX_KEY_MAX bytes (zeros without one; the header's last byte is always 0).
 * An entry is a signature of its text: each pair of adjacent characters sets a bit (pair_bit), bit k being byte
 * k / 8's 0x80 >> k % 8; bit 0, never a pair's, is the entry's deleted mark. A text can hold a search's characters
 * only if its entry has every bit the search's has. */
#define HSX_EXT ".hsx"
enum {
  HSX_HEAD = 512,
  HSX_AT_SIZE = 4,
  HSX_AT_SHIFT = 8,
  HSX_AT_CASE = 12,
  HSX_AT_FILTER = 14,
  HSX_AT_PAIRS = 16,
  HSX_KEY_AT = 20,
  HSX_KEY_MAX = HSX_HEAD - HSX_KEY_AT - 1,
  HSX_ENTRY_MIN = 16,
  HSX_ENTRY_MAX = 64,
  HSX_PAIR_BITS = 256, /* the bits the letter pairs' table needs */
  HSX_LETTERS = 26     /* A to Z, the letters of a pair the table gives */
};
#define HSX_DELETED 0x80u /* the deleted mark in an entry's first byte */
#define HSX_PAIR_FACTOR 78u /* bit of a pair c1, c2 (not two letters): (c1 + c2 * 78) mod (bits - 1) + 1, 2 for 1 */

/* Character filters 1 to 3: every character as 7-bit ASCII, control characters as blanks; the bytes as they are (2);
 * the bytes as they are, ignoring case by the codepage's (SET CODEPAGE) instead of ASCII's. */
enum { HSX_FILTER_ASCII = 1, HSX_FILTER_CODEPAGE = 3 };
/* What hs_Verify() looks for: the text starting with the value, ending with it, holding each of its words, holding
 * it (any other number too). */
enum { HS_VERIFY_START = 1, HS_VERIFY_END = 2, HS_VERIFY_WORDS = 3 };
/* hs_Open()'s modes (0 to 3): bit 0 exclusive, bit 1 read-only; another number is the default, shared read-only. */
enum { HSX_MODE_EXCLUSIVE = 1, HSX_MODE_READONLY = 2, HSX_MODE_MOST = 3, HSX_MODE_DEFAULT = HSX_MODE_READONLY };
/* Key sizes 1 to 3 (entries of 16 << (size - 1) bytes); another is the default. A new index takes letter pairs at
 * key size HSX_PAIRS_KEY_SIZE alone (entries of HSX_PAIR_BITS bits). */
enum { HSX_KEY_SIZE_MOST = 3, HSX_KEY_SIZE_DEFAULT = 2, HSX_PAIRS_KEY_SIZE = 2 };
/* The buffer of entries read ahead and written behind: a number of KB (0: the default), within these bytes. */
enum { HSX_BUFFER_DEFAULT = 16384, HSX_BUFFER_MIN = 512, HSX_BUFFER_MAX = 64536, HSX_KB = 1024 };

/* The functions' results: from 0 a value (a handle, a count, a record, 1 for done or yes, 0 for no), below 0 these
 * errors, as HiPer-SEEK numbers them. */
enum {
  HS_NO = 0,
  HS_YES = 1,
  HS_E_CREATE = -1,
  HS_E_HEADER = -3,
  HS_E_READ = -5,
  HS_E_WRITE = -6,
  HS_E_NO_ENTRY = -7,
  HS_E_DELETED = -8,
  HS_E_NOT_DELETED = -9,
  HS_E_OPEN = -10,
  HS_E_EMPTY = -13,
  HS_E_ARGUMENT = -16,
  HS_E_HANDLE = -18,
  HS_E_LOCK = -20,
  HS_E_UNLOCK = -22,
  HS_E_NO_TABLE = -24,
  HS_E_TABLE = -25
};

/* The bit (from 0) a pair of capital letters sets in an entry of HSX_PAIR_BITS bits when the index takes letter pairs,
 * by first letter (a row), then second: as observed in the files the reference writes, an entry per pair holding that
 * pair alone (tests/run/rdd_hsx_pairs.prg prints them; docs/rdd.md#hiper-seek-indexes). */
static const unsigned char letter_pair_bits[HSX_LETTERS * HSX_LETTERS] = {
    /* A */ 0x07, 0x66, 0xDE, 0xB9, 0x13, 0x30, 0xA7, 0x04, 0xAD, 0x04, 0x4F, 0xFB, 0xC2,
            0xFA, 0x07, 0xBB, 0x07, 0xFB, 0xD1, 0xF9, 0x29, 0x65, 0x27, 0x1D, 0x47, 0x28,
    /* B */ 0x9C, 0x03, 0x07, 0x07, 0x95, 0x07, 0x07, 0x07, 0xAC, 0x07, 0x07, 0x64, 0x07,
            0x07, 0x94, 0x07, 0x07, 0x6B, 0x26, 0x07, 0x7E, 0x07, 0x07, 0x07, 0x07, 0x07,
    /* C */ 0xEA, 0x07, 0x26, 0x07, 0xE5, 0x07, 0x07, 0xD0, 0x91, 0x07, 0x74, 0x6A, 0x07,
            0x07, 0xFD, 0x07, 0x07, 0xA6, 0x28, 0xED, 0x81, 0x07, 0x07, 0x07, 0x3F, 0x04,
    /* D */ 0x7D, 0x04, 0x04, 0x1D, 0xFD, 0x07, 0x1C, 0x07, 0xE2, 0x07, 0x07, 0x03, 0x03,
            0x04, 0x80, 0x07, 0x07, 0x7C, 0x2C, 0x04, 0x73, 0x07, 0x04, 0x07, 0x25, 0x07,
    /* E */ 0xC1, 0x25, 0xEC, 0xC6, 0x72, 0x5E, 0x69, 0x03, 0x2C, 0x07, 0x04, 0xF5, 0x9F,
            0xFB, 0x5D, 0x97, 0x24, 0xF8, 0xFD, 0xFC, 0x24, 0x46, 0x1C, 0x93, 0x13, 0x04,
    /* F */ 0x5C, 0x07, 0x07, 0x07, 0x7B, 0x4E, 0x07, 0x07, 0xB4, 0x07, 0x07, 0x96, 0x07,
            0x07, 0x7A, 0x07, 0x07, 0x68, 0x04, 0x23, 0x37, 0x07, 0x07, 0x07, 0x07, 0x07,
    /* G */ 0x79, 0x07, 0x07, 0x07, 0xC3, 0x07, 0x02, 0x56, 0x4D, 0x07, 0x07, 0x55, 0x02,
            0x4C, 0x37, 0x07, 0x07, 0xB3, 0x1B, 0x04, 0x36, 0x07, 0x07, 0x07, 0x3F, 0x07,
    /* H */ 0xC5, 0x07, 0x07, 0x07, 0xE4, 0x07, 0x07, 0x07, 0xA4, 0x07, 0x07, 0x12, 0x04,
            0x01, 0xDC, 0x07, 0x07, 0x63, 0x07, 0x3E, 0x23, 0x07, 0x07, 0x07, 0xA9, 0x07,
    /* I */ 0xC0, 0x62, 0xFA, 0xCF, 0x9B, 0x8F, 0x9E, 0x01, 0x07, 0x07, 0x01, 0xD4, 0xA3,
            0xF8, 0xFA, 0x61, 0x07, 0xB2, 0xE1, 0xFC, 0x8E, 0x78, 0x07, 0x04, 0x07, 0x54,
    /* J */ 0x04, 0x07, 0x07, 0x07, 0x22, 0x07, 0x07, 0x06, 0x06, 0x06, 0x06, 0x06, 0x06,
            0x06, 0x0F, 0x06, 0x06, 0x06, 0x06, 0x06, 0x22, 0x06, 0x06, 0x06, 0x06, 0x06,
    /* K */ 0x0F, 0x06, 0x06, 0x06, 0x87, 0x06, 0x06, 0x06, 0x45, 0x06, 0x06, 0x04, 0x06,
            0x0E, 0x0E, 0x06, 0x06, 0x06, 0x0E, 0x06, 0x06, 0x06, 0x06, 0x06, 0x1B, 0x06,
    /* L */ 0xFD, 0x04, 0x0D, 0x3E, 0xFB, 0x12, 0x04, 0x06, 0xFF, 0x06, 0x1A, 0xD5, 0x11,
            0x06, 0xEE, 0x0D, 0x06, 0x06, 0x53, 0xA2, 0x9A, 0x0C, 0x06, 0x06, 0x86, 0x06,
    /* M */ 0xD8, 0x36, 0x06, 0x06, 0xFE, 0x06, 0x06, 0x06, 0xE7, 0x06, 0x06, 0x06, 0x44,
            0x0C, 0xDF, 0x8C, 0x06, 0x06, 0x04, 0x06, 0x92, 0x06, 0x06, 0x06, 0x04, 0x06,
    /* N */ 0xE6, 0x06, 0xCC, 0xCA, 0xFC, 0x35, 0xF6, 0x06, 0xE3, 0x04, 0x35, 0x04, 0x04,
            0x2B, 0xCD, 0x04, 0x06, 0x0B, 0xC9, 0xFB, 0x4B, 0x34, 0x0B, 0x06, 0x21, 0x04,
    /* O */ 0x4A, 0x60, 0xA1, 0xAB, 0x21, 0x49, 0xA8, 0x11, 0x85, 0x04, 0x0A, 0xF3, 0xF4,
            0xF8, 0x52, 0xDB, 0x06, 0xFA, 0xD2, 0xD7, 0xBF, 0x34, 0x77, 0x33, 0x20, 0x04,
    /* P */ 0xBA, 0x06, 0x06, 0x06, 0xE8, 0x06, 0x06, 0xE0, 0xA0, 0x06, 0x06, 0xBE, 0x06,
            0x06, 0xD9, 0x1A, 0x06, 0xBD, 0x20, 0x5A, 0x43, 0x06, 0x06, 0x06, 0x33, 0x06,
    /* Q */ 0x06, 0x06, 0x06, 0x06, 0x06, 0x06, 0x06, 0x06, 0x06, 0x06, 0x06, 0x06, 0x06,
            0x06, 0x06, 0x06, 0x06, 0x06, 0x06, 0x6F, 0x06, 0x06, 0x06, 0x06, 0x06, 0x06,
    /* R */ 0xF9, 0x59, 0x75, 0x71, 0xFA, 0x2F, 0x6E, 0x2F, 0xFC, 0x06, 0x2E, 0x19, 0xC7,
            0x70, 0xF9, 0x6D, 0x06, 0x8B, 0xB7, 0x90, 0x8A, 0x32, 0x0A, 0x06, 0x99, 0x06,
    /* S */ 0x51, 0x06, 0xAF, 0x05, 0xDA, 0x09, 0x05, 0xAA, 0xF7, 0x05, 0x2B, 0x42, 0x32,
            0x10, 0xCE, 0xB1, 0x04, 0x05, 0xB0, 0xFC, 0xB6, 0x05, 0x09, 0x05, 0x3D, 0x05,
    /* T */ 0xF2, 0x05, 0x10, 0x04, 0xF9, 0x05, 0x05, 0xDD, 0xF8, 0x05, 0x05, 0x19, 0x08,
            0x05, 0xF1, 0x05, 0x05, 0xFA, 0x31, 0x84, 0x98, 0x05, 0x04, 0x05, 0xB5, 0x04,
    /* U */ 0x50, 0x5F, 0x58, 0x3D, 0x3C, 0x08, 0x2E, 0x05, 0x3C, 0x05, 0x05, 0xD6, 0xC4,
            0xB8, 0x2D, 0x83, 0x05, 0xCB, 0xBC, 0xAE, 0x05, 0x05, 0x05, 0x04, 0x05, 0x05,
    /* V */ 0x89, 0x05, 0x05, 0x05, 0xC8, 0x05, 0x05, 0x05, 0x82, 0x05, 0x05, 0x05, 0x05,
            0x05, 0x31, 0x05, 0x05, 0x05, 0x05, 0x05, 0x04, 0x05, 0x05, 0x05, 0x05, 0x05,
    /* W */ 0x88, 0x05, 0x05, 0x05, 0x41, 0x05, 0x05, 0x1F, 0x3B, 0x05, 0x04, 0x04, 0x05,
            0x17, 0x3A, 0x05, 0x05, 0x04, 0x04, 0x05, 0x05, 0x05, 0x05, 0x05, 0x05, 0x05,
    /* X */ 0x04, 0x05, 0x17, 0x05, 0x1F, 0x05, 0x05, 0x05, 0x18, 0x05, 0x05, 0x05, 0x05,
            0x05, 0x16, 0x16, 0x05, 0x05, 0x05, 0x2D, 0x05, 0x05, 0x05, 0x05, 0x1E, 0x05,
    /* Y */ 0x1E, 0x15, 0x2A, 0x48, 0x15, 0x05, 0x04, 0x05, 0x04, 0x04, 0x04, 0x7F, 0x14,
            0x67, 0x14, 0x57, 0x04, 0x40, 0x6C, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04,
    /* Z */ 0x2A, 0x04, 0x04, 0x04, 0x38, 0x04, 0x04, 0x04, 0x18, 0x04, 0x04, 0x04, 0x04,
            0x04, 0x29, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04, 0x04, 0x03, 0x04
};

/* An open index. `count` is its entries as known (shared: read again from the file's size where it matters). The
 * buffer holds `bufLen` entries from entry `bufFirst` (0: none), `bufDirty` when they changed since read; shared, it
 * lasts one operation, and one that writes reads a single entry (all of them are written back). `key` is the key
 * expression (a block, a root through xb_hsx_mark; NIL: none), `keyText` its text when it was given as one (kept in
 * the header). `pins`: code running blocks over it (hs_Close() meanwhile closes it and the last unpin frees it). */
typedef struct hsx_index {
  xb_shared *s;
  xb_file f;
  uint32_t size;
  int ignoreCase, filter, pairs;
  int shared, readonly;
  int locked; /* shared: an operation that writes holds the header's lock */
  uint32_t count;
  int headDirty;
  unsigned char *buf;
  uint32_t bufMax, bufFirst, bufLen;
  int bufDirty;
  char *search; /* hs_Set()'s value (malloc'ed, NULL before one); its entry; the last entry hs_Next() looked at */
  size_t searchLen;
  unsigned char want[HSX_ENTRY_MAX];
  uint32_t at;
  char *keyText;
  xb_item key;
  uint32_t pins;
  int closed;
} hsx_index;

/* A flow's indexes (xb_env.hsx): by handle, NULL where none is open. */
struct xb_hsx_set {
  hsx_index **at;
  uint32_t cap;
};

/* The case and filter a text is read with, and the codepage that may fold its case. */
typedef struct hsx_reading {
  int ignoreCase, filter;
  const xb_codepage *cp;
} hsx_reading;

static hsx_reading reading_of(xb_ctx *ctx, const hsx_index *ix) {
  hsx_reading r = {ix->ignoreCase, ix->filter, xb_codepage_of(ctx)};
  return r;
}

/* A character in the case the reading compares it in. */
static unsigned folded(const hsx_reading *r, unsigned c) {
  if (!r->ignoreCase) return c;
  if (r->filter == HSX_FILTER_CODEPAGE && r->cp->upper) return r->cp->upper[c];
  return (unsigned char)xb_ascii_upper((char)c);
}

/* A character as a pair's bit takes it: folded, then filtered. */
static unsigned signed_char(const hsx_reading *r, unsigned c) {
  c = folded(r, c);
  if (r->filter == HSX_FILTER_ASCII) {
    c &= 0x7F;
    if (c < ' ' || c == 0x7F) c = ' ';
  }
  return c;
}

/* The bit, from 1, the pair c1, c2 sets in an entry of `bits` bits; 0 for none (a blank or a NUL in it). */
static uint32_t pair_bit(unsigned c1, unsigned c2, uint32_t bits, int pairs) {
  if (c1 == ' ' || c2 == ' ' || !c1 || !c2) return 0;
  if (pairs && c1 >= 'A' && c1 <= 'Z' && c2 >= 'A' && c2 <= 'Z')
    return letter_pair_bits[(c1 - 'A') * HSX_LETTERS + c2 - 'A'] + 1u;
  uint32_t b = (c1 + c2 * HSX_PAIR_FACTOR) % (bits - 1) + 1;
  return b == 1 ? 2 : b;
}

/* The entry of `n` bytes of text into `e` (the index's size), not deleted. */
static void sign(const hsx_index *ix, const hsx_reading *r, const char *s, size_t n, unsigned char *e) {
  uint32_t bits = ix->size * 8;
  int pairs = ix->pairs && bits >= HSX_PAIR_BITS;
  memset(e, 0, ix->size);
  if (!n) return;
  unsigned c1 = signed_char(r, (unsigned char)s[0]);
  for (size_t i = 1; i < n; ++i) {
    unsigned c2 = signed_char(r, (unsigned char)s[i]);
    uint32_t b = pair_bit(c1, c2, bits, pairs);
    if (b--) e[b >> 3] |= (unsigned char)(0x80u >> (b & 7));
    c1 = c2;
  }
}

/* Whether `n` bytes of `text` from `at` equal `sub`'s, compared as the reading folds them. */
static int same_at(const hsx_reading *r, const char *sub, size_t n, const char *text) {
  for (size_t i = 0; i < n; ++i)
    if (folded(r, (unsigned char)sub[i]) != folded(r, (unsigned char)text[i])) return 0;
  return 1;
}

/* Whether `text` holds `sub` (none: no). */
static int holds(const hsx_reading *r, const char *sub, size_t nsub, const char *text, size_t n) {
  if (!nsub) return 0;
  for (size_t at = 0; at + nsub <= n; ++at)
    if (same_at(r, sub, nsub, text + at)) return 1;
  return 0;
}

/* hs_Verify()'s test of `text` against `sub` (`type`: HS_VERIFY_*, another number a phrase anywhere). */
static int verified(const hsx_reading *r, const char *text, size_t n, const char *sub, size_t nsub, int64_t type) {
  if (type == HS_VERIFY_WORDS) {
    int any = 0;
    for (size_t i = 0; i < nsub;) {
      while (i < nsub && sub[i] == ' ') ++i;
      size_t start = i;
      while (i < nsub && sub[i] != ' ') ++i;
      if (i == start) continue;
      if (!holds(r, sub + start, i - start, text, n)) return 0;
      any = 1;
    }
    return any;
  }
  if (!nsub || nsub > n) return 0;
  if (type == HS_VERIFY_START) return same_at(r, sub, nsub, text);
  if (type == HS_VERIFY_END) return same_at(r, sub, nsub, text + n - nsub);
  return holds(r, sub, nsub, text, n);
}

static int64_t entry_pos(const hsx_index *ix, uint32_t n) { return HSX_HEAD + (int64_t)(n - 1) * ix->size; }

/* The entries the file holds now: 0 after an error. */
static uint32_t file_count(hsx_index *ix) {
  int32_t err;
  int64_t size = xb_platform_file_seek(ix->f, 0, FS_END, &err);
  if (size <= HSX_HEAD) return 0;
  int64_t n = (size - HSX_HEAD) / ix->size;
  return n > UINT32_MAX ? UINT32_MAX : (uint32_t)n;
}

static int write_header(hsx_index *ix) {
  unsigned char h[HSX_HEAD];
  memset(h, 0, sizeof h);
  uint32_t shift = 0;
  while ((1u << shift) < ix->size) ++shift;
  xb_put_le32(h, ix->count);
  xb_put_le32(h + HSX_AT_SIZE, ix->size);
  xb_put_le32(h + HSX_AT_SHIFT, shift);
  xb_put_le16(h + HSX_AT_CASE, (uint16_t)(ix->ignoreCase ? 1 : 0));
  xb_put_le16(h + HSX_AT_FILTER, (uint16_t)ix->filter);
  xb_put_le32(h + HSX_AT_PAIRS, ix->pairs ? 1u : 0u);
  if (ix->keyText) {
    size_t n = strlen(ix->keyText);
    memcpy(h + HSX_KEY_AT, ix->keyText, n > HSX_KEY_MAX ? HSX_KEY_MAX : n);
  }
  int32_t err;
  if (!xb_platform_file_write_at(ix->f, 0, h, sizeof h, &err)) return HS_E_HEADER;
  ix->headDirty = 0;
  return HS_YES;
}

static int flush_buffer(hsx_index *ix) {
  if (!ix->bufDirty) return HS_YES;
  int32_t err;
  if (!xb_platform_file_write_at(ix->f, entry_pos(ix, ix->bufFirst), ix->buf, (size_t)ix->bufLen * ix->size, &err))
    return HS_E_WRITE;
  ix->bufDirty = 0;
  return HS_YES;
}

/* Writes what the buffer and the header hold. */
static int flush_all(hsx_index *ix) {
  int r = flush_buffer(ix);
  return r == HS_YES && ix->headDirty ? write_header(ix) : r;
}

/* Shared, the start of an operation: what the buffer holds may be stale. */
static void fresh(hsx_index *ix) {
  if (ix->shared) ix->bufFirst = ix->bufLen = 0;
}

/* Entry `n` (1 to count) through the buffer, read ahead from it when not there: in `*e`. */
static int entry_read(hsx_index *ix, uint32_t n, unsigned char **e) {
  if (n == 0 || n > ix->count) return HS_E_NO_ENTRY;
  if (!ix->bufFirst || n < ix->bufFirst || n - ix->bufFirst >= ix->bufLen) {
    int r = flush_buffer(ix);
    if (r != HS_YES) return r;
    uint32_t len = ix->locked ? 1 : ix->count - n + 1 < ix->bufMax ? ix->count - n + 1 : ix->bufMax;
    int32_t err;
    ix->bufFirst = ix->bufLen = 0;
    if (!xb_file_read_at(ix->f, entry_pos(ix, n), ix->buf, (size_t)len * ix->size, &err)) return HS_E_READ;
    ix->bufFirst = n;
    ix->bufLen = len;
  }
  *e = ix->buf + (size_t)(n - ix->bufFirst) * ix->size;
  return HS_YES;
}

/* Room in the buffer for entry `n` (1 to count + 1; count + 1 a new one), to be written over whole: in `*e`. */
static int entry_slot(hsx_index *ix, uint32_t n, unsigned char **e) {
  int within = ix->bufFirst && n >= ix->bufFirst && n - ix->bufFirst < ix->bufLen;
  int after = ix->bufFirst && n - ix->bufFirst == ix->bufLen && ix->bufLen < ix->bufMax;
  if (!within && !after) {
    int r = flush_buffer(ix);
    if (r != HS_YES) return r;
    ix->bufFirst = n;
    ix->bufLen = 0;
  }
  if (!within) ++ix->bufLen;
  *e = ix->buf + (size_t)(n - ix->bufFirst) * ix->size;
  return HS_YES;
}

/* Shared, an operation that writes: the header's bytes locked (waiting for other users; one held through an index
 * of this flow fails at once), the count read again. Read-only, no write is allowed. */
static int write_begin(hsx_index *ix) {
  if (ix->readonly) return HS_E_LOCK;
  fresh(ix);
  if (!ix->shared) return HS_YES;
  int32_t err;
  if (!xb_shared_lock(ix->s, 0, HSX_HEAD, XB_LOCK_WRITE, 1, &err)) return HS_E_LOCK;
  ix->locked = 1;
  ix->count = file_count(ix);
  return HS_YES;
}

/* Its end, `r` its result so far: shared, what it wrote reaches the file (what failed to is dropped), then the lock
 * goes. */
static int write_end(hsx_index *ix, int r) {
  if (!ix->shared) return r;
  int w = flush_all(ix);
  if (r == HS_YES) r = w;
  ix->bufFirst = ix->bufLen = 0;
  ix->bufDirty = ix->headDirty = ix->locked = 0;
  int32_t err;
  if (!xb_shared_unlock(ix->s, 0, HSX_HEAD, &err) && r == HS_YES) r = HS_E_UNLOCK;
  return r;
}

static struct xb_hsx_set *set_of(xb_ctx *ctx) {
  if (!ctx->env->hsx) {
    ctx->env->hsx = calloc(1, sizeof *ctx->env->hsx);
    if (!ctx->env->hsx) xb_gc_fatal("out of memory");
  }
  return ctx->env->hsx;
}

/* The index a handle argument names, NULL for none (`*code`: HS_E_ARGUMENT for an argument that is no number,
 * HS_E_HANDLE for a number that is no handle). */
static hsx_index *index_arg(xb_ctx *ctx, uint32_t argc, const xb_item *argv, uint32_t k, int *code) {
  if (k >= argc || !xb_is_number(&argv[k])) {
    *code = HS_E_ARGUMENT;
    return NULL;
  }
  int64_t h = xb_num_to_i64(&argv[k]);
  const struct xb_hsx_set *set = ctx->env->hsx;
  hsx_index *ix = set && h >= 0 && h < set->cap ? set->at[h] : NULL;
  *code = HS_E_HANDLE;
  return ix;
}

/* A new handle for `ix`: the lowest free. */
static int64_t handle_new(xb_ctx *ctx, hsx_index *ix) {
  struct xb_hsx_set *set = set_of(ctx);
  uint32_t h = 0;
  while (h < set->cap && set->at[h]) ++h;
  if (h == set->cap) {
    uint32_t cap = set->cap ? set->cap * 2 : 16;
    hsx_index **grown = realloc(set->at, cap * sizeof *grown);
    if (!grown) xb_gc_fatal("out of memory");
    memset(grown + set->cap, 0, (cap - set->cap) * sizeof *grown);
    set->at = grown;
    set->cap = cap;
  }
  set->at[h] = ix;
  return h;
}

static void index_free(hsx_index *ix) {
  free(ix->buf);
  free(ix->search);
  free(ix->keyText);
  free(ix);
}

/* Writes what is pending and closes the file; the index is freed unless pinned (then by its last unpin). */
static int index_close(hsx_index *ix) {
  int r = flush_all(ix);
  int32_t err;
  xb_shared_close(ix->s, &err);
  ix->closed = 1;
  xb_set_nil(&ix->key);
  if (!ix->pins) index_free(ix);
  return r;
}

static void index_unpin(hsx_index *ix) {
  if (--ix->pins == 0 && ix->closed) index_free(ix);
}

/* hs_Close()'s work, and of an index a function opened for itself. */
static int handle_close(xb_ctx *ctx, int64_t h) {
  struct xb_hsx_set *set = ctx->env->hsx;
  hsx_index *ix = set->at[h];
  set->at[h] = NULL;
  return index_close(ix);
}

static int64_t handle_of(xb_ctx *ctx, const hsx_index *ix) {
  const struct xb_hsx_set *set = ctx->env->hsx;
  int64_t h = 0;
  while (set->at[h] != ix) ++h;
  return h;
}

void xb_hsx_close_all(xb_env *env) {
  struct xb_hsx_set *set = env->hsx;
  if (!set) return;
  for (uint32_t h = 0; h < set->cap; ++h)
    if (set->at[h]) {
      hsx_index *ix = set->at[h];
      set->at[h] = NULL;
      index_close(ix);
    }
  free(set->at);
  free(set);
  env->hsx = NULL;
}

void xb_hsx_mark(xb_env *env, int (*mark)(xb_item *)) {
  const struct xb_hsx_set *set = env->hsx;
  for (uint32_t h = 0; set && h < set->cap; ++h)
    if (set->at[h]) mark(&set->at[h]->key);
}

/* The entries a buffer of `kb` KB holds (hs_Create()'s and hs_Open()'s nBufSize). */
static uint32_t buffer_entries(int64_t kb, uint32_t size) {
  int64_t bytes = kb > 0 && kb <= HSX_BUFFER_MAX / HSX_KB ? kb * HSX_KB : kb ? HSX_BUFFER_MAX : HSX_BUFFER_DEFAULT;
  if (bytes < HSX_BUFFER_MIN) bytes = HSX_BUFFER_MIN;
  if (bytes > HSX_BUFFER_MAX) bytes = HSX_BUFFER_MAX;
  uint32_t n = (uint32_t)bytes / size;
  return n ? n : 1;
}

static hsx_index *index_new(xb_shared *s, uint32_t size, int64_t kb) {
  hsx_index *ix = calloc(1, sizeof *ix);
  if (!ix) xb_gc_fatal("out of memory");
  ix->s = s;
  ix->f = xb_shared_handle(s);
  ix->size = size;
  ix->bufMax = buffer_entries(kb, size);
  ix->buf = malloc((size_t)ix->bufMax * size);
  if (!ix->buf) xb_gc_fatal("out of memory");
  xb_set_nil(&ix->key);
  return ix;
}

/* A block of an expression's text into `r` (rooted by the caller), its error trapped as Type() traps one (HiPer-SEEK
 * answers -16 to a text that does not compile, raising nothing): 0 when it is none. */
static int compiled(xb_ctx *ctx, const char *text, size_t n, xb_item *r) {
  int32_t trapped = ctx->error_trapped;
  ctx->error_trapped = 0;
  ++ctx->error_trap;
  xb_db_block_of(ctx, text, n, r);
  --ctx->error_trap;
  int ok = !ctx->error_trapped && r->type == XB_T_BLOCK;
  if (ctx->error_trapped) xb_pending_clear(ctx, XB_PENDING_TRAP);
  ctx->error_trapped = trapped;
  if (!ok) xb_set_nil(r);
  return ok;
}

/* The text of a value (a string's bytes; another value's none). */
static const char *text_of(const xb_item *v, size_t *n) {
  if (v->type != XB_T_STRING) {
    *n = 0;
    return "";
  }
  *n = v->v.s->len;
  return xb_str_data(v->v.s);
}

/* Evaluates a block into `r` (rooted by the caller) with area `a` current (pinned by the caller; NULL: in the current
 * area, or with none open): 0 after an error. */
static int evaluated(xb_ctx *ctx, xb_area *a, const xb_item *block, xb_item *r) {
  if (a) return xb_area_eval(ctx, a, block, r);
  xb_item b = *block;
  xb_gc_root_push(ctx, &b);
  xb_block_call(ctx, r, &b, 0, r); /* no arguments; argv stays a valid address */
  xb_gc_root_pop(ctx, 1);
  return !(xb_pending_get(ctx) && xb_pending(ctx));
}

/* The entry of the text `expr` gives (a string: its own; a block: its value; NULL: the index's key expression's value)
 * into `e`, evaluated in area `a` (as evaluated() takes it). With the key expression, `*deleted` (when not NULL) is
 * that area's record's deleted mark (no table: not deleted). HS_YES, HS_E_HANDLE for an index closed meanwhile (by
 * code a move ran), or HS_E_ARGUMENT without a key expression or after an error; `ix` pinned by the caller. */
static int entry_of(xb_ctx *ctx, hsx_index *ix, xb_area *a, const xb_item *expr, unsigned char *e, int *deleted) {
  if (ix->closed) return HS_E_HANDLE;
  if (!expr && ix->key.type != XB_T_BLOCK) return HS_E_ARGUMENT;
  hsx_reading rd = reading_of(ctx, ix);
  size_t n;
  if (expr && expr->type == XB_T_STRING) {
    const char *s = text_of(expr, &n);
    sign(ix, &rd, s, n, e);
    return HS_YES;
  }
  xb_item v;
  xb_set_nil(&v);
  xb_gc_root_push(ctx, &v);
  int ok = evaluated(ctx, a, expr ? expr : &ix->key, &v) && !(a && a->closed);
  if (ok && !expr && deleted) {
    xb_area *at = a ? a : xb_area_current(ctx);
    *deleted = 0;
    if (at && !at->eof) {
      ok = xb_area_load(ctx, at) && !at->closed;
      *deleted = ok && at->rdd->deleted(ctx, at);
    }
  }
  if (ok && !ix->closed) {
    const char *s = text_of(&v, &n);
    sign(ix, &rd, s, n, e);
  }
  xb_gc_root_pop(ctx, 1);
  return ok ? HS_YES : HS_E_ARGUMENT;
}

/* Adds an entry (`e`, with the deleted mark when `deleted`): its number in `*n`. */
static int add_entry(hsx_index *ix, const unsigned char *e, int deleted, uint32_t *n) {
  int r = write_begin(ix);
  if (r != HS_YES) return r;
  unsigned char *slot;
  if (ix->count == UINT32_MAX) r = HS_E_NO_ENTRY;
  else r = entry_slot(ix, ix->count + 1, &slot);
  if (r == HS_YES) {
    memcpy(slot, e, ix->size);
    if (deleted) slot[0] |= HSX_DELETED;
    ix->bufDirty = 1;
    ix->headDirty = 1;
    *n = ++ix->count;
  }
  return write_end(ix, r);
}

/* Writes entry `n` (1 to count) over whole. */
static int replace_entry(hsx_index *ix, uint32_t n, const unsigned char *e, int deleted) {
  int r = write_begin(ix);
  if (r != HS_YES) return r;
  unsigned char *slot;
  r = n == 0 || n > ix->count ? HS_E_NO_ENTRY : entry_slot(ix, n, &slot);
  if (r == HS_YES) {
    memcpy(slot, e, ix->size);
    if (deleted) slot[0] |= HSX_DELETED;
    ix->bufDirty = 1;
  }
  return write_end(ix, r);
}

/* Sets (`on`) or clears entry `n`'s deleted mark: HS_E_DELETED or HS_E_NOT_DELETED when it is so already. */
static int mark_entry(hsx_index *ix, uint32_t n, int on) {
  int r = write_begin(ix);
  if (r != HS_YES) return r;
  unsigned char *e;
  r = entry_read(ix, n, &e);
  if (r == HS_YES) {
    int was = (e[0] & HSX_DELETED) != 0;
    if (was == on) {
      r = on ? HS_E_DELETED : HS_E_NOT_DELETED;
    } else {
      e[0] = (unsigned char)(on ? e[0] | HSX_DELETED : e[0] & ~HSX_DELETED);
      ix->bufDirty = 1;
    }
  }
  return write_end(ix, r);
}

/* hs_Set()'s work: the search for `n` bytes of `s`, from the first entry. */
static int search_set(xb_ctx *ctx, hsx_index *ix, const char *s, size_t n) {
  int r = flush_all(ix);
  if (r != HS_YES) return r;
  fresh(ix);
  if (ix->shared) ix->count = file_count(ix);
  if (!ix->count) return HS_E_EMPTY;
  char *copy = malloc(n + 1);
  if (!copy) xb_gc_fatal("out of memory");
  memcpy(copy, s, n);
  copy[n] = '\0';
  free(ix->search);
  ix->search = copy;
  ix->searchLen = n;
  hsx_reading rd = reading_of(ctx, ix);
  sign(ix, &rd, s, n, ix->want);
  ix->at = 0;
  return HS_YES;
}

/* hs_Next()'s work: the next entry holding the search's bits (under SET DELETED, not deleted) in `*n`, 0 for none.
 * Through the buffer as it is: hs_Next() reads a shared file again first, hs_Filter() once, at hs_Set(). */
static int search_next(xb_ctx *ctx, hsx_index *ix, uint32_t *n) {
  *n = 0;
  if (!ix->search) return HS_YES;
  int hideDeleted = ctx->env->settings->set_deleted;
  while (ix->at < ix->count) {
    unsigned char *e;
    int r = entry_read(ix, ++ix->at, &e);
    if (r != HS_YES) return r;
    if (hideDeleted && (e[0] & HSX_DELETED)) continue;
    uint32_t i = 0;
    while (i < ix->size && (e[i] & ix->want[i]) == ix->want[i]) ++i;
    if (i == ix->size) {
      *n = ix->at;
      return HS_YES;
    }
  }
  return HS_YES;
}

/* The key size, buffer, case and filter of a new index, and its key expression: a text (compiled, kept in the
 * header) or a block. */
typedef struct hsx_spec {
  const xb_str *name;
  int64_t keySize, kb, filter;
  int ignoreCase;
  const xb_item *expr;
} hsx_spec;

/* Creates the index file (emptied when it exists and nobody uses it), open exclusive: its handle, or an error. */
static int64_t index_create(xb_ctx *ctx, const hsx_spec *sp) {
  if (!sp->name || !sp->name->len) return HS_E_ARGUMENT;
  int64_t keySize = sp->keySize >= 1 && sp->keySize <= HSX_KEY_SIZE_MOST ? sp->keySize : HSX_KEY_SIZE_DEFAULT;
  int64_t filter = sp->filter >= HSX_FILTER_ASCII && sp->filter <= HSX_FILTER_CODEPAGE ? sp->filter : HSX_FILTER_ASCII;
  xb_item key;
  xb_set_nil(&key);
  xb_gc_root_push(ctx, &key);
  const char *text = NULL;
  size_t textLen = 0;
  if (sp->expr && sp->expr->type == XB_T_STRING && sp->expr->v.s->len) {
    text = text_of(sp->expr, &textLen);
    if (!compiled(ctx, text, textLen, &key)) {
      xb_gc_root_pop(ctx, 1);
      return HS_E_ARGUMENT;
    }
  } else if (sp->expr && sp->expr->type == XB_T_BLOCK) {
    key = *sp->expr;
  }
  char *path = xb_file_new_path(ctx, xb_str_data(sp->name), sp->name->len, HSX_EXT);
  xb_shared *s;
  int32_t err;
  int ok = xb_shared_open(path, 0, 1, 1, &s, &err);
  free(path);
  if (!ok) {
    xb_gc_root_pop(ctx, 1);
    return HS_E_CREATE;
  }
  hsx_index *ix = index_new(s, (uint32_t)HSX_ENTRY_MIN << (keySize - 1), sp->kb);
  int64_t h = handle_new(ctx, ix); /* the collector reaches its key through the handles from now on */
  ix->ignoreCase = sp->ignoreCase;
  ix->filter = (int)filter;
  ix->pairs = sp->ignoreCase && keySize == HSX_PAIRS_KEY_SIZE && filter != HSX_FILTER_CODEPAGE;
  ix->key = key;
  if (text) {
    ix->keyText = malloc(textLen + 1);
    if (!ix->keyText) xb_gc_fatal("out of memory");
    memcpy(ix->keyText, text, textLen);
    ix->keyText[textLen] = '\0';
  }
  xb_gc_root_pop(ctx, 1);
  int r = write_header(ix);
  if (r != HS_YES) {
    handle_close(ctx, h);
    return r;
  }
  return h;
}

/* Reads the header of a file just opened: its entries' size and the rest; its key expression compiled. */
static int read_header(xb_ctx *ctx, hsx_index *ix, uint32_t *size) {
  unsigned char h[HSX_HEAD];
  int32_t err;
  if (!xb_file_read_at(ix->f, 0, h, sizeof h, &err)) return HS_E_READ;
  *size = xb_get_le32(h + HSX_AT_SIZE);
  if (*size != HSX_ENTRY_MIN && *size != HSX_ENTRY_MIN * 2 && *size != HSX_ENTRY_MAX) return HS_E_READ;
  ix->ignoreCase = xb_get_le16(h + HSX_AT_CASE) != 0;
  ix->filter = xb_get_le16(h + HSX_AT_FILTER);
  ix->pairs = xb_get_le32(h + HSX_AT_PAIRS) != 0;
  if (h[HSX_KEY_AT] >= ' ') {
    const unsigned char *end = memchr(h + HSX_KEY_AT, '\0', HSX_KEY_MAX);
    size_t n = end ? (size_t)(end - (h + HSX_KEY_AT)) : HSX_KEY_MAX;
    ix->keyText = malloc(n + 1);
    if (!ix->keyText) xb_gc_fatal("out of memory");
    memcpy(ix->keyText, h + HSX_KEY_AT, n);
    ix->keyText[n] = '\0';
    if (!compiled(ctx, ix->keyText, n, &ix->key)) return HS_E_ARGUMENT;
  }
  return HS_YES;
}

/* Opens an index file (found as USE finds a table: SET DEFAULT, SET PATH) in a mode of hs_Open(): its handle. */
static int64_t index_open(xb_ctx *ctx, const xb_str *name, int64_t kb, int64_t mode) {
  if (!name || !name->len) return HS_E_ARGUMENT;
  if (mode < 0 || mode > HSX_MODE_MOST) mode = HSX_MODE_DEFAULT;
  int readonly = (mode & HSX_MODE_READONLY) != 0, shared = !(mode & HSX_MODE_EXCLUSIVE);
  char *path = xb_file_found_path(ctx, xb_str_data(name), name->len, HSX_EXT);
  xb_shared *s;
  int32_t err;
  int ok = xb_shared_open(path, readonly, !shared, 0, &s, &err);
  free(path);
  if (!ok) return HS_E_OPEN;
  hsx_index *probe = index_new(s, HSX_ENTRY_MIN, 0); /* its buffer sized once the header tells the entries' size */
  int64_t h = handle_new(ctx, probe); /* the collector reaches the key compiled into it through the handles */
  probe->shared = shared;
  probe->readonly = readonly;
  uint32_t size = HSX_ENTRY_MIN;
  int r;
  if (shared && !xb_shared_lock(s, 0, HSX_HEAD, XB_LOCK_READ, 1, &err)) {
    r = HS_E_LOCK;
  } else {
    r = read_header(ctx, probe, &size);
    if (shared && !xb_shared_unlock(s, 0, HSX_HEAD, &err) && r == HS_YES) r = HS_E_UNLOCK;
  }
  if (r != HS_YES) {
    handle_close(ctx, h);
    return r;
  }
  free(probe->buf);
  probe->size = size;
  probe->bufMax = buffer_entries(kb, size);
  probe->buf = malloc((size_t)probe->bufMax * size);
  if (!probe->buf) xb_gc_fatal("out of memory");
  probe->count = file_count(probe);
  return h;
}


/* Argument k as an integer (truncated), 0 when it is no number: what HiPer-SEEK's C takes. */
static int64_t int_arg(uint32_t argc, const xb_item *argv, uint32_t k) { return xb_num_arg(argc, argv, k, 0); }

/* A logical argument that is .T. unless given as .F. (any other value counts as none). */
static int true_unless_false(uint32_t argc, const xb_item *argv, uint32_t k) {
  return !(k < argc && argv[k].type == XB_T_LOGICAL && !argv[k].v.l);
}

/* An expression argument (a string or a block), NULL for none. */
static const xb_item *expr_arg(uint32_t argc, const xb_item *argv, uint32_t k) {
  return k < argc && (argv[k].type == XB_T_STRING || argv[k].type == XB_T_BLOCK) ? &argv[k] : NULL;
}

/* A record number argument (1 to the entries; another is out of bounds), `*n`: 0 when it is no number. */
static int record_arg(uint32_t argc, const xb_item *argv, uint32_t k, uint32_t *n) {
  if (k >= argc || !xb_is_number(&argv[k])) return 0;
  int64_t v = xb_num_to_i64(&argv[k]);
  *n = v < 1 || v > UINT32_MAX ? 0 : (uint32_t)v;
  return 1;
}

/* hs_Create( cFile, [nBufSize], [nKeySize], [lCase], [nFilter], [xExpr] ): a new empty index, open exclusive. */
void xbf_HS_CREATE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  hsx_spec sp = {xb_db_str_arg(argc, argv, 0), int_arg(argc, argv, 2), int_arg(argc, argv, 1),
                 int_arg(argc, argv, 4), true_unless_false(argc, argv, 3), argc > 5 ? &argv[5] : NULL};
  xb_set_int(ret, index_create(ctx, &sp));
}

/* hs_Open( cFile, [nBufSize], [nOpenMode] ). */
void xbf_HS_OPEN(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_int(ret, index_open(ctx, xb_db_str_arg(argc, argv, 0), int_arg(argc, argv, 1),
                           xb_num_arg(argc, argv, 2, HSX_MODE_DEFAULT)));
}

/* hs_Close( nHandle ): 1, or the error of writing what was pending (closed all the same). */
void xbf_HS_CLOSE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  int code;
  hsx_index *ix = index_arg(ctx, argc, argv, 0, &code);
  xb_set_int(ret, ix ? handle_close(ctx, handle_of(ctx, ix)) : code);
}

/* hs_Add() (`replace` 0) and hs_Replace(): an entry made of xExpr (argument 1; without it the key expression's value
 * in the current area, with the record's deleted mark unless lDeleted is given) and lDeleted, added or written over
 * entry nRecord (argument 2). Before the expression is evaluated, as HiPer-SEEK's order of checks gives: hs_Add()
 * needs an expression, a read-only index takes no write, and hs_Replace()'s entry must be there. */
static void put_entry(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv, int replace) {
  int code;
  hsx_index *ix = index_arg(ctx, argc, argv, 0, &code);
  uint32_t n = 0;
  if (!ix || (replace && !record_arg(argc, argv, 2, &n))) {
    xb_set_int(ret, ix ? HS_E_ARGUMENT : code);
    return;
  }
  const xb_item *expr = expr_arg(argc, argv, 1);
  uint32_t delK = replace ? 3 : 2;
  int deleted = xb_db_logical_arg(argc, argv, delK);
  int *fromRecord = argc > delK && argv[delK].type == XB_T_LOGICAL ? NULL : &deleted;
  if (replace && ix->shared && n > ix->count) ix->count = file_count(ix);
  int r = HS_YES;
  if (!replace && !expr && ix->key.type != XB_T_BLOCK) r = HS_E_ARGUMENT;
  else if (ix->readonly) r = HS_E_LOCK;
  else if (replace && (n == 0 || n > ix->count)) r = HS_E_NO_ENTRY;
  if (r != HS_YES) {
    xb_set_int(ret, r);
    return;
  }
  unsigned char e[HSX_ENTRY_MAX];
  ++ix->pins;
  r = entry_of(ctx, ix, NULL, expr, e, fromRecord);
  if (r == HS_YES && ix->closed) r = HS_E_HANDLE;
  else if (r == HS_YES) r = replace ? replace_entry(ix, n, e, deleted) : add_entry(ix, e, deleted, &n);
  index_unpin(ix);
  xb_set_int(ret, r == HS_YES && !replace ? (int64_t)n : r);
}

/* hs_Add( nHandle, [xExpr], [lDeleted] ): the new entry's number. */
void xbf_HS_ADD(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { put_entry(ctx, ret, argc, argv, 0); }

/* hs_Replace( nHandle, [xExpr], nRecord, [lDeleted] ): entry nRecord made anew, as hs_Add() makes one: 1. */
void xbf_HS_REPLACE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { put_entry(ctx, ret, argc, argv, 1); }

/* hs_IfDel( nHandle, nRecord ): 1 when entry nRecord is marked deleted, else 0. */
void xbf_HS_IFDEL(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  int code;
  hsx_index *ix = index_arg(ctx, argc, argv, 0, &code);
  uint32_t n;
  if (!ix || !record_arg(argc, argv, 1, &n)) {
    xb_set_int(ret, ix ? HS_E_ARGUMENT : code);
    return;
  }
  fresh(ix);
  if (ix->shared && n > ix->count) ix->count = file_count(ix);
  unsigned char *e;
  int r = entry_read(ix, n, &e);
  xb_set_int(ret, r == HS_YES ? (e[0] & HSX_DELETED ? HS_YES : HS_NO) : r);
}

static void deletion(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv, int on) {
  int code;
  hsx_index *ix = index_arg(ctx, argc, argv, 0, &code);
  uint32_t n;
  if (!ix || !record_arg(argc, argv, 1, &n)) xb_set_int(ret, ix ? HS_E_ARGUMENT : code);
  else xb_set_int(ret, mark_entry(ix, n, on));
}

/* hs_Delete( nHandle, nRecord ), hs_Undelete( nHandle, nRecord ): entry nRecord's deleted mark set, cleared. */
void xbf_HS_DELETE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { deletion(ctx, ret, argc, argv, 1); }
void xbf_HS_UNDELETE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { deletion(ctx, ret, argc, argv, 0); }

/* hs_KeyCount( nHandle ): the entries (shared: as the file holds them now). */
void xbf_HS_KEYCOUNT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  int code;
  hsx_index *ix = index_arg(ctx, argc, argv, 0, &code);
  if (ix && ix->shared) ix->count = file_count(ix);
  xb_set_int(ret, ix ? (int64_t)ix->count : code);
}

/* hs_Set( nHandle, cValue ): the search hs_Next() makes, from the first entry. */
void xbf_HS_SET(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  int code;
  hsx_index *ix = index_arg(ctx, argc, argv, 0, &code);
  const xb_str *s = xb_db_str_arg(argc, argv, 1);
  if (!s) xb_set_int(ret, HS_E_ARGUMENT);
  else xb_set_int(ret, ix ? search_set(ctx, ix, xb_str_data(s), s->len) : code);
}

/* hs_Next( nHandle ): the next entry that may hold hs_Set()'s value, 0 after the last (or before any hs_Set()). */
void xbf_HS_NEXT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  int code;
  hsx_index *ix = index_arg(ctx, argc, argv, 0, &code);
  uint32_t n = 0;
  if (ix && ix->shared) {
    fresh(ix);
    ix->count = file_count(ix);
  }
  int r = ix ? search_next(ctx, ix, &n) : code;
  xb_set_int(ret, r == HS_YES ? (int64_t)n : r);
}

/* The text a source of hs_Verify() gives into `v` (rooted by the caller): a block's value, a string; NULL: the key
 * expression's value (none without one). 0 when there is none, or after an error. */
static int source_text(xb_ctx *ctx, const hsx_index *ix, const xb_item *src, xb_item *v) {
  if (src && src->type == XB_T_BLOCK) return evaluated(ctx, NULL, src, v);
  if (src && src->type == XB_T_STRING) {
    *v = *src;
    return 1;
  }
  return ix && ix->key.type == XB_T_BLOCK && evaluated(ctx, NULL, &ix->key, v);
}

/* hs_Verify( nHandle, [xSource], [cValue], [nType] ): 1 when the text (xSource: a block's value or a string; without
 * it the key expression's value) holds cValue (without it hs_Set()'s) as nType asks (1 at its start, 2 at its end, 3
 * each of its words anywhere, else anywhere), compared as the index reads text; else 0.
 * hs_Verify( xSource, cValue, [lIgnoreCase] ): .T. when the text holds cValue anywhere (case ignored by the
 * codepage's). */
void xbf_HS_VERIFY(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_item v;
  xb_set_nil(&v);
  xb_gc_root_push(ctx, &v);
  if (argc > 0 && xb_is_number(&argv[0])) {
    int code;
    hsx_index *ix = index_arg(ctx, argc, argv, 0, &code);
    if (ix) {
      ++ix->pins;
      int have = source_text(ctx, ix, argc > 1 && argv[1].type != XB_T_NIL ? &argv[1] : NULL, &v);
      const xb_str *sub = xb_db_str_arg(argc, argv, 2);
      const char *subText = sub ? xb_str_data(sub) : ix->search;
      size_t n, subLen = sub ? sub->len : ix->searchLen;
      const char *text = text_of(&v, &n);
      hsx_reading rd = reading_of(ctx, ix);
      if (ix->closed) code = HS_E_HANDLE;
      else if (!have || !subText) code = HS_E_ARGUMENT;
      else code = verified(&rd, text, n, subText, subLen, int_arg(argc, argv, 3));
      index_unpin(ix);
    }
    xb_set_int(ret, code);
  } else {
    const xb_str *sub = xb_db_str_arg(argc, argv, 1);
    int ok = 0;
    if (argc > 0 && sub && sub->len && source_text(ctx, NULL, &argv[0], &v)) {
      size_t n;
      const char *text = text_of(&v, &n);
      hsx_reading rd = {xb_db_logical_arg(argc, argv, 2), HSX_FILTER_CODEPAGE, xb_codepage_of(ctx)};
      ok = holds(&rd, xb_str_data(sub), sub->len, text, n);
    }
    xb_set_logical(ret, ok);
  }
  xb_gc_root_pop(ctx, 1);
}

/* hs_Index( cFile, xExpr, [nKeySize], [nOpenMode], [nBufSize], [lCase], [nFilter] ): a new index of the current
 * area's records (an entry each, in record order, with its deleted mark; neither SET DELETED nor the filter hides
 * one), then opened as hs_Open() opens one: its handle. */
void xbf_HS_INDEX(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_area *a = xb_area_record(ctx);
  if (!a) {
    xb_area_unused_error(ctx, "HS_INDEX");
    xb_set_int(ret, HS_E_NO_TABLE);
    return;
  }
  hsx_spec sp = {xb_db_str_arg(argc, argv, 0), int_arg(argc, argv, 2), int_arg(argc, argv, 4),
                 int_arg(argc, argv, 6), true_unless_false(argc, argv, 5), argc > 1 ? &argv[1] : NULL};
  int64_t h = index_create(ctx, &sp);
  if (h < 0) {
    xb_set_int(ret, h);
    return;
  }
  hsx_index *ix = ctx->env->hsx->at[h];
  xb_area_pin(a);
  ++ix->pins;
  uint32_t back = a->recno, last = a->rdd->lastrec(ctx, a, XB_LASTREC_FRESH);
  int r = HS_YES, failed = 0;
  for (uint32_t rec = 1; rec <= last && r == HS_YES; ++rec) {
    if (!xb_area_goto(ctx, a, rec) || a->closed) {
      failed = 1;
      break;
    }
    unsigned char e[HSX_ENTRY_MAX];
    int deleted = 0;
    uint32_t n = 0;
    r = entry_of(ctx, ix, a, NULL, e, &deleted);
    if (a->closed) failed = 1;
    if (r == HS_YES) r = ix->closed ? HS_E_HANDLE : add_entry(ix, e, deleted, &n);
    if (r == HS_YES && n != rec) r = HS_E_NO_ENTRY;
  }
  if (!a->closed && !xb_pending(ctx)) xb_area_goto(ctx, a, back);
  xb_area_unpin(a);
  int closed = ix->closed;
  index_unpin(ix);
  if (!closed) {
    int c = handle_close(ctx, h);
    if (r == HS_YES) r = c;
  }
  if (r == HS_YES && failed) r = HS_E_TABLE;
  xb_set_int(ret, r == HS_YES ? index_open(ctx, sp.name, sp.kb, xb_num_arg(argc, argv, 3, HSX_MODE_DEFAULT)) : r);
}

/* One value of hs_Filter() (`n` bytes of `s`): the records (up to `last`, those the table has) of the entries that may
 * hold it, and whose verifying expression's value holds it (`verify` NIL: all of them), join the area's record map.
 * The table failed (HS_E_TABLE) when the code the move and the expression ran dropped the map (a filter set or
 * cleared) or renumbered the records (PACK, ZAP: `packs` counted them before). `a` and `ix` pinned. */
static int filter_value(xb_ctx *ctx, xb_area *a, hsx_index *ix, const char *s, size_t n, const xb_item *verify,
                        uint32_t last, uint32_t packs) {
  int r = search_set(ctx, ix, s, n);
  xb_item v;
  xb_set_nil(&v);
  xb_gc_root_push(ctx, &v);
  hsx_reading rd = reading_of(ctx, ix);
  while (r == HS_YES) {
    uint32_t rec;
    r = search_next(ctx, ix, &rec);
    if (r != HS_YES || !rec) break;
    if (rec > last) continue;
    if (verify->type == XB_T_BLOCK) {
      if (!xb_area_goto(ctx, a, rec) || a->closed || !evaluated(ctx, a, verify, &v) || a->closed ||
          !a->recordMap || a->packs != packs) {
        r = HS_E_TABLE;
        break;
      }
      if (ix->closed) {
        r = HS_E_HANDLE;
        break;
      }
      size_t len;
      const char *text = text_of(&v, &len);
      if (!verified(&rd, text, len, s, n, 0)) continue;
    }
    xb_area_map_add(a, rec);
  }
  xb_gc_root_pop(ctx, 1);
  return r;
}

/* hs_Filter()'s work on `ix` (closed after it when `opened`): the record map of the current area made anew from
 * `len` bytes of `text`, each of its words (`words`) or whole. The records in the map, or an error (and no map). */
static int64_t filter_index(xb_ctx *ctx, hsx_index *ix, int opened, const char *text, size_t len, int words,
                            uint32_t argc, xb_item *argv) {
  ++ix->pins; /* a relation's move, made now, runs the program's code */
  xb_area *a = xb_area_record(ctx);
  int64_t r = HS_YES;
  xb_item verify;
  xb_set_nil(&verify);
  xb_gc_root_push(ctx, &verify);
  if (ix->closed) {
    r = HS_E_HANDLE;
  } else if (!a) {
    xb_area_unused_error(ctx, "HS_FILTER");
    r = HS_E_NO_TABLE;
  } else if (argc > 2 && argv[2].type == XB_T_STRING && argv[2].v.s->len) {
    if (!compiled(ctx, xb_str_data(argv[2].v.s), argv[2].v.s->len, &verify)) r = HS_E_ARGUMENT;
  } else if (argc > 2 && argv[2].type == XB_T_BLOCK) {
    verify = argv[2];
  } else if (argc < 3 || argv[2].type == XB_T_NIL) {
    verify = ix->key;
  }
  if (r != HS_YES && a) xb_area_map_drop(a);
  if (r == HS_YES) {
    xb_area_pin(a);
    uint32_t back = a->recno, last = a->rdd->lastrec(ctx, a, XB_LASTREC_FRESH);
    xb_area_map_start(a);
    for (size_t i = 0; i < len && r == HS_YES;) {
      size_t start = i, end = len;
      if (words) {
        while (start < len && text[start] == ' ') ++start;
        end = start;
        while (end < len && text[end] != ' ') ++end;
      }
      i = end;
      if (end > start) r = filter_value(ctx, a, ix, text + start, end - start, &verify, last, a->packs);
    }
    if (!a->closed && !xb_pending(ctx)) xb_area_goto(ctx, a, back);
    if (r == HS_YES && a->closed) r = HS_E_TABLE;
    if (r == HS_YES) r = (int64_t)xb_area_map_count(a);
    else if (!a->closed) xb_area_map_drop(a);
    xb_area_unpin(a);
  }
  xb_gc_root_pop(ctx, 1);
  if (opened && !ix->closed) handle_close(ctx, handle_of(ctx, ix));
  index_unpin(ix);
  return r;
}

/* hs_Filter( cFile | nHandle, [cValue], [xVerify], [nBufSize], [nOpenMode] ): the current area shows only the records
 * whose entries may hold a word of cValue and whose verifying expression's value holds that word (xVerify: a text
 * compiled or a block; without it the index's key expression; with neither, none is verified): the number of those
 * records. cFile is opened for it as hs_Open() opens one, and closed after. With a handle and no cValue, hs_Set()'s
 * value, whole. */
void xbf_HS_FILTER(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  const xb_str *file = xb_db_str_arg(argc, argv, 0), *value = xb_db_str_arg(argc, argv, 1);
  const char *text = value ? xb_str_data(value) : NULL;
  size_t len = value ? value->len : 0;
  int64_t h = HS_E_ARGUMENT;
  int opened = 0, words = 1;
  char *kept = NULL; /* hs_Set()'s value, which filtering replaces */
  if (file && file->len) {
    if (len) h = index_open(ctx, file, int_arg(argc, argv, 3), xb_num_arg(argc, argv, 4, HSX_MODE_DEFAULT));
    opened = h >= 0;
  } else if (argc > 0 && xb_is_number(&argv[0])) {
    int code;
    hsx_index *ix = index_arg(ctx, argc, argv, 0, &code);
    h = ix ? handle_of(ctx, ix) : code;
    if (ix && !text && ix->searchLen) {
      kept = malloc(ix->searchLen);
      if (!kept) xb_gc_fatal("out of memory");
      memcpy(kept, ix->search, ix->searchLen);
      text = kept;
      len = ix->searchLen;
      words = 0;
    }
  }
  if (h >= 0 && !len) h = HS_E_ARGUMENT;
  xb_set_int(ret, h < 0 ? h : filter_index(ctx, ctx->env->hsx->at[h], opened, text, len, words, argc, argv));
  free(kept);
}

void xbf_VERSION(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv);

/* hs_Version(): what the functions are, with the runtime's Version(). */
void xbf_HS_VERSION(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  static const char lead[] = "HiPer-SEEK compatible indexes: ";
  xb_item v;
  xb_set_nil(&v);
  xb_gc_root_push(ctx, &v);
  xbf_VERSION(ctx, &v, 0, NULL);
  size_t n = v.v.s->len, leadLen = sizeof lead - 1;
  char *text = malloc(leadLen + n);
  if (!text) xb_gc_fatal("out of memory");
  memcpy(text, lead, leadLen);
  memcpy(text + leadLen, xb_str_data(v.v.s), n);
  xb_set_str(ret, xb_str_new(text, leadLen + n));
  free(text);
  xb_gc_root_pop(ctx, 1);
}

/* The CA-Clipper names of the same functions (cftsRecN() is hs_KeyCount()). */
void xbf_CFTSADD(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { xbf_HS_ADD(ctx, ret, argc, argv); }
void xbf_CFTSCLOSE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { xbf_HS_CLOSE(ctx, ret, argc, argv); }
void xbf_CFTSCREA(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { xbf_HS_CREATE(ctx, ret, argc, argv); }
void xbf_CFTSDELETE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { xbf_HS_DELETE(ctx, ret, argc, argv); }
void xbf_CFTSIFDEL(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { xbf_HS_IFDEL(ctx, ret, argc, argv); }
void xbf_CFTSNEXT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { xbf_HS_NEXT(ctx, ret, argc, argv); }
void xbf_CFTSOPEN(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { xbf_HS_OPEN(ctx, ret, argc, argv); }
void xbf_CFTSRECN(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { xbf_HS_KEYCOUNT(ctx, ret, argc, argv); }
void xbf_CFTSREPLAC(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { xbf_HS_REPLACE(ctx, ret, argc, argv); }
void xbf_CFTSSET(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { xbf_HS_SET(ctx, ret, argc, argv); }
void xbf_CFTSUNDEL(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { xbf_HS_UNDELETE(ctx, ret, argc, argv); }
void xbf_CFTSVERI(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { xbf_HS_VERIFY(ctx, ret, argc, argv); }
void xbf_CFTSVERS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { xbf_HS_VERSION(ctx, ret, argc, argv); }

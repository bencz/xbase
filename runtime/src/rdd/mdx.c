/* MDX order files (dBASE IV's multiple indexes, as Clipper 5.3's DBFMDX writes them; rdd/index.h). A file is a bag of
 * up to 47 tags, each a B-tree of 1024-byte blocks; every place in the file is a number of 512-byte pages. Every
 * binary field is little-endian (core/bytes.h):
 *
 *   pages 0-3, the header: 0 the version (2), 4-19 the table's name, 20 the pages of a block (2), 22 a block's bytes
 *     (1024), 24 1 for the table's production file, 25 the tag table's slots (48), 26 a slot's bytes (32), 28 the tag
 *     count, 32 the pages of the file, 44-46 the date of the last change (year % 100, month, day), zeros elsewhere;
 *   the tag table at 0x200: a slot per tag after slot 0, whose byte 17 is the first tag of a binary tree of the tags'
 *     names; a tag's slot: 0 its header's page, 4 its name (NUL ended), 15 its format (0x10, and 0x08 descending, 0x40
 *     unique), 16 and 17 the slots of the tags whose names come before and after it in the tree, 18 its parent's, 20
 *     the key's type (C N D);
 *   a tag's header, a block: 0 the root's page, 4 the pages of its blocks, 8 its format, 9 the key's type, 12 the key's
 *     length, 14 the keys a block holds, 18 an item's bytes (the key and 4, made a multiple of 4), 23 1 when unique,
 *     24 the key's text, 245 1 with a FOR condition, 248 and 252 the pages of its first and its last block, 762 the
 *     condition's text;
 *   a block of a tree: 0 its key count n, 4 the page of the tag's block made before it (0 for the first), then items:
 *     a page or record number and a key. A leaf's n items are its entries and the number after them is 0; a branch's
 *     items point at its children, each with the greatest key under it, and the number after them is its last child.
 *
 * Keys: a character key's bytes padded with blanks, compared as bytes; a number in binary-coded decimal, 12 bytes (0x34
 * plus the digits before the point, or minus the zeros after it; the digits' count times 4, plus 1, and 0x80 when
 * negative; the digits from the first that is not 0, two to a byte), compared as numbers; a date's day number as a
 * double (the empty date 1e100). A descending tag keeps its entries in its own order; equal keys stay in the order
 * they came.
 *
 * The trees change as Clipper's do, byte for byte: an entry goes after the entries of its key; a full block takes the
 * new item, then gives half of its items (the new one with them when it goes in that half) to a new block before it in
 * the tree, and the greatest key of the new block goes to the parent; a full root gets a new root first. An entry
 * removed leaves its block; a block left empty leaves its parent, never to be used again (as Clipper, nothing is ever
 * freed), and a branch's key changes with the greatest key under it. INDEX ON adds the records' keys one at a time in
 * record order; REINDEX, PACK and ZAP make the file anew with every tag's header first, then their roots, then each
 * tag's keys. */
#include "rdd/ifile.h"
#include "rdd/index.h"

#include "rdd/rdd.h"

#include "core/bytes.h"
#include "core/file.h"
#include "core/numeric.h"
#include "core/shared_file.h"

#include <stdlib.h>
#include <string.h>

#define MDX_PAGE 512
#define MDX_BLOCK 1024
#define MDX_BLOCK_PAGES 2
#define MDX_HEADER 2048           /* the header and the tag table: pages 0 to 3 */
#define MDX_HEADER_PAGES 4
#define MDX_PAGES_MAX (UINT32_MAX / MDX_PAGE) /* the pages of a file: a block's byte offset fits 32 bits */
#define MDX_VERSION 2
#define MDX_TABLE_NAME 4
#define MDX_TABLE_NAME_LEN 16
#define MDX_BLOCK_PAGES_AT 20     /* the header's field of a block's pages */
#define MDX_BLOCK_SIZE 22
#define MDX_PRODUCTION 24
#define MDX_SLOTS 25
#define MDX_SLOT_SIZE 26
#define MDX_TAG_COUNT 28
#define MDX_FILE_PAGES 32
#define MDX_UPDATED 44
#define MDX_TABLE 0x200           /* the tag table */
#define MDX_SLOT 32
#define MDX_SLOT_COUNT 48         /* slot 0 and 47 tags */
#define MDX_TAG_MAX (MDX_SLOT_COUNT - 1)
#define MDX_TREE_ROOT 17          /* in slot 0: the first tag of the names' tree */
#define MDX_S_HEADER 0
#define MDX_S_NAME 4
#define MDX_S_FORMAT 15
#define MDX_S_LEFT 16
#define MDX_S_RIGHT 17
#define MDX_S_PARENT 18
#define MDX_S_TYPE 20
#define MDX_T_ROOT 0              /* a tag's header */
#define MDX_T_PAGES 4
#define MDX_T_FORMAT 8
#define MDX_T_TYPE 9
#define MDX_T_KEY_LEN 12
#define MDX_T_MAX 14
#define MDX_T_ITEM 18
#define MDX_T_UNIQUE 23
#define MDX_T_KEY 24
#define MDX_T_KEY_MAX 220         /* the key's text */
#define MDX_T_HAS_FOR 245
#define MDX_T_PACKED 246          /* 1 once a PACK that removed records rebuilt the tag (Clipper's; kept as found) */
#define MDX_T_FIRST 248
#define MDX_T_LAST 252
#define MDX_T_FOR 762
#define MDX_T_FOR_MAX 261         /* the condition's text, to the block's end */
#define MDX_FORMAT 0x10
#define MDX_DESCEND 0x08
#define MDX_UNIQUE 0x40
#define MDX_N_COUNT 0             /* a block of a tree */
#define MDX_N_PREV 4
#define MDX_N_ITEMS 8
#define MDX_ROOM (MDX_BLOCK - MDX_N_ITEMS - 4) /* the items' bytes: room for the number after the last one */
#define MDX_KEY_MAX 248           /* the longest key whose item's length a byte holds, as Clipper's reads it */
#define MDX_NUM_LEN 12            /* a number's key */
#define MDX_NUM_BIAS 0x34         /* its first byte for no digit before the point */
#define MDX_NUM_SIGN 0x80
#define MDX_NUM_DIGITS 20
#define MDX_NUM_INT_DIGITS 10     /* the digits of a number of no decimals: at least these */
#define MDX_NUM_TEXT 21           /* the longest text of a number (sign, digits, point) Clipper's DBFMDX keeps: a longer
                                     one is the key of 0 */
#define MDX_DATE_LEN 8
#define MDX_EMPTY_DATE 1e100
#define MDX_DEPTH 32              /* levels a tree may have: past what the file's 4 GB of pages hold */

typedef struct node {
  xb_ipage head; /* its slot (rdd/ifile.h): its byte offset, its pins */
  unsigned char b[MDX_BLOCK];
} node;

/* What a REINDEX keeps of a tag while the file is made anew (`fresh` of a bag already open, then the other tags):
 * its entries in record order. */
typedef struct kept {
  unsigned char *keys;
  uint32_t *recnos;
  uint32_t count;
} kept;

struct xb_tag {
  xb_bag *bag;
  char name[XB_INDEX_NAME_MAX + 1];
  uint32_t slot;        /* in the tag table, from 1 */
  uint32_t header;      /* its header's page */
  xb_index_info info;
  uint32_t keyLen, item, max;
  uint32_t root, pages, first, last;
  int headerDirty;
  unsigned char packed; /* the header's MDX_T_PACKED byte */
  int gone;             /* out of the file (removed, the file made anew): it finds no block */
  kept again;           /* REINDEX: its entries */
  /* The cursor: path[0] is the root; a branch's pos is the child descended, the leaf's the entry. */
  struct {
    uint32_t page, pos;
  } path[MDX_DEPTH];
  uint32_t depth;
  int on;
  uint32_t onRecno;
  unsigned char onKey[XB_INDEX_KEY_MAX]; /* the key of the entry the cursor is on */
  int displaced;        /* shared: that entry went; the cursor is on the one after it (or none) */
  uint32_t seen;        /* shared: the lock taken last when its cursor was placed again (xb_bag.generation) */
  uint32_t changes, placed; /* entries added or removed, and their number when the cursor was placed */
  uint64_t total;       /* the entries, as a count with no bounds found them while `changes` was totalAt - 1 */
  uint32_t totalAt;
};

struct xb_bag {
  xb_ifile file;        /* the blocks kept and the lock of a shared file (rdd/ifile.h) */
  int readonly, exclusive;
  unsigned char head[MDX_HEADER];
  int headDirty;
  xb_tag **tags;        /* in the tag table's order */
  uint32_t ntags;
  xb_tag **dead;        /* tags out of the file, kept until the bag goes (an order may still name one) */
  uint32_t ndead;
  int rebuilding;       /* made anew by a REINDEX: the tags it adds make it anew again with all of them */
  uint32_t rebuildFrom; /* the first of `dead` the REINDEX retired: the tags it is to add again */
  int relayPending;     /* tags were added again: the file is laid out anew before anything else reads or writes it */
  unsigned char split[2 * MDX_BLOCK]; /* a full block with its new item */
  uint32_t generation;  /* shared: the locks taken, each a time the file may have changed */
};

/* Blocks. */
static uint32_t count_of(const unsigned char *b) { return xb_get_le32(b + MDX_N_COUNT); }
static unsigned char *item_at(const xb_tag *t, unsigned char *b, uint32_t i) {
  return b + MDX_N_ITEMS + (size_t)i * t->item;
}
static uint32_t number_at(const xb_tag *t, unsigned char *b, uint32_t i) { return xb_get_le32(item_at(t, b, i)); }
static unsigned char *key_at(const xb_tag *t, unsigned char *b, uint32_t i) { return item_at(t, b, i) + 4; }
static int is_leaf(const xb_tag *t, unsigned char *b) { return number_at(t, b, count_of(b)) == 0; }

static uint32_t page_of(const node *p) { return p->head.offset / MDX_PAGE; }

static uint32_t file_pages(const xb_bag *b) { return xb_get_le32(b->head + MDX_FILE_PAGES); }

/* The block of tag `t` at page `page`, pinned (release it): one whose count or number after its items is not the
 * tag's is a broken file. */
static node *get(xb_tag *t, uint32_t page, int32_t *err) {
  xb_bag *b = t->bag;
  if (t->gone || page < MDX_HEADER_PAGES || file_pages(b) < MDX_HEADER_PAGES ||
      page > file_pages(b) - MDX_BLOCK_PAGES) {
    *err = XB_FERR_FAILURE;
    return NULL;
  }
  uint32_t offset = (uint32_t)((uint64_t)page * MDX_PAGE); /* within 32 bits: file_pages() is capped */
  node *p = (node *)xb_ifile_find(&b->file, offset);
  if (!p) {
    if (!(p = (node *)xb_ifile_victim(&b->file, err))) return NULL;
    if (!xb_file_read_at(b->file.f, offset, p->b, MDX_BLOCK, err)) return NULL;
    xb_ifile_place(&b->file, &p->head, offset);
    p->head.pins = 0;
    p->head.dirty = 0;
  }
  if (count_of(p->b) > t->max) { /* kept by another tag of other items, or broken */
    *err = XB_FERR_FAILURE;
    return NULL;
  }
  ++p->head.pins;
  return p;
}

static void release(node *p) { --p->head.pins; }

static void touch(xb_bag *b, node *p) { xb_ifile_touch(&b->file, &p->head); }

/* A new block at the end of the file, zeros, pinned; with `t`, the next of the tag's blocks (its chain). */
static node *new_block(xb_bag *b, xb_tag *t, int32_t *err) {
  uint32_t page = file_pages(b);
  if (page > MDX_PAGES_MAX - MDX_BLOCK_PAGES) { /* past the 4 GB a block's offset reaches */
    *err = XB_FERR_FAILURE;
    return NULL;
  }
  node *p = (node *)xb_ifile_victim(&b->file, err);
  if (!p) return NULL;
  xb_put_le32(b->head + MDX_FILE_PAGES, page + MDX_BLOCK_PAGES);
  b->headDirty = 1;
  xb_ifile_place(&b->file, &p->head, (uint32_t)((uint64_t)page * MDX_PAGE));
  p->head.pins = 1;
  memset(p->b, 0, MDX_BLOCK);
  touch(b, p);
  if (t) {
    xb_put_le32(p->b + MDX_N_PREV, t->last);
    if (!t->first) t->first = page;
    t->last = page;
    t->pages += MDX_BLOCK_PAGES;
    t->headerDirty = 1;
  }
  return p;
}

/* Keys. */

/* A number's key: its digits as Str() writes them with its decimals, from the first that is not 0; a number whose
 * text, sign and point included, is longer than MDX_NUM_TEXT (or past what a key's first byte places) is 0, as in
 * Clipper (its keys of 1e22 or of -1e17 with 2 decimals). */
static void number_key(const xb_item *v, unsigned char *out) {
  int width, dec;
  xb_num_field(v, &width, &dec);
  char text[64];
  int all = (int)sizeof text;
  xb_num_to_field_buf(v, all, dec > all - 2 ? all - 2 : dec, text);
  char digits[sizeof text];
  int n = 0, intDigits = 0, point = 0, neg = 0, zeros = 0;
  for (int i = 0; i < all; ++i) {
    char c = text[i];
    if (c == '-') neg = 1;
    if (c == '.') point = 1;
    if (c < '0' || c > '9') continue;
    if (!n && c == '0') { /* before the first digit that counts */
      zeros += point;
      continue;
    }
    if (!point) ++intDigits;
    digits[n++] = c;
  }
  if (text[0] == '*' || neg + (intDigits ? intDigits : 1) + (dec ? dec + 1 : 0) > MDX_NUM_TEXT ||
      (n && !intDigits && zeros >= MDX_NUM_BIAS))
    n = 0;
  int exp = n ? (intDigits ? intDigits : -zeros) : 0;
  int count = dec ? n : n > MDX_NUM_INT_DIGITS ? n : MDX_NUM_INT_DIGITS;
  if (count > MDX_NUM_DIGITS) count = MDX_NUM_DIGITS;
  memset(out, 0, MDX_NUM_LEN);
  out[0] = (unsigned char)(MDX_NUM_BIAS + exp);
  out[1] = (unsigned char)((count << 2) | 1 | (neg && n ? MDX_NUM_SIGN : 0));
  if (!n) out[0] = MDX_NUM_BIAS;
  for (int i = 0; i < n && i < MDX_NUM_DIGITS; ++i)
    out[2 + i / 2] |= (unsigned char)((digits[i] - '0') << (i % 2 ? 0 : 4));
}

/* -1, 0 or 1 for a number's key below zero, zero or above it. */
static int number_sign(const unsigned char *k) {
  for (int i = 2; i < MDX_NUM_LEN; ++i)
    if (k[i]) return k[1] & MDX_NUM_SIGN ? -1 : 1;
  return 0;
}

static int number_compare(const unsigned char *a, const unsigned char *b) {
  int sa = number_sign(a), sb = number_sign(b);
  if (sa != sb) return sa < sb ? -1 : 1;
  if (!sa) return 0;
  int c = a[0] != b[0] ? (a[0] < b[0] ? -1 : 1) : memcmp(a + 2, b + 2, MDX_NUM_LEN - 2);
  return sa < 0 ? -c : c;
}

/* A number's key as text Val() reads: its digits around the point its first byte places. */
static void number_value(const unsigned char *k, xb_item *r) {
  char text[2 * MDX_NUM_DIGITS + 64];
  size_t n = 0;
  int exp = (int)k[0] - MDX_NUM_BIAS, sign = number_sign(k);
  if (sign < 0) text[n++] = '-';
  if (exp <= 0) {
    text[n++] = '0';
    text[n++] = '.';
    for (int i = 0; i < -exp && n < sizeof text - MDX_NUM_DIGITS - 2; ++i) text[n++] = '0';
  }
  for (int i = 0; i < MDX_NUM_DIGITS || i < exp; ++i) {
    if (i == exp && exp > 0) text[n++] = '.';
    if (n >= sizeof text - 1) break;
    text[n++] = (char)('0' + (i < MDX_NUM_DIGITS ? (k[2 + i / 2] >> (i % 2 ? 0 : 4)) & 0x0F : 0));
  }
  xb_num_parse(text, n, r);
}

static void mdx_key_shape(const xb_item *v, char type, uint32_t *len, uint32_t *dec) {
  *dec = 0;
  if (type == 'C') *len = v->v.s->len > UINT32_MAX ? UINT32_MAX : (uint32_t)v->v.s->len;
  else *len = type == 'N' ? MDX_NUM_LEN : MDX_DATE_LEN;
}

static int mdx_value_key(const xb_index_info *info, const xb_item *v, unsigned char *out, size_t *used) {
  uint32_t len = info->keyLen;
  *used = len;
  switch (info->type) {
  case 'C': {
    if (v->type != XB_T_STRING) return 0;
    size_t n = v->v.s->len < len ? v->v.s->len : len;
    memcpy(out, xb_str_data(v->v.s), n);
    memset(out + n, ' ', len - n);
    *used = n;
    return 1;
  }
  case 'N':
    if (!xb_is_number(v)) return 0;
    number_key(v, out);
    return 1;
  case 'D':
    if (v->type != XB_T_DATE) return 0;
    xb_put_le_double(out, v->v.i ? (double)v->v.i : MDX_EMPTY_DATE);
    return 1;
  default: return 0;
  }
}

static void mdx_key_value(const xb_index_info *info, const unsigned char *key, uint16_t dec, xb_item *r) {
  switch (info->type) {
  case 'C': xb_set_str(r, xb_str_new((const char *)key, info->keyLen)); return;
  case 'D': {
    double d = xb_get_le_double(key);
    xb_set_date(r, d >= MDX_EMPTY_DATE || d < 0 ? 0 : (int64_t)d);
    return;
  }
  default:
    number_value(key, r);
    xb_set_double(r, xb_num_value(r), dec); /* the key keeps no decimals */
    return;
  }
}

static int mdx_compare(const xb_index_info *info, const unsigned char *a, const unsigned char *b, size_t len) {
  int c;
  if (info->type == 'N') c = number_compare(a, b);
  else if (info->type == 'D') {
    double x = xb_get_le_double(a), y = xb_get_le_double(b);
    c = x < y ? -1 : x > y;
  } else c = memcmp(a, b, len);
  return info->descend ? -c : c;
}

static int mdx_stored_descending(const xb_index_info *info) { return info->descend; }

static int compare(const xb_tag *t, const unsigned char *a, const unsigned char *b, size_t len) {
  return mdx_compare(&t->info, a, b, len);
}

/* Shared files (docs/rdd.md, rdd/ifile.h): the byte XB_DBASE_LOCK of the file locked around every operation, shared
 * to read and exclusive to change it, as Clipper's DBFMDX locks it to change the file (it reads without a lock). The
 * file keeps no counter of changes: the blocks kept are dropped and the header and the tags' headers read again at
 * each operation, and a tag's cursor is placed again on its entry at its first operation then (refresh). A change is
 * written before the lock goes. An exclusive file skips all of it. */
static void read_tag_numbers(xb_tag *t, const unsigned char *h) {
  t->root = xb_get_le32(h + MDX_T_ROOT);
  t->pages = xb_get_le32(h + MDX_T_PAGES);
  t->first = xb_get_le32(h + MDX_T_FIRST);
  t->last = xb_get_le32(h + MDX_T_LAST);
}

static int find_entry(xb_tag *t, const unsigned char *key, uint32_t recno, uint32_t *found, int32_t *err);
static int rebuild_done(xb_bag *b, int32_t *err);
static int write_all(xb_bag *b, int32_t *err);

/* The lock just taken: the header read again (a tag's header at its first operation, refresh), the blocks kept
 * forgotten. */
static int reread(xb_ifile *f, int32_t *err) {
  xb_bag *b = f->owner;
  ++b->generation;
  xb_ifile_forget(f);
  if (!xb_file_read_at(f->f, 0, b->head, MDX_HEADER, err)) return 0; /* written back whole */
  if (file_pages(b) > MDX_PAGES_MAX) {
    *err = XB_FERR_FAILURE;
    return 0;
  }
  return 1;
}

static int commit(xb_ifile *f, int32_t *err) { return write_all(f->owner, err); }

/* A change that failed half way: nothing of it is written later. */
static void abandon(xb_ifile *f) {
  xb_bag *b = f->owner;
  xb_ifile_forget(f);
  b->headDirty = 0;
  for (uint32_t i = 0; i < b->ntags; ++i) b->tags[i]->headerDirty = 0;
}

static int write_node(xb_ifile *f, xb_ipage *p, int32_t *err) {
  return xb_platform_file_write_at(f->f, p->offset, ((node *)p)->b, MDX_BLOCK, err);
}

static const xb_ifile_ops mdx_file = {
    .min = XB_IFILE_CACHE_MIN,
    .write = write_node,
    .refresh = reread,
    .commit = commit,
    .abandon = abandon,
};

static int begin(xb_bag *b, int kind, int32_t *err) { return xb_ifile_begin(&b->file, kind, err); }

static int finish(xb_bag *b, int ok, int32_t *err) { return xb_ifile_finish(&b->file, ok, 0, err); }

/* Shared: the first operation of tag `t` under a lock reads its header again and places its cursor again on its entry
 * (gone: on the one after it, `displaced`). 0 after an error. */
static int refresh(xb_tag *t, int32_t *err) {
  xb_bag *b = t->bag;
  if (b->exclusive || t->seen == b->generation) return 1;
  unsigned char h[MDX_T_LAST + 4];
  if (!xb_file_read_at(b->file.f, (int64_t)t->header * MDX_PAGE, h, sizeof h, err)) return 0;
  read_tag_numbers(t, h);
  t->seen = b->generation;
  t->displaced = 0;
  ++t->changes;
  if (!t->on) return 1;
  uint32_t was = t->onRecno, found;
  unsigned char key[XB_INDEX_KEY_MAX];
  memcpy(key, t->onKey, t->keyLen);
  int r = find_entry(t, key, was, &found, err);
  if (r < 0) return 0;
  t->displaced = r == 0 || found != was || memcmp(t->onKey, key, t->keyLen) != 0;
  return 1;
}

/* An operation of tag `t`: the lock (begin), its cursor placed again (refresh). */
static int enter(xb_tag *t, int kind, int32_t *err) {
  if (!rebuild_done(t->bag, err) || !begin(t->bag, kind, err)) return 0;
  if (refresh(t, err)) return 1;
  finish(t->bag, 0, err);
  return 0;
}

/* Navigation. */

/* The cursor on the entry at the path's leaf. */
static int on_entry(xb_tag *t, uint32_t *recno, int32_t *err) {
  node *p = get(t, t->path[t->depth - 1].page, err);
  if (!p) return -1;
  uint32_t pos = t->path[t->depth - 1].pos;
  *recno = t->onRecno = number_at(t, p->b, pos);
  memcpy(t->onKey, key_at(t, p->b, pos), t->keyLen);
  release(p);
  t->on = 1;
  t->placed = t->changes;
  return 1;
}

/* Down from page `page` (at path level `t->depth`) to a leaf along the first (`last`: the last) children; the leaf's
 * pos its first entry (its last). */
static int edge(xb_tag *t, uint32_t page, int last, int32_t *err) {
  for (;;) {
    if (t->depth >= MDX_DEPTH) {
      *err = XB_FERR_FAILURE;
      return 0;
    }
    node *p = get(t, page, err);
    if (!p) return 0;
    uint32_t n = count_of(p->b);
    int leaf = is_leaf(t, p->b);
    t->path[t->depth].page = page;
    t->path[t->depth].pos = last ? (leaf && n ? n - 1 : n) : 0;
    ++t->depth;
    page = number_at(t, p->b, last ? n : 0);
    release(p);
    if (leaf) return 1;
  }
}

/* From the leaf at the end of the path, past its entries (`back`: before them): the next leaf's first entry (the
 * previous one's last). 0 when there is none. */
static int climb(xb_tag *t, int back, uint32_t *recno, int32_t *err) {
  while (t->depth > 1) {
    --t->depth;
    node *p = get(t, t->path[t->depth - 1].page, err);
    if (!p) return -1;
    uint32_t n = count_of(p->b), q = t->path[t->depth - 1].pos;
    uint32_t child = 0;
    if (back ? q > 0 : q < n) {
      q = back ? q - 1 : q + 1;
      t->path[t->depth - 1].pos = q;
      child = number_at(t, p->b, q);
    }
    release(p);
    if (!child) continue;
    if (!edge(t, child, back, err)) return -1;
    p = get(t, t->path[t->depth - 1].page, err);
    if (!p) return -1;
    uint32_t m = count_of(p->b);
    release(p);
    if (m) return on_entry(t, recno, err);
    return climb(t, back, recno, err); /* an empty leaf (another program's file) */
  }
  t->on = 0;
  return 0;
}

static int go_edge(xb_tag *t, int last, uint32_t *recno, int32_t *err) {
  t->depth = 0;
  if (!edge(t, t->root, last, err)) return -1;
  node *p = get(t, t->path[t->depth - 1].page, err);
  if (!p) return -1;
  uint32_t n = count_of(p->b);
  release(p);
  if (n) return on_entry(t, recno, err);
  return climb(t, last, recno, err);
}

static int go_step(xb_tag *t, int back, uint32_t *recno, int32_t *err) {
  if (!t->on) return 0;
  node *p = get(t, t->path[t->depth - 1].page, err);
  if (!p) return -1;
  uint32_t n = count_of(p->b), pos = t->path[t->depth - 1].pos;
  release(p);
  if (back ? pos > 0 : pos + 1 < n) {
    t->path[t->depth - 1].pos = back ? pos - 1 : pos + 1;
    return on_entry(t, recno, err);
  }
  return climb(t, back, recno, err);
}

/* Whether a key comes before the bound: its first `len` bytes before the bound's (`past`: not after them). */
static int before(const xb_tag *t, const xb_index_bound *x, const unsigned char *k) {
  size_t len = t->info.type == 'C' ? x->len : t->keyLen;
  int c = compare(t, k, x->key, len);
  return x->past ? c <= 0 : c < 0;
}

/* The cursor on the first entry not before the bound: 0 when every entry is before it. A branch's key is the greatest
 * under it: the first child whose key is not before the bound holds it (else the last child). */
static int descend(xb_tag *t, const xb_index_bound *x, uint32_t *recno, int32_t *err) {
  uint32_t page = t->root;
  t->depth = 0;
  for (;;) {
    if (t->depth >= MDX_DEPTH) {
      *err = XB_FERR_FAILURE;
      return -1;
    }
    node *p = get(t, page, err);
    if (!p) return -1;
    uint32_t n = count_of(p->b), lo = 0, hi = n;
    while (lo < hi) {
      uint32_t mid = lo + (hi - lo) / 2;
      if (before(t, x, key_at(t, p->b, mid))) lo = mid + 1;
      else hi = mid;
    }
    int leaf = is_leaf(t, p->b);
    t->path[t->depth].page = page;
    t->path[t->depth].pos = lo;
    ++t->depth;
    page = number_at(t, p->b, lo);
    release(p);
    if (leaf) return lo < n ? on_entry(t, recno, err) : climb(t, 0, recno, err);
  }
}

static int seek_key(xb_tag *t, const unsigned char *key, size_t len, int last, uint32_t *recno, int32_t *err) {
  xb_index_bound x = {key, len < t->keyLen ? len : t->keyLen, 0, 0, last};
  int r = descend(t, &x, recno, err);
  if (!last) return r;
  if (r == 0) return go_edge(t, 1, recno, err);
  return r < 0 ? r : go_step(t, 1, recno, err);
}

/* The entry (key, recno): among the entries of its key, in the order they came; not there, the cursor on the first
 * entry after them (where it would go). */
static int find_entry(xb_tag *t, const unsigned char *key, uint32_t recno, uint32_t *found, int32_t *err) {
  xb_index_bound x = {key, t->keyLen, 0, 0, 0};
  int r = descend(t, &x, found, err);
  while (r > 0 && *found != recno && compare(t, t->onKey, key, t->keyLen) == 0) r = go_step(t, 0, found, err);
  return r;
}

/* Counting: the leaves walked from a place, none of the format keeps a count. */

/* Adds to `*n` the entries from the cursor's place (`r`: whether it is on one) to the first not before `hi` (NULL:
 * none), or to the place `stop` (a leaf's page and position) when given (`*met`: it was reached; a place before the
 * cursor's is none). */
static int count_from(xb_tag *t, int r, const xb_index_bound *hi, const uint32_t *stop, uint64_t *n, int *met,
                      int32_t *err) {
  *n = 0;
  if (met) *met = 0;
  uint32_t visits = file_pages(t->bag) / MDX_BLOCK_PAGES + 1, recno;
  while (r > 0) {
    if (!visits--) { /* a loop: a broken file */
      *err = XB_FERR_FAILURE;
      return 0;
    }
    uint32_t page = t->path[t->depth - 1].page, pos = t->path[t->depth - 1].pos;
    node *p = get(t, page, err);
    if (!p) return 0;
    uint32_t end = count_of(p->b);
    int done = 0;
    if (stop && page == stop[0]) {
      if (stop[1] < pos) end = pos;
      else {
        end = stop[1];
        if (met) *met = 1;
      }
      done = 1;
    }
    for (uint32_t i = pos; hi && i < end; ++i)
      if (!before(t, hi, key_at(t, p->b, i))) {
        end = i;
        done = 1;
        break;
      }
    release(p);
    *n += end - pos;
    if (done) return 1;
    r = climb(t, 0, &recno, err);
  }
  return r == 0;
}

static int place_at(xb_tag *t, const xb_index_bound *lo, int32_t *err) {
  uint32_t recno;
  return lo ? descend(t, lo, &recno, err) : go_edge(t, 0, &recno, err);
}

static int count_range(xb_tag *t, const xb_index_bound *lo, const xb_index_bound *hi, uint64_t *n, int32_t *err) {
  int r = place_at(t, lo, err);
  int ok = r >= 0 && count_from(t, r, hi, NULL, n, NULL, err);
  t->on = 0;
  return ok;
}

static int count_to_cursor(xb_tag *t, const xb_index_bound *lo, uint64_t *n, int32_t *err) {
  *n = 0;
  if (!t->on) return 1;
  uint32_t stop[2] = {t->path[t->depth - 1].page, t->path[t->depth - 1].pos};
  uint32_t recno = t->onRecno, placed = t->placed;
  unsigned char key[XB_INDEX_KEY_MAX];
  memcpy(key, t->onKey, t->keyLen);
  struct {
    uint32_t page, pos;
  } path[MDX_DEPTH];
  uint32_t depth = t->depth;
  memcpy(path, t->path, sizeof path);
  int met = 0, r = place_at(t, lo, err);
  int ok = r >= 0 && count_from(t, r, NULL, stop, n, &met, err);
  if (ok && !met) *n = 0; /* the bound comes after the cursor */
  memcpy(t->path, path, sizeof path); /* the cursor where it was */
  t->depth = depth;
  t->on = 1;
  t->onRecno = recno;
  t->placed = placed;
  memcpy(t->onKey, key, t->keyLen);
  return ok;
}

/* The cursor on entry `k` (from 0) of those not before `lo`. */
static int select_entry(xb_tag *t, const xb_index_bound *lo, uint64_t k, uint32_t *recno, int32_t *err) {
  int r = place_at(t, lo, err);
  uint32_t visits = file_pages(t->bag) / MDX_BLOCK_PAGES + 1;
  while (r > 0) {
    if (!visits--) {
      *err = XB_FERR_FAILURE;
      return -1;
    }
    node *p = get(t, t->path[t->depth - 1].page, err);
    if (!p) return -1;
    uint32_t m = count_of(p->b), pos = t->path[t->depth - 1].pos;
    release(p);
    if (k < m - pos) {
      t->path[t->depth - 1].pos = pos + (uint32_t)k;
      return on_entry(t, recno, err);
    }
    k -= m - pos;
    t->path[t->depth - 1].pos = m - 1;
    r = climb(t, 0, recno, err);
  }
  t->on = 0;
  return r;
}

/* Changes, as Clipper's DBFMDX makes them (see the top of the file). */

/* Writes an item: the number, the key, zeros to the item's end. */
static void put_item(const xb_tag *t, unsigned char *b, uint32_t i, uint32_t number, const unsigned char *key) {
  unsigned char *it = item_at(t, b, i);
  xb_put_le32(it, number);
  memcpy(it + 4, key, t->keyLen);
  memset(it + 4 + t->keyLen, 0, t->item - 4 - t->keyLen);
}

/* Item `pos` of `n` and the ones after it (and the number after them) one place on, the new item in its place. */
static void insert_item(const xb_tag *t, unsigned char *b, uint32_t pos, uint32_t number, const unsigned char *key) {
  uint32_t n = count_of(b);
  memmove(item_at(t, b, pos + 1), item_at(t, b, pos), (size_t)(n - pos) * t->item + 4);
  put_item(t, b, pos, number, key);
  xb_put_le32(b + MDX_N_COUNT, n + 1);
}

/* The greatest key under the child at path level `d`'s pos changed: the first ancestor holding a key for it gets the
 * new one (a last child's greatest key is its parent's). */
static int new_greatest(xb_tag *t, uint32_t d, const unsigned char *key, int32_t *err) {
  for (uint32_t k = d + 1; k-- > 0;) {
    node *p = get(t, t->path[k].page, err);
    if (!p) return 0;
    int set = t->path[k].pos < count_of(p->b);
    if (set) {
      memcpy(key_at(t, p->b, t->path[k].pos), key, t->keyLen);
      touch(t->bag, p);
    }
    release(p);
    if (set) return 1;
  }
  return 1;
}

/* Adds the item (number, key) at `pos` of the block at path level `d`, splitting it (and its ancestors) when full. */
static int add_item(xb_tag *t, uint32_t d, uint32_t pos, uint32_t number, const unsigned char *key, int32_t *err) {
  xb_bag *b = t->bag;
  node *p = get(t, t->path[d].page, err);
  if (!p) return 0;
  uint32_t n = count_of(p->b);
  if (n < t->max) {
    insert_item(t, p->b, pos, number, key);
    touch(b, p);
    release(p);
    return 1;
  }
  int leaf = is_leaf(t, p->b);
  node *r = NULL;
  if (d == 0 && !(r = new_block(b, t, err))) { /* a full root: a new root above it first */
    release(p);
    return 0;
  }
  node *l = new_block(b, t, err);
  if (!l) {
    if (r) release(r);
    release(p);
    return 0;
  }
  /* The new block takes the first half of the items, and the new one when it goes there: it copies them from the
   * full block with the new item in, past its end. */
  uint32_t k = n / 2, lc = pos < k ? k + 1 : k;
  unsigned char *all = b->split;
  memcpy(all, p->b, MDX_BLOCK);
  memset(all + MDX_BLOCK, 0, MDX_BLOCK);
  if (pos < k) insert_item(t, all, pos, number, key);
  memcpy(item_at(t, l->b, 0), item_at(t, all, 0), (size_t)((leaf ? lc : k) + 1) * t->item + 4);
  xb_put_le32(l->b + MDX_N_COUNT, leaf ? lc : lc - 1);
  if (leaf) xb_put_le32(item_at(t, l->b, lc), 0);
  unsigned char sep[XB_INDEX_KEY_MAX];
  memcpy(sep, key_at(t, l->b, lc - 1), t->keyLen);
  memmove(item_at(t, p->b, 0), item_at(t, p->b, k), (size_t)(n - k) * t->item + 4);
  xb_put_le32(p->b + MDX_N_COUNT, n - k);
  uint32_t left = page_of(l), right = page_of(p);
  if (r) {
    put_item(t, r->b, 0, left, sep);
    put_item(t, r->b, 1, right, key_at(t, p->b, n - k - 1));
    xb_put_le32(r->b + MDX_N_COUNT, 1);
    t->root = page_of(r);
    t->headerDirty = 1;
    release(r);
  }
  if (pos >= k) insert_item(t, p->b, pos - k, number, key);
  touch(b, l);
  touch(b, p);
  release(l);
  release(p);
  return d == 0 || add_item(t, d - 1, t->path[d - 1].pos, left, sep, err);
}

/* Whether the tag has an entry of the key (unique). */
static int has_key(xb_tag *t, const unsigned char *key, int *has, int32_t *err) {
  xb_index_bound x = {key, t->keyLen, 0, 0, 0};
  uint32_t found;
  int r = descend(t, &x, &found, err);
  if (r < 0) return 0;
  *has = r > 0 && compare(t, t->onKey, key, t->keyLen) == 0;
  return 1;
}

/* Adds an entry after the entries of its key; a unique tag's key there already adds nothing. */
static int insert_entry(xb_tag *t, const unsigned char *key, uint32_t recno, int32_t *err) {
  if (t->info.unique) {
    int has;
    if (!has_key(t, key, &has, err)) return 0;
    if (has) return 1;
  }
  ++t->changes;
  t->on = 0;
  uint32_t page = t->root;
  t->depth = 0;
  for (;;) {
    if (t->depth >= MDX_DEPTH) {
      *err = XB_FERR_FAILURE;
      return 0;
    }
    node *p = get(t, page, err);
    if (!p) return 0;
    uint32_t pos = 0, hi = count_of(p->b);
    while (pos < hi) { /* after the entries of the key */
      uint32_t mid = pos + (hi - pos) / 2;
      if (compare(t, key_at(t, p->b, mid), key, t->keyLen) <= 0) pos = mid + 1;
      else hi = mid;
    }
    int leaf = is_leaf(t, p->b);
    t->path[t->depth].page = page;
    t->path[t->depth].pos = pos;
    ++t->depth;
    page = number_at(t, p->b, pos);
    release(p);
    if (leaf) break;
  }
  return add_item(t, t->depth - 1, t->path[t->depth - 1].pos, recno, key, err);
}

/* Takes the child at path level `d`'s pos out of its block; a block left without children leaves its own parent. */
static int remove_child(xb_tag *t, uint32_t d, int32_t *err) {
  node *p = get(t, t->path[d].page, err);
  if (!p) return 0;
  uint32_t n = count_of(p->b), i = t->path[d].pos;
  if (n == 0 && d > 0) {
    release(p);
    return remove_child(t, d - 1, err);
  }
  if (n == 0) { /* the root's last child: the tree is an empty leaf */
    xb_put_le32(item_at(t, p->b, 0), 0);
    touch(t->bag, p);
    release(p);
    return 1;
  }
  /* Clipper moves the items after child i and the number after them, and one item more: what of it is in the block */
  size_t from = (size_t)(item_at(t, p->b, i + 1) - p->b), len = (size_t)(n - i) * t->item + 4;
  if (from < MDX_BLOCK) memmove(item_at(t, p->b, i), p->b + from, from + len > MDX_BLOCK ? MDX_BLOCK - from : len);
  xb_put_le32(p->b + MDX_N_COUNT, n - 1);
  touch(t->bag, p);
  unsigned char key[XB_INDEX_KEY_MAX];
  int last = i == n && d > 0;
  if (last) memcpy(key, key_at(t, p->b, n - 1), t->keyLen);
  release(p);
  return !last || new_greatest(t, d - 1, key, err);
}

static int delete_entry(xb_tag *t, const unsigned char *key, uint32_t recno, int32_t *err) {
  uint32_t found;
  int r = find_entry(t, key, recno, &found, err);
  if (r < 0) return 0;
  if (r == 0 || found != recno || compare(t, t->onKey, key, t->keyLen) != 0) return 1; /* not there */
  ++t->changes;
  t->on = 0;
  uint32_t d = t->depth - 1, pos = t->path[d].pos;
  node *p = get(t, t->path[d].page, err);
  if (!p) return 0;
  uint32_t n = count_of(p->b);
  if (n == 1 && d > 0) { /* the leaf would be empty: it leaves the tree as it is */
    release(p);
    return remove_child(t, d - 1, err);
  }
  memmove(item_at(t, p->b, pos), item_at(t, p->b, pos + 1), (size_t)(n - pos - 1) * t->item + 4);
  xb_put_le32(p->b + MDX_N_COUNT, n - 1);
  touch(t->bag, p);
  unsigned char greatest[XB_INDEX_KEY_MAX];
  int last = pos == n - 1 && n > 1 && d > 0;
  if (last) memcpy(greatest, key_at(t, p->b, n - 2), t->keyLen);
  release(p);
  return !last || new_greatest(t, d - 1, greatest, err);
}

/* Tags and the file. */

static void put_tag_header(const xb_tag *t, unsigned char *h);

/* Writes the blocks, the tags' headers and the header that changed. */
static int write_all(xb_bag *b, int32_t *err) {
  if (!xb_ifile_write_all(&b->file, err)) return 0;
  for (uint32_t i = 0; i < b->ntags; ++i) {
    xb_tag *t = b->tags[i];
    if (!t->headerDirty) continue;
    unsigned char h[MDX_BLOCK];
    put_tag_header(t, h);
    if (!xb_platform_file_write_at(b->file.f, (int64_t)t->header * MDX_PAGE, h, MDX_BLOCK, err)) return 0;
    t->headerDirty = 0;
  }
  if (!b->headDirty) return 1;
  xb_dbf_put_today(b->head + MDX_UPDATED);
  if (!xb_platform_file_write_at(b->file.f, 0, b->head, MDX_HEADER, err)) return 0;
  b->headDirty = 0;
  return 1;
}

/* A tag's format byte (its header's and its slot's). */
static unsigned char format_of(const xb_tag *t) {
  return (unsigned char)(MDX_FORMAT | (t->info.descend ? MDX_DESCEND : 0) | (t->info.unique ? MDX_UNIQUE : 0));
}

static void put_tag_header(const xb_tag *t, unsigned char *h) {
  memset(h, 0, MDX_BLOCK);
  xb_put_le32(h + MDX_T_ROOT, t->root);
  xb_put_le32(h + MDX_T_PAGES, t->pages);
  h[MDX_T_FORMAT] = format_of(t);
  h[MDX_T_TYPE] = (unsigned char)t->info.type;
  xb_put_le16(h + MDX_T_KEY_LEN, (uint16_t)t->keyLen);
  xb_put_le16(h + MDX_T_MAX, (uint16_t)t->max);
  xb_put_le16(h + MDX_T_ITEM, (uint16_t)t->item);
  h[MDX_T_UNIQUE] = (unsigned char)(t->info.unique != 0);
  memcpy(h + MDX_T_KEY, t->info.key, strlen(t->info.key)); /* at most MDX_T_KEY_MAX (mdx_build) */
  if (t->info.cond[0]) {
    h[MDX_T_HAS_FOR] = 1;
    memcpy(h + MDX_T_FOR, t->info.cond, strlen(t->info.cond));
  }
  h[MDX_T_PACKED] = t->packed;
  xb_put_le32(h + MDX_T_FIRST, t->first);
  xb_put_le32(h + MDX_T_LAST, t->last);
}

static unsigned char *slot_at(xb_bag *b, uint32_t i) { return b->head + MDX_TABLE + (size_t)i * MDX_SLOT; }

/* The tag's slot from its fields (its links in the names' tree kept). */
static void put_slot(xb_bag *b, const xb_tag *t) {
  unsigned char *s = slot_at(b, t->slot);
  xb_put_le32(s + MDX_S_HEADER, t->header);
  memset(s + MDX_S_NAME, 0, MDX_S_FORMAT - MDX_S_NAME);
  memcpy(s + MDX_S_NAME, t->name, strlen(t->name));
  s[MDX_S_FORMAT] = format_of(t);
  s[MDX_S_TYPE] = (unsigned char)t->info.type;
  b->headDirty = 1;
}

/* The names' tree: slot i's name, and its tree's links (0: none). */
static const char *slot_name(xb_bag *b, uint32_t i) { return (const char *)slot_at(b, i) + MDX_S_NAME; }

static void tree_insert(xb_bag *b, uint32_t i) {
  unsigned char *root = slot_at(b, 0);
  uint32_t at = root[MDX_TREE_ROOT];
  if (!at) {
    root[MDX_TREE_ROOT] = (unsigned char)i;
    return;
  }
  for (uint32_t steps = 0; steps < MDX_SLOT_COUNT; ++steps) {
    unsigned char *s = slot_at(b, at);
    int side = strncmp(slot_name(b, i), slot_name(b, at), MDX_S_FORMAT - MDX_S_NAME) < 0 ? MDX_S_LEFT : MDX_S_RIGHT;
    if (!s[side]) {
      s[side] = (unsigned char)i;
      slot_at(b, i)[MDX_S_PARENT] = (unsigned char)at;
      return;
    }
    at = s[side];
  }
}

/* Slot `i` out of the names' tree: a slot with two children gives way to the first name after it. */
static void tree_remove(xb_bag *b, uint32_t i) {
  unsigned char *s = slot_at(b, i);
  uint32_t left = s[MDX_S_LEFT], right = s[MDX_S_RIGHT], parent = s[MDX_S_PARENT], child;
  if (left && right) {
    uint32_t next = right;
    for (uint32_t steps = 0; slot_at(b, next)[MDX_S_LEFT] && steps < MDX_SLOT_COUNT; ++steps)
      next = slot_at(b, next)[MDX_S_LEFT];
    unsigned char *ns = slot_at(b, next);
    if (next != right) { /* the successor leaves its place, its right child in it */
      uint32_t np = ns[MDX_S_PARENT], nr = ns[MDX_S_RIGHT];
      slot_at(b, np)[MDX_S_LEFT] = (unsigned char)nr;
      if (nr) slot_at(b, nr)[MDX_S_PARENT] = (unsigned char)np;
      ns[MDX_S_RIGHT] = (unsigned char)right;
      slot_at(b, right)[MDX_S_PARENT] = (unsigned char)next;
    }
    ns[MDX_S_LEFT] = (unsigned char)left;
    slot_at(b, left)[MDX_S_PARENT] = (unsigned char)next;
    child = next;
  } else {
    child = left ? left : right;
  }
  if (child) slot_at(b, child)[MDX_S_PARENT] = (unsigned char)parent;
  if (!parent) slot_at(b, 0)[MDX_TREE_ROOT] = (unsigned char)child;
  else if (slot_at(b, parent)[MDX_S_LEFT] == i) slot_at(b, parent)[MDX_S_LEFT] = (unsigned char)child;
  else slot_at(b, parent)[MDX_S_RIGHT] = (unsigned char)child;
}

/* The slot after `i` comes one place down, the links renumbered. */
static void renumber(xb_bag *b, uint32_t i) {
  unsigned char *root = slot_at(b, 0);
  if (root[MDX_TREE_ROOT] > i) --root[MDX_TREE_ROOT];
  for (uint32_t k = 1; k < MDX_SLOT_COUNT; ++k) {
    unsigned char *s = slot_at(b, k);
    for (int f = MDX_S_LEFT; f <= MDX_S_PARENT; ++f)
      if (s[f] > i) --s[f];
  }
}

static void kept_free(kept *k) {
  free(k->keys);
  free(k->recnos);
  memset(k, 0, sizeof *k);
}

/* Keeps a tag the bag no longer lists until the bag goes: an order may still name it, but finds no block through it. */
static void retire(xb_bag *b, xb_tag *t) {
  xb_tag **grown = realloc(b->dead, (b->ndead + 1) * sizeof *grown);
  if (!grown) xb_gc_fatal("out of memory");
  b->dead = grown;
  b->dead[b->ndead++] = t;
  t->on = 0;
  t->gone = 1;
  kept_free(&t->again);
}

/* Takes tag `t` out of the tag table (DELETE TAG): the slots after it a place down, its blocks left in the file. */
static void remove_tag(xb_bag *b, xb_tag *t) {
  uint32_t i = 0;
  while (i < b->ntags && b->tags[i] != t) ++i;
  if (i == b->ntags) return;
  uint32_t slot = t->slot;
  tree_remove(b, slot);
  memmove(slot_at(b, slot), slot_at(b, slot + 1), (size_t)(b->ntags - slot) * MDX_SLOT);
  memset(slot_at(b, b->ntags), 0, MDX_SLOT); /* Clipper leaves it as it was */
  renumber(b, slot);
  memmove(b->tags + i, b->tags + i + 1, (b->ntags - i - 1) * sizeof *b->tags);
  --b->ntags;
  for (uint32_t k = i; k < b->ntags; ++k) --b->tags[k]->slot;
  xb_put_le16(b->head + MDX_TAG_COUNT, (uint16_t)b->ntags);
  b->headDirty = 1;
  b->file.wrote = 1;
  retire(b, t);
}

static void bag_free(xb_bag *b) {
  for (uint32_t i = 0; i < b->ntags; ++i) {
    kept_free(&b->tags[i]->again);
    free(b->tags[i]);
  }
  free(b->tags);
  for (uint32_t i = 0; i < b->ndead; ++i) {
    kept_free(&b->dead[i]->again);
    free(b->dead[i]);
  }
  free(b->dead);
  xb_ifile_free(&b->file);
  free(b);
}

static xb_bag *bag_new(xb_shared *s, int readonly, int exclusive, const xb_ifile_locks *locks) {
  xb_bag *b = calloc(1, sizeof *b);
  if (!b) xb_gc_fatal("out of memory");
  xb_ifile_init(&b->file, &mdx_file, b, s, !exclusive, exclusive ? XB_IFILE_CACHE : XB_IFILE_CACHE_SHARED,
                sizeof(node), locks);
  b->readonly = readonly;
  b->exclusive = exclusive;
  return b;
}

/* A key's text from a header: up to a NUL, `max` bytes at most, trailing blanks left out. */
static void header_text(const unsigned char *h, uint32_t max, char *out) {
  uint32_t n = 0;
  while (n < max && n < XB_INDEX_KEY_MAX && h[n]) ++n;
  while (n && h[n - 1] == ' ') --n;
  memcpy(out, h, n);
  out[n] = '\0';
}

/* The sizes of a tag's items for a key of `keyLen` bytes. */
static void item_sizes(xb_tag *t, uint32_t keyLen) {
  t->keyLen = keyLen;
  t->item = (keyLen + 4 + 3) / 4 * 4;
  t->max = MDX_ROOM / t->item;
}

/* Reads the tag of slot `i`: 0 when its header is not an MDX tag's. */
static int read_tag(xb_bag *b, uint32_t i, int32_t *err) {
  unsigned char *s = slot_at(b, i), h[MDX_BLOCK];
  uint32_t header = xb_get_le32(s + MDX_S_HEADER);
  if (header < MDX_HEADER_PAGES || header > file_pages(b) - MDX_BLOCK_PAGES ||
      !xb_file_read_at(b->file.f, (int64_t)header * MDX_PAGE, h, MDX_BLOCK, err))
    return 0;
  char type = (char)h[MDX_T_TYPE];
  uint32_t keyLen = xb_get_le16(h + MDX_T_KEY_LEN);
  if ((type != 'C' && type != 'N' && type != 'D') || keyLen > MDX_KEY_MAX ||
      (type == 'N' && keyLen != MDX_NUM_LEN) || (type == 'D' && keyLen != MDX_DATE_LEN))
    return 0;
  xb_tag *t = calloc(1, sizeof *t);
  if (!t) xb_gc_fatal("out of memory");
  t->bag = b;
  t->slot = i;
  t->header = header;
  item_sizes(t, keyLen);
  if (xb_get_le16(h + MDX_T_ITEM) != t->item || xb_get_le16(h + MDX_T_MAX) != t->max) {
    free(t);
    return 0;
  }
  header_text(s + MDX_S_NAME, XB_INDEX_NAME_MAX, t->name);
  header_text(h + MDX_T_KEY, MDX_T_KEY_MAX, t->info.key);
  if (h[MDX_T_HAS_FOR]) header_text(h + MDX_T_FOR, MDX_T_FOR_MAX, t->info.cond);
  t->info.type = type;
  t->info.keyLen = keyLen;
  t->info.unique = h[MDX_T_UNIQUE] != 0 || (h[MDX_T_FORMAT] & MDX_UNIQUE) != 0;
  t->info.descend = (h[MDX_T_FORMAT] & MDX_DESCEND) != 0;
  t->info.production = b->head[MDX_PRODUCTION] != 0;
  t->packed = h[MDX_T_PACKED];
  read_tag_numbers(t, h);
  xb_tag **grown = realloc(b->tags, (b->ntags + 1) * sizeof *grown);
  if (!grown) xb_gc_fatal("out of memory");
  b->tags = grown;
  b->tags[b->ntags++] = t;
  return 1;
}

/* Reads the header and the tags: 0 when the file is not an MDX file. */
static int load(xb_bag *b, int32_t *err) {
  int64_t size = xb_platform_file_seek(b->file.f, 0, FS_END, err);
  if (size < 0) return 0;
  if (size < MDX_HEADER || !xb_file_read_at(b->file.f, 0, b->head, MDX_HEADER, err)) {
    *err = XB_FERR_FAILURE;
    return 0;
  }
  uint32_t n = xb_get_le16(b->head + MDX_TAG_COUNT);
  if (b->head[0] != MDX_VERSION || xb_get_le16(b->head + MDX_BLOCK_SIZE) != MDX_BLOCK || n > MDX_TAG_MAX ||
      file_pages(b) < MDX_HEADER_PAGES || file_pages(b) > MDX_PAGES_MAX) {
    *err = XB_FERR_FAILURE;
    return 0;
  }
  int links = slot_at(b, 0)[MDX_TREE_ROOT] <= n; /* the names' tree links tags there are */
  for (uint32_t i = 1; links && i <= n; ++i)
    for (int f = MDX_S_LEFT; f <= MDX_S_PARENT; ++f) links = links && slot_at(b, i)[f] <= n;
  if (!links) {
    *err = XB_FERR_FAILURE;
    return 0;
  }
  for (uint32_t i = 1; i <= n; ++i)
    if (!read_tag(b, i, err)) {
      if (!*err) *err = XB_FERR_FAILURE;
      return 0;
    }
  return 1;
}

static int mdx_open(xb_ctx *ctx, struct xb_area *a, const char *path, int readonly, int exclusive,
                    const xb_ifile_locks *locks, xb_bag **out,
                    int32_t *err) {
  XB_UNUSED(ctx); XB_UNUSED(a);
  xb_shared *s;
  if (!xb_shared_open(path, readonly, exclusive, 0, &s, err)) return 0;
  xb_bag *b = bag_new(s, readonly, exclusive, locks);
  int ok = begin(b, XB_LOCK_READ, err);
  if (ok) {
    ok = load(b, err);
    ok = finish(b, ok, err) && ok;
  }
  if (!ok) {
    if (!*err) *err = XB_FERR_FAILURE;
    int32_t ignored;
    xb_shared_close(b->file.s, &ignored);
    bag_free(b);
    return 0;
  }
  *out = b;
  return 1;
}

/* Starts the file again with no tag, the table's name `table` in its header (and whether it is the table's production
 * file); the tags it had are retired. */
static int start_file(xb_bag *b, const char *table, int production, int32_t *err) {
  while (b->ntags) retire(b, b->tags[--b->ntags]);
  xb_ifile_forget(&b->file);
  if (!xb_platform_file_truncate(b->file.f, 0, err)) return 0;
  memset(b->head, 0, MDX_HEADER);
  b->head[0] = MDX_VERSION;
  for (size_t i = 0; i < MDX_TABLE_NAME_LEN && table[i]; ++i) b->head[MDX_TABLE_NAME + i] = (unsigned char)table[i];
  xb_put_le16(b->head + MDX_BLOCK_PAGES_AT, MDX_BLOCK_PAGES);
  xb_put_le16(b->head + MDX_BLOCK_SIZE, MDX_BLOCK);
  b->head[MDX_PRODUCTION] = (unsigned char)(production != 0);
  b->head[MDX_SLOTS] = MDX_SLOT_COUNT;
  b->head[MDX_SLOT_SIZE] = MDX_SLOT;
  xb_put_le32(b->head + MDX_FILE_PAGES, MDX_HEADER_PAGES);
  b->headDirty = 1;
  b->file.wrote = 1;
  return 1;
}

/* A tag header's block at the end of the file, for tag `t` (written whole from its fields). */
static int header_block(xb_bag *b, xb_tag *t, int32_t *err) {
  node *h = new_block(b, NULL, err);
  if (!h) return 0;
  t->header = page_of(h);
  release(h);
  xb_ifile_place(&b->file, &h->head, 0);
  h->head.dirty = 0;
  t->headerDirty = 1;
  return 1;
}

/* A new tag's fields and its header's block (its root not yet): in the next slot, or in the slot of tag `old`, which
 * goes (its blocks are left in the file). */
static xb_tag *new_tag(xb_bag *b, const char *name, const xb_index_info *info, xb_tag *old, int32_t *err) {
  if (!old && b->ntags >= MDX_TAG_MAX) { /* the tag table is full */
    *err = XB_FERR_FAILURE;
    return NULL;
  }
  xb_tag *t = calloc(1, sizeof *t);
  if (!t) xb_gc_fatal("out of memory");
  t->bag = b;
  strcpy(t->name, name);
  t->info = *info;
  t->info.partial = t->info.custom = 0;
  item_sizes(t, info->keyLen);
  if (!header_block(b, t, err)) {
    free(t);
    return NULL;
  }
  if (old) {
    t->slot = old->slot;
    b->tags[old->slot - 1] = t;
    retire(b, old);
    put_slot(b, t);
    return t;
  }
  xb_tag **grown = realloc(b->tags, (b->ntags + 1) * sizeof *grown);
  if (!grown) xb_gc_fatal("out of memory");
  b->tags = grown;
  b->tags[b->ntags++] = t;
  t->slot = b->ntags;
  xb_put_le16(b->head + MDX_TAG_COUNT, (uint16_t)b->ntags);
  put_slot(b, t);
  memset(slot_at(b, t->slot) + MDX_S_LEFT, 0, MDX_S_PARENT - MDX_S_LEFT + 1); /* another program's slot left there */
  tree_insert(b, t->slot);
  return t;
}

/* The tag's root, an empty leaf: the first of its blocks. */
static int new_root(xb_bag *b, xb_tag *t, int32_t *err) {
  node *r = new_block(b, t, err);
  if (!r) return 0;
  t->root = page_of(r);
  release(r);
  return 1;
}

/* The order of entries `i` and `j` by record number. */
static int by_recno(const void *a, const void *b) {
  uint64_t x = *(const uint64_t *)a, y = *(const uint64_t *)b;
  return x < y ? -1 : x > y;
}

/* The entries sorted as stored, again in record order (as INDEX ON reads them): `keys` and `recnos` made anew. */
static void record_order(const xb_tag *t, const unsigned char *keys, const uint32_t *recnos, uint32_t count,
                         kept *out) {
  uint64_t *order = malloc((size_t)(count ? count : 1) * sizeof *order);
  out->keys = malloc((size_t)(count ? count : 1) * t->keyLen);
  out->recnos = malloc((size_t)(count ? count : 1) * sizeof *out->recnos);
  if (!order || !out->keys || !out->recnos) xb_gc_fatal("out of memory");
  for (uint32_t i = 0; i < count; ++i) order[i] = (uint64_t)recnos[i] << 32 | i;
  qsort(order, count, sizeof *order, by_recno);
  for (uint32_t i = 0; i < count; ++i) {
    uint32_t at = (uint32_t)(order[i] & UINT32_MAX);
    memcpy(out->keys + (size_t)i * t->keyLen, keys + (size_t)at * t->keyLen, t->keyLen);
    out->recnos[i] = recnos[at];
  }
  out->count = count;
  free(order);
}

static int fill(xb_tag *t, const kept *k, int32_t *err) {
  for (uint32_t i = 0; i < k->count; ++i)
    if (!insert_entry(t, k->keys + (size_t)i * t->keyLen, k->recnos[i], err)) return 0;
  return 1;
}

/* REINDEX: the file made anew with every tag rebuilt so far, as Clipper's makes it: their headers, their roots, then
 * each tag's entries in record order. The tags keep their objects (orders name them). */
static int relay(xb_bag *b, int32_t *err) {
  uint32_t n = b->ntags;
  xb_tag **tags = malloc((n ? n : 1) * sizeof *tags);
  if (!tags) xb_gc_fatal("out of memory");
  memcpy(tags, b->tags, n * sizeof *tags);
  char table[MDX_TABLE_NAME_LEN + 1] = {0};
  memcpy(table, b->head + MDX_TABLE_NAME, MDX_TABLE_NAME_LEN);
  b->ntags = 0; /* the tags are put back below, not retired */
  int ok = start_file(b, table, b->head[MDX_PRODUCTION], err);
  for (uint32_t i = 0; ok && i < n; ++i) {
    xb_tag *t = tags[i];
    t->root = t->first = t->last = t->pages = 0;
    if (!(ok = header_block(b, t, err))) break;
    t->on = 0;
    ++t->changes;
    b->tags[b->ntags++] = t;
    t->slot = b->ntags;
    xb_put_le16(b->head + MDX_TAG_COUNT, (uint16_t)b->ntags);
    put_slot(b, t);
    tree_insert(b, t->slot);
  }
  for (uint32_t i = 0; ok && i < n; ++i) ok = new_root(b, tags[i], err);
  for (uint32_t i = 0; ok && i < n; ++i) ok = fill(tags[i], &tags[i]->again, err);
  free(tags);
  return ok;
}

/* The REINDEX is over: the file laid out with every tag it added again, once. */
static int rebuild_done(xb_bag *b, int32_t *err) {
  if (!b->rebuilding) return 1;
  int ok = !b->relayPending || relay(b, err);
  b->rebuilding = b->relayPending = 0;
  for (uint32_t i = 0; i < b->ntags; ++i) kept_free(&b->tags[i]->again);
  return ok;
}

static xb_tag *find_tag(const xb_bag *b, const char *name) {
  for (uint32_t i = 0; i < b->ntags; ++i)
    if (strcmp(b->tags[i]->name, name) == 0) return b->tags[i];
  return NULL;
}

static int mdx_hold(xb_ctx *ctx, xb_bag *b, int write, int32_t *err) {
  XB_UNUSED(ctx);
  return xb_ifile_hold(&b->file, write, err);
}

static int mdx_let_go(xb_ctx *ctx, xb_bag *b, int32_t *err) {
  XB_UNUSED(ctx);
  return xb_ifile_let_go(&b->file, err);
}

static int mdx_busy(xb_bag *b, int32_t *err) { return xb_ifile_busy(&b->file, err); }

static int mdx_flush(xb_ctx *ctx, xb_bag *b, int32_t *err) {
  XB_UNUSED(ctx);
  return b->readonly || (rebuild_done(b, err) && write_all(b, err));
}

static int mdx_close(xb_ctx *ctx, xb_bag *b, int32_t *err) {
  XB_UNUSED(ctx);
  int ok = mdx_flush(ctx, b, err);
  int32_t closeErr = 0;
  if (!xb_shared_close(b->file.s, &closeErr) && ok) {
    *err = closeErr;
    ok = 0;
  }
  bag_free(b);
  return ok;
}

/* Tag `name` from the sorted entries, in the bag open in `*bag` or in the file at `path`: added at the end, or in
 * the slot of the tag of that name. The file is made anew when `fresh` and when it holds no MDX file; made anew in a
 * bag already open (REINDEX), the tags added after make it anew again with all of them, as Clipper's REINDEX lays it
 * out. A file made here is made exclusive, then opened as asked. */
static int mdx_build(xb_ctx *ctx, struct xb_area *a, xb_bag **bag, const char *path, const char *name, int fresh,
                     const xb_index_info *info,
                     const unsigned char *keys, const uint32_t *recnos, uint32_t count, uint32_t records, int readonly,
                     int exclusive, const xb_ifile_locks *locks, xb_tag **tag, int32_t *err) {
  XB_UNUSED(ctx); XB_UNUSED(a);
  XB_UNUSED(records);
  /* A key's text past its room is refused: Clipper's DBFMDX keeps its first 221 bytes, which it then cannot read */
  if (strlen(name) > XB_INDEX_NAME_MAX || info->keyLen > MDX_KEY_MAX || strlen(info->key) > MDX_T_KEY_MAX ||
      strlen(info->cond) > MDX_T_FOR_MAX || (info->type != 'C' && info->type != 'N' && info->type != 'D')) {
    *err = XB_FERR_FAILURE;
    return 0;
  }
  if (readonly || (*bag && (*bag)->readonly)) {
    *err = XB_FERR_ACCESS;
    return 0;
  }
  xb_file_id id;
  int32_t ignored;
  int exists = *bag || xb_platform_path_id(path, &id, &ignored);
  if (!exclusive && exists) { /* another program's tags are not this one's to change (Clipper: Exclusive required) */
    *err = XB_FERR_ACCESS;
    return 0;
  }
  xb_bag *b = *bag;
  int made = 0, ok = 1, again = 0;
  if (!b) {
    made = fresh || !exists;
    xb_shared *s;
    if (!xb_shared_open(path, 0, made || exclusive, made ? XB_SHARED_MAKE : 0, &s, err)) return 0;
    b = bag_new(s, 0, made || exclusive, locks);
  } else {
    for (uint32_t i = b->rebuildFrom; b->rebuilding && !fresh && !again && i < b->ndead; ++i)
      again = strcmp(b->dead[i]->name, name) == 0; /* a tag the REINDEX makes again */
    if (!again) ok = rebuild_done(b, err);
    if (fresh) {
      b->rebuilding = 1;
      b->rebuildFrom = b->ndead;
    }
  }
  int held = ok && mdx_hold(ctx, b, 1, err);
  ok = held;
  if (ok && !*bag && !made) {
    if (!load(b, err)) { /* an empty file is made anew; another one is no MDX file to lose */
      int64_t size = xb_platform_file_seek(b->file.f, 0, FS_END, err);
      for (uint32_t i = 0; i < b->ntags; ++i) free(b->tags[i]);
      b->ntags = 0;
      if (size == 0) {
        *err = 0;
        fresh = 1;
      } else {
        b->file.heldOk = ok = 0;
      }
    }
  }
  xb_tag *t = NULL;
  if (ok) {
    char table[MDX_TABLE_NAME_LEN + 1];
    if (made || fresh) {
      xb_file_stem(path, table, MDX_TABLE_NAME_LEN); /* the table's name, the production file's */
      ok = start_file(b, table, info->production, err);
    }
    xb_tag *old = ok ? find_tag(b, name) : NULL; /* a new tag in its slot */
    if (ok) {
      t = new_tag(b, name, info, old, err);
      ok = t != NULL;
      for (uint32_t i = 0; ok && i < b->ndead; ++i) /* made again (REINDEX): the byte of the tag it was */
        if (strcmp(b->dead[i]->name, name) == 0) t->packed = b->dead[i]->packed;
    }
    if (ok) ok = new_root(b, t, err);
    kept k = {NULL, NULL, 0};
    if (ok) record_order(t, keys, recnos, count, &k);
    if (ok && !again) ok = fill(t, &k, err);
    if (ok && b->rebuilding) {
      t->again = k; /* kept for the tags the REINDEX adds after it */
      k.keys = NULL;
      k.recnos = NULL;
      if (again) b->relayPending = 1; /* laid out once, after the last tag (rebuild_done) */
    }
    kept_free(&k);
    if (!ok) {
      b->file.heldOk = 0;
      if (t) remove_tag(b, t); /* the file keeps no tag half made */
    }
  }
  int released = 1;
  if (held) {
    b->file.heldWrote = 1;
    released = mdx_let_go(ctx, b, err);
  }
  ok = ok && released;
  if (ok && b->exclusive) ok = write_all(b, err);
  if (!*bag) {
    if (!ok) {
      abandon(&b->file);
      mdx_close(ctx, b, &ignored);
      return 0;
    }
    if (made && !exclusive) { /* made exclusive: opened again shared */
      if (!mdx_close(ctx, b, err) || !mdx_open(ctx, a, path, 0, 0, locks, &b, err)) return 0;
      if (!(t = find_tag(b, name))) {
        mdx_close(ctx, b, &ignored);
        *err = XB_FERR_FAILURE;
        return 0;
      }
    }
    *bag = b;
  }
  if (!ok) return 0;
  *tag = t;
  return 1;
}

static uint32_t mdx_tag_count(const xb_bag *b) { return b->ntags; }

static xb_tag *mdx_tag_at(xb_bag *b, uint32_t i, xb_index_info *info, const char **name) {
  xb_tag *t = b->tags[i];
  *info = t->info;
  *name = t->name;
  return t;
}

static void mdx_set_type(xb_tag *t, char type) { t->info.type = type; }

static int mdx_remove(xb_ctx *ctx, xb_bag *b, xb_tag *t, int32_t *err) {
  XB_UNUSED(ctx);
  if (!rebuild_done(b, err)) return 0;
  if (!b->exclusive) { /* as for a new tag */
    *err = XB_FERR_ACCESS;
    return 0;
  }
  if (!begin(b, XB_LOCK_WRITE, err)) return 0;
  remove_tag(b, t);
  return xb_ifile_finish(&b->file, 1, 1, err) && (!b->exclusive || write_all(b, err));
}

static int mdx_sync(xb_ctx *ctx, xb_bag *b, int32_t *err) {
  XB_UNUSED(ctx);
  return b->readonly || xb_platform_file_sync(b->file.f, err);
}

static xb_file mdx_handle(const xb_bag *b) { return b->file.f; }

/* The cursor's operations: under the lock when shared (begin, finish). */
static int mdx_first(xb_ctx *ctx, xb_tag *t, uint32_t *recno, int32_t *err) {
  XB_UNUSED(ctx);
  if (!enter(t, XB_LOCK_READ, err)) return -1;
  int r = go_edge(t, 0, recno, err);
  return finish(t->bag, r >= 0, err) ? r : -1;
}

static int mdx_last(xb_ctx *ctx, xb_tag *t, uint32_t *recno, int32_t *err) {
  XB_UNUSED(ctx);
  if (!enter(t, XB_LOCK_READ, err)) return -1;
  int r = go_edge(t, 1, recno, err);
  return finish(t->bag, r >= 0, err) ? r : -1;
}

static int mdx_next(xb_ctx *ctx, xb_tag *t, uint32_t *recno, int32_t *err) {
  XB_UNUSED(ctx);
  if (!enter(t, XB_LOCK_READ, err)) return -1;
  int r;
  if (!t->displaced) r = go_step(t, 0, recno, err);
  else if (t->on) r = (*recno = t->onRecno, 1); /* the entry after the one that went */
  else r = 0;
  return finish(t->bag, r >= 0, err) ? r : -1;
}

static int mdx_prev(xb_ctx *ctx, xb_tag *t, uint32_t *recno, int32_t *err) {
  XB_UNUSED(ctx);
  if (!enter(t, XB_LOCK_READ, err)) return -1;
  int r = t->displaced && !t->on ? go_edge(t, 1, recno, err) : go_step(t, 1, recno, err);
  return finish(t->bag, r >= 0, err) ? r : -1;
}

static int mdx_seek(xb_ctx *ctx, xb_tag *t, const unsigned char *key, size_t len, int last, uint32_t *recno,
                    int32_t *err) {
  XB_UNUSED(ctx);
  if (!enter(t, XB_LOCK_READ, err)) return -1;
  int r = seek_key(t, key, len, last, recno, err);
  return finish(t->bag, r >= 0, err) ? r : -1;
}

static int mdx_find(xb_ctx *ctx, xb_tag *t, const unsigned char *key, uint32_t recno, uint32_t *found, int32_t *err) {
  XB_UNUSED(ctx);
  if (!enter(t, XB_LOCK_READ, err)) return -1;
  int r = find_entry(t, key, recno, found, err);
  return finish(t->bag, r >= 0, err) ? r : -1;
}

/* A count with no bounds is kept while the tag does not change (exclusive: nobody else changes it). */
static int mdx_count(xb_ctx *ctx, xb_tag *t, const xb_index_bound *lo, const xb_index_bound *hi, uint64_t *n,
                     int32_t *err) {
  XB_UNUSED(ctx);
  if (!enter(t, XB_LOCK_READ, err)) return 0;
  int whole = !lo && !hi && t->bag->exclusive;
  if (whole && t->totalAt == t->changes + 1) {
    *n = t->total;
    return finish(t->bag, 1, err);
  }
  int ok = count_range(t, lo, hi, n, err);
  if (ok && whole) {
    t->total = *n;
    t->totalAt = t->changes + 1;
  }
  return finish(t->bag, ok, err);
}

static int mdx_count_before(xb_ctx *ctx, xb_tag *t, const xb_index_bound *lo, uint64_t *n, int32_t *err) {
  XB_UNUSED(ctx);
  if (!enter(t, XB_LOCK_READ, err)) return 0;
  return finish(t->bag, count_to_cursor(t, lo, n, err), err);
}

static int mdx_select(xb_ctx *ctx, xb_tag *t, const xb_index_bound *lo, uint64_t k, uint32_t *recno, int32_t *err) {
  XB_UNUSED(ctx);
  if (!enter(t, XB_LOCK_READ, err)) return -1;
  int r = select_entry(t, lo, k, recno, err);
  return finish(t->bag, r >= 0, err) ? r : -1;
}

static const unsigned char *mdx_key(xb_tag *t) { return t->on ? t->onKey : NULL; }

static int mdx_at(const xb_tag *t, uint32_t recno) { return t->on && t->placed == t->changes && t->onRecno == recno; }

static int mdx_replace(xb_ctx *ctx, xb_tag *t, const unsigned char *old, const unsigned char *key, uint32_t recno,
                       int32_t *err) {
  XB_UNUSED(ctx);
  if (!enter(t, XB_LOCK_WRITE, err)) return 0;
  int ok = (!old || delete_entry(t, old, recno, err)) && (!key || insert_entry(t, key, recno, err));
  return finish(t->bag, ok, err);
}

const xb_index_format xb_index_mdx = {
    .ext = ".mdx",
    .lockScheme = 7,
    .tagged = 1,
    .keyMax = MDX_KEY_MAX,
    .tiesByRecord = 0,
    .custom = 0,
    .types = "CND",
    .typeError = 1006,
    .alwaysOpens = 1,
    .key_shape = mdx_key_shape,
    .value_key = mdx_value_key,
    .key_value = mdx_key_value,
    .compare = mdx_compare,
    .stored_descending = mdx_stored_descending,
    .open = mdx_open,
    .tag_count = mdx_tag_count,
    .tag_at = mdx_tag_at,
    .build = mdx_build,
    .remove = mdx_remove,
    .set_custom = NULL,
    .set_type = mdx_set_type,
    .hold = mdx_hold,
    .let_go = mdx_let_go,
    .busy = mdx_busy,
    .flush = mdx_flush,
    .sync = mdx_sync,
    .close = mdx_close,
    .handle = mdx_handle,
    .first = mdx_first,
    .last = mdx_last,
    .next = mdx_next,
    .prev = mdx_prev,
    .seek = mdx_seek,
    .find = mdx_find,
    .count = mdx_count,
    .count_before = mdx_count_before,
    .select = mdx_select,
    .key = mdx_key,
    .at = mdx_at,
    .replace = mdx_replace,
};

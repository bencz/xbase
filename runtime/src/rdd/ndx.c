/* NDX index files (dBASE III's, as Clipper 5.3's DBFNDX writes them; rdd/index.h): one order per file, a B+ tree of
 * 512-byte pages whose leaves hold every entry (a key and a record number) and whose branches hold the greatest key of
 * each child but the last. Every binary field is little-endian (core/bytes.h):
 *
 *   page 0, the header: 0-3 the root's page number, 4-7 the number the next new page gets (pages are never given
 *     back: one a change leaves is left where it is), 8-11 zero, 12-13 the key's length, 14-15 the entries a page
 *     holds, 16-17 the key's type (0 character, 1 a number or a date), 18-19 an entry's size (the key's length and 8,
 *     made a multiple of 4), 23 1 for a unique order, from 24 the key expression's text; zeros elsewhere;
 *   every other page: 0-3 its entry count n, then its entries: the child's page number (0 in a leaf), the record
 *     number (0 in a branch) and the key. A branch's entry after its last (at n) holds only the page of the keys after
 *     all others: 4 bytes at 4 + n * entry size, within the page even when n is the most a page holds.
 *
 * A number's key is its double, a date's its day number as a double (an empty date 0). In memory, a number's key is
 * the form whose bytes compare as the numbers do (xb_index_number_key): the cursor's keys and the keys given to the
 * operations are that form, and pages keep the file's.
 *
 * The changes are Clipper's, step by step, so that the files are the same bytes, the bytes past a page's entries
 * included: a page in memory has room for three entries more than a page holds, as Clipper's steps write there.
 * - A build adds the entries one by one, in the order the records were collected.
 * - An entry goes after the entries of its key (a branch's child is the first whose key comes after it). A leaf that
 *   overflows keeps the first half (one more for an odd count) and a new page takes the rest; a branch keeps the
 *   first (keys - 1) / 2 keys with the next page, the following key goes up, a new page takes the rest. The record and
 *   key of the first entry past the kept ones go with the child of the entry after it, the rest of the page moving
 *   down an entry. A root that splits gets a new root above it.
 * - An entry goes from its leaf; its leaf's last entry gone, the first branch above that holds the leaf's key takes
 *   the new last key. A page left with fewer than half the entries a page holds joins its right neighbour of the same
 *   branch (its left one when it is the last) when the two hold fewer than a page does together (a branch's: with the
 *   key between them), the page on the left keeping them; else the two share them, the page that was short of
 *   entries getting the larger half. A root branch left without keys gives way to its only child. */
#include "rdd/index.h"
#include "rdd/ifile.h"

#include "rdd/rdd.h"

#include "core/bytes.h"
#include "core/file.h"
#include "core/shared_file.h"

#include <stdlib.h>
#include <string.h>

#define NDX_PAGE 512
#define NDX_ROOT 0 /* the header's fields: their offsets */
#define NDX_NEXT 4
#define NDX_KEY_LEN 12
#define NDX_MAX 14
#define NDX_TYPE 16
#define NDX_ENTRY_SIZE 18
#define NDX_UNIQUE 23
#define NDX_KEY_TEXT 24
#define NDX_PAGES_HEAD 8  /* the header's bytes a flush rewrites: the root and the next page */
#define NDX_TYPE_NUMBER 1 /* the key type of numbers and dates */
#define NDX_COUNT 4       /* a page's entry count, before its entries */
#define NDX_CHILD 4       /* an entry's child page number, before its record number */
#define NDX_ENTRY_HEAD 8  /* an entry's child page and record number, before its key */
#define NDX_ALIGN 4       /* an entry's size is a multiple of it */
#define NDX_SLACK 3       /* entries a page has room for in memory past those it holds */
#define NDX_DEPTH 40      /* levels a tree may have: past what 2^32 pages hold */
#define NDX_PAGES_MAX (UINT32_MAX / NDX_PAGE) /* page numbers whose offsets a 32-bit offset reaches */

typedef struct page {
  xb_ipage head;
  unsigned char b[]; /* the tag's `buf` bytes */
} page;

struct xb_tag {
  xb_ifile file;                /* shared: each operation under the lock, the pages read again (docs/rdd.md) */
  int readonly;
  xb_index_info info;
  uint32_t esz, max, buf;       /* an entry's size, the entries a page holds, a page's bytes in memory */
  int number;                   /* the keys are doubles in the file */
  uint32_t root, next;          /* the header's page numbers */
  int headerDirty;
  /* The cursor: path[0] is the root; a branch's level holds the child descended, the leaf's the entry. */
  struct {
    uint32_t page, pos;
  } path[NDX_DEPTH];
  uint32_t depth;
  int on;
  uint32_t onRecno;
  unsigned char onKey[XB_INDEX_KEY_MAX]; /* the entry's key, in memory's form */
  int displaced;                /* shared: that entry went; the cursor is on the one after it (or none) */
  uint32_t changes, placed;     /* changes made, and their number when the cursor was placed */
  uint32_t visits;              /* pages a count may still read: a broken file's loop ends as an error */
  uint64_t total;               /* the entries, as a count with no bounds found them while `changes` was totalAt - 1 */
  uint32_t totalAt;             /* 0: none counted */
};

static const xb_ifile_ops ndx_file; /* the file's part of the shared layer (below) */

static uint32_t entry_size(uint32_t keyLen) { return (keyLen + NDX_ENTRY_HEAD + NDX_ALIGN - 1) & ~(NDX_ALIGN - 1u); }

/* A page buffer's fields. */
static uint32_t count(const unsigned char *b) { return xb_get_le32(b); }
static void set_count(unsigned char *b, uint32_t n) { xb_put_le32(b, n); }
static unsigned char *slot(const xb_tag *x, unsigned char *b, uint32_t i) { return b + NDX_COUNT + (size_t)i * x->esz; }
static uint32_t child(const xb_tag *x, unsigned char *b, uint32_t i) { return xb_get_le32(slot(x, b, i)); }
static uint32_t recno_of(const xb_tag *x, unsigned char *b, uint32_t i) {
  return xb_get_le32(slot(x, b, i) + NDX_CHILD);
}
static unsigned char *key_of(const xb_tag *x, unsigned char *b, uint32_t i) {
  return slot(x, b, i) + NDX_ENTRY_HEAD;
}
static int is_leaf(const xb_tag *x, unsigned char *b) { return child(x, b, 0) == 0; }

/* A key of the file in memory's form (`tmp`: room for a number's). */
static const unsigned char *mem_key(const xb_tag *x, const unsigned char *k, unsigned char *tmp) {
  if (!x->number) return k;
  xb_index_number_key(xb_get_le_double(k), tmp);
  return tmp;
}

static void file_key(const xb_tag *x, const unsigned char *k, unsigned char *out) {
  if (x->number) xb_put_le_double(out, xb_index_key_number(k));
  else memcpy(out, k, x->info.keyLen);
}

/* Entry i's key against `len` bytes of `key` (memory's form). */
static int compare_at(const xb_tag *x, unsigned char *b, uint32_t i, const unsigned char *key, size_t len) {
  unsigned char tmp[XB_INDEX_NUMBER_LEN];
  return memcmp(mem_key(x, key_of(x, b, i), tmp), key, len);
}

static uint32_t number_of(const page *p) { return p->head.offset / NDX_PAGE; }

/* Page number `n`, pinned (release it). Its bytes past the page in memory are zeros as it is read. */
static page *get(xb_tag *x, uint32_t n, int32_t *err) {
  if (n == 0 || n >= x->next) {
    *err = XB_FERR_FAILURE;
    return NULL;
  }
  uint32_t offset = n * NDX_PAGE;
  page *p = (page *)xb_ifile_find(&x->file, offset);
  if (p) {
    ++p->head.pins;
    return p;
  }
  p = (page *)xb_ifile_victim(&x->file, err);
  if (!p) return NULL;
  if (!xb_file_read_at(x->file.f, offset, p->b, NDX_PAGE, err)) return NULL;
  memset(p->b + NDX_PAGE, 0, x->buf - NDX_PAGE);
  if (count(p->b) > x->max) {
    *err = XB_FERR_FAILURE;
    return NULL;
  }
  xb_ifile_place(&x->file, &p->head, offset);
  p->head.pins = 1;
  p->head.dirty = 0;
  return p;
}

static void release(page *p) { --p->head.pins; }
static void touched(xb_tag *x, page *p) { xb_ifile_touch(&x->file, &p->head); }

/* A new page, zeros, pinned: the next number of the file. */
static page *new_page(xb_tag *x, int32_t *err) {
  if (x->next >= NDX_PAGES_MAX) {
    *err = XB_FERR_FAILURE;
    return NULL;
  }
  page *p = (page *)xb_ifile_victim(&x->file, err);
  if (!p) return NULL;
  memset(p->b, 0, x->buf);
  xb_ifile_place(&x->file, &p->head, x->next * NDX_PAGE);
  ++x->next;
  p->head.pins = 1;
  touched(x, p);
  x->headerDirty = 1;
  return p;
}

static void put_header(const xb_index_info *info, uint32_t esz, uint32_t max, int number, unsigned char *h) {
  memset(h, 0, NDX_PAGE);
  xb_put_le32(h + NDX_ROOT, 1);
  xb_put_le32(h + NDX_NEXT, 2);
  xb_put_le16(h + NDX_KEY_LEN, (uint16_t)info->keyLen);
  xb_put_le16(h + NDX_MAX, (uint16_t)max);
  xb_put_le16(h + NDX_TYPE, number ? NDX_TYPE_NUMBER : 0);
  xb_put_le16(h + NDX_ENTRY_SIZE, (uint16_t)esz);
  h[NDX_UNIQUE] = (unsigned char)(info->unique != 0);
  memcpy(h + NDX_KEY_TEXT, info->key, strlen(info->key));
}

/* Whether a header (of a file `end` bytes long) is an NDX one: its sizes agree, its root is in the file. */
static int header_valid(const unsigned char *h, int64_t end) {
  uint32_t keyLen = xb_get_le16(h + NDX_KEY_LEN), esz = xb_get_le16(h + NDX_ENTRY_SIZE);
  uint32_t type = xb_get_le16(h + NDX_TYPE), root = xb_get_le32(h + NDX_ROOT);
  return keyLen >= 1 && keyLen <= XB_INDEX_KEY_MAX && esz == entry_size(keyLen) &&
         xb_get_le16(h + NDX_MAX) == (NDX_PAGE - NDX_COUNT) / esz && (type == 0 || type == NDX_TYPE_NUMBER) &&
         (type == 0 || keyLen == XB_INDEX_NUMBER_LEN) && root >= 1 && (int64_t)root * NDX_PAGE < end &&
         end / NDX_PAGE <= NDX_PAGES_MAX;
}

/* The root and the next page from a header (of a file `end` bytes long): the next page within the file, its pages
 * when the header's is none of them (a build that did not end, a damaged header). */
static void set_pages(xb_tag *x, const unsigned char *h, int64_t end) {
  uint32_t pages = end / NDX_PAGE > NDX_PAGES_MAX ? NDX_PAGES_MAX : (uint32_t)(end / NDX_PAGE);
  x->root = xb_get_le32(h + NDX_ROOT);
  x->next = xb_get_le32(h + NDX_NEXT);
  if (x->next <= x->root || x->next > pages) x->next = pages;
}

static int open_tag(const char *path, int readonly, int exclusive, const xb_ifile_locks *locks, xb_tag **out,
                    int32_t *err) {
  xb_shared *sf;
  if (!xb_shared_open(path, readonly, exclusive, 0, &sf, err)) return 0;
  xb_file f = xb_shared_handle(sf);
  unsigned char h[NDX_PAGE];
  int64_t end = -1;
  if (!xb_file_read_at(f, 0, h, NDX_PAGE, err) || (end = xb_platform_file_seek(f, 0, FS_END, err)) < 0 ||
      !header_valid(h, end)) {
    if (end >= 0) *err = XB_FERR_FAILURE;
    int32_t ignored;
    xb_shared_close(sf, &ignored);
    return 0;
  }
  xb_tag *x = calloc(1, sizeof *x);
  if (!x) xb_gc_fatal("out of memory");
  x->readonly = readonly;
  memcpy(x->info.key, h + NDX_KEY_TEXT, XB_INDEX_KEY_MAX);
  x->info.keyLen = xb_get_le16(h + NDX_KEY_LEN);
  x->info.unique = h[NDX_UNIQUE] != 0;
  x->number = xb_get_le16(h + NDX_TYPE) == NDX_TYPE_NUMBER;
  x->esz = entry_size(x->info.keyLen);
  x->max = (NDX_PAGE - NDX_COUNT) / x->esz;
  x->buf = NDX_COUNT + (x->max + NDX_SLACK) * x->esz;
  set_pages(x, h, end);
  xb_ifile_init(&x->file, &ndx_file, x, sf, !exclusive, exclusive ? XB_IFILE_CACHE : XB_IFILE_CACHE_SHARED,
                sizeof(page) + x->buf, locks);
  *out = x;
  return 1;
}

static int flush_tag(xb_tag *x, int32_t *err) {
  if (!xb_ifile_write_all(&x->file, err)) return 0;
  if (!x->headerDirty) return 1;
  unsigned char h[NDX_PAGES_HEAD];
  xb_put_le32(h + NDX_ROOT, x->root);
  xb_put_le32(h + NDX_NEXT, x->next);
  if (!xb_platform_file_write_at(x->file.f, 0, h, sizeof h, err)) return 0;
  x->headerDirty = 0;
  return 1;
}

static int close_tag(xb_tag *x, int32_t *err) {
  int ok = x->readonly || flush_tag(x, err);
  int32_t closeErr = 0;
  if (!xb_shared_close(x->file.s, &closeErr) && ok) {
    *err = closeErr;
    ok = 0;
  }
  xb_ifile_free(&x->file);
  free(x);
  return ok;
}

static int push(xb_tag *x, uint32_t n, uint32_t pos, int32_t *err) {
  if (x->depth >= NDX_DEPTH) {
    *err = XB_FERR_FAILURE;
    return 0;
  }
  x->path[x->depth].page = n;
  x->path[x->depth].pos = pos;
  ++x->depth;
  return 1;
}

/* The cursor on the leaf's entry at the path's end: its record number. */
static int on_entry(xb_tag *x, uint32_t *recno, int32_t *err) {
  page *p = get(x, x->path[x->depth - 1].page, err);
  if (!p) return -1;
  uint32_t pos = x->path[x->depth - 1].pos;
  unsigned char tmp[XB_INDEX_NUMBER_LEN];
  *recno = x->onRecno = recno_of(x, p->b, pos);
  memcpy(x->onKey, mem_key(x, key_of(x, p->b, pos), tmp), x->info.keyLen);
  release(p);
  x->on = 1;
  x->placed = x->changes;
  return 1;
}

/* Down from page `n` to a leaf along the first (`last`: the last) children, pushing the path; the leaf's level on
 * its first (last) entry. */
static int edge(xb_tag *x, uint32_t n, int last, int32_t *err) {
  for (;;) {
    page *p = get(x, n, err);
    if (!p) return 0;
    uint32_t c = count(p->b);
    int leaf = is_leaf(x, p->b);
    uint32_t pos = !last ? 0 : leaf ? (c ? c - 1 : 0) : c;
    uint32_t down = leaf ? 0 : child(x, p->b, pos);
    release(p);
    if (!push(x, n, pos, err)) return 0;
    if (leaf) return 1;
    n = down;
  }
}

/* From the leaf at the path's end, whose entry at `pos` (forward) or before it (back) is past its entries: on to the
 * nearest leaf with entries that way, on its first (last) entry. 1 on an entry, 0 when none is left, -1 after an
 * error. */
static int settle(xb_tag *x, int back, uint32_t *recno, int32_t *err) {
  for (;;) {
    page *p = get(x, x->path[x->depth - 1].page, err);
    if (!p) return -1;
    uint32_t n = count(p->b), pos = x->path[x->depth - 1].pos;
    release(p);
    if (pos < n) return on_entry(x, recno, err);
    /* up to a branch with a child that way */
    uint32_t d = x->depth - 1;
    for (;;) {
      if (d == 0) {
        x->on = 0;
        return 0;
      }
      --d;
      page *b = get(x, x->path[d].page, err);
      if (!b) return -1;
      uint32_t bn = count(b->b), bpos = x->path[d].pos;
      release(b);
      if (back ? bpos > 0 : bpos < bn) {
        x->path[d].pos = back ? bpos - 1 : bpos + 1;
        break;
      }
    }
    page *b = get(x, x->path[d].page, err);
    if (!b) return -1;
    uint32_t down = child(x, b->b, x->path[d].pos);
    release(b);
    x->depth = d + 1;
    if (!edge(x, down, back, err)) return -1;
  }
}

static int go_first(xb_tag *x, uint32_t *recno, int32_t *err) {
  x->depth = 0;
  return edge(x, x->root, 0, err) ? settle(x, 0, recno, err) : -1;
}

static int go_last(xb_tag *x, uint32_t *recno, int32_t *err) {
  x->depth = 0;
  return edge(x, x->root, 1, err) ? settle(x, 1, recno, err) : -1;
}

static int go_next(xb_tag *x, uint32_t *recno, int32_t *err) {
  ++x->path[x->depth - 1].pos;
  return settle(x, 0, recno, err);
}

static int go_prev(xb_tag *x, uint32_t *recno, int32_t *err) {
  uint32_t *pos = &x->path[x->depth - 1].pos;
  if (*pos > 0) {
    --*pos;
    return on_entry(x, recno, err);
  }
  page *p = get(x, x->path[x->depth - 1].page, err); /* before the leaf's first: past its entries, back */
  if (!p) return -1;
  *pos = count(p->b);
  release(p);
  return settle(x, 1, recno, err);
}

/* Whether entry i of a page comes before the bound (a branch's entry: its key, the greatest of its child). Equal keys
 * come in the order they were added, not by record: a whole bound compares the key alone. */
static int before(const xb_tag *x, const xb_index_bound *t, unsigned char *b, uint32_t i) {
  int c = compare_at(x, b, i, t->key, t->whole ? x->info.keyLen : t->len);
  return t->past ? c <= 0 : c < 0;
}

/* The index in page buffer `b` of its first entry not before the bound (its count when there is none): in a branch,
 * the child where entries not before it may start. */
static uint32_t lower_bound(const xb_tag *x, const xb_index_bound *t, unsigned char *b) {
  uint32_t lo = 0, hi = count(b);
  while (lo < hi) {
    uint32_t mid = lo + (hi - lo) / 2;
    if (before(x, t, b, mid)) lo = mid + 1;
    else hi = mid;
  }
  return lo;
}

/* Places the cursor on the first entry not before the bound; 0 when every entry is. */
static int descend(xb_tag *x, const xb_index_bound *t, uint32_t *recno, int32_t *err) {
  uint32_t n = x->root;
  x->depth = 0;
  for (;;) {
    page *p = get(x, n, err);
    if (!p) return -1;
    uint32_t pos = lower_bound(x, t, p->b);
    int leaf = is_leaf(x, p->b);
    uint32_t down = leaf ? 0 : child(x, p->b, pos);
    release(p);
    if (!push(x, n, pos, err)) return -1;
    if (leaf) return settle(x, 0, recno, err);
    n = down;
  }
}

static int seek_key(xb_tag *x, const unsigned char *key, size_t len, int last, uint32_t *recno, int32_t *err) {
  xb_index_bound t = {key, len < x->info.keyLen ? len : x->info.keyLen, 0, 0, last};
  int r = descend(x, &t, recno, err);
  if (!last) return r;
  if (r == 0) return go_last(x, recno, err);
  return r < 0 ? r : go_prev(x, recno, err);
}

/* The entry (key, recno): among the entries of its key, which come in the order they were added. Not there: the
 * first entry after the key's. */
static int find_entry(xb_tag *x, const unsigned char *key, uint32_t recno, uint32_t *found, int32_t *err) {
  int r = seek_key(x, key, x->info.keyLen, 0, found, err);
  while (r > 0 && *found != recno && memcmp(x->onKey, key, x->info.keyLen) == 0) r = go_next(x, found, err);
  return r;
}

/* Counting: the format keeps no counts, so the leaves are read; a broken file's loop ends as an error. */
static page *get_level(xb_tag *x, uint32_t n, uint32_t depth, int32_t *err) {
  if (depth >= NDX_DEPTH || x->visits == 0) {
    *err = XB_FERR_FAILURE;
    return NULL;
  }
  --x->visits;
  return get(x, n, err);
}

/* Adds to `*n` the entries under page `pg` not before `lo` and before `hi` (NULL: no bound that side), or, with
 * `cursor`, before the cursor's entry, whose path goes through this page. Only the pages that hold the bounds are
 * searched; the subtrees between them are counted whole. */
static int count_between(xb_tag *x, uint32_t pg, uint32_t depth, const xb_index_bound *lo, const xb_index_bound *hi,
                         int cursor, uint64_t *n, int32_t *err) {
  page *p = get_level(x, pg, depth, err);
  if (!p) return 0;
  uint32_t c = count(p->b);
  uint32_t a = lo ? lower_bound(x, lo, p->b) : 0;
  uint32_t b = cursor ? x->path[depth].pos : hi ? lower_bound(x, hi, p->b) : c;
  if (is_leaf(x, p->b)) {
    release(p);
    if (b > a) *n += b - a;
    return 1;
  }
  if (a > b) {
    release(p);
    return 1;
  }
  uint32_t *kids = malloc((size_t)(b - a + 1) * sizeof *kids);
  if (!kids) xb_gc_fatal("out of memory");
  for (uint32_t i = a; i <= b; ++i) kids[i - a] = child(x, p->b, i);
  release(p);
  int ok = 1;
  for (uint32_t i = a; ok && i <= b; ++i) {
    int last = i == b && (cursor || hi);
    ok = count_between(x, kids[i - a], depth + 1, i == a ? lo : NULL, last && !cursor ? hi : NULL, last && cursor, n,
                       err);
  }
  free(kids);
  return ok;
}

static int count_range(xb_tag *x, const xb_index_bound *lo, const xb_index_bound *hi, uint64_t *n, int32_t *err) {
  *n = 0;
  x->visits = x->next;
  return count_between(x, x->root, 0, lo, hi, 0, n, err);
}

static int count_to_cursor(xb_tag *x, const xb_index_bound *lo, uint64_t *n, int32_t *err) {
  *n = 0;
  x->visits = x->next;
  return x->on ? count_between(x, x->root, 0, lo, NULL, 1, n, err) : 1;
}

/* Places the cursor on entry `*k` (from 0) among those under page `pg` not before `lo` (NULL: all), the path above
 * it at levels 0 .. depth - 1: 1 on it, 0 when there are fewer (`*k` less those there are), -1 after an error. */
static int select_from(xb_tag *x, uint32_t pg, uint32_t depth, const xb_index_bound *lo, uint64_t *k, uint32_t *recno,
                       int32_t *err) {
  page *p = get_level(x, pg, depth, err);
  if (!p) return -1;
  uint32_t c = count(p->b), a = lo ? lower_bound(x, lo, p->b) : 0;
  x->path[depth].page = pg;
  if (is_leaf(x, p->b)) {
    release(p);
    uint32_t there = c > a ? c - a : 0;
    if (*k >= there) {
      *k -= there;
      return 0;
    }
    x->path[depth].pos = a + (uint32_t)*k;
    x->depth = depth + 1;
    return on_entry(x, recno, err);
  }
  uint32_t *kids = malloc((size_t)(c - a + 1) * sizeof *kids);
  if (!kids) xb_gc_fatal("out of memory");
  for (uint32_t i = a; i <= c; ++i) kids[i - a] = child(x, p->b, i);
  release(p);
  int r = 0;
  for (uint32_t i = a; r == 0 && i <= c; ++i) {
    x->path[depth].pos = i;
    r = select_from(x, kids[i - a], depth + 1, i == a ? lo : NULL, k, recno, err);
  }
  free(kids);
  return r;
}

static int select_entry(xb_tag *x, const xb_index_bound *lo, uint64_t k, uint32_t *recno, int32_t *err) {
  x->visits = x->next;
  int r = select_from(x, x->root, 0, lo, &k, recno, err);
  if (r <= 0) x->on = 0;
  return r;
}

/* Branch slot j's key becomes `key` (the file's form). */
static void set_key(xb_tag *x, unsigned char *b, uint32_t j, const unsigned char *key) {
  memcpy(key_of(x, b, j), key, x->info.keyLen);
}

static int split(xb_tag *x, uint32_t d, int leaf, int32_t *err);

/* The page at path level d split into page `left` and the new page `right`; `up` the greatest key on the left. */
static int split_up(xb_tag *x, uint32_t d, uint32_t left, uint32_t right, const unsigned char *up, int32_t *err) {
  if (d == 0) { /* the root split: a new one above */
    page *r = new_page(x, err);
    if (!r) return 0;
    xb_put_le32(slot(x, r->b, 0), left);
    set_key(x, r->b, 0, up);
    xb_put_le32(slot(x, r->b, 1), right);
    set_count(r->b, 1);
    x->root = number_of(r);
    release(r);
    return 1;
  }
  page *p = get(x, x->path[d - 1].page, err);
  if (!p) return 0;
  uint32_t j = x->path[d - 1].pos, n = count(p->b);
  memmove(slot(x, p->b, j + 1), slot(x, p->b, j), (size_t)(n - j) * x->esz + NDX_CHILD);
  xb_put_le32(slot(x, p->b, j), left);
  xb_put_le32(slot(x, p->b, j) + NDX_CHILD, 0);
  set_key(x, p->b, j, up);
  xb_put_le32(slot(x, p->b, j + 1), right);
  set_count(p->b, n + 1);
  touched(x, p);
  release(p);
  return n + 1 > x->max ? split(x, d - 1, 0, err) : 1;
}

/* The page at path level d holds one entry (a branch: one key) more than a page does. */
static int split(xb_tag *x, uint32_t d, int leaf, int32_t *err) {
  page *p = get(x, x->path[d].page, err);
  if (!p) return 0;
  uint32_t total = count(p->b);
  uint32_t left = leaf ? (total + 1) / 2 : (total - 1) / 2;
  uint32_t first = leaf ? left : left + 1, moved = leaf ? total - left : total - left - 1;
  page *r = new_page(x, err);
  if (!r) {
    release(p);
    return 0;
  }
  memcpy(slot(x, r->b, 0), slot(x, p->b, first), (size_t)(moved + (leaf ? 0 : 1)) * x->esz);
  set_count(r->b, moved);
  unsigned char up[XB_INDEX_KEY_MAX];
  memcpy(up, key_of(x, p->b, leaf ? left - 1 : left), x->info.keyLen);
  memmove(slot(x, p->b, left) + NDX_CHILD, slot(x, p->b, left + 1) + NDX_CHILD, (size_t)(total - left) * x->esz);
  set_count(p->b, left);
  touched(x, p);
  uint32_t l = number_of(p), rn = number_of(r);
  release(r);
  release(p);
  return split_up(x, d, l, rn, up, err);
}

static int insert_entry(xb_tag *x, const unsigned char *key, uint32_t recno, int32_t *err) {
  uint32_t found;
  if (x->info.unique) {
    int r = seek_key(x, key, x->info.keyLen, 0, &found, err);
    if (r < 0) return 0;
    if (r > 0 && memcmp(x->onKey, key, x->info.keyLen) == 0) return 1;
  }
  ++x->changes;
  x->on = 0;
  x->depth = 0;
  uint32_t n = x->root;
  for (;;) { /* after the entries of the key */
    page *p = get(x, n, err);
    if (!p) return 0;
    uint32_t c = count(p->b), pos = 0;
    while (pos < c && compare_at(x, p->b, pos, key, x->info.keyLen) <= 0) ++pos;
    int leaf = is_leaf(x, p->b);
    uint32_t down = leaf ? 0 : child(x, p->b, pos);
    if (leaf) {
      memmove(slot(x, p->b, pos + 1), slot(x, p->b, pos), (size_t)(c - pos) * x->esz);
      xb_put_le32(slot(x, p->b, pos), 0);
      xb_put_le32(slot(x, p->b, pos) + NDX_CHILD, recno);
      file_key(x, key, key_of(x, p->b, pos));
      set_count(p->b, c + 1);
      touched(x, p);
    }
    release(p);
    if (!push(x, n, pos, err)) return 0;
    if (leaf) return c + 1 > x->max ? split(x, x->depth - 1, 1, err) : 1;
    n = down;
  }
}

/* A leaf left empty that no page can take entries from (one entry a page; the only child of a branch with no key)
 * leaves its branch (with the branch's key before it, or the one before the last child), and a branch left with no
 * child leaves its own; a root left with none is an empty leaf. Clipper's DBFNDX reads no empty leaf. */
static int drop(xb_tag *x, uint32_t d, int32_t *err) {
  page *parent = get(x, x->path[d - 1].page, err);
  if (!parent) return 0;
  uint32_t j = x->path[d - 1].pos, pn = count(parent->b);
  touched(x, parent);
  if (pn == 0 && d - 1 > 0) {
    release(parent);
    return drop(x, d - 1, err);
  }
  if (pn == 0) {
    xb_put_le32(slot(x, parent->b, 0), 0);
  } else {
    if (j < pn) memmove(slot(x, parent->b, j), slot(x, parent->b, j + 1), (size_t)(pn - j - 1) * x->esz + NDX_CHILD);
    set_count(parent->b, pn - 1);
  }
  release(parent);
  return 1;
}

/* The page at path level d may hold fewer entries than half a page's: it joins its neighbour or shares with it. */
static int underflow(xb_tag *x, uint32_t d, int leaf, int32_t *err) {
  page *p = get(x, x->path[d].page, err);
  if (!p) return 0;
  uint32_t n = count(p->b);
  if (leaf && n == 0 && d > 0 && x->max / 2 == 0) {
    release(p);
    return drop(x, d, err);
  }
  if (d == 0) { /* the root: one left without keys gives way to its child */
    if (!leaf && n == 0) {
      x->root = child(x, p->b, 0);
      x->headerDirty = 1;
    }
    release(p);
    return 1;
  }
  release(p);
  if (n >= x->max / 2) return 1;
  page *parent = get(x, x->path[d - 1].page, err);
  if (!parent) return 0;
  uint32_t j = x->path[d - 1].pos, pn = count(parent->b);
  if (pn == 0) { /* its branch's only child (Clipper leaves such branches when pages hold few entries): no
                    neighbour to join; left empty, it leaves its branch */
    release(parent);
    return leaf && n == 0 ? drop(x, d, err) : 1;
  }
  uint32_t sj = j < pn ? j : j - 1; /* the key between the two pages */
  int shortLeft = j < pn;
  page *lp = get(x, child(x, parent->b, sj), err);
  page *rp = lp ? get(x, child(x, parent->b, sj + 1), err) : NULL;
  if (!rp) {
    if (lp) release(lp);
    release(parent);
    return 0;
  }
  unsigned char *L = lp->b, *R = rp->b, *P = parent->b;
  uint32_t ln = count(L), rn = count(R), total = ln + rn;
  size_t es = x->esz;
  touched(x, lp);
  touched(x, rp);
  touched(x, parent);
  if (total < x->max) { /* joined in the left page; the right one is left */
    if (leaf) {
      memcpy(slot(x, L, ln), slot(x, R, 0), (size_t)rn * es);
      set_count(L, total);
    } else {
      set_key(x, L, ln, key_of(x, P, sj));
      memcpy(slot(x, L, ln + 1), slot(x, R, 0), (size_t)rn * es + NDX_CHILD);
      set_count(L, total + 1);
    }
    memmove(slot(x, P, sj) + NDX_CHILD, slot(x, P, sj + 1) + NDX_CHILD, (size_t)(pn - sj - 1) * es);
    set_count(P, pn - 1);
    release(rp);
    release(lp);
    release(parent);
    return underflow(x, d - 1, 0, err);
  }
  uint32_t nl = shortLeft ? (total + 1) / 2 : total / 2; /* the page short of entries gets the larger half */
  if (leaf) {
    if (nl > ln) {
      uint32_t m = nl - ln;
      memcpy(slot(x, L, ln), slot(x, R, 0), (size_t)m * es);
      memmove(slot(x, R, 0), slot(x, R, m), (size_t)(rn - m) * es);
    } else {
      uint32_t m = ln - nl;
      memmove(slot(x, R, m), slot(x, R, 0), (size_t)rn * es);
      memcpy(slot(x, R, 0), slot(x, L, nl), (size_t)m * es);
    }
    set_key(x, P, sj, key_of(x, L, nl - 1));
  } else {
    unsigned char up[XB_INDEX_KEY_MAX];
    if (nl > ln) {
      uint32_t m = nl - ln;
      set_key(x, L, ln, key_of(x, P, sj));
      memcpy(slot(x, L, ln + 1), slot(x, R, 0), (size_t)m * es);
      memcpy(up, key_of(x, R, m - 1), x->info.keyLen);
      memmove(slot(x, R, 0), slot(x, R, m), (size_t)(rn - m) * es + NDX_CHILD);
    } else {
      uint32_t m = ln - nl;
      memmove(slot(x, R, m), slot(x, R, 0), (size_t)rn * es + NDX_CHILD);
      memcpy(slot(x, R, 0), slot(x, L, nl + 1), (size_t)(m - 1) * es);
      xb_put_le32(slot(x, R, m - 1), child(x, L, ln));
      set_key(x, R, m - 1, key_of(x, P, sj));
      memcpy(up, key_of(x, L, nl), x->info.keyLen);
    }
    set_key(x, P, sj, up);
  }
  set_count(L, nl);
  set_count(R, total - nl);
  release(rp);
  release(lp);
  release(parent);
  return 1;
}

static int delete_entry(xb_tag *x, const unsigned char *key, uint32_t recno, int32_t *err) {
  uint32_t found;
  int r = find_entry(x, key, recno, &found, err);
  if (r < 0) return 0;
  if (r == 0 || found != recno || memcmp(x->onKey, key, x->info.keyLen) != 0) return 1; /* not there */
  ++x->changes;
  x->on = 0;
  uint32_t d = x->depth - 1, pos = x->path[d].pos;
  page *p = get(x, x->path[d].page, err);
  if (!p) return 0;
  uint32_t n = count(p->b);
  memmove(slot(x, p->b, pos), slot(x, p->b, pos + 1), (size_t)(n - pos - 1) * x->esz);
  set_count(p->b, n - 1);
  touched(x, p);
  if (pos == n - 1 && n > 1) { /* its last entry went: the branch that holds the leaf's key takes the new one */
    for (uint32_t k = d; k-- > 0;) {
      page *b = get(x, x->path[k].page, err);
      if (!b) {
        release(p);
        return 0;
      }
      int holds = x->path[k].pos < count(b->b);
      if (holds) {
        set_key(x, b->b, x->path[k].pos, key_of(x, p->b, n - 2));
        touched(x, b);
      }
      release(b);
      if (holds) break;
    }
  }
  release(p);
  return underflow(x, d, 1, err);
}

/* Shared indexes. Every operation holds the index lock (a read lock to read, a write lock to change it); the file
 * keeps no counter of changes, so the pages kept are read again each time, the header first, and the cursor placed
 * again on its entry (gone: on the one after it, `displaced`). A change is written before the lock goes. An
 * exclusive index skips all of it. */

/* Whether the cursor's path still leads from the root to its entry (the pages read again): its place stands, and
 * equal keys need not be walked to find it. -1 after an error. */
static int on_path(xb_tag *x, int32_t *err) {
  uint32_t n = x->root;
  for (uint32_t d = 0; d < x->depth; ++d) {
    if (x->path[d].page != n) return 0;
    page *p = get(x, n, err);
    if (!p) return -1;
    uint32_t c = count(p->b), pos = x->path[d].pos;
    int leaf = is_leaf(x, p->b), last = d + 1 == x->depth, ok;
    if (leaf != last || pos > c || (leaf && pos == c)) {
      ok = 0;
    } else if (leaf) {
      unsigned char tmp[XB_INDEX_NUMBER_LEN];
      ok = recno_of(x, p->b, pos) == x->onRecno &&
           memcmp(mem_key(x, key_of(x, p->b, pos), tmp), x->onKey, x->info.keyLen) == 0;
    } else {
      ok = 1;
      n = child(x, p->b, pos);
    }
    release(p);
    if (!ok) return 0;
  }
  return 1;
}

/* The lock just taken: the header read again, the pages kept forgotten, the cursor placed again. */
static int refresh(xb_ifile *f, int32_t *err) {
  xb_tag *x = f->owner;
  x->displaced = 0;
  unsigned char h[NDX_PAGES_HEAD];
  int64_t end = -1;
  if (!xb_file_read_at(f->f, 0, h, sizeof h, err) || (end = xb_platform_file_seek(f->f, 0, FS_END, err)) < 0)
    return 0;
  xb_ifile_forget(f);
  set_pages(x, h, end);
  ++x->changes;
  if (!x->on) return 1;
  int still = on_path(x, err);
  if (still < 0) return 0;
  if (still) {
    x->placed = x->changes;
    return 1;
  }
  uint32_t was = x->onRecno, found;
  unsigned char key[XB_INDEX_KEY_MAX];
  memcpy(key, x->onKey, x->info.keyLen);
  int r = find_entry(x, key, was, &found, err);
  if (r < 0) return 0;
  x->displaced = r == 0 || found != was || memcmp(x->onKey, key, x->info.keyLen) != 0;
  return 1;
}

static int commit(xb_ifile *f, int32_t *err) { return flush_tag(f->owner, err); }

static void abandon(xb_ifile *f) {
  xb_tag *x = f->owner;
  xb_ifile_forget(f);
  x->headerDirty = 0;
}

static int write_page(xb_ifile *f, xb_ipage *p, int32_t *err) {
  return xb_platform_file_write_at(f->f, p->offset, ((page *)p)->b, NDX_PAGE, err);
}

static const xb_ifile_ops ndx_file = {
    .min = XB_IFILE_CACHE_MIN,
    .write = write_page,
    .refresh = refresh,
    .commit = commit,
    .abandon = abandon,
};

static int begin(xb_tag *x, int kind, int32_t *err) { return xb_ifile_begin(&x->file, kind, err); }

static int finish(xb_tag *x, int ok, int wrote, int32_t *err) { return xb_ifile_finish(&x->file, ok, wrote, err); }

static int ndx_first(xb_ctx *ctx, xb_tag *x, uint32_t *recno, int32_t *err) {
  XB_UNUSED(ctx);
  if (!begin(x, XB_LOCK_READ, err)) return -1;
  int r = go_first(x, recno, err);
  return finish(x, r >= 0, 0, err) ? r : -1;
}

static int ndx_last(xb_ctx *ctx, xb_tag *x, uint32_t *recno, int32_t *err) {
  XB_UNUSED(ctx);
  if (!begin(x, XB_LOCK_READ, err)) return -1;
  int r = go_last(x, recno, err);
  return finish(x, r >= 0, 0, err) ? r : -1;
}

static int ndx_next(xb_ctx *ctx, xb_tag *x, uint32_t *recno, int32_t *err) {
  XB_UNUSED(ctx);
  if (!begin(x, XB_LOCK_READ, err)) return -1;
  int r;
  if (!x->displaced) r = x->on ? go_next(x, recno, err) : 0;
  else if (x->on) r = (*recno = x->onRecno, 1); /* the entry after the one that went */
  else r = 0;
  return finish(x, r >= 0, 0, err) ? r : -1;
}

static int ndx_prev(xb_ctx *ctx, xb_tag *x, uint32_t *recno, int32_t *err) {
  XB_UNUSED(ctx);
  if (!begin(x, XB_LOCK_READ, err)) return -1;
  int r = !x->on ? go_last(x, recno, err) : go_prev(x, recno, err);
  return finish(x, r >= 0, 0, err) ? r : -1;
}

static int ndx_seek(xb_ctx *ctx, xb_tag *x, const unsigned char *key, size_t len, int last, uint32_t *recno,
                    int32_t *err) {
  XB_UNUSED(ctx);
  if (!begin(x, XB_LOCK_READ, err)) return -1;
  int r = seek_key(x, key, len, last, recno, err);
  return finish(x, r >= 0, 0, err) ? r : -1;
}

static int ndx_find(xb_ctx *ctx, xb_tag *x, const unsigned char *key, uint32_t recno, uint32_t *found, int32_t *err) {
  XB_UNUSED(ctx);
  if (!begin(x, XB_LOCK_READ, err)) return -1;
  int r;
  if (x->on && !x->displaced && x->onRecno == recno && memcmp(x->onKey, key, x->info.keyLen) == 0)
    r = (*found = recno, 1); /* the cursor is on it: its key's entries before it are not walked again */
  else r = find_entry(x, key, recno, found, err);
  return finish(x, r >= 0, 0, err) ? r : -1;
}

/* A count with no bounds is kept while the index does not change (no entry added or removed here, no operation of
 * a shared file, which may have found another program's change). */
static int ndx_count(xb_ctx *ctx, xb_tag *x, const xb_index_bound *lo, const xb_index_bound *hi, uint64_t *n,
                     int32_t *err) {
  XB_UNUSED(ctx);
  if (!begin(x, XB_LOCK_READ, err)) return 0;
  int whole = !lo && !hi;
  if (whole && x->totalAt == x->changes + 1) {
    *n = x->total;
    return finish(x, 1, 0, err);
  }
  int ok = count_range(x, lo, hi, n, err);
  if (ok && whole) {
    x->total = *n;
    x->totalAt = x->changes + 1;
  }
  return finish(x, ok, 0, err);
}

static int ndx_count_before(xb_ctx *ctx, xb_tag *x, const xb_index_bound *lo, uint64_t *n, int32_t *err) {
  XB_UNUSED(ctx);
  if (!begin(x, XB_LOCK_READ, err)) return 0;
  return finish(x, count_to_cursor(x, lo, n, err), 0, err);
}

static int ndx_select(xb_ctx *ctx, xb_tag *x, const xb_index_bound *lo, uint64_t k, uint32_t *recno, int32_t *err) {
  XB_UNUSED(ctx);
  if (!begin(x, XB_LOCK_READ, err)) return -1;
  int r = select_entry(x, lo, k, recno, err);
  return finish(x, r >= 0, 0, err) ? r : -1;
}

static int ndx_replace(xb_ctx *ctx, xb_tag *x, const unsigned char *old, const unsigned char *key, uint32_t recno,
                       int32_t *err) {
  XB_UNUSED(ctx);
  if (!begin(x, XB_LOCK_WRITE, err)) return 0;
  int ok = (!old || delete_entry(x, old, recno, err)) && (!key || insert_entry(x, key, recno, err));
  x->on = 0;
  return finish(x, ok, 1, err);
}

static const unsigned char *ndx_key(xb_tag *x) { return x->on ? x->onKey : NULL; }

static int ndx_at(const xb_tag *x, uint32_t recno) { return x->on && x->placed == x->changes && x->onRecno == recno; }

/* An NDX file is a bag of one order. */
struct xb_bag {
  xb_tag *tag;
};

static int ndx_hold(xb_ctx *ctx, xb_bag *b, int write, int32_t *err) {
  XB_UNUSED(ctx);
  return xb_ifile_hold(&b->tag->file, write, err);
}

static int ndx_let_go(xb_ctx *ctx, xb_bag *b, int32_t *err) {
  XB_UNUSED(ctx);
  return xb_ifile_let_go(&b->tag->file, err);
}

static int ndx_busy(xb_bag *b, int32_t *err) { return xb_ifile_busy(&b->tag->file, err); }

static int ndx_open(xb_ctx *ctx, struct xb_area *a, const char *path, int readonly, int exclusive,
                    const xb_ifile_locks *locks, xb_bag **out,
                    int32_t *err) {
  XB_UNUSED(ctx); XB_UNUSED(a);
  xb_tag *t;
  if (!open_tag(path, readonly, exclusive, locks, &t, err)) return 0;
  xb_bag *b = malloc(sizeof *b);
  if (!b) xb_gc_fatal("out of memory");
  b->tag = t;
  *out = b;
  return 1;
}

static uint32_t ndx_tag_count(const xb_bag *b) {
  (void)b;
  return 1;
}

static xb_tag *ndx_tag_at(xb_bag *b, uint32_t i, xb_index_info *info, const char **name) {
  (void)i;
  *info = b->tag->info;
  *name = NULL; /* the file's name */
  return b->tag;
}

/* A new file each time (one order per file: the caller closed one of the name): its header and an empty root leaf,
 * then the entries added one by one, in the order given. */
static int ndx_build(xb_ctx *ctx, struct xb_area *a, xb_bag **bag, const char *path, const char *name, int fresh,
                     const xb_index_info *info,
                     const unsigned char *keys, const uint32_t *recnos, uint32_t n, uint32_t records, int readonly,
                     int exclusive, const xb_ifile_locks *locks, xb_tag **tag, int32_t *err) {
  XB_UNUSED(ctx); XB_UNUSED(a);
  (void)name;
  (void)fresh;
  (void)records;
  int number = info->type != 'C';
  uint32_t esz = entry_size(info->keyLen);
  unsigned char h[2 * NDX_PAGE];
  put_header(info, esz, (NDX_PAGE - NDX_COUNT) / esz, number, h);
  memset(h + NDX_PAGE, 0, NDX_PAGE);
  xb_shared *sf = NULL;
  if (!xb_shared_open(path, 0, 1, XB_SHARED_MAKE, &sf, err)) return 0;
  int ok = xb_platform_file_write_at(xb_shared_handle(sf), 0, h, sizeof h, err);
  int32_t closeErr = 0;
  if (!xb_shared_close(sf, &closeErr) && ok) {
    *err = closeErr;
    ok = 0;
  }
  xb_tag *x = NULL;
  if (!ok || !open_tag(path, 0, 1, locks, &x, err)) return 0;
  x->info.type = info->type;
  for (uint32_t i = 0; ok && i < n; ++i) ok = insert_entry(x, keys + (size_t)i * info->keyLen, recnos[i], err);
  int32_t ignored;
  if (!close_tag(x, ok ? err : &ignored) || !ok) return 0;
  if (!ndx_open(ctx, a, path, readonly, exclusive, locks, bag, err)) return 0;
  (*bag)->tag->info.type = info->type;
  *tag = (*bag)->tag;
  return 1;
}

/* The file's one order: the file goes with it. */
static int ndx_remove(xb_ctx *ctx, xb_bag *b, xb_tag *t, int32_t *err) {
  XB_UNUSED(ctx);
  (void)b;
  (void)t;
  (void)err;
  return 1;
}

static void ndx_set_type(xb_tag *t, char type) { t->info.type = type; }

static int ndx_flush(xb_ctx *ctx, xb_bag *b, int32_t *err) {
  XB_UNUSED(ctx);
  return flush_tag(b->tag, err);
}

static int ndx_sync(xb_ctx *ctx, xb_bag *b, int32_t *err) {
  XB_UNUSED(ctx);
  return b->tag->readonly || xb_platform_file_sync(b->tag->file.f, err);
}

static int ndx_close(xb_ctx *ctx, xb_bag *b, int32_t *err) {
  XB_UNUSED(ctx);
  int ok = close_tag(b->tag, err);
  free(b);
  return ok;
}

static xb_file ndx_handle(const xb_bag *b) { return b->tag->file.f; }

static int ndx_compare(const xb_index_info *info, const unsigned char *a, const unsigned char *b, size_t len) {
  (void)info;
  return memcmp(a, b, len);
}

static int ndx_stored_descending(const xb_index_info *info) {
  (void)info;
  return 0; /* no descending order */
}

const xb_index_format xb_index_ndx = {
    .ext = ".ndx",
    .lockScheme = 1,
    .tagged = 0,
    .keyMax = XB_INDEX_KEY_MAX,
    .tiesByRecord = 0,
    .custom = 0,
    .dbase3 = 1,
    .types = "CND",
    .key_shape = xb_index_double_key_shape,
    .value_key = xb_index_double_value_key,
    .key_value = xb_index_double_key_value,
    .compare = ndx_compare,
    .stored_descending = ndx_stored_descending,
    .open = ndx_open,
    .tag_count = ndx_tag_count,
    .tag_at = ndx_tag_at,
    .build = ndx_build,
    .remove = ndx_remove,
    .set_type = ndx_set_type,
    .hold = ndx_hold,
    .let_go = ndx_let_go,
    .busy = ndx_busy,
    .flush = ndx_flush,
    .sync = ndx_sync,
    .close = ndx_close,
    .handle = ndx_handle,
    .first = ndx_first,
    .last = ndx_last,
    .next = ndx_next,
    .prev = ndx_prev,
    .seek = ndx_seek,
    .find = ndx_find,
    .count = ndx_count,
    .count_before = ndx_count_before,
    .select = ndx_select,
    .key = ndx_key,
    .at = ndx_at,
    .replace = ndx_replace,
};

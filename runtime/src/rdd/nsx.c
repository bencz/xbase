/* NSX order files (SIx's, DBFNSX's, as the reference writes them, byte for byte; rdd/index.h). A file is a bag of up
 * to 50 tags, each a B-tree of 1024-byte pages whose branches hold entries too (an entry is in one page only); every
 * place is a byte offset (a file whose signature is 'I' keeps page numbers instead). Every binary field is
 * little-endian (core/bytes.h):
 *
 *   page 0, the header: 0 the signature 'i', 1 zero, 2 the tag count, 4 a counter of changes (16 bits), 6 the first
 *     free page (0xFFFFFFFF: none), 10 the file's length, from 14 a slot per tag (16 bytes: its name, NUL ended, in 12;
 *     its header's page);
 *   a tag's header: 0 'i', 1 its flags (0x01 partial, 0x02 template, 0x04 changes only, 0x08 no update: custom,
 *     0x20 repeated keys), 2 its root's page, 6 the key's type (0x0400 C, 0x0008 N, 0x0020 D, 0x0080 L), 8 the key's
 *     length, 10 1 when unique, 12 1 when descending, 14 the key's text (256 bytes), 270 the FOR condition's (256);
 *   a branch: 0 its kind (0, 1 the root), 1 4, 2 its entry count, 4 the page of the keys before its first entry, then
 *     its entries: the page of the keys after it, its record number (32 bits), its key;
 *   a leaf: 0 its kind (2, 3 the root), 1 the bytes of its record numbers (2 to 4: as the table's record count needs
 *     when built), 2 its entry count, 4 the offset of its free bytes, from 6 its entries packed: the record number,
 *     the entry's bytes with these and the next (0: 256), then unless the key repeats the key before it whole, the
 *     count of its first bytes it repeats and the rest of it: as it is when that is shorter, else with the trailing
 *     blanks (zeros for a key not of characters) left out and runs coded, 0xFF and a count and the byte for four or
 *     more of one byte, 0xFF 1 for 0xFF, 0xFF and a count and 0xFF for two or more of 0xFF. The key before a leaf's
 *     first entry is the entry before it in the tree (the nearest branch above it that leads there past an entry);
 *     the tree's first entry repeats none;
 *   a free page: 'f', its other bytes as they were, the next free page at 6.
 *
 * Keys compare as bytes, then by record number (CDX's keys: rdd/index.c); a descending tag is stored the same way and
 * walked from its end.
 *
 * The changes are the reference's, byte for byte (the bytes past a page's entries included): an entry goes into its
 * leaf, whose entries from it on are packed again; a leaf that overflows keeps its entries up to the first that starts
 * at NSX_SPLIT or past it, that one goes up to the branch and the rest to a new page; a full branch keeps the first
 * half of its entries and the new one (one more when it goes after the middle), the last of them goes up, the rest to
 * a new page; a full root gets a new root above it. A removed entry of a branch takes the first entry after it in
 * the tree, which leaves its leaf; a leaf left empty is freed with the branches above it left with no entry, and the
 * entry of the nearest branch with entries that led there goes to the leaf beside it (the first of the next one's
 * entries, the last of the one before's). New pages come from the free list, else from the end of the file. A build
 * (INDEX ON, REINDEX, PACK, ZAP) adds its sorted entries to new pages at the end of the file, a leaf full sending the
 * entry that did not fit up to its branch, and when the last leaf is left empty, its branch's last entry and the one
 * before it change places. */
#include "rdd/index.h"
#include "rdd/ifile.h"

#include "rdd/rdd.h"

#include "core/bytes.h"
#include "core/file.h"
#include "core/shared_file.h"

#include <stdlib.h>
#include <string.h>

#define NSX_PAGE 1024
#define NSX_PAGE_BITS 10          /* a large file's page numbers: offsets shifted by these */
#define NSX_SIG 'i'
#define NSX_SIG_LARGE 'I'
#define NSX_FREE_SIG 'f'
#define NSX_NONE 0xFFFFFFFFu      /* the free list's end */
#define NSX_TAGS 50
#define NSX_NAME 11               /* a tag name's characters */
#define NSX_SLOT 16               /* a tag's slot in the header: its name in 12 bytes, its header's page */
#define NSX_H_COUNT 2             /* the header's fields */
#define NSX_H_VERSION 4
#define NSX_H_FREE 6
#define NSX_H_SIZE 10
#define NSX_H_SLOTS 14
#define NSX_T_FLAGS 1             /* a tag's header */
#define NSX_T_ROOT 2
#define NSX_T_TYPE 6
#define NSX_T_KEY_LEN 8
#define NSX_T_UNIQUE 10
#define NSX_T_DESCEND 12
#define NSX_T_KEY 14
#define NSX_T_FOR 270
#define NSX_T_TEXT 256            /* each expression's room */
#define NSX_T_LEN 6               /* the header's bytes a change of the root or the flags writes */
#define NSX_TAG_PARTIAL 0x01
#define NSX_TAG_CHGONLY 0x04     /* entries added on changes only (sx_Chill()) */
#define NSX_TAG_CUSTOM 0x08       /* no update: the program's entries */
#define NSX_TYPE_LNUM 0x0002      /* key types: Clipper's (extend.api) */
#define NSX_TYPE_DNUM 0x0008
#define NSX_TYPE_DATE 0x0020
#define NSX_TYPE_LOG 0x0080
#define NSX_TYPE_CHAR 0x0400
#define NSX_ROOT 1                /* a page's kind: its bits (none: a branch) */
#define NSX_LEAF 2
#define NSX_P_RECLEN 1            /* a page's fields */
#define NSX_P_COUNT 2
#define NSX_P_USED 4              /* a leaf's */
#define NSX_P_LOWER 4             /* a branch's */
#define NSX_P_NEXT 6              /* a free page's */
#define NSX_LEAF_HEAD 6
#define NSX_BRANCH_HEAD 8
#define NSX_BRANCH_REC 4          /* a branch's record numbers: always 4 bytes */
#define NSX_SPLIT 592             /* a leaf that overflows keeps its entries before the first starting from here */
#define NSX_RLE 0xFF
#define NSX_KEY_MAX 250
#define NSX_DEPTH 32              /* levels a tree may have */
#define NSX_LEAF_MAX ((NSX_PAGE - NSX_LEAF_HEAD) / 2) /* a leaf's entries at most: 2 bytes each at least */

typedef struct page {
  xb_ipage head;    /* its slot (rdd/ifile.h): its byte offset, pins */
  uint32_t count;   /* its entry count and a leaf's free offset, written into its bytes when it is written (a freed */
  uint32_t used;    /* page's too, as the reference keeps them) */
  unsigned char b[NSX_PAGE];
} page;

/* A level of the way down to an entry: a page and the place followed in it (a branch's child, 0 the one before its
 * first entry; a leaf's entry), and when the place is past a branch's entry that entry's key, the key before the
 * entries below it. On a branch at the end of the way, the cursor is on the entry before its place. */
typedef struct way_step {
  uint32_t page, at;
  unsigned char key[NSX_KEY_MAX];
} way_step;

/* A leaf's entries decoded (room for one more: an entry being inserted). */
typedef struct leaf {
  uint32_t n;
  uint32_t rec[NSX_LEAF_MAX + 1];
  uint32_t end[NSX_LEAF_MAX + 2]; /* end[i]: where entry i starts (end[n]: past the last) */
  unsigned char *keys;            /* n keys (malloc'ed: NSX_LEAF_MAX + 1 of the tag's length) */
} leaf;

struct xb_tag {
  xb_bag *bag;
  char name[NSX_NAME + 1];
  uint32_t head, root;      /* places, as the file keeps them */
  unsigned char flags;
  unsigned char fill;       /* the trailing byte a leaf leaves out: blank, or zero */
  uint32_t keyLen, max;     /* a branch's entries at most */
  xb_index_info info;
  int headDirty;            /* the root or the flags changed: the header's first bytes are written */
  int headNew;              /* the header is written whole */
  int gone;                 /* out of the file (removed, the file made anew): it finds no page */
  /* the cursor, in stored order */
  way_step path[NSX_DEPTH];
  uint32_t depth;
  int on;
  uint32_t onRecno;
  unsigned char onKey[NSX_KEY_MAX];
  uint32_t placed;          /* the bag's changes when it got there */
  leaf lf;                  /* the leaf decoded last: its page, prev key and the bag's changes then */
  uint32_t lfPage, lfChanges;
  int lfValid;
  unsigned char lfPrev[NSX_KEY_MAX];
  int lfHasPrev;
  uint64_t total;           /* the entries, counted with no bounds while the bag's changes were totalAt - 1 */
  uint32_t totalAt;
};

struct xb_bag {
  xb_ifile file;            /* the pages kept and the lock of a shared file (rdd/ifile.h) */
  int readonly, exclusive;
  unsigned shift;           /* a place's offset: the place shifted by this (a large file's pages) */
  unsigned char head[NSX_PAGE]; /* as read and changed */
  uint32_t version, freeHead, size;
  uint32_t sizeRead;        /* the header's length as last read or written (`size` may be the file's end past it) */
  int changed;              /* the session changed the file: the counter goes up at its end (the reference's) */
  int headDirty;
  xb_tag **tags;            /* in the slots' order */
  uint32_t ntags;
  xb_tag **dead;            /* tags out of the file, kept until the bag goes (an order may still name one) */
  uint32_t ndead;
  char **again;             /* the tags a build of the file made anew (REINDEX) is to add again, in one session */
  uint32_t nagain;
  uint32_t changes;         /* pages changed, or found changed: cursors placed before are placed again */
  int stale;                /* shared: the pages kept are read again at the next lock */
  leaf work;                /* a leaf's entries while one is inserted (keys of NSX_KEY_MAX bytes) */
};

static const xb_ifile_ops nsx_file;

static int64_t file_pos(const xb_bag *b, uint32_t place) { return (int64_t)place << b->shift; }

static uint32_t rec_bytes(uint32_t records) { return records < 0x10000u ? 2 : records < 0x1000000u ? 3 : 4; }

static int is_leaf(const page *p) { return (p->b[0] & NSX_LEAF) != 0; }

static unsigned char *branch_entry(const xb_tag *t, page *p, uint32_t i) {
  return p->b + NSX_BRANCH_HEAD + (size_t)i * (t->keyLen + 8);
}
static uint32_t branch_child(const xb_tag *t, page *p, uint32_t c) {
  return c ? xb_get_le32(branch_entry(t, p, c - 1)) : xb_get_le32(p->b + NSX_P_LOWER);
}
static uint32_t branch_rec(const xb_tag *t, page *p, uint32_t i) { return xb_get_le32(branch_entry(t, p, i) + 4); }
static unsigned char *branch_key(const xb_tag *t, page *p, uint32_t i) { return branch_entry(t, p, i) + 8; }

static int damaged(int32_t *err) {
  *err = XB_FERR_FAILURE;
  return 0;
}

/* Pages. */

/* Whether `pos` is a page's offset past the header's, within the 32 bits of the offsets the pages are kept by. */
static int page_pos(int64_t pos) {
  return pos >= NSX_PAGE && pos <= (int64_t)UINT32_MAX - NSX_PAGE && !(pos % NSX_PAGE);
}

/* The page at place `at`, of any kind, pinned (release it). A place that is no page's (past 32 bits, not on a page's
 * start), a kind of none, or a free offset past what a page holds is a broken file. */
static page *fetch(xb_bag *b, uint32_t at, int32_t *err) {
  int64_t pos = file_pos(b, at);
  if (!page_pos(pos)) {
    damaged(err);
    return NULL;
  }
  page *p = (page *)xb_ifile_find(&b->file, (uint32_t)pos);
  if (!p) {
    if (!(p = (page *)xb_ifile_victim(&b->file, err))) return NULL;
    if (!xb_file_read_at(b->file.f, pos, p->b, NSX_PAGE, err)) return NULL;
    xb_ifile_place(&b->file, &p->head, (uint32_t)pos);
    p->head.pins = 0;
    p->head.dirty = 0;
    int freed = p->b[0] == NSX_FREE_SIG;
    p->count = freed ? 0 : xb_get_le16(p->b + NSX_P_COUNT);
    p->used = !freed && is_leaf(p) ? xb_get_le16(p->b + NSX_P_USED) : 0;
    if (!freed && (p->b[0] > (NSX_ROOT | NSX_LEAF) || p->used > NSX_PAGE)) {
      xb_ifile_place(&b->file, &p->head, 0);
      damaged(err);
      return NULL;
    }
  }
  ++p->head.pins;
  return p;
}

static void release(page *p) { --p->head.pins; }

/* A page of a tree at place `at`, pinned: a free page, or a leaf whose record numbers take no 1 to 4 bytes, is a broken
 * file (a branch's link to a page freed). */
static page *get(xb_bag *b, uint32_t at, int32_t *err) {
  page *p = fetch(b, at, err);
  if (p && (p->b[0] == NSX_FREE_SIG || (is_leaf(p) && (p->b[NSX_P_RECLEN] < 1 || p->b[NSX_P_RECLEN] > 4)))) {
    release(p);
    damaged(err);
    return NULL;
  }
  return p;
}

/* The free list's first page, pinned, taken off the list (its next the list's head): a page there that is not free is
 * a broken file. NULL after an error. */
static page *take_free(xb_bag *b, int32_t *err) {
  page *p = fetch(b, b->freeHead, err);
  if (p && p->b[0] != NSX_FREE_SIG) {
    release(p);
    damaged(err);
    return NULL;
  }
  if (p) b->freeHead = xb_get_le32(p->b + NSX_P_NEXT);
  return p;
}

static void touch(xb_bag *b, page *p) {
  xb_ifile_touch(&b->file, &p->head);
  ++b->changes;
}

static uint32_t place_of(const xb_bag *b, const page *p) { return p->head.offset >> b->shift; }

/* The place after the file's last page (a part of a page counted whole). 0 after an error. */
static uint32_t end_place(xb_bag *b, int32_t *err) {
  int64_t end = xb_platform_file_seek(b->file.f, 0, FS_END, err);
  if (end < 0) return 0;
  int64_t pos = (end + NSX_PAGE - 1) / NSX_PAGE * NSX_PAGE;
  if (pos > UINT32_MAX) return (uint32_t)damaged(err);
  return (uint32_t)(pos >> b->shift);
}

/* A place at the end of the file (the reference's allocation, which builds use alone). 0 past 32 bits. */
static uint32_t alloc_place(xb_bag *b, int32_t *err) {
  if (!b->size && !(b->size = end_place(b, err))) return 0; /* not known: the file's length */
  uint32_t step = b->shift ? 1u : NSX_PAGE, at = b->size;
  if (file_pos(b, at) > (int64_t)UINT32_MAX - 2 * NSX_PAGE) return (uint32_t)damaged(err);
  b->size += step;
  return at;
}

/* A slot for a page at place `at`, its bytes zeros, pinned and changed. */
static page *place_new(xb_bag *b, uint32_t at, int32_t *err) {
  page *p = (page *)xb_ifile_victim(&b->file, err);
  if (!p) return NULL;
  xb_ifile_place(&b->file, &p->head, (uint32_t)file_pos(b, at));
  p->head.pins = 1;
  memset(p->b, 0, NSX_PAGE);
  p->count = p->used = 0;
  touch(b, p);
  return p;
}

/* A new page: the first free one, else one at the end; zeros, pinned. */
static page *new_page(xb_bag *b, int32_t *err) {
  b->changed = 1;
  if (b->freeHead && b->freeHead != NSX_NONE) {
    page *p = take_free(b, err);
    if (!p) return NULL;
    memset(p->b, 0, NSX_PAGE);
    p->count = p->used = 0;
    touch(b, p);
    return p;
  }
  uint32_t at = alloc_place(b, err);
  return at ? place_new(b, at, err) : NULL;
}

/* Gives a page to the free list: its kind 'f', the next free page at NSX_P_NEXT, its other bytes left. */
static void free_page(xb_bag *b, page *p) {
  p->b[0] = NSX_FREE_SIG;
  xb_put_le32(p->b + NSX_P_NEXT, b->freeHead);
  b->freeHead = place_of(b, p);
  b->changed = 1;
  touch(b, p);
}

/* Leaves: an entry's bytes (see the top of the file). */

/* Decodes the entry at `off` of a leaf whose entries end at `used`, its key built on `key` (the key before it): its
 * record number in `*rec`, the offset after it; 0 for bytes that are no entry. */
static uint32_t leaf_get(const xb_tag *t, const unsigned char *b, uint32_t used, uint32_t off, unsigned char *key,
                         uint32_t *rec) {
  uint32_t r = b[NSX_P_RECLEN], len = t->keyLen;
  if (r < 1 || r > 4 || off + r >= used) return 0;
  *rec = 0;
  for (uint32_t i = 0; i < r; ++i) *rec |= (uint32_t)b[off + i] << 8 * i;
  off += r;
  uint32_t size = b[off++];
  if (size == r + 1) return off; /* the key before it whole */
  uint32_t data = (size - r - 2) & 0xFF;
  if (data > NSX_KEY_MAX || off + data >= used) return 0;
  uint32_t dup = b[off++];
  if (data + dup == len) {
    memcpy(key + dup, b + off, data);
    return off + data;
  }
  if (data + dup > len) return 0;
  while (data--) {
    unsigned char c = b[off++];
    if (c == NSX_RLE) {
      if (!data--) return 0;
      uint32_t rep = b[off++];
      if (rep != 1) {
        if (!data-- || rep + dup > len) return 0;
        memset(key + dup, b[off++], rep);
        dup += rep;
        continue;
      }
    }
    if (dup >= len) return 0;
    key[dup++] = c;
  }
  memset(key + dup, t->fill, len - dup);
  return off;
}

/* Packs an entry at `off` of leaf bytes `b` after the key `prev` (NULL: none, the tree's first entry): the offset after
 * it, 0 when it does not fit the page (its bytes written so far left there, as the reference leaves them). */
static uint32_t leaf_put(const xb_tag *t, unsigned char *b, uint32_t off, const unsigned char *prev,
                         const unsigned char *key, uint32_t rec) {
  uint32_t r = b[NSX_P_RECLEN], size = r, dup = 0, len = t->keyLen;
  if (off + r >= NSX_PAGE) return 0;
  unsigned char *p = b + off;
  for (uint32_t i = 0; i < (r >= 1 && r <= 3 ? r : 4); ++i) *p++ = (unsigned char)(rec >> 8 * i);
  ++size;
  if (prev) {
    while (prev[dup] == key[dup]) {
      ++dup;
      if (--len == 0) {
        *p = (unsigned char)size;
        return off + size;
      }
    }
  }
  ++size;
  if (off + size > NSX_PAGE) return 0;
  p[1] = (unsigned char)dup;
  const unsigned char *src = key + dup, *end = src + len;
  while (end[-1] == t->fill) {
    if (--end == src) {
      *p = (unsigned char)size;
      return off + size;
    }
  }
  unsigned char *dst = p + 2;
  int64_t room = (int64_t)NSX_PAGE - off - size + 1;
  if (room > (int64_t)len) room = len;
  if (room > 0) {
    while (src < end) {
      unsigned char c = *src++;
      if (c == NSX_RLE) {
        if (src < end && *src == NSX_RLE) {
          unsigned rep = 2;
          if ((room -= 3) <= 0) break;
          ++src;
          while (src < end && *src == NSX_RLE) {
            ++src;
            ++rep;
          }
          *dst++ = NSX_RLE;
          *dst++ = (unsigned char)rep;
          *dst++ = NSX_RLE;
        } else {
          if ((room -= 2) <= 0) break;
          *dst++ = NSX_RLE;
          *dst++ = 1;
        }
      } else if (end - src > 2 && src[0] == c && src[1] == c && src[2] == c) {
        unsigned rep = 4;
        if ((room -= 3) <= 0) break;
        src += 3;
        while (src < end && *src == c) {
          ++src;
          ++rep;
        }
        *dst++ = NSX_RLE;
        *dst++ = (unsigned char)rep;
        *dst++ = c;
      } else if (--room == 0) {
        break;
      } else {
        *dst++ = c;
      }
    }
    if (room > 0) {
      size += (uint32_t)(dst - (p + 2));
      *p = (unsigned char)size;
      return off + size;
    }
  }
  off += size + len;
  if (off > NSX_PAGE) return 0;
  memcpy(p + 2, key + dup, len);
  *p = (unsigned char)(size + len);
  return off;
}

/* Decodes a leaf's entries into `lf`, the key before its first `prev` (NULL: none). 0 for bytes that are no leaf. */
static int leaf_decode(const xb_tag *t, const page *p, const unsigned char *prev, leaf *lf) {
  unsigned char key[NSX_KEY_MAX];
  if (prev) memcpy(key, prev, t->keyLen);
  else memset(key, t->fill, t->keyLen);
  uint32_t off = NSX_LEAF_HEAD;
  if (p->count > NSX_LEAF_MAX) return 0;
  for (uint32_t i = 0; i < p->count; ++i) {
    lf->end[i] = off;
    off = leaf_get(t, p->b, p->used, off, key, &lf->rec[i]);
    if (!off) return 0;
    memcpy(lf->keys + (size_t)i * t->keyLen, key, t->keyLen);
  }
  lf->end[p->count] = off;
  lf->n = p->count;
  return 1;
}

/* The way down. */

/* The key before the entries below level `d`: the nearest level above it that leads past an entry; NULL for none. */
static const unsigned char *prev_of(const xb_tag *t, uint32_t d) {
  while (d-- > 0)
    if (t->path[d].at) return t->path[d].key;
  return NULL;
}

/* Level `d` of the way: page `p`, place `at` (a branch's: the child; past an entry, its key kept). */
static void set_level(xb_tag *t, uint32_t d, page *p, uint32_t at) {
  way_step *v = &t->path[d];
  v->page = place_of(t->bag, p);
  v->at = at;
  if (!is_leaf(p) && at) memcpy(v->key, branch_key(t, p, at - 1), t->keyLen);
}

/* The leaf at level `d` of the way, decoded (kept while nothing changes). 0 after an error. */
static const leaf *leaf_at(xb_tag *t, uint32_t d, page *p, int32_t *err) {
  const unsigned char *prev = prev_of(t, d);
  if (t->lfValid && t->lfPage == t->path[d].page && t->lfChanges == t->bag->changes && t->lfHasPrev == (prev != NULL) &&
      (!prev || memcmp(prev, t->lfPrev, t->keyLen) == 0))
    return &t->lf;
  if (!t->lf.keys) {
    t->lf.keys = malloc((size_t)(NSX_LEAF_MAX + 1) * (t->keyLen ? t->keyLen : 1));
    if (!t->lf.keys) xb_gc_fatal("out of memory");
  }
  t->lfValid = 0;
  if (!leaf_decode(t, p, prev, &t->lf)) {
    damaged(err);
    return NULL;
  }
  t->lfValid = 1;
  t->lfPage = t->path[d].page;
  t->lfChanges = t->bag->changes;
  t->lfHasPrev = prev != NULL;
  if (prev) memcpy(t->lfPrev, prev, t->keyLen);
  return &t->lf;
}

/* The cursor on the entry at the end of the way. */
static int land(xb_tag *t, uint32_t *recno, int32_t *err) {
  uint32_t d = t->depth - 1;
  page *p = get(t->bag, t->path[d].page, err);
  if (!p) return -1;
  if (is_leaf(p)) {
    const leaf *lf = leaf_at(t, d, p, err);
    if (!lf) {
      release(p);
      return -1;
    }
    uint32_t i = t->path[d].at;
    t->onRecno = lf->rec[i];
    memcpy(t->onKey, lf->keys + (size_t)i * t->keyLen, t->keyLen);
  } else {
    uint32_t i = t->path[d].at - 1;
    t->onRecno = branch_rec(t, p, i);
    memcpy(t->onKey, branch_key(t, p, i), t->keyLen);
  }
  release(p);
  t->on = 1;
  t->placed = t->bag->changes;
  *recno = t->onRecno;
  return 1;
}

/* Down from place `at` (level `d` of the way) to a leaf along the first (`last`: the last) children; the leaf's place
 * its first entry (its last; 0 when it has none). */
static int down(xb_tag *t, uint32_t at, uint32_t d, int last, int32_t *err) {
  for (;; ++d) {
    if (d >= NSX_DEPTH) return damaged(err);
    page *p = get(t->bag, at, err);
    if (!p) return 0;
    if (is_leaf(p)) {
      set_level(t, d, p, last && p->count ? p->count - 1 : 0);
      t->depth = d + 1;
      release(p);
      return 1;
    }
    if (p->count > t->max) {
      release(p);
      return damaged(err);
    }
    set_level(t, d, p, last ? p->count : 0);
    at = branch_child(t, p, last ? p->count : 0);
    release(p);
  }
}

/* From the end of the way, past a leaf's entries (`back`: before them): up to the first branch that has an entry
 * after (before) the place followed, the cursor on it. 0 when there is none. */
static int climb(xb_tag *t, int back, uint32_t *recno, int32_t *err) {
  while (t->depth > 1) {
    --t->depth;
    way_step *v = &t->path[t->depth - 1];
    if (back ? v->at > 0 : 1) {
      page *p = get(t->bag, v->page, err);
      if (!p) return -1;
      int on = back ? v->at > 0 : v->at < p->count;
      if (on && !back) set_level(t, t->depth - 1, p, v->at + 1);
      release(p);
      if (on) return land(t, recno, err);
    }
  }
  t->on = 0;
  return 0;
}

/* The cursor on the leaf entry at the end of the way, or, when the leaf has none there (empty, or past its last;
 * `back`: before its first), on the entry the climb finds. */
static int settle(xb_tag *t, int back, uint32_t *recno, int32_t *err) {
  page *p = get(t->bag, t->path[t->depth - 1].page, err);
  if (!p) return -1;
  uint32_t n = p->count, at = t->path[t->depth - 1].at;
  release(p);
  if (back ? n > 0 && at < n : at < n) return land(t, recno, err);
  return climb(t, back, recno, err);
}

static int go_edge(xb_tag *t, int last, uint32_t *recno, int32_t *err) {
  t->depth = 0;
  if (!t->root || !down(t, t->root, 0, last, err)) {
    if (!t->root) damaged(err);
    return -1;
  }
  return settle(t, last, recno, err);
}

/* The entry after (`back`: before) the cursor's in stored order. */
static int step(xb_tag *t, int back, uint32_t *recno, int32_t *err) {
  uint32_t d = t->depth - 1;
  page *p = get(t->bag, t->path[d].page, err);
  if (!p) return -1;
  uint32_t at = t->path[d].at, n = p->count;
  if (is_leaf(p)) {
    release(p);
    if (back ? at > 0 : at + 1 < n) {
      t->path[d].at = back ? at - 1 : at + 1;
      return land(t, recno, err);
    }
    return climb(t, back, recno, err);
  }
  /* on the branch's entry at - 1: down into the child after it (back: before it) */
  uint32_t c = back ? at - 1 : at, child = branch_child(t, p, c);
  if (back) set_level(t, d, p, c);
  release(p);
  if (!down(t, child, d + 1, back, err)) return -1;
  return settle(t, back, recno, err);
}

/* Whether stored entry (k, rec) comes before bound `x` (in stored order). */
static int before(const xb_tag *t, const xb_index_bound *x, const unsigned char *k, uint32_t rec) {
  if (x->whole) {
    int c = memcmp(k, x->key, t->keyLen);
    return c < 0 || (c == 0 && rec < x->recno);
  }
  int c = memcmp(k, x->key, x->len);
  return x->past ? c <= 0 : c < 0;
}

/* The cursor on the first stored entry not before `x`: 0 when every entry is before it. */
static int lower(xb_tag *t, const xb_index_bound *x, uint32_t *recno, int32_t *err) {
  uint32_t at = t->root;
  t->depth = 0;
  for (uint32_t d = 0;; ++d) {
    if (d >= NSX_DEPTH || !at) return damaged(err) - 1;
    page *p = get(t->bag, at, err);
    if (!p) return -1;
    if (is_leaf(p)) {
      t->path[d].page = at; /* the leaf's place, which leaf_at keeps its entries by */
      const leaf *lf = leaf_at(t, d, p, err);
      if (!lf) {
        release(p);
        return -1;
      }
      uint32_t i = 0;
      while (i < lf->n && before(t, x, lf->keys + (size_t)i * t->keyLen, lf->rec[i])) ++i;
      set_level(t, d, p, i);
      t->depth = d + 1;
      release(p);
      return settle(t, 0, recno, err);
    }
    if (p->count > t->max) {
      release(p);
      return damaged(err) - 1;
    }
    uint32_t lo = 0, hi = p->count;
    while (lo < hi) {
      uint32_t mid = lo + (hi - lo) / 2;
      if (before(t, x, branch_key(t, p, mid), branch_rec(t, p, mid))) lo = mid + 1;
      else hi = mid;
    }
    set_level(t, d, p, lo);
    at = branch_child(t, p, lo);
    release(p);
  }
}

/* The cursor's way found again when pages changed since it got there: on its entry, or (`*gone`) on the first entry
 * after where it was (off when none is). 0 after an error. */
static int cursor_fresh(xb_tag *t, int *gone, int32_t *err) {
  *gone = 0;
  if (!t->on || t->placed == t->bag->changes) return 1;
  unsigned char key[NSX_KEY_MAX];
  uint32_t rec = t->onRecno, found;
  memcpy(key, t->onKey, t->keyLen);
  xb_index_bound x = {key, t->keyLen, rec, 1, 0};
  int r = lower(t, &x, &found, err);
  if (r < 0) return 0;
  *gone = !(r > 0 && found == rec && memcmp(t->onKey, key, t->keyLen) == 0);
  return 1;
}

/* The stored entry after (`back`: before) the cursor's; when that entry went, the first after (before) where it was. */
static int go_step(xb_tag *t, int back, uint32_t *recno, int32_t *err) {
  if (!t->on) return 0;
  int gone;
  if (!cursor_fresh(t, &gone, err)) return -1;
  if (!gone) return step(t, back, recno, err);
  if (!back) return t->on ? (*recno = t->onRecno, 1) : 0;
  return t->on ? step(t, 1, recno, err) : go_edge(t, 1, recno, err);
}

static int descending(const xb_tag *t) { return t->info.descend; }

/* SEEK: stored, the first entry whose prefix comes at or after the key (`last`: the last at or before it);
 * descending, the same the other way round. */
static int tag_seek(xb_tag *t, const unsigned char *key, size_t len, int last, uint32_t *recno, int32_t *err) {
  if (len > t->keyLen) len = t->keyLen;
  int back = descending(t) ? !last : last;
  xb_index_bound x = {key, len, 0, 0, back};
  int r = lower(t, &x, recno, err);
  if (!back || r < 0) return r;
  return r ? step(t, 1, recno, err) : go_edge(t, 1, recno, err);
}

/* The entry (key, recno), or the first after where it would be (in the tag's order). */
static int tag_find(xb_tag *t, const unsigned char *key, uint32_t recno, uint32_t *found, int32_t *err) {
  xb_index_bound x = {key, t->keyLen, recno, 1, 0};
  int r = lower(t, &x, found, err);
  if (r < 0) return r;
  if ((r > 0 && *found == recno && memcmp(t->onKey, key, t->keyLen) == 0) || !descending(t)) return r;
  return r ? step(t, 1, found, err) : go_edge(t, 1, found, err); /* descending: the one before where it would be */
}

/* The cursor at a bound of the tag's order, in stored order: none, the start (`high`: the end, the cursor off);
 * ascending, the first stored entry at or after it; descending, the first stored entry the tag's order puts before
 * it. 1 on an entry, 0 at the end. */
static int bound_at(xb_tag *t, const xb_index_bound *x, int high, uint32_t *recno, int32_t *err) {
  if (!x && high) {
    t->on = 0;
    return 0;
  }
  if (!x) return go_edge(t, 0, recno, err);
  if (!descending(t)) return lower(t, x, recno, err);
  xb_index_bound y = *x; /* descending: before it the greater keys; at it what is stored up to it */
  if (y.whole) {
    if (y.recno == UINT32_MAX) return bound_at(t, NULL, 1, recno, err);
    ++y.recno;
  } else {
    y.past = !y.past;
  }
  return lower(t, &y, recno, err);
}

/* The entries from the cursor's (`r`: whether it is on one) up to the stored entry (`stopKey`, `stopRec`; NULL: the
 * end), that one left out. */
static int count_to(xb_tag *t, int r, const unsigned char *stopKey, uint32_t stopRec, uint64_t *n, int32_t *err) {
  uint32_t recno;
  /* more entries than the file's pages hold: pages linked more than once (a broken file) */
  uint64_t pages = (uint64_t)(file_pos(t->bag, t->bag->size) / NSX_PAGE) + 1;
  uint64_t most = t->bag->size ? pages * (NSX_LEAF_MAX + 1) : UINT64_MAX;
  *n = 0;
  while (r > 0) {
    if (*n > most) return damaged(err);
    if (stopKey) {
      int c = memcmp(t->onKey, stopKey, t->keyLen);
      if (c > 0 || (c == 0 && t->onRecno >= stopRec)) break;
    }
    ++*n;
    r = step(t, 0, &recno, err);
  }
  return r >= 0;
}

/* The cursor kept across a count. */
typedef struct cursor_copy {
  way_step path[NSX_DEPTH];
  uint32_t depth, onRecno, placed;
  int on;
  unsigned char onKey[NSX_KEY_MAX];
} cursor_copy;

static void cursor_keep(const xb_tag *t, cursor_copy *c) {
  memcpy(c->path, t->path, t->depth * sizeof *c->path);
  c->depth = t->depth;
  c->onRecno = t->onRecno;
  c->placed = t->placed;
  c->on = t->on;
  memcpy(c->onKey, t->onKey, t->keyLen);
}

static void cursor_back(xb_tag *t, const cursor_copy *c) {
  memcpy(t->path, c->path, c->depth * sizeof *c->path);
  t->depth = c->depth;
  t->onRecno = c->onRecno;
  t->placed = c->placed;
  t->on = c->on;
  memcpy(t->onKey, c->onKey, t->keyLen);
}

/* The entries between the bounds of the tag's order: stored, from lo's place to hi's; descending, from hi's to lo's. */
static int tag_count(xb_tag *t, const xb_index_bound *lo, const xb_index_bound *hi, uint64_t *n, int32_t *err) {
  int asc = !descending(t);
  uint32_t recno;
  unsigned char stop[NSX_KEY_MAX];
  int r = bound_at(t, asc ? hi : lo, 1, &recno, err);
  if (r < 0) return 0;
  uint32_t stopRec = t->onRecno;
  if (r) memcpy(stop, t->onKey, t->keyLen);
  int from = bound_at(t, asc ? lo : hi, 0, &recno, err);
  return from >= 0 && count_to(t, from, r ? stop : NULL, stopRec, n, err);
}

/* The entries from the bound's place in the tag's order to the cursor's, the cursor's left out. */
static int tag_count_before(xb_tag *t, const xb_index_bound *lo, uint64_t *n, int32_t *err) {
  *n = 0;
  if (!t->on) return 1;
  int gone;
  if (!cursor_fresh(t, &gone, err)) return 0;
  uint32_t recno;
  unsigned char cur[NSX_KEY_MAX], stop[NSX_KEY_MAX];
  int on = t->on;
  uint32_t curRec = t->onRecno;
  memcpy(cur, t->onKey, t->keyLen);
  if (!descending(t)) { /* from the bound to the cursor's place */
    int r = bound_at(t, lo, 0, &recno, err);
    return r >= 0 && count_to(t, r, on ? cur : NULL, curRec, n, err);
  }
  int r = bound_at(t, lo, 1, &recno, err); /* descending: the stored entries after the cursor's, up to the bound */
  if (r < 0) return 0;
  uint32_t stopRec = t->onRecno;
  if (r) memcpy(stop, t->onKey, t->keyLen);
  if (!on) return 1;
  xb_index_bound x = {cur, t->keyLen, curRec, 1, 0};
  int from = lower(t, &x, &recno, err);
  if (from > 0 && !gone) from = step(t, 0, &recno, err);
  return from >= 0 && count_to(t, from, r ? stop : NULL, stopRec, n, err);
}

/* The cursor on entry `k` (from 0) of the tag's order from the bound's place. */
static int tag_select(xb_tag *t, const xb_index_bound *lo, uint64_t k, uint32_t *recno, int32_t *err) {
  int back = descending(t), r;
  if (!back) {
    r = bound_at(t, lo, 0, recno, err);
  } else {
    r = bound_at(t, lo, 1, recno, err);
    r = r > 0 ? step(t, 1, recno, err) : r == 0 ? go_edge(t, 1, recno, err) : r;
  }
  while (r > 0 && k--) r = step(t, back, recno, err);
  if (r == 0) t->on = 0;
  return r;
}

/* Changes, as the reference's (see the top of the file). */

/* Whether entry (k, rec) comes before (key, recno) in stored order; `anyRec`: by its key alone. */
static int entry_before(const xb_tag *t, const unsigned char *k, uint32_t rec, const unsigned char *key, uint32_t recno,
                        int anyRec) {
  int c = memcmp(k, key, t->keyLen);
  return c < 0 || (c == 0 && !anyRec && rec < recno);
}

static int entry_is(const xb_tag *t, const unsigned char *k, uint32_t rec, const unsigned char *key, uint32_t recno,
                    int anyRec) {
  return memcmp(k, key, t->keyLen) == 0 && (anyRec || rec == recno);
}

/* The way down to entry (key, recno) as the reference's search takes it (`anyRec`: any entry of the key, for a unique
 * tag): through each branch's child before its first entry not below it, to the place in a leaf before its first
 * entry not below it; found (`*found`) on a branch, the way ends there on it, unless `anyRec`. 0 after an error. */
static int find_way(xb_tag *t, const unsigned char *key, uint32_t recno, int anyRec, int *found, int32_t *err) {
  uint32_t at = t->root;
  *found = 0;
  t->depth = 0;
  for (uint32_t d = 0;; ++d) {
    if (d >= NSX_DEPTH || !at) return damaged(err);
    page *p = get(t->bag, at, err);
    if (!p) return 0;
    if (is_leaf(p)) {
      t->path[d].page = at;
      const leaf *lf = leaf_at(t, d, p, err);
      if (!lf) {
        release(p);
        return 0;
      }
      uint32_t i = 0;
      while (i < lf->n && entry_before(t, lf->keys + (size_t)i * t->keyLen, lf->rec[i], key, recno, anyRec)) ++i;
      if (i < lf->n && entry_is(t, lf->keys + (size_t)i * t->keyLen, lf->rec[i], key, recno, anyRec)) *found = 1;
      set_level(t, d, p, i);
      t->depth = d + 1;
      release(p);
      return 1;
    }
    if (p->count > t->max) {
      release(p);
      return damaged(err);
    }
    uint32_t lo = 0, hi = p->count;
    while (lo < hi) {
      uint32_t mid = lo + (hi - lo) / 2;
      if (entry_before(t, branch_key(t, p, mid), branch_rec(t, p, mid), key, recno, anyRec)) lo = mid + 1;
      else hi = mid;
    }
    int is = lo < p->count && entry_is(t, branch_key(t, p, lo), branch_rec(t, p, lo), key, recno, anyRec);
    *found = *found || is;
    if (is && !anyRec) { /* on the branch's entry */
      set_level(t, d, p, lo + 1);
      t->depth = d + 1;
      release(p);
      return 1;
    }
    set_level(t, d, p, lo);
    at = branch_child(t, p, lo);
    release(p);
  }
}

/* An entry (`child`, `rec`, `key`) into a branch at `pos`, the entries from there one place on. */
static void branch_insert(xb_bag *b, xb_tag *t, page *p, uint32_t pos, uint32_t child, uint32_t rec,
                          const unsigned char *key) {
  unsigned char *e = branch_entry(t, p, pos);
  if (pos < p->count) memmove(branch_entry(t, p, pos + 1), e, (size_t)(t->keyLen + 8) * (p->count - pos));
  xb_put_le32(e, child);
  xb_put_le32(e + 4, rec);
  memcpy(e + 8, key, t->keyLen);
  ++p->count;
  touch(b, p);
}

/* An entry going up: its page (the one after it), record and key. */
typedef struct rising {
  uint32_t page, rec;
  unsigned char key[NSX_KEY_MAX];
} rising;

/* Splits a full branch for the entry `up` coming in at `pos`: the first half (one more when the entry goes after the
 * middle) stays, with the entry when it goes there; the rest goes to a new page; the last entry kept, or the new
 * entry when it falls between, goes up in `up` (its page then the new page's). 0 after an error. */
static int branch_split(xb_bag *b, xb_tag *t, page *p, uint32_t pos, rising *up, int32_t *err) {
  page *q = new_page(b, err);
  if (!q) return 0;
  q->b[NSX_P_RECLEN] = NSX_BRANCH_REC;
  size_t len = t->keyLen + 8;
  uint32_t keys = p->count, half = (keys + 1) >> 1;
  if (half < pos) ++half;
  if (half < pos) {
    uint32_t n = pos - half;
    memcpy(branch_entry(t, q, 0), branch_entry(t, p, half), len * n);
    q->count = n;
    branch_insert(b, t, q, n, up->page, up->rec, up->key);
    memcpy(branch_entry(t, q, q->count), branch_entry(t, p, pos), len * (keys - pos));
    q->count += keys - pos;
    p->count = half;
  } else {
    memcpy(branch_entry(t, q, 0), branch_entry(t, p, half), len * (keys - half));
    q->count = keys - half;
    p->count = half;
    if (pos != half) branch_insert(b, t, p, pos, up->page, up->rec, up->key);
  }
  if (pos != half) {
    unsigned char *e = branch_entry(t, p, p->count - 1);
    up->page = xb_get_le32(e);
    up->rec = xb_get_le32(e + 4);
    memcpy(up->key, e + 8, t->keyLen);
    --p->count;
  }
  xb_put_le32(q->b + NSX_P_LOWER, up->page);
  up->page = place_of(b, q);
  touch(b, p);
  touch(b, q);
  release(q);
  return 1;
}

/* The entry `up` into the branches above level `d` of the way, the nearest first, each split when full; past the
 * root, a new root above it. 0 after an error. */
static int rise(xb_bag *b, xb_tag *t, uint32_t d, rising *up, int32_t *err) {
  page *p = NULL;
  for (uint32_t k = d; k-- > 0;) {
    if (p) release(p);
    if (!(p = get(b, t->path[k].page, err))) return 0;
    if (p->count < t->max) {
      branch_insert(b, t, p, t->path[k].at, up->page, up->rec, up->key);
      release(p);
      return 1;
    }
    if (!branch_split(b, t, p, t->path[k].at, up, err)) {
      release(p);
      return 0;
    }
  }
  if (p) {
    if (p->b[0] & NSX_ROOT) {
      p->b[0] &= (unsigned char)~NSX_ROOT;
      touch(b, p);
    }
    release(p);
  }
  page *r = new_page(b, err);
  if (!r) return 0;
  r->b[0] = NSX_ROOT;
  r->b[NSX_P_RECLEN] = NSX_BRANCH_REC;
  xb_put_le32(r->b + NSX_P_LOWER, t->root);
  branch_insert(b, t, r, 0, up->page, up->rec, up->key);
  t->root = place_of(b, r);
  t->headDirty = 1;
  b->changed = 1;
  release(r);
  return 1;
}

/* Inserts (key, rec) at entry `u` of the leaf at the end of the way, its entries read after `prevOld` (NULL: the key
 * before them by the way): the entries from `u` on packed again (all of them when the record numbers need more
 * bytes); a leaf that overflows keeps its entries before the first that starts at NSX_SPLIT or past it, that one
 * rises, and the others go to a new leaf. 0 after an error. */
static int leaf_insert(xb_tag *t, uint32_t u, const unsigned char *key, uint32_t rec, const unsigned char *prevOld,
                       int32_t *err) {
  xb_bag *b = t->bag;
  uint32_t d = t->depth - 1, len = t->keyLen;
  page *p = get(b, t->path[d].page, err);
  if (!p) return 0;
  leaf *w = &b->work;
  if (!leaf_decode(t, p, prevOld ? prevOld : prev_of(t, d), w) || u > w->n) {
    release(p);
    return damaged(err);
  }
  uint32_t n = w->n, halfOff = 0, halfAt = 0;
  for (uint32_t i = 0; i < u && !halfOff; ++i)
    if (w->end[i] >= NSX_SPLIT) {
      halfOff = w->end[i];
      halfAt = i;
    }
  uint32_t off = w->end[u];
  memmove(w->keys + (size_t)(u + 1) * len, w->keys + (size_t)u * len, (size_t)(n - u) * len);
  memmove(&w->rec[u + 1], &w->rec[u], (n - u) * sizeof *w->rec);
  memcpy(w->keys + (size_t)u * len, key, len);
  w->rec[u] = rec;
  uint32_t r = p->b[NSX_P_RECLEN], start = u;
  if (rec_bytes(rec) > r) { /* the record numbers need more bytes: every entry packed again */
    r = rec_bytes(rec);
    p->b[NSX_P_RECLEN] = (unsigned char)r;
    start = 0;
    off = NSX_LEAF_HEAD;
    halfOff = halfAt = 0;
  }
  p->count = n + 1;
  touch(b, p);
  const unsigned char *prev = start ? w->keys + (size_t)(start - 1) * len : prev_of(t, d);
  rising up;
  int split = 0;
  for (uint32_t i = start; i <= n; ++i) {
    if (!halfOff && off >= NSX_SPLIT) {
      halfOff = off;
      halfAt = i;
    }
    uint32_t next = leaf_put(t, p->b, off, prev, w->keys + (size_t)i * len, w->rec[i]);
    if (!next) {
      if (split || !halfOff) { /* never with the reference's leaves: one split takes any entry */
        release(p);
        return damaged(err);
      }
      split = 1;
      p->count = halfAt;
      p->used = halfOff;
      p->b[0] &= (unsigned char)~NSX_ROOT;
      touch(b, p);
      release(p);
      if (!(p = new_page(b, err))) return 0;
      p->b[0] = NSX_LEAF;
      p->b[NSX_P_RECLEN] = (unsigned char)r;
      p->count = n - halfAt;
      up.page = place_of(b, p);
      up.rec = w->rec[halfAt];
      memcpy(up.key, w->keys + (size_t)halfAt * len, len);
      i = halfAt;
      next = NSX_LEAF_HEAD;
    }
    off = next;
    prev = w->keys + (size_t)i * len;
  }
  p->used = off;
  touch(b, p);
  release(p);
  return !split || rise(b, t, d, &up, err);
}

static int insert_entry(xb_tag *t, const unsigned char *key, uint32_t rec, int32_t *err) {
  int found;
  if (!find_way(t, key, rec, t->info.unique, &found, err)) return 0;
  if (found) return 1; /* there already (unique: an entry of the key) */
  return leaf_insert(t, t->path[t->depth - 1].at, key, rec, NULL, err);
}

/* Removes entry `u` of the leaf at level `d` of the way, which has others: the entry after it packed again after the
 * one before it, the bytes after them moved down. 0 after an error. */
static int leaf_remove(xb_tag *t, page *p, uint32_t d, uint32_t u, int32_t *err) {
  const unsigned char *prev = prev_of(t, d);
  unsigned char key[NSX_KEY_MAX], before[NSX_KEY_MAX];
  if (prev) memcpy(key, prev, t->keyLen);
  else memset(key, t->fill, t->keyLen);
  uint32_t off = NSX_LEAF_HEAD, rec;
  for (uint32_t i = 0; i < u; ++i)
    if (!(off = leaf_get(t, p->b, p->used, off, key, &rec))) return damaged(err);
  uint32_t count = p->count - 1;
  if (count > u) {
    memcpy(before, key, t->keyLen);
    uint32_t gone = leaf_get(t, p->b, p->used, off, key, &rec);
    uint32_t after = gone ? leaf_get(t, p->b, p->used, gone, key, &rec) : 0;
    unsigned char scratch[NSX_PAGE]; /* packed apart: a page whose entry would not fit stays as it was */
    memcpy(scratch, p->b, NSX_PAGE);
    uint32_t at = after ? leaf_put(t, scratch, off, prev || u ? before : NULL, key, rec) : 0;
    if (!at || at > after) return damaged(err);
    memcpy(p->b + off, scratch + off, at - off);
    memmove(p->b + at, p->b + after, p->used - after);
    off = at + p->used - after;
  }
  p->used = off;
  p->count = count;
  touch(t->bag, p);
  return 1;
}

/* Removes entry (key, rec), as the reference does (see the top of the file); nothing when it is not there. 0 after an
 * error. */
static int delete_entry(xb_tag *t, const unsigned char *key, uint32_t rec, int32_t *err) {
  xb_bag *b = t->bag;
  int found;
  if (!find_way(t, key, rec, 0, &found, err)) return 0;
  if (!found) return 1;
  uint32_t d = t->depth - 1;
  page *p = get(b, t->path[d].page, err);
  if (!p) return 0;
  if (!is_leaf(p)) { /* a branch's entry takes the first entry after it, which leaves its leaf */
    uint32_t base = d, e = t->path[d].at - 1;
    if (!down(t, branch_child(t, p, e + 1), d + 1, 0, err)) {
      release(p);
      return 0;
    }
    d = t->depth - 1;
    page *l = get(b, t->path[d].page, err);
    unsigned char next[NSX_KEY_MAX];
    uint32_t nextRec;
    const unsigned char *prev = prev_of(t, d);
    if (prev) memcpy(next, prev, t->keyLen);
    if (!l || !l->count || !prev || !leaf_get(t, l->b, l->used, NSX_LEAF_HEAD, next, &nextRec)) {
      if (l) release(l);
      release(p);
      return damaged(err);
    }
    memcpy(branch_key(t, p, e), next, t->keyLen);
    xb_put_le32(branch_entry(t, p, e) + 4, nextRec);
    memcpy(t->path[base].key, next, t->keyLen);
    touch(b, p);
    release(p);
    p = l;
  }
  uint32_t u = t->path[d].at;
  if (p->count > 1) {
    int ok = leaf_remove(t, p, d, u, err);
    release(p);
    return ok;
  }
  /* the leaf's last entry: the leaf goes, with the branches above it left without an entry */
  uint32_t k = d;
  while (k-- > 0) {
    free_page(b, p);
    release(p);
    if (!(p = get(b, t->path[k].page, err))) return 0;
    if (p->count) break;
  }
  if (k == UINT32_MAX) { /* the tree is an empty root leaf */
    p->b[0] = NSX_ROOT | NSX_LEAF;
    p->b[NSX_P_RECLEN] = (unsigned char)rec_bytes(0);
    p->used = NSX_LEAF_HEAD;
    p->count = 0;
    touch(b, p);
    release(p);
    return 1;
  }
  /* the entry of the branch that led there goes to the leaf beside it: led through the child before its first
   * entry, its first entry goes to the first leaf after it; else the entry before the child goes to the last leaf of
   * the child before it */
  uint32_t c = t->path[k].at, e = c ? c - 1 : 0, child = branch_child(t, p, c ? c - 1 : 1);
  unsigned char sep[NSX_KEY_MAX];
  memcpy(sep, branch_key(t, p, e), t->keyLen);
  uint32_t sepRec = branch_rec(t, p, e);
  if (!c) xb_put_le32(p->b + NSX_P_LOWER, child);
  if (--p->count > e)
    memmove(branch_entry(t, p, e), branch_entry(t, p, e + 1), (size_t)(t->keyLen + 8) * (p->count - e));
  touch(b, p);
  set_level(t, k, p, e);
  t->depth = k + 1;
  release(p);
  if (!down(t, child, k + 1, c != 0, err)) return 0;
  if (c) ++t->path[t->depth - 1].at; /* after its last */
  return leaf_insert(t, t->path[t->depth - 1].at, sep, sepRec, c ? NULL : sep, err);
}

/* Builds (INDEX ON, REINDEX, PACK, ZAP). */

/* A page being built: its place (a free page's, taken when it was begun; else 0, one at the end of the file when it
 * is stored), its count, a leaf's free offset, its bytes. */
typedef struct node {
  uint32_t at, count, used;
  unsigned char b[NSX_PAGE];
} node;

typedef struct builder {
  xb_bag *b;
  xb_tag *t;
  node *open[NSX_DEPTH];     /* the page being filled at each level (level 0 the leaves) */
  uint32_t recBytes;
  uint32_t lastLeaf;         /* the place of the leaf stored last */
  unsigned char last[NSX_KEY_MAX]; /* the entry before the one being added: its key and record */
  uint32_t lastRec;
} builder;

/* A page begun at `level` (a leaf's or a branch's bytes), the first free page its place, as the reference begins one.
 * NULL after an error. */
static node *node_new(builder *bd, uint32_t level, int32_t *err) {
  node *n = calloc(1, sizeof *n);
  if (!n) xb_gc_fatal("out of memory");
  xb_bag *b = bd->b;
  if (b->freeHead && b->freeHead != NSX_NONE) {
    page *p = take_free(b, err);
    if (!p) {
      free(n);
      return NULL;
    }
    n->at = place_of(b, p);
    release(p);
  }
  if (!level) {
    n->b[0] = NSX_LEAF;
    n->b[NSX_P_RECLEN] = (unsigned char)bd->recBytes;
    n->used = NSX_LEAF_HEAD;
  } else {
    n->b[NSX_P_RECLEN] = NSX_BRANCH_REC;
  }
  bd->open[level] = n;
  return n;
}

/* A page built goes into the file, at its place or at the end: its place. 0 after an error. */
static uint32_t store(builder *bd, node *n, int32_t *err) {
  uint32_t at = n->at ? n->at : alloc_place(bd->b, err);
  page *p = !at ? NULL : n->at ? fetch(bd->b, at, err) : place_new(bd->b, at, err);
  if (!p) return 0;
  if (n->at) touch(bd->b, p);
  memcpy(p->b, n->b, NSX_PAGE);
  p->count = n->count;
  p->used = n->used;
  release(p);
  return at;
}

/* Adds the next entry in sorted order: into the leaf being filled, else (it does not fit) the leaf is stored, a new
 * one begun, and the entry goes up to the branch, which is stored in turn when full. 0 after an error. */
static int build_add(builder *bd, const unsigned char *key, uint32_t rec, int32_t *err) {
  xb_tag *t = bd->t;
  uint32_t child = 0, level = 0;
  node *n;
  for (;; ++level) {
    if (level >= NSX_DEPTH) return damaged(err);
    n = bd->open[level];
    if (!n) {
      if (!(n = node_new(bd, level, err))) return 0;
      if (!level) n->used = leaf_put(t, n->b, NSX_LEAF_HEAD, NULL, key, rec);
      else xb_put_le32(n->b + NSX_P_LOWER, child);
      break;
    }
    if (!level) {
      uint32_t off = leaf_put(t, n->b, n->used, bd->last, key, rec);
      if (off) {
        n->used = off;
        break;
      }
      memset(n->b + n->used, 0, NSX_PAGE - n->used);
    } else if (!n->count) {
      xb_put_le32(n->b + NSX_P_LOWER, child);
      break;
    } else {
      xb_put_le32(n->b + NSX_BRANCH_HEAD + (size_t)(n->count - 1) * (t->keyLen + 8), child);
      if (n->count < t->max) break;
    }
    if (!(child = store(bd, n, err))) return 0;
    free(n);
    bd->open[level] = NULL;
    if (!level) bd->lastLeaf = child;
    if (!node_new(bd, level, err)) return 0;
  }
  if (level) {
    unsigned char *e = n->b + NSX_BRANCH_HEAD + (size_t)n->count * (t->keyLen + 8);
    xb_put_le32(e + 4, rec);
    memcpy(e + 8, key, t->keyLen);
  }
  ++n->count;
  return 1;
}

/* Stores the pages left open, from the leaves up, each one's place into its parent; the top one is the root. When the
 * last leaf is left empty (its entry went up), the last entry of the branch above it (the nearest with entries) goes
 * into it, and the entry before it, the last of the leaf before, takes its place in the branch. */
static int build_end(builder *bd, int32_t *err) {
  xb_tag *t = bd->t;
  xb_bag *b = bd->b;
  if (!bd->open[0] && !node_new(bd, 0, err)) return 0;
  uint32_t emptyLeaf = 0, lastBranch = 0;
  for (uint32_t level = 0; level < NSX_DEPTH && bd->open[level]; ++level) {
    node *n = bd->open[level];
    int top = level + 1 == NSX_DEPTH || !bd->open[level + 1];
    if (top) n->b[0] |= NSX_ROOT;
    uint32_t at = store(bd, n, err);
    if (!at) return 0;
    if (!level && !n->count) emptyLeaf = at;
    else if (emptyLeaf && !lastBranch && n->count) lastBranch = at;
    if (top) {
      t->root = at;
      break;
    }
    node *up = bd->open[level + 1];
    if (!up->count) xb_put_le32(up->b + NSX_P_LOWER, at);
    else xb_put_le32(up->b + NSX_BRANCH_HEAD + (size_t)(up->count - 1) * (t->keyLen + 8), at);
  }
  if (!lastBranch) return 1;
  page *leafPage = get(b, emptyLeaf, err), *before = leafPage ? get(b, bd->lastLeaf, err) : NULL;
  page *branch = before ? get(b, lastBranch, err) : NULL;
  int ok = branch && before->count && branch->count;
  if (ok) { /* the entry before the last leaves the leaf before: its bytes stay past the leaf's end */
    uint32_t r = before->b[NSX_P_RECLEN], off = NSX_LEAF_HEAD;
    --before->count;
    for (uint32_t i = 0; i < before->count && off + r < NSX_PAGE; ++i)
      off += before->b[off + r] ? before->b[off + r] : 256u;
    before->used = off;
    unsigned char *e = branch_entry(t, branch, branch->count - 1);
    uint32_t used = leaf_put(t, leafPage->b, NSX_LEAF_HEAD, bd->last, e + 8, xb_get_le32(e + 4));
    ok = used != 0 || damaged(err);
    leafPage->used = used;
    ++leafPage->count;
    xb_put_le32(e + 4, bd->lastRec);
    memcpy(e + 8, bd->last, t->keyLen);
    touch(b, leafPage);
    touch(b, before);
    touch(b, branch);
  } else if (!*err) {
    damaged(err);
  }
  if (branch) release(branch);
  if (before) release(before);
  if (leafPage) release(leafPage);
  return ok;
}

/* Tags and the file. */

static unsigned char *slot_at(xb_bag *b, uint32_t i) { return b->head + NSX_H_SLOTS + (size_t)i * NSX_SLOT; }

/* The slots in use, NSX_TAGS at most (read_head refuses a header that counts more). */
static uint32_t slot_count(xb_bag *b) {
  uint32_t n = xb_get_le16(b->head + NSX_H_COUNT);
  return n < NSX_TAGS ? n : NSX_TAGS;
}

/* Whether a slot's name is `name`, letter case aside, as the reference compares them (its first NSX_NAME). */
static int slot_named(const unsigned char *s, const char *name) {
  for (uint32_t i = 0; i < NSX_NAME; ++i) {
    char a = xb_ascii_upper((char)s[i]), c = xb_ascii_upper(name[i]);
    if (a != c) return 0;
    if (!a) return 1;
  }
  return 1;
}

/* The slot of tag `name`: slot_count() when no slot has it. */
static uint32_t slot_of(xb_bag *b, const char *name) {
  uint32_t n = slot_count(b), i = 0;
  while (i < n && !slot_named(slot_at(b, i), name)) ++i;
  return i;
}

/* The tag's slot gets its header's place: the slot of its name, else a new one after the others (its name written
 * NUL ended over what was there, as the reference writes it). 0 when the header has no slot left. */
static int slot_put(xb_bag *b, const xb_tag *t, int32_t *err) {
  uint32_t n = slot_count(b), i = slot_of(b, t->name);
  if (i == n && n >= NSX_TAGS) return damaged(err);
  unsigned char *s = slot_at(b, i);
  if (i == n) {
    size_t len = strlen(t->name);
    xb_put_le16(b->head + NSX_H_COUNT, (uint16_t)(n + 1));
    memcpy(s, t->name, len);
    s[len] = 0;
  }
  xb_put_le32(s + NSX_NAME + 1, t->head);
  b->headDirty = 1;
  return 1;
}

/* The slot of tag `name` goes, the slots after it (and one more, as the reference moves them) a place down. */
static void slot_remove(xb_bag *b, const char *name) {
  uint32_t n = slot_count(b), i = slot_of(b, name);
  if (i == n) return;
  memmove(slot_at(b, i), slot_at(b, i + 1), (size_t)(n - i) * NSX_SLOT);
  memset(slot_at(b, n - 1), 0, NSX_SLOT);
  xb_put_le16(b->head + NSX_H_COUNT, (uint16_t)(n - 1));
  b->headDirty = 1;
}

static uint16_t type_code(char type) {
  return type == 'N' ? NSX_TYPE_DNUM : type == 'D' ? NSX_TYPE_DATE : type == 'L' ? NSX_TYPE_LOG : NSX_TYPE_CHAR;
}

static char type_of(uint32_t code) {
  switch (code) {
  case NSX_TYPE_LNUM:
  case NSX_TYPE_DNUM: return 'N';
  case NSX_TYPE_DATE: return 'D';
  case NSX_TYPE_LOG: return 'L';
  case NSX_TYPE_CHAR: return 'C';
  default: return 0;
  }
}

static void nsx_set_type(xb_tag *t, char type) {
  t->info.type = type;
  t->fill = type == 'C' ? ' ' : 0;
}

/* A new tag's fields (its key's length and type, its flags). */
static xb_tag *tag_new(xb_bag *b, const char *name, const xb_index_info *info) {
  xb_tag *t = calloc(1, sizeof *t);
  if (!t) xb_gc_fatal("out of memory");
  t->bag = b;
  strcpy(t->name, name);
  t->info = *info;
  t->keyLen = info->keyLen;
  t->max = (NSX_PAGE - NSX_BRANCH_HEAD) / (t->keyLen + 8);
  nsx_set_type(t, info->type);
  return t;
}

static void tag_free(xb_tag *t) {
  free(t->lf.keys);
  free(t);
}

/* Keeps a tag the bag no longer lists until the bag goes: an order may still name it, but finds no page through it. */
static void retire(xb_bag *b, xb_tag *t) {
  xb_tag **grown = realloc(b->dead, (b->ndead + 1) * sizeof *grown);
  if (!grown) xb_gc_fatal("out of memory");
  b->dead = grown;
  b->dead[b->ndead++] = t;
  t->on = 0;
  t->gone = 1;
  free(t->lf.keys); /* an order may still name it, its leaf never decoded again */
  t->lf.keys = NULL;
  t->lfValid = 0;
  t->root = 0;
  t->headDirty = t->headNew = 0;
}

/* The tag of slot `i`, read from its header (not in the bag's list): NULL when the header is not an NSX tag's. */
static xb_tag *read_tag(xb_bag *b, uint32_t i, int32_t *err) {
  unsigned char *s = slot_at(b, i), h[NSX_PAGE];
  uint32_t head = xb_get_le32(s + NSX_NAME + 1);
  if (!head || s[0] <= ' ' || !page_pos(file_pos(b, head))) {
    damaged(err);
    return NULL;
  }
  if (!xb_file_read_at(b->file.f, file_pos(b, head), h, NSX_PAGE, err)) return NULL;
  char type = type_of(xb_get_le16(h + NSX_T_TYPE));
  uint32_t keyLen = xb_get_le16(h + NSX_T_KEY_LEN);
  if (h[0] != NSX_SIG || xb_get_le16(h + NSX_T_UNIQUE) > 1 || xb_get_le16(h + NSX_T_DESCEND) > 1 || !type ||
      !keyLen || keyLen > NSX_KEY_MAX || h[NSX_T_KEY] < ' ' ||
      ((type == 'N' || type == 'D') && keyLen != XB_INDEX_NUMBER_LEN) || (type == 'L' && keyLen != 1)) {
    damaged(err);
    return NULL;
  }
  xb_index_info info;
  memset(&info, 0, sizeof info);
  xb_index_header_text(h + NSX_T_KEY, NSX_T_TEXT, info.key);
  if (h[NSX_T_FOR] >= ' ') xb_index_header_text(h + NSX_T_FOR, NSX_T_TEXT, info.cond);
  info.type = type;
  info.keyLen = keyLen;
  info.unique = h[NSX_T_UNIQUE] != 0;
  info.descend = h[NSX_T_DESCEND] != 0;
  info.custom = (h[NSX_T_FLAGS] & NSX_TAG_CUSTOM) != 0;
  info.partial = (h[NSX_T_FLAGS] & NSX_TAG_PARTIAL) != 0;
  char name[NSX_NAME + 1];
  uint32_t n = 0;
  for (; n < NSX_NAME && s[n]; ++n) name[n] = (char)s[n];
  name[n] = '\0';
  xb_tag *t = tag_new(b, name, &info);
  t->head = head;
  t->flags = h[NSX_T_FLAGS];
  t->root = xb_get_le32(h + NSX_T_ROOT);
  return t;
}

/* Whether tags `a` and `c` keep the same keys in the same order (not so for a tag another program made again under
 * its name with another key, condition or kind). */
static int same_keys(const xb_tag *a, const xb_tag *c) {
  char key[XB_INDEX_KEY_MAX + 1], cond[XB_INDEX_KEY_MAX + 1]; /* `a`'s texts as its header gives them back */
  xb_index_header_text((const unsigned char *)a->info.key, NSX_T_TEXT, key);
  xb_index_header_text((const unsigned char *)a->info.cond, NSX_T_TEXT, cond);
  return a->info.type == c->info.type && a->keyLen == c->keyLen && !a->info.unique == !c->info.unique &&
         !a->info.descend == !c->info.descend && strcmp(key, c->info.key) == 0 && strcmp(cond, c->info.cond) == 0;
}

/* The bag's tags from the header's slots, in their order: a tag the bag had stays (the orders naming it keep it),
 * found by its name, its header's place, root and flags read again; one whose keys changed (another program made it
 * again), or that no slot names any more, retires, and the slot's tag is read as a new one. 0 after an error: the
 * bag's tags as they were. */
static int read_tags(xb_bag *b, int32_t *err) {
  uint32_t n = slot_count(b);
  xb_tag **list = calloc(n ? n : 1, sizeof *list);
  if (!list) xb_gc_fatal("out of memory");
  for (uint32_t k = 0; k < n; ++k) {
    if ((list[k] = read_tag(b, k, err))) continue;
    while (k) tag_free(list[--k]);
    free(list);
    return 0;
  }
  for (uint32_t k = 0; k < n; ++k) {
    xb_tag *fresh = list[k];
    for (uint32_t i = 0; i < b->ntags; ++i) {
      xb_tag *t = b->tags[i];
      if (!t || !slot_named(slot_at(b, k), t->name) || !same_keys(t, fresh)) continue;
      t->head = fresh->head;
      t->flags = fresh->flags;
      t->root = fresh->root;
      t->info.custom = fresh->info.custom;
      t->info.partial = fresh->info.partial;
      tag_free(fresh);
      list[k] = t;
      b->tags[i] = NULL;
      break;
    }
  }
  for (uint32_t i = 0; i < b->ntags; ++i)
    if (b->tags[i]) retire(b, b->tags[i]);
  free(b->tags);
  b->tags = list;
  b->ntags = n;
  return 1;
}

/* The header's fields into the bag. 0 when it is no NSX file's, or when its length is no whole count of pages (a page
 * at least). A length short of the file's end is the end's: new pages never go over pages of the file. */
static int read_head(xb_bag *b, int32_t *err) {
  const unsigned char *h = b->head;
  if ((h[0] != NSX_SIG && h[0] != NSX_SIG_LARGE) || h[1] || xb_get_le16(h + NSX_H_COUNT) > NSX_TAGS)
    return damaged(err);
  b->shift = h[0] == NSX_SIG_LARGE ? NSX_PAGE_BITS : 0;
  b->version = xb_get_le16(h + NSX_H_VERSION);
  b->freeHead = xb_get_le32(h + NSX_H_FREE);
  b->size = b->sizeRead = xb_get_le32(h + NSX_H_SIZE);
  if (!b->size) return 1; /* not known: the file's end (alloc_place) */
  int64_t pos = file_pos(b, b->size);
  if (pos < NSX_PAGE || pos % NSX_PAGE) return damaged(err);
  uint32_t end = end_place(b, err);
  if (!end) return 0;
  if (b->size < end) b->size = end;
  return 1;
}

/* Reads the header and the tags: 0 when the file is not an NSX file. */
static int load(xb_bag *b, int32_t *err) {
  int64_t size = xb_platform_file_seek(b->file.f, 0, FS_END, err);
  if (size < 0) return 0;
  if (size < NSX_PAGE || size > UINT32_MAX) return damaged(err);
  return xb_file_read_at(b->file.f, 0, b->head, NSX_PAGE, err) && read_head(b, err) && read_tags(b, err);
}

static int write_tag_header(xb_bag *b, xb_tag *t, int32_t *err) {
  if (t->gone || (!t->headDirty && !t->headNew)) return 1;
  unsigned char h[NSX_PAGE];
  size_t n = t->headNew ? NSX_PAGE : NSX_T_LEN;
  memset(h, 0, n);
  h[0] = NSX_SIG;
  h[NSX_T_FLAGS] = t->flags;
  xb_put_le32(h + NSX_T_ROOT, t->root);
  if (t->headNew) {
    xb_put_le16(h + NSX_T_TYPE, type_code(t->info.type));
    xb_put_le16(h + NSX_T_KEY_LEN, (uint16_t)t->keyLen);
    h[NSX_T_UNIQUE] = (unsigned char)(t->info.unique != 0);
    h[NSX_T_DESCEND] = (unsigned char)(t->info.descend != 0);
    memcpy(h + NSX_T_KEY, t->info.key, strlen(t->info.key)); /* at most NSX_T_TEXT (nsx_build) */
    memcpy(h + NSX_T_FOR, t->info.cond, strlen(t->info.cond));
  }
  if (!xb_platform_file_write_at(b->file.f, file_pos(b, t->head), h, n, err)) return 0;
  t->headDirty = t->headNew = 0;
  return 1;
}

static int write_head(xb_bag *b, int32_t *err) {
  unsigned char *h = b->head;
  h[0] = b->shift ? NSX_SIG_LARGE : NSX_SIG;
  h[1] = 0;
  xb_put_le16(h + NSX_H_VERSION, (uint16_t)b->version);
  xb_put_le32(h + NSX_H_FREE, b->freeHead);
  xb_put_le32(h + NSX_H_SIZE, b->sizeRead = b->size);
  if (!xb_platform_file_write_at(b->file.f, 0, h, NSX_PAGE, err)) return 0;
  b->headDirty = 0;
  return 1;
}

/* Writes the pages, the tags' headers and the header that changed. */
static int write_all(xb_bag *b, int32_t *err) {
  if (!xb_ifile_write_all(&b->file, err)) return 0;
  for (uint32_t i = 0; i < b->ntags; ++i)
    if (!write_tag_header(b, b->tags[i], err)) return 0;
  return !b->headDirty || write_head(b, err);
}

/* Sessions: the reference counts its writes of the header (at offset 4), once at the end of each operation that
 * changed the file, as it writes the header then: an exclusive file's ends here (an operation, or the last let go of a
 * hold); a shared file's at each commit. The tags a REINDEX makes again are one session. */
static void session_end(xb_bag *b) {
  if (!b->exclusive || b->file.held || b->nagain || !b->changed) return;
  b->version = (b->version + 1) & UINT16_MAX;
  b->changed = 0;
  b->headDirty = 1;
}

static void again_clear(xb_bag *b) {
  for (uint32_t i = 0; i < b->nagain; ++i) free(b->again[i]);
  free(b->again);
  b->again = NULL;
  b->nagain = 0;
}

/* Another operation than the next tag of a REINDEX: the REINDEX's session ends. */
static void again_end(xb_bag *b) {
  if (!b->nagain) return;
  again_clear(b);
  session_end(b);
}

/* Whether tag `name` is one the REINDEX makes again (then it is no more to come). */
static int again_take(xb_bag *b, const char *name) {
  for (uint32_t i = 0; i < b->nagain; ++i) {
    if (!slot_named((const unsigned char *)b->again[i], name)) continue;
    free(b->again[i]);
    memmove(&b->again[i], &b->again[i + 1], (b->nagain - i - 1) * sizeof *b->again);
    --b->nagain;
    return 1;
  }
  return 0;
}

/* The tags of the bag but `name`, which a REINDEX makes again after it. */
static void again_from(xb_bag *b, const char *name) {
  again_clear(b);
  b->again = malloc((b->ntags ? b->ntags : 1) * sizeof *b->again);
  if (!b->again) xb_gc_fatal("out of memory");
  for (uint32_t i = 0; i < b->ntags; ++i) {
    if (slot_named((const unsigned char *)b->tags[i]->name, name)) continue;
    b->again[b->nagain] = malloc(strlen(b->tags[i]->name) + 1);
    if (!b->again[b->nagain]) xb_gc_fatal("out of memory");
    strcpy(b->again[b->nagain++], b->tags[i]->name);
  }
}

/* Makes the file anew, with no tag (the tags it had retired), as the reference's REINDEX and a new file: the header's
 * slots kept (`keep`: the tags made again take theirs back in their order) or zeros, the free list none, the counter
 * 0. */
static int start_file(xb_bag *b, int keep, int32_t *err) {
  while (b->ntags) retire(b, b->tags[--b->ntags]);
  xb_ifile_forget(&b->file);
  if (!keep) memset(b->head, 0, NSX_PAGE);
  xb_put_le16(b->head + NSX_H_COUNT, 0);
  b->version = 0;
  b->size = 0;
  b->freeHead = NSX_NONE;
  b->changed = b->headDirty = 1;
  b->file.wrote = 1;
  ++b->changes;
  return xb_platform_file_truncate(b->file.f, NSX_PAGE, err);
}

/* The tag named `name`, letter case aside, as the slots name them. */
static xb_tag *find_tag(const xb_bag *b, const char *name) {
  for (uint32_t i = 0; i < b->ntags; ++i)
    if (slot_named((const unsigned char *)b->tags[i]->name, name)) return b->tags[i];
  return NULL;
}

/* Frees a tag's pages, each child's before its branch. */
static int free_tree(xb_bag *b, xb_tag *t, uint32_t at, uint32_t depth, int32_t *err) {
  if (depth >= NSX_DEPTH) return damaged(err);
  page *p = get(b, at, err);
  if (!p) return 0;
  if (!is_leaf(p)) {
    if (p->count > t->max) {
      release(p);
      return damaged(err);
    }
    for (uint32_t c = 0; c <= p->count; ++c)
      if (!free_tree(b, t, branch_child(t, p, c), depth + 1, err)) {
        release(p);
        return 0;
      }
  }
  free_page(b, p);
  release(p);
  return 1;
}

/* The tag's entries from the sorted ones, its header's place first when it has none, as the reference builds it: a
 * table of no records (a custom order's: none counted), a root leaf from the free list or the end; else pages at the
 * end of the file. 0 after an error. */
static int fill_tag(xb_bag *b, xb_tag *t, const unsigned char *keys, const uint32_t *recnos, uint32_t count,
                    uint32_t records, int32_t *err) {
  if (t->info.custom) records = 0;
  b->changed = 1;
  t->headNew = 1;
  if (!t->head) {
    if (!(t->head = alloc_place(b, err)) || !slot_put(b, t, err)) return 0;
  }
  if (!records) {
    page *r = new_page(b, err);
    if (!r) return 0;
    r->b[0] = NSX_ROOT | NSX_LEAF;
    r->b[NSX_P_RECLEN] = (unsigned char)rec_bytes(0);
    r->used = NSX_LEAF_HEAD;
    t->root = place_of(b, r);
    release(r);
    return 1;
  }
  builder bd;
  memset(&bd, 0, sizeof bd);
  bd.b = b;
  bd.t = t;
  bd.recBytes = rec_bytes(records);
  int ok = 1;
  for (uint32_t i = 0; ok && i < count; ++i) {
    const unsigned char *k = keys + (size_t)i * t->keyLen;
    ok = build_add(&bd, k, recnos[i], err);
    if (i + 1 < count) {
      memcpy(bd.last, k, t->keyLen);
      bd.lastRec = recnos[i];
    }
  }
  ok = ok && build_end(&bd, err);
  for (uint32_t i = 0; i < NSX_DEPTH; ++i) free(bd.open[i]);
  return ok;
}

/* Adds tag `name` from the sorted entries: in the place of tag `old` (its pages freed, its header's place taken), or
 * after the others. 0 after an error. */
static int add_tag(xb_bag *b, const char *name, const xb_index_info *info, xb_tag *old, const unsigned char *keys,
                   const uint32_t *recnos, uint32_t count, uint32_t records, xb_tag **out, int32_t *err) {
  if (!old && slot_of(b, name) >= NSX_TAGS) return damaged(err); /* no slot left in the header */
  xb_tag *t = tag_new(b, name, info);
  t->flags = (unsigned char)((info->partial ? NSX_TAG_PARTIAL : 0) | (info->custom ? NSX_TAG_CUSTOM : 0));
  uint32_t i = 0;
  if (old) {
    t->head = old->head;
    if (old->root && !free_tree(b, old, old->root, 0, err)) {
      tag_free(t);
      return 0;
    }
    while (b->tags[i] != old) ++i;
    b->tags[i] = t;
    retire(b, old);
  } else {
    xb_tag **grown = realloc(b->tags, (b->ntags + 1) * sizeof *grown);
    if (!grown) xb_gc_fatal("out of memory");
    b->tags = grown;
    i = b->ntags++;
    b->tags[i] = t;
  }
  if (!fill_tag(b, t, keys, recnos, count, records, err)) { /* the file keeps no tag half made */
    if (!old) slot_remove(b, t->name);
    memmove(b->tags + i, b->tags + i + 1, (b->ntags - i - 1) * sizeof *b->tags);
    --b->ntags;
    retire(b, t);
    return 0;
  }
  ++b->changes;
  *out = t;
  return 1;
}

/* Shared files (docs/rdd.md, rdd/ifile.h): the lock of the table's scheme taken around every operation, shared to
 * read and exclusive to change; the header read under it. Its counter, free list's head or length changed, another
 * program changed the file: the pages kept are dropped, the tags read again from the slots (read_tags: the tags it
 * added too, a tag it removed or made again with other keys finding no page), and the cursors placed again. A change
 * is written before the lock goes, the counter one higher. */
static int refresh(xb_ifile *f, int32_t *err) {
  xb_bag *b = f->owner;
  unsigned char h[NSX_PAGE];
  if (!xb_file_read_at(f->f, 0, h, NSX_PAGE, err)) return 0;
  if (!b->stale && xb_get_le16(h + NSX_H_VERSION) == b->version && xb_get_le32(h + NSX_H_FREE) == b->freeHead &&
      xb_get_le32(h + NSX_H_SIZE) == b->sizeRead)
    return 1;
  xb_ifile_forget(f);
  b->stale = 1; /* until the header and the tags are read whole */
  ++b->changes;
  memcpy(b->head, h, NSX_PAGE);
  if (!read_head(b, err) || !read_tags(b, err)) return 0;
  b->stale = 0;
  return 1;
}

static int commit(xb_ifile *f, int32_t *err) {
  xb_bag *b = f->owner;
  b->version = (b->version + 1) & UINT16_MAX;
  b->changed = 0;
  b->headDirty = 1;
  return write_all(b, err);
}

/* A change that failed half way: nothing of it is written later; the file is read again at the next lock. */
static void abandon(xb_ifile *f) {
  xb_bag *b = f->owner;
  xb_ifile_forget(f);
  b->stale = 1;
  b->changed = b->headDirty = 0;
  for (uint32_t i = 0; i < b->ntags; ++i) b->tags[i]->headDirty = b->tags[i]->headNew = 0;
}

/* A page's count, and a leaf's free offset (a freed page's too: its kind has the leaf's bit), into its bytes. */
static int write_page(xb_ifile *f, xb_ipage *ip, int32_t *err) {
  page *p = (page *)ip;
  xb_put_le16(p->b + NSX_P_COUNT, (uint16_t)p->count);
  if (p->b[0] & NSX_LEAF) xb_put_le16(p->b + NSX_P_USED, (uint16_t)p->used);
  return xb_platform_file_write_at(f->f, p->head.offset, p->b, NSX_PAGE, err);
}

static const xb_ifile_ops nsx_file = {
    .min = XB_IFILE_CACHE_MIN,
    .write = write_page,
    .refresh = refresh,
    .commit = commit,
    .abandon = abandon,
};

static int begin(xb_bag *b, int kind, int32_t *err) { return xb_ifile_begin(&b->file, kind, err); }

static int finish(xb_bag *b, int ok, int32_t *err) { return xb_ifile_finish(&b->file, ok, 0, err); }

/* A change's end: its session's (session_end). */
static int finish_change(xb_bag *b, int ok, int32_t *err) {
  ok = finish(b, ok, err);
  session_end(b);
  return ok;
}

static xb_bag *bag_new(xb_shared *s, int readonly, int exclusive, const xb_ifile_locks *locks) {
  xb_bag *b = calloc(1, sizeof *b);
  if (!b) xb_gc_fatal("out of memory");
  xb_ifile_init(&b->file, &nsx_file, b, s, !exclusive, exclusive ? XB_IFILE_CACHE : XB_IFILE_CACHE_SHARED,
                sizeof(page), locks);
  b->readonly = readonly;
  b->exclusive = exclusive;
  b->stale = !exclusive;
  b->work.keys = malloc((size_t)(NSX_LEAF_MAX + 1) * NSX_KEY_MAX);
  if (!b->work.keys) xb_gc_fatal("out of memory");
  return b;
}

static void bag_free(xb_bag *b) {
  for (uint32_t i = 0; i < b->ntags; ++i) tag_free(b->tags[i]);
  free(b->tags);
  for (uint32_t i = 0; i < b->ndead; ++i) tag_free(b->dead[i]);
  free(b->dead);
  again_clear(b);
  free(b->work.keys);
  xb_ifile_free(&b->file);
  free(b);
}

static int nsx_open(xb_ctx *ctx, struct xb_area *a, const char *path, int readonly, int exclusive,
                    const xb_ifile_locks *locks, xb_bag **out, int32_t *err) {
  XB_UNUSED(ctx);
  XB_UNUSED(a);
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

static uint32_t nsx_tag_count(const xb_bag *b) { return b->ntags; }

static xb_tag *nsx_tag_at(xb_bag *b, uint32_t i, xb_index_info *info, const char **name) {
  xb_tag *t = b->tags[i];
  *info = t->info;
  *name = t->name;
  return t;
}

static int nsx_hold(xb_ctx *ctx, xb_bag *b, int write, int32_t *err) {
  XB_UNUSED(ctx);
  return xb_ifile_hold(&b->file, write, err);
}

static int nsx_busy(xb_bag *b, int32_t *err) { return xb_ifile_busy(&b->file, err); }

static int nsx_let_go(xb_ctx *ctx, xb_bag *b, int32_t *err) {
  XB_UNUSED(ctx);
  int ok = xb_ifile_let_go(&b->file, err);
  session_end(b);
  return ok;
}

static int nsx_flush(xb_ctx *ctx, xb_bag *b, int32_t *err) {
  XB_UNUSED(ctx);
  if (b->readonly) return 1;
  again_end(b);
  return write_all(b, err);
}

static int nsx_sync(xb_ctx *ctx, xb_bag *b, int32_t *err) {
  XB_UNUSED(ctx);
  return b->readonly || xb_platform_file_sync(b->file.f, err);
}

static int nsx_close(xb_ctx *ctx, xb_bag *b, int32_t *err) {
  int ok = nsx_flush(ctx, b, err);
  int32_t closeErr = 0;
  if (!xb_shared_close(b->file.s, &closeErr) && ok) {
    *err = closeErr;
    ok = 0;
  }
  bag_free(b);
  return ok;
}

static xb_file nsx_handle(const xb_bag *b) { return b->file.f; }

/* Tag `name` from the sorted entries, in the bag open in `*bag` or in the file at `path`: added, or in the place of
 * the tag of that name. The file is made anew when `fresh` and when it holds no NSX file; made anew in a bag already
 * open (REINDEX, PACK, ZAP), the tags it had come again in their order, in one session with it. A file made here is
 * made exclusive, then opened as asked. */
static int nsx_build(xb_ctx *ctx, struct xb_area *a, xb_bag **bag, const char *path, const char *name, int fresh,
                     const xb_index_info *info, const unsigned char *keys, const uint32_t *recnos, uint32_t count,
                     uint32_t records, int readonly, int exclusive, const xb_ifile_locks *locks, xb_tag **tag,
                     int32_t *err) {
  if (strlen(name) > NSX_NAME || !info->keyLen || info->keyLen > NSX_KEY_MAX || strlen(info->key) > NSX_T_TEXT ||
      strlen(info->cond) > NSX_T_TEXT || !info->type || !strchr("CNDL", info->type))
    return damaged(err);
  if (readonly || (*bag && (*bag)->readonly)) {
    *err = XB_FERR_ACCESS;
    return 0;
  }
  xb_bag *b = *bag;
  int made = 0, ok = 1;
  if (!b) {
    xb_file_id id;
    int32_t ignored;
    made = fresh || !xb_platform_path_id(path, &id, &ignored);
    xb_shared *s;
    if (!xb_shared_open(path, 0, made || exclusive, made, &s, err)) return 0;
    b = bag_new(s, 0, made || exclusive, locks);
  }
  if (made) { /* nobody else has the file: no lock to take */
    b->file.held = 1;
    b->file.heldOk = 1;
    fresh = 1;
  } else {
    ok = nsx_hold(ctx, b, 1, err);
  }
  if (ok && !*bag && !made && !load(b, err)) { /* an empty file is made anew; another one is no NSX file to lose */
    int64_t size = xb_platform_file_seek(b->file.f, 0, FS_END, err);
    for (uint32_t i = 0; i < b->ntags; ++i) tag_free(b->tags[i]);
    b->ntags = 0;
    if (size == 0) {
      *err = 0;
      fresh = 1;
    } else {
      b->file.heldOk = 0;
      ok = 0;
    }
  }
  xb_tag *t = NULL;
  if (b->file.held) {
    if (ok) {
      if (fresh || !again_take(b, name)) again_end(b);
      if (fresh && *bag) again_from(b, name);
      if (fresh) ok = start_file(b, *bag != NULL, err);
      if (ok) ok = add_tag(b, name, info, find_tag(b, name), keys, recnos, count, records, &t, err);
    }
    if (!ok) b->file.heldOk = 0;
    int released = nsx_let_go(ctx, b, err);
    ok = ok && released;
  }
  if (!*bag) {
    int32_t ignored;
    if (!ok) { /* what a failed build left half done is not written */
      abandon(&b->file);
      nsx_close(ctx, b, &ignored);
      return 0;
    }
    if (made && !exclusive) { /* made exclusive: opened again shared */
      if (!nsx_close(ctx, b, err) || !nsx_open(ctx, a, path, 0, 0, locks, &b, err)) return 0;
      if (!(t = find_tag(b, name))) {
        nsx_close(ctx, b, &ignored);
        return damaged(err);
      }
      nsx_set_type(t, info->type);
    }
    *bag = b;
  }
  if (!ok) return 0;
  *tag = t;
  return 1;
}

/* ordDestroy(): the tag's slot goes; when others stay, its pages and its header's page go to the free list, the
 * header's page as a page of zeros first, as the reference frees them. A tag another program removed is gone
 * already. */
static int nsx_remove(xb_ctx *ctx, xb_bag *b, xb_tag *t, int32_t *err) {
  XB_UNUSED(ctx);
  if (!begin(b, XB_LOCK_WRITE, err)) return 0;
  again_end(b);
  if (t->gone) return finish(b, 1, err);
  uint32_t i = 0;
  while (i < b->ntags && b->tags[i] != t) ++i;
  if (i == b->ntags) return finish(b, damaged(err), err);
  int ok = 1;
  if (b->ntags > 1) {
    ok = !t->root || free_tree(b, t, t->root, 0, err);
    page *h = NULL;
    if (ok) {
      h = (page *)xb_ifile_find(&b->file, (uint32_t)file_pos(b, t->head));
      if (h) ++h->head.pins;
      else h = place_new(b, t->head, err);
      ok = h != NULL;
    }
    if (ok) {
      memset(h->b, 0, NSX_PAGE);
      h->count = h->used = 0;
      free_page(b, h);
      release(h);
      slot_remove(b, t->name);
    }
  }
  memmove(b->tags + i, b->tags + i + 1, (b->ntags - i - 1) * sizeof *b->tags);
  --b->ntags;
  retire(b, t);
  ++b->changes;
  b->changed = 1;
  b->file.wrote = 1;
  return finish_change(b, ok, err);
}

static int nsx_set_custom(xb_ctx *ctx, xb_tag *t, int on, int32_t *err) {
  XB_UNUSED(ctx);
  xb_bag *b = t->bag;
  if (!begin(b, XB_LOCK_WRITE, err)) return 0;
  again_end(b);
  if (!t->info.custom != !on) { /* changed: partial and not "changes only" then, as the reference marks it */
    t->flags = (unsigned char)((t->flags & ~(NSX_TAG_CUSTOM | NSX_TAG_CHGONLY)) | NSX_TAG_PARTIAL |
                               (on ? NSX_TAG_CUSTOM : 0));
    t->info.custom = on != 0;
    t->info.partial = 1;
    t->headDirty = 1;
    b->changed = 1;
    b->file.wrote = 1;
  }
  return finish_change(b, 1, err);
}

static int nsx_replace(xb_ctx *ctx, xb_tag *t, const unsigned char *old, const unsigned char *key, uint32_t recno,
                       int32_t *err) {
  XB_UNUSED(ctx);
  xb_bag *b = t->bag;
  if (!begin(b, XB_LOCK_WRITE, err)) return 0;
  again_end(b);
  int ok = (!old || delete_entry(t, old, recno, err)) && (!key || insert_entry(t, key, recno, err));
  t->on = 0;
  if (t->headDirty) b->file.wrote = 1;
  return finish_change(b, ok, err);
}

/* The cursor's operations, each under the file's read lock. */
static int nsx_first(xb_ctx *ctx, xb_tag *t, uint32_t *recno, int32_t *err) {
  XB_UNUSED(ctx);
  if (!begin(t->bag, XB_LOCK_READ, err)) return -1;
  int r = go_edge(t, descending(t), recno, err);
  return finish(t->bag, r >= 0, err) ? r : -1;
}

static int nsx_last(xb_ctx *ctx, xb_tag *t, uint32_t *recno, int32_t *err) {
  XB_UNUSED(ctx);
  if (!begin(t->bag, XB_LOCK_READ, err)) return -1;
  int r = go_edge(t, !descending(t), recno, err);
  return finish(t->bag, r >= 0, err) ? r : -1;
}

static int nsx_next(xb_ctx *ctx, xb_tag *t, uint32_t *recno, int32_t *err) {
  XB_UNUSED(ctx);
  if (!begin(t->bag, XB_LOCK_READ, err)) return -1;
  int r = go_step(t, descending(t), recno, err);
  return finish(t->bag, r >= 0, err) ? r : -1;
}

static int nsx_prev(xb_ctx *ctx, xb_tag *t, uint32_t *recno, int32_t *err) {
  XB_UNUSED(ctx);
  if (!begin(t->bag, XB_LOCK_READ, err)) return -1;
  int r = go_step(t, !descending(t), recno, err);
  return finish(t->bag, r >= 0, err) ? r : -1;
}

static int nsx_seek(xb_ctx *ctx, xb_tag *t, const unsigned char *key, size_t len, int last, uint32_t *recno,
                    int32_t *err) {
  XB_UNUSED(ctx);
  if (!begin(t->bag, XB_LOCK_READ, err)) return -1;
  int r = tag_seek(t, key, len, last, recno, err);
  return finish(t->bag, r >= 0, err) ? r : -1;
}

static int nsx_find(xb_ctx *ctx, xb_tag *t, const unsigned char *key, uint32_t recno, uint32_t *found, int32_t *err) {
  XB_UNUSED(ctx);
  if (!begin(t->bag, XB_LOCK_READ, err)) return -1;
  int r = tag_find(t, key, recno, found, err);
  return finish(t->bag, r >= 0, err) ? r : -1;
}

/* A count with no bounds is kept while the bag does not change: the format holds no counts, and counting walks every
 * entry. The cursor stays where it was. */
static int nsx_count(xb_ctx *ctx, xb_tag *t, const xb_index_bound *lo, const xb_index_bound *hi, uint64_t *n,
                     int32_t *err) {
  XB_UNUSED(ctx);
  if (!begin(t->bag, XB_LOCK_READ, err)) return 0;
  int whole = !lo && !hi;
  if (whole && t->totalAt == t->bag->changes + 1) {
    *n = t->total;
    return finish(t->bag, 1, err);
  }
  cursor_copy *kept = malloc(sizeof *kept);
  if (!kept) xb_gc_fatal("out of memory");
  cursor_keep(t, kept);
  int ok = tag_count(t, lo, hi, n, err);
  cursor_back(t, kept);
  free(kept);
  if (ok && whole) {
    t->total = *n;
    t->totalAt = t->bag->changes + 1;
  }
  return finish(t->bag, ok, err);
}

static int nsx_count_before(xb_ctx *ctx, xb_tag *t, const xb_index_bound *lo, uint64_t *n, int32_t *err) {
  XB_UNUSED(ctx);
  if (!begin(t->bag, XB_LOCK_READ, err)) return 0;
  cursor_copy *kept = malloc(sizeof *kept);
  if (!kept) xb_gc_fatal("out of memory");
  cursor_keep(t, kept);
  int ok = tag_count_before(t, lo, n, err);
  cursor_back(t, kept);
  free(kept);
  return finish(t->bag, ok, err);
}

static int nsx_select(xb_ctx *ctx, xb_tag *t, const xb_index_bound *lo, uint64_t k, uint32_t *recno, int32_t *err) {
  XB_UNUSED(ctx);
  if (!begin(t->bag, XB_LOCK_READ, err)) return -1;
  int r = tag_select(t, lo, k, recno, err);
  return finish(t->bag, r >= 0, err) ? r : -1;
}

static const unsigned char *nsx_key(xb_tag *t) { return t->on ? t->onKey : NULL; }

static int nsx_at(const xb_tag *t, uint32_t recno) {
  return t->on && t->placed == t->bag->changes && t->onRecno == recno;
}

const xb_index_format xb_index_nsx = {
    .ext = ".nsx",
    .lockScheme = 1,
    .tagged = 1,
    .keyMax = NSX_KEY_MAX,
    .tiesByRecord = 1,
    .custom = 1,
    .keepsPlace = 1,
    .key_shape = xb_index_double_key_shape,
    .value_key = xb_index_double_value_key,
    .key_value = xb_index_double_key_value,
    .compare = xb_index_bytes_compare,
    .stored_descending = xb_index_stored_ascending,
    .open = nsx_open,
    .tag_count = nsx_tag_count,
    .tag_at = nsx_tag_at,
    .build = nsx_build,
    .remove = nsx_remove,
    .set_custom = nsx_set_custom,
    .set_type = nsx_set_type,
    .hold = nsx_hold,
    .let_go = nsx_let_go,
    .busy = nsx_busy,
    .flush = nsx_flush,
    .sync = nsx_sync,
    .close = nsx_close,
    .handle = nsx_handle,
    .first = nsx_first,
    .last = nsx_last,
    .next = nsx_next,
    .prev = nsx_prev,
    .seek = nsx_seek,
    .find = nsx_find,
    .count = nsx_count,
    .count_before = nsx_count_before,
    .select = nsx_select,
    .key = nsx_key,
    .at = nsx_at,
    .replace = nsx_replace,
};

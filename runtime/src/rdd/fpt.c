/* FPT memo files (FoxPro's, with the FlexFile free list as Clipper 5.3's DBFCDX writes it, byte for byte;
 * rdd/memo.h), and DBV files, the same under another extension (Clipper's DBFMEMO and DBFBLOB).
 *
 *   the header, 1024 bytes: 0-3 the first free block (big-endian), 4-7 the block size (big-endian; FoxPro reads
 *     6-7), 8-15 a writer's signature (zero here), 0x200-0x209 "FlexFile3" and 3, then little-endian: 0x20C the byte
 *     offset of the free list's reversed page, 0x210 of its page (0: none), 0x214 the changes made to the file open
 *     shared (one per list written; a value by pointer, one per write), 0x218 the root's block (0: none); zeros else;
 *   a memo from the start of a block: its type (1: text; values of other types: rdd/flex.h) and length, big-endian,
 *     then its bytes; the rest of its last block zeros, the file ending where its blocks do;
 *   the free list's page: type 1000 and payload length 1010 (big-endian), then the payload, 0xAD where never written:
 *     the item count c as 4c + 3 (little-endian 16 bits), then per item its byte offset and byte length
 *     (little-endian), by offset; the reversed page holds the items by size (equal sizes by offset), length first; at
 *     most FPT_ITEMS items;
 *   a free area begins with type 1001 and its length less 8 (big-endian) when the list marks it changed.
 *
 * A write is Clipper's: the new memo takes the smallest free area it fits (equal sizes: the first by offset; exactly:
 * the area goes; else what is left holds more than a free area's header), or the end, and is written, and the list;
 * then the old memo's blocks go back (to the end of the file, or into the list, joined with the free areas beside
 * them) and the list is written again, the free areas' headers and the header. A list's pages are written whole when
 * made, and when the list was empty on the way (an area taken from or joined leaves it before what is left of it comes
 * back); otherwise their head and items alone, the bytes after the items left as they were. Their blocks are taken
 * before freed blocks join the list; a list that empties keeps them for the rest of the session (the header tells of
 * none). A file without the FlexFile mark keeps no list: what a write frees is lost, but at the file's end. Shared, a
 * write holds the lock of byte 0 and starts from the header and list as they are on disk. */
#include "rdd/memo.h"

#include "rdd/flex.h"

#include "core/bytes.h"
#include "core/file.h"
#include "core/shared_file.h"

#include "dbinfo.ch"

#include <stdlib.h>
#include <string.h>

#define FPT_HEADER 1024
#define FPT_HALF 512          /* the header part a file without the FlexFile mark keeps */
#define FPT_PAGE 1000         /* the type of the free list's pages */
#define FPT_FREE 1001         /* the type of a free area */
#define FPT_PAYLOAD 1010      /* bytes of a free list page after its type and length */
#define FPT_ITEMS 126         /* items a page holds: (FPT_PAYLOAD - 2) / 8 */
#define FPT_ITEM_HEAD 8       /* type and length before a memo's bytes, or a page's */
#define FPT_UNUSED 0xAD       /* the unused bytes of a free list page */
#define FPT_LOCK 0            /* the byte locked while the file changes (shared) */
#define FPT_JOINED 4096       /* a memo whose head and text fit this many bytes is written at once */
#define FPT_FLEX 0x200        /* the FlexFile mark, then the list's page offsets and the counter */
#define FPT_REV 0x20C
#define FPT_DIR 0x210
#define FPT_COUNTER 0x214     /* the changes made to a file open shared (little-endian) */
#define FPT_ROOT 0x218        /* the root's block (little-endian), locked by BLOBRootLock() */
#define FPT_ROOT_LEN 4
#define FPT_FLEX_BLOCK 0x21C  /* FlexFile's own block size (little-endian 16 bits), when the header's is 0 */
#define FPT_FLEX_SMALL 32     /* a block size below this is FlexFile's alone (the header's 0), as Clipper writes it */
#define FPT_SIGNATURE 8       /* a writer's signature; one there marks a free list of another kind */
#define FPT_MAX_POS UINT32_MAX /* the list's pages hold byte offsets in 32 bits: a FlexFile file stays below 4 GB */

static const char flex_mark[10] = {'F', 'l', 'e', 'x', 'F', 'i', 'l', 'e', '3', 3};
static const char six_mark[7] = {'S', 'I', 'x', 'M', 'e', 'm', 'o'};

typedef struct area {
  uint32_t offset, size; /* in blocks */
} area;

struct xb_memo {
  xb_shared *s;
  xb_file f;
  int exclusive;
  int flex;                            /* the file has the FlexFile mark: it keeps a free list */
  uint32_t bs;                         /* the block size */
  unsigned char header[FPT_HEADER];    /* as read (shared: again for each write) */
  uint32_t next;                       /* the first block past the allocated ones */
  area items[FPT_ITEMS + 1];           /* the free list, by size, equal sizes by offset */
  unsigned char marks[FPT_ITEMS + 1];  /* per place in the list: the area there needs its header written */
  uint32_t count;
  int changed;                         /* the list changed in this write */
  uint32_t keptDir, keptRev;           /* the byte offsets of the list's pages, kept taken while it is empty (shared
                                          too: other programs never take blocks no list holds) */
  int emptied;                         /* ... and was empty on the way, as Clipper changes it (an area taken from,
                                          or joined, leaves the list before what is left of it comes back): its
                                          pages are written whole again */
  int unsound;                         /* the list as read had areas that are none of the file's, or overlap */
  int rootLocked;                      /* the root's lock is held (shared) */
  int once, counted;                   /* a change that counts once (a value by pointer, as Clipper's), and did */
  int rootChange;                      /* the change replaces the root: the header is written with its bytes */
};

static uint32_t blocks_for(const xb_memo *m, uint64_t bytes) { return (uint32_t)((bytes + m->bs - 1) / m->bs); }

static int64_t pos_of(const xb_memo *m, uint32_t block) { return (int64_t)block * m->bs; }

/* The header's length: FoxPro's half without the FlexFile part. */
static uint32_t header_len(int flex) { return flex ? FPT_HEADER : FPT_HALF; }

/* The first block a memo can take. */
static uint32_t first_block(const xb_memo *m) { return blocks_for(m, header_len(m->flex)); }

/* A new file's header (`flex`: with the FlexFile mark) and its length: the header, then zeros up to the first block
 * when that is past it (with the mark, as the reference makes it: measured from the header's end, so it stops short
 * when blocks are over 2048 bytes). */
static int64_t new_header(uint32_t bs, int flex, unsigned char *h) {
  uint32_t len = header_len(flex), next = (len + bs - 1) / bs;
  memset(h, 0, FPT_HEADER);
  xb_put_be32(h, next);
  if (!flex || bs >= FPT_FLEX_SMALL) xb_put_be32(h + 4, bs);
  else xb_put_le16(h + FPT_FLEX_BLOCK, (uint16_t)bs); /* Clipper's place of a small block size */
  if (!flex) return (int64_t)next * bs;
  memcpy(h + FPT_FLEX, flex_mark, sizeof flex_mark);
  int64_t rest = (int64_t)next * bs - FPT_HEADER;
  return rest > FPT_HEADER ? rest : FPT_HEADER;
}

static int write_new(xb_file f, uint32_t bs, int flex, int32_t *err) {
  unsigned char h[FPT_HEADER];
  int64_t size = new_header(bs, flex, h);
  return xb_platform_file_write_at(f, 0, h, header_len(flex), err) && xb_platform_file_truncate(f, size, err);
}

static int fpt_create(const char *path, uint32_t blockSize, int32_t *err) {
  xb_shared *s;
  if (!xb_shared_open(path, 0, 1, XB_SHARED_MAKE, &s, err)) return 0;
  int ok = write_new(xb_shared_handle(s), blockSize, 1, err);
  int32_t closeErr = 0;
  if (!xb_shared_close(s, &closeErr) && ok) {
    *err = closeErr;
    ok = 0;
  }
  return ok;
}

/* Whether area a comes before area b by size, equal sizes by offset (the order the list's reversed page keeps and
 * the smallest area that fits is chosen in). */
static int smaller(area a, area b) { return a.size < b.size || (a.size == b.size && a.offset < b.offset); }

/* By size, then offset; the marks go with their areas. */
static void sort_items(xb_memo *m) {
  for (uint32_t i = 1; i < m->count; ++i) {
    area a = m->items[i];
    unsigned char mark = m->marks[i];
    uint32_t j = i;
    for (; j > 0 && smaller(a, m->items[j - 1]); --j) {
      m->items[j] = m->items[j - 1];
      m->marks[j] = m->marks[j - 1];
    }
    m->items[j] = a;
    m->marks[j] = mark;
  }
}

/* The first `len` bytes of the header read or written; in a shared file the root's bytes left out unless `withRoot`:
 * another program may hold their lock (BLOBRootLock()), which keeps them from other handles where locks are mandatory
 * (Windows, as DOS); the root is read and written by itself (xb_fpt_root, a change of the root under its lock). */
static int header_io(xb_memo *m, int write, size_t len, int withRoot, int32_t *err) {
  if (m->exclusive || withRoot || len <= FPT_ROOT) {
    return write ? xb_platform_file_write_at(m->f, 0, m->header, len, err)
                 : xb_file_read_at(m->f, 0, m->header, len, err);
  }
  size_t after = FPT_ROOT + FPT_ROOT_LEN;
  return write ? xb_platform_file_write_at(m->f, 0, m->header, FPT_ROOT, err) &&
                     xb_platform_file_write_at(m->f, (int64_t)after, m->header + after, len - after, err)
               : xb_file_read_at(m->f, 0, m->header, FPT_ROOT, err) &&
                     xb_file_read_at(m->f, (int64_t)after, m->header + after, len - after, err);
}

/* The header: 1024 bytes, or FoxPro's 512 in a file without the FlexFile part. */
static int read_header(xb_memo *m, int32_t *err) {
  memset(m->header, 0, FPT_HEADER);
  int64_t end = xb_platform_file_seek(m->f, 0, FS_END, err);
  if (end < 0) return 0;
  return header_io(m, 0, end < FPT_HEADER ? FPT_HALF : FPT_HEADER, 0, err);
}

/* The header and the free list from the file. */
static int load(xb_memo *m, int32_t *err) {
  if (!read_header(m, err)) return 0;
  m->next = xb_get_be32(m->header);
  m->count = 0;
  m->changed = m->emptied = m->unsound = 0;
  memset(m->marks, 0, sizeof m->marks);
  uint32_t dir = m->flex ? xb_get_le32(m->header + FPT_DIR) : 0;
  if (!dir) return 1;
  unsigned char page[FPT_ITEM_HEAD + FPT_PAYLOAD];
  if (!xb_file_read_at(m->f, dir, page, sizeof page, err)) return 0;
  uint32_t n = ((uint32_t)xb_get_le16(page + FPT_ITEM_HEAD) - 3) >> 2;
  if (xb_get_be32(page) != FPT_PAGE || xb_get_be32(page + 4) < FPT_PAYLOAD || n > FPT_ITEMS) {
    *err = XB_FERR_FAILURE;
    return 0;
  }
  for (uint32_t i = 0; i < n; ++i) { /* an area that is not one, or overlaps one (a damaged list), is left out */
    const unsigned char *p = page + FPT_ITEM_HEAD + 2 + 8 * i;
    area a = {xb_get_le32(p) / m->bs, xb_get_le32(p + 4) / m->bs};
    int sound = a.size && a.offset >= first_block(m) && a.offset < m->next && a.size <= m->next - a.offset;
    for (uint32_t j = 0; sound && j < m->count; ++j)
      sound = a.offset >= m->items[j].offset + m->items[j].size || m->items[j].offset >= a.offset + a.size;
    if (sound) m->items[m->count++] = a;
    else m->unsound = 1;
  }
  sort_items(m);
  return 1;
}

static int fpt_open(const char *path, int readonly, int exclusive, xb_memo **out, int32_t *err) {
  xb_memo *m = calloc(1, sizeof *m);
  if (!m) xb_gc_fatal("out of memory");
  if (!xb_shared_open(path, readonly, exclusive, 0, &m->s, err)) {
    free(m);
    return 0;
  }
  m->f = xb_shared_handle(m->s);
  m->exclusive = exclusive;
  int ok = xb_shared_lock(m->s, FPT_LOCK, 1, XB_LOCK_READ, 1, err); /* a header another program is not writing */
  if (ok) {
    ok = read_header(m, err);
    if (ok) {
      m->flex = memcmp(m->header + FPT_FLEX, flex_mark, sizeof flex_mark) == 0 &&
                memcmp(m->header + FPT_SIGNATURE, six_mark, sizeof six_mark) != 0; /* another kind of list there */
      m->bs = xb_get_be32(m->header + 4);
      if (m->bs > UINT16_MAX + 1u && (m->bs & UINT16_MAX)) m->bs &= UINT16_MAX; /* 16 bits a writer put in 32 */
      if (m->flex && !m->bs) m->bs = xb_get_le16(m->header + FPT_FLEX_BLOCK);
      if (!m->bs) {
        *err = XB_FERR_FAILURE;
        ok = 0;
      }
      ok = ok && load(m, err);
    }
    int32_t ignored;
    xb_shared_unlock(m->s, FPT_LOCK, 1, &ignored);
  }
  if (!ok) {
    int32_t ignored;
    xb_shared_close(m->s, &ignored);
    free(m);
    return 0;
  }
  *out = m;
  return 1;
}

static int fpt_close(xb_memo *m, int32_t *err) {
  int ok = xb_shared_close(m->s, err);
  free(m);
  return ok;
}

static uint32_t fpt_block_size(const xb_memo *m) { return m->bs; }

static xb_file fpt_handle(const xb_memo *m) { return m->f; }

int xb_fpt_head(xb_memo *m, uint32_t block, uint32_t *type, uint32_t *len, int32_t *err) {
  unsigned char head[FPT_ITEM_HEAD];
  int64_t end = xb_platform_file_seek(m->f, 0, FS_END, err);
  if (end < 0 || !xb_file_read_at(m->f, pos_of(m, block), head, sizeof head, err)) return 0;
  *type = xb_get_be32(head);
  *len = xb_get_be32(head + 4);
  /* in the header, a free area, a list's page, or a length past the file: damaged */
  if (block < first_block(m) || !xb_flex_is_value(*type) || (int64_t)*len > end - pos_of(m, block) - FPT_ITEM_HEAD) {
    *err = XB_FERR_FAILURE;
    return 0;
  }
  return 1;
}

int xb_fpt_payload(xb_memo *m, uint32_t block, uint32_t *type, unsigned char **p, size_t *len, int32_t *err) {
  uint32_t n;
  *p = NULL;
  if (!xb_fpt_head(m, block, type, &n, err)) return 0;
  *p = malloc(n ? n : 1);
  if (!*p) xb_gc_fatal("out of memory");
  *len = n;
  if (xb_file_read_at(m->f, pos_of(m, block) + FPT_ITEM_HEAD, *p, n, err)) return 1;
  free(*p);
  *p = NULL;
  return 0;
}

static int fpt_read(xb_ctx *ctx, xb_memo *m, const xb_memo_ref *ref, xb_item *r, int32_t *err) {
  uint32_t block = ref->block;
  if (!block) {
    xb_set_str(r, xb_str_empty());
    return 1;
  }
  uint32_t type;
  unsigned char *p;
  size_t len;
  if (!xb_fpt_payload(m, block, &type, &p, &len, err)) return 0;
  int ok = xb_flex_decode(ctx, type, p, len, r);
  free(p);
  if (!ok) *err = XB_FERR_FAILURE; /* a value's bytes that are not one */
  return ok;
}

/* Joins free areas that touch and gives back to the end those that end there, until none does; then drops the
 * emptied places (their marks go with the others). */
static void coalesce(xb_memo *m) {
  for (int again = 1; again;) {
    again = 0;
    for (uint32_t i = 0; i < m->count && !again; ++i) {
      area *a = &m->items[i];
      if (!a->offset || !a->size) continue;
      if (a->offset + a->size == m->next) {
        m->next -= a->size;
        a->offset = a->size = 0;
        again = m->changed = 1;
        break;
      }
      for (uint32_t j = 0; j < m->count; ++j) /* the area right after it, wherever the list has it */
        if (j != i && m->items[j].offset == a->offset + a->size && m->items[j].size) {
          a->size += m->items[j].size;
          m->marks[i] = 1;
          m->items[j].offset = m->items[j].size = 0;
          again = m->changed = 1;
          break;
        }
    }
  }
  uint32_t kept = 0;
  for (uint32_t i = 0; i < m->count; ++i)
    if (m->items[i].offset && m->items[i].size) {
      m->items[kept] = m->items[i];
      m->marks[kept++] = m->marks[i];
    }
  for (uint32_t i = kept; i < m->count; ++i) m->marks[i] = 0;
  m->count = kept;
}

/* `k` blocks at `p` are free. */
static void release(xb_memo *m, uint32_t p, uint32_t k) {
  uint32_t touching = 0;
  for (uint32_t i = 0; i < m->count; ++i)
    touching += m->items[i].offset + m->items[i].size == p || m->items[i].offset == p + k;
  if (m->count && touching == m->count) m->emptied = 1;
  if (p + k == m->next) {
    m->next -= k;
    coalesce(m);
    return;
  }
  m->changed = 1;
  uint32_t i = 0;
  for (; i < m->count; ++i) {
    area *a = &m->items[i];
    if (a->offset + a->size == p) {
      a->size += k;
      break;
    }
    if (a->offset == p + k) {
      a->offset = p;
      a->size += k;
      break;
    }
  }
  if (i < m->count) {
    m->marks[i] = 1;
  } else if (m->count <= FPT_ITEMS) { /* one past FPT_ITEMS: the smallest goes when the list is written */
    m->items[m->count] = (area){p, k};
    m->marks[m->count++] = 1;
  }
  coalesce(m);
  sort_items(m);
}

/* The first block of `n` free ones: the smallest free area they fit (exactly: the area goes, the later ones move
 * up and the marks stay where they are; else what is left must hold more than a free area's header, as Clipper
 * takes them, which only blocks below 9 bytes make a rule), else the end. */
static uint32_t take(xb_memo *m, uint32_t n) {
  for (uint32_t i = 0; i < m->count; ++i) {
    area *a = &m->items[i];
    if (a->size < n || (a->size != n && (uint64_t)(a->size - n) * m->bs <= FPT_ITEM_HEAD)) continue;
    uint32_t at = a->offset;
    m->changed = 1;
    if (m->count == 1) m->emptied = 1;
    if (a->size == n) {
      memmove(&m->items[i], &m->items[i + 1], (m->count - i - 1) * sizeof *m->items);
      m->marks[--m->count] = 0;
    } else {
      a->offset += n;
      a->size -= n;
      m->marks[i] = 1;
      sort_items(m);
    }
    return at;
  }
  uint32_t at = m->next;
  m->next += n;
  return at;
}

/* Writes one of the list's pages: the areas by offset, or `reversed` by size (as the list is kept) with each area's
 * length before its offset (and 16 bits of its block count there, as the reference keeps them). A `fresh` page is
 * written whole, its unused bytes FPT_UNUSED; then only its head and items, the bytes after them left as they were,
 * as Clipper writes it. */
static int write_page(xb_memo *m, uint32_t pos, int reversed, int fresh, int32_t *err) {
  unsigned char page[FPT_ITEM_HEAD + FPT_PAYLOAD];
  memset(page, FPT_UNUSED, sizeof page);
  xb_put_be32(page, FPT_PAGE);
  xb_put_be32(page + 4, FPT_PAYLOAD);
  uint32_t n = m->count < FPT_ITEMS ? m->count : FPT_ITEMS, first = m->count - n; /* the smallest goes past them */
  area listed[FPT_ITEMS];
  memcpy(listed, &m->items[first], n * sizeof *listed);
  for (uint32_t i = 1; !reversed && i < n; ++i) { /* by offset */
    area a = listed[i];
    uint32_t j = i;
    for (; j > 0 && listed[j - 1].offset > a.offset; --j) listed[j] = listed[j - 1];
    listed[j] = a;
  }
  xb_put_le16(page + FPT_ITEM_HEAD, (uint16_t)(n << 2 | 3));
  for (uint32_t i = 0; i < n; ++i) {
    const area *a = &listed[i];
    unsigned char *p = page + FPT_ITEM_HEAD + 2 + 8 * i;
    uint32_t offset = a->offset * m->bs, size = (reversed ? (uint16_t)a->size : a->size) * m->bs;
    xb_put_le32(p, reversed ? size : offset);
    xb_put_le32(p + 4, reversed ? offset : size);
  }
  return xb_platform_file_write_at(m->f, pos, page, fresh ? sizeof page : FPT_ITEM_HEAD + 2 + 8 * (size_t)n, err);
}

/* The bytes of the list's two pages. */
static uint64_t pages_bytes(const xb_memo *m) {
  return 2u * (uint64_t)blocks_for(m, FPT_ITEM_HEAD + FPT_PAYLOAD) * m->bs;
}

/* Whether `bytes` more at the end, and the list's two pages after them, stay within the byte offsets the list's
 * pages hold (FPT_MAX_POS). */
static int fits(const xb_memo *m, uint64_t bytes) {
  return (uint64_t)pos_of(m, m->next) + bytes + pages_bytes(m) <= FPT_MAX_POS;
}

/* Blocks for the list's two pages (their byte offsets). */
static void take_pages(xb_memo *m, uint32_t *dir, uint32_t *rev) {
  uint32_t pages = blocks_for(m, FPT_ITEM_HEAD + FPT_PAYLOAD);
  *dir = (uint32_t)pos_of(m, take(m, pages));
  *rev = (uint32_t)pos_of(m, take(m, pages));
}

/* The end of a write: the list's pages released or made and written, the changed free areas' headers, the header;
 * the file cut when it ends sooner than it did (`before`). */
static int finish(xb_memo *m, uint32_t before, int32_t *err) {
  unsigned char *h = m->header;
  if (!m->flex) { /* no list kept: what this write freed is lost (but at the file's end) */
    m->count = 0;
    m->changed = 0;
    memset(m->marks, 0, sizeof m->marks);
    xb_put_be32(h, m->next);
    return xb_platform_file_write_at(m->f, 0, h, FPT_HALF, err) &&
           (m->next == before || xb_platform_file_truncate(m->f, pos_of(m, m->next), err));
  }
  if (!m->exclusive && !(m->once && m->counted)) xb_put_le32(h + FPT_COUNTER, xb_get_le32(h + FPT_COUNTER) + 1);
  m->counted = 1;
  uint32_t dir = xb_get_le32(h + FPT_DIR), rev = xb_get_le32(h + FPT_REV);
  if (!m->count && dir) { /* the list emptied: the header tells of no pages, their blocks stay taken (Clipper's) */
    m->keptDir = dir;
    m->keptRev = rev;
    dir = rev = 0;
  }
  int fresh = m->count && !dir, whole = fresh || m->emptied;
  m->emptied = 0;
  if (fresh && m->keptDir) { /* the pages the list had before it emptied, while the file stays open */
    dir = m->keptDir;
    rev = m->keptRev;
  } else if (fresh) {
    take_pages(m, &dir, &rev);
  }
  if (fresh) m->keptDir = m->keptRev = 0;
  if (dir && m->changed && (!write_page(m, dir, 0, whole, err) || !write_page(m, rev, 1, whole, err))) return 0;
  xb_put_le32(h + FPT_REV, rev);
  xb_put_le32(h + FPT_DIR, dir);
  for (uint32_t i = 0; m->changed && i < m->count; ++i) {
    const area *a = &m->items[i];
    uint64_t bytes = (uint64_t)a->size * m->bs;
    if (!m->marks[i] || bytes < FPT_ITEM_HEAD) continue;
    unsigned char head[FPT_ITEM_HEAD];
    xb_put_be32(head, FPT_FREE);
    xb_put_be32(head + 4, (uint32_t)(bytes - FPT_ITEM_HEAD));
    if (!xb_platform_file_write_at(m->f, pos_of(m, a->offset), head, sizeof head, err)) return 0;
  }
  memset(m->marks, 0, sizeof m->marks);
  if (m->count > FPT_ITEMS) { /* the one past what a page holds is forgotten */
    memmove(&m->items[0], &m->items[1], FPT_ITEMS * sizeof *m->items);
    m->count = FPT_ITEMS;
  }
  m->changed = 0;
  xb_put_be32(h, m->next); /* the file ends where its blocks do: cut, or its last block filled with zeros */
  return header_io(m, 1, FPT_HEADER, m->rootChange, err) &&
         (m->next == before || xb_platform_file_truncate(m->f, pos_of(m, m->next), err));
}

/* A write: the memo at `old` replaced by one of `type` and `n` payload bytes (text of none: no memo), a record's
 * (FIELD), one by pointer (DIRECT), or the root's (ROOT; then `old` is the root's block). */
enum { FIELD, DIRECT, ROOT };
typedef struct change {
  uint32_t old, type;
  const void *p;
  size_t n;
  int how;
} change;

/* Whether the `k` blocks at `p` hold no free area and none of the list's pages, so that they may be freed: a memo a
 * stale pointer names (freed already, joined to the area before it), or that two records of a damaged table share,
 * is never freed twice. */
static int in_use(const xb_memo *m, uint32_t p, uint32_t k) {
  for (uint32_t i = 0; i < m->count; ++i)
    if (m->items[i].offset < p + k && p < m->items[i].offset + m->items[i].size) return 0;
  uint32_t pages[] = {xb_get_le32(m->header + FPT_DIR), xb_get_le32(m->header + FPT_REV), m->keptDir, m->keptRev};
  uint32_t span = blocks_for(m, FPT_ITEM_HEAD + FPT_PAYLOAD);
  for (size_t i = 0; i < sizeof pages / sizeof *pages; ++i) {
    uint32_t at = pages[i] / m->bs;
    if (pages[i] && at < p + k && p < at + span) return 0;
  }
  return 1;
}

/* A change with the file to itself (exclusive, or under its lock). */
static int write_memo(xb_memo *m, const change *c, uint32_t *block, int32_t *err) {
  uint32_t old = c->old;
  if (c->how == ROOT && !xb_fpt_root(m, &old, err)) return 0;
  uint32_t before = m->next, freed = 0;
  size_t n = c->n;
  if (old >= first_block(m) && old < m->next) { /* a memo elsewhere (a damaged record) is not freed */
    unsigned char head[FPT_ITEM_HEAD];
    if (!xb_file_read_at(m->f, pos_of(m, old), head, sizeof head, err)) return 0;
    uint32_t type = xb_get_be32(head), len = xb_get_be32(head + 4);
    uint32_t k = blocks_for(m, (uint64_t)len + FPT_ITEM_HEAD);
    /* zeros (a head no write makes: the bytes inside a memo, past one) are no memo either */
    if (xb_flex_is_value(type) && (type || len) && k <= m->next - old && in_use(m, old, k)) freed = k;
  }
  *block = 0;
  int memo = n || c->type != XB_FLEX_TEXT;
  if (memo) {
    uint64_t bytes = (uint64_t)n + FPT_ITEM_HEAD;
    uint32_t count = blocks_for(m, bytes);
    if (bytes > UINT32_MAX || count > UINT32_MAX - m->next || (m->flex && !fits(m, (uint64_t)count * m->bs))) {
      *err = XB_FERR_DISK_FULL; /* past what the format addresses */
      return 0;
    }
    uint32_t at = take(m, count);
    unsigned char head[FPT_ITEM_HEAD];
    xb_put_be32(head, c->type);
    xb_put_be32(head + 4, (uint32_t)n);
    int64_t pos = pos_of(m, at);
    unsigned char joined[FPT_JOINED]; /* a short memo's head and payload: one write */
    int one = n <= sizeof joined - FPT_ITEM_HEAD;
    if (one) {
      memcpy(joined, head, FPT_ITEM_HEAD);
      if (n) memcpy(joined + FPT_ITEM_HEAD, c->p, n);
    }
    if (one ? !xb_platform_file_write_at(m->f, pos, joined, FPT_ITEM_HEAD + n, err)
            : !xb_platform_file_write_at(m->f, pos, head, sizeof head, err) ||
                  !xb_platform_file_write_at(m->f, pos + FPT_ITEM_HEAD, c->p, n, err))
      return 0;
    *block = at;
  }
  if (c->how == ROOT) xb_put_le32(m->header + FPT_ROOT, *block); /* written with the header */
  if (freed) { /* after the new memo took its blocks and was written, as Clipper's does */
    if (memo && !finish(m, before, err)) return 0;
    before = m->next;
    if (m->flex && old + freed != m->next && !xb_get_le32(m->header + FPT_DIR) && !m->keptDir) {
      if (!fits(m, 0)) {
        *err = XB_FERR_DISK_FULL;
        return 0;
      }
      take_pages(m, &m->keptDir, &m->keptRev); /* the pages the list will need: not from the blocks freed now */
    }
    release(m, old, freed);
  }
  return finish(m, before, err);
}

/* A change, exclusive, or shared under the lock of byte FPT_LOCK from the header and list as other programs left
 * them; what failed leaves the file's state in memory again. */
static int apply(xb_memo *m, const change *c, uint32_t *block, int32_t *err) {
  *block = 0;
  if (!c->old && c->how != ROOT && c->type == XB_FLEX_TEXT && !c->n) return 1; /* none for none: nothing changes */
  m->once = c->how != FIELD; /* the shared counter goes up once (a record's write: once a list written) */
  m->counted = 0;
  m->rootChange = c->how == ROOT;
  if (m->exclusive) {
    if (write_memo(m, c, block, err)) return 1;
    int32_t ignored;
    load(m, &ignored);
    return 0;
  }
  if (!xb_shared_lock(m->s, FPT_LOCK, 1, XB_LOCK_WRITE, 1, err)) return 0;
  int ok = load(m, err) && write_memo(m, c, block, err);
  int32_t unlockErr = 0;
  if (!xb_shared_unlock(m->s, FPT_LOCK, 1, &unlockErr) && ok) {
    *err = unlockErr;
    ok = 0;
  }
  return ok;
}

static int fpt_write(xb_memo *m, const xb_memo_ref *old, const char *p, size_t n, xb_memo_ref *ref, int32_t *err) {
  change c = {old->block, XB_FLEX_TEXT, p, n, FIELD};
  *ref = (xb_memo_ref){0, 0, 0};
  return apply(m, &c, &ref->block, err);
}

/* A value of another type than a string (rdd/flex.h): only a file with the FlexFile mark holds one. */
static int fpt_write_value(xb_memo *m, const xb_memo_ref *old, const xb_item *v, xb_memo_ref *ref, int *refused,
                           int32_t *err) {
  uint32_t type;
  unsigned char *bytes;
  size_t n;
  *ref = (xb_memo_ref){0, 0, 0};
  *refused = !m->flex || !xb_flex_encode(v, xb_fpt_room(m), &type, &bytes, &n);
  if (*refused) return 1;
  change c = {old->block, type, bytes, n, FIELD};
  int ok = apply(m, &c, &ref->block, err);
  free(bytes);
  return ok;
}

int xb_fpt_put(xb_memo *m, uint32_t old, uint32_t type, const unsigned char *p, size_t n, uint32_t *block,
               int32_t *err) {
  change c = {old, type, p, n, DIRECT};
  return apply(m, &c, block, err);
}

int xb_fpt_flex(const xb_memo *m) { return m->flex; }

int xb_memo_typed(const xb_memo_format *mf, const xb_memo *m) { return mf->infoType == DB_MEMO_FPT && xb_fpt_flex(m); }

uint64_t xb_fpt_room(const xb_memo *m) {
  uint64_t used = (uint64_t)pos_of(m, m->next) + FPT_ITEM_HEAD + pages_bytes(m);
  return used < FPT_MAX_POS ? FPT_MAX_POS - used : 0;
}

int xb_fpt_root(xb_memo *m, uint32_t *block, int32_t *err) {
  unsigned char bytes[FPT_ROOT_LEN];
  if (m->exclusive) memcpy(bytes, m->header + FPT_ROOT, FPT_ROOT_LEN);
  else if (!xb_file_read_at(m->f, FPT_ROOT, bytes, FPT_ROOT_LEN, err)) return 0;
  *block = xb_get_le32(bytes);
  return 1;
}

int xb_fpt_put_root(xb_memo *m, uint32_t type, const unsigned char *p, size_t n, uint32_t *block, int32_t *err) {
  change c = {0, type, p, n, ROOT};
  return apply(m, &c, block, err);
}

int xb_fpt_lock_root(xb_memo *m, int on, int32_t *err) {
  if (m->exclusive || on == m->rootLocked) return 1;
  if (on ? !xb_shared_lock(m->s, FPT_ROOT, FPT_ROOT_LEN, XB_LOCK_WRITE, 0, err)
         : !xb_shared_unlock(m->s, FPT_ROOT, FPT_ROOT_LEN, err))
    return 0;
  m->rootLocked = on;
  return 1;
}

int xb_fpt_root_held(const xb_memo *m) { return m->exclusive || m->rootLocked; }

int xb_fpt_sound(xb_memo *m, int repair, int *sound, int32_t *err) {
  int ok = m->exclusive || xb_shared_lock(m->s, FPT_LOCK, 1, repair ? XB_LOCK_WRITE : XB_LOCK_READ, 1, err);
  if (!ok) return 0;
  ok = load(m, err);
  *sound = ok && !m->unsound;
  if (ok && repair && m->unsound) { /* the list of the areas kept, written whole */
    m->changed = m->emptied = 1;
    m->once = m->counted = m->rootChange = 0;
    ok = finish(m, m->next, err);
  }
  int32_t unlockErr = 0;
  if (!m->exclusive && !xb_shared_unlock(m->s, FPT_LOCK, 1, &unlockErr) && ok) {
    *err = unlockErr;
    ok = 0;
  }
  return ok;
}

/* ZAP makes the file a FlexFile one, as Clipper's does. */
static int fpt_zap(xb_memo *m, int32_t *err) {
  if (!write_new(m->f, m->bs, 1, err)) return 0;
  m->flex = 1;
  m->keptDir = m->keptRev = 0;
  return load(m, err);
}

/* The header's first free block on disk (PACK keeps it past every copy, so that a failure loses nothing). */
static int write_next(xb_memo *m, int32_t *err) {
  xb_put_be32(m->header, m->next);
  return xb_platform_file_write_at(m->f, 0, m->header, 4, err);
}

/* PACK: the copies go after the last block, each at the next block from the first one, as the reference packs them:
 * a memo's type, length and bytes, no 0xAF, so the blocks between are not filled. The old free list is dropped from
 * the start: a failure leaves its areas unused, never given to a new memo over a copy. */
static int fpt_pack_begin(xb_memo *m, uint32_t *from, int32_t *err) {
  int64_t end = xb_platform_file_seek(m->f, 0, FS_END, err);
  if (end < 0) return 0;
  if (end > pos_of(m, m->next)) m->next = blocks_for(m, (uint64_t)end); /* past anything already there */
  *from = m->next;
  m->count = 0;
  m->changed = 0;
  m->keptDir = m->keptRev = 0;
  if (m->flex) {
    xb_put_le32(m->header + FPT_REV, 0);
    xb_put_le32(m->header + FPT_DIR, 0);
    if (!xb_platform_file_write_at(m->f, FPT_REV, m->header + FPT_REV, 8, err)) return 0;
  }
  return write_next(m, err);
}

static int fpt_pack_copy(xb_memo *m, const xb_memo_ref *ref, uint32_t *copy, int32_t *err) {
  uint32_t block = ref->block;
  unsigned char head[FPT_ITEM_HEAD];
  if (!xb_file_read_at(m->f, pos_of(m, block), head, sizeof head, err)) return 0;
  uint64_t bytes = (uint64_t)xb_get_be32(head + 4) + FPT_ITEM_HEAD;
  int64_t end = xb_platform_file_seek(m->f, 0, FS_END, err);
  if (end < 0) return 0;
  uint32_t at = blocks_for(m, (uint64_t)(end > pos_of(m, m->next) ? end : pos_of(m, m->next)));
  if (!xb_file_copy_within(m->f, pos_of(m, block), pos_of(m, at), (int64_t)bytes, err)) return 0;
  m->next = blocks_for(m, (uint64_t)pos_of(m, at) + bytes);
  *copy = at;
  return write_next(m, err);
}

static int fpt_pack_move(xb_memo *m, uint32_t from, uint32_t *shift, int32_t *err) {
  return xb_file_move_tail(m->f, m->bs, first_block(m), from, shift, err);
}

/* A fresh header, its first free block after the copies; the file cut after them. */
static int fpt_pack_end(xb_memo *m, uint32_t from, uint32_t shift, int32_t *err) {
  int64_t end = xb_platform_file_seek(m->f, 0, FS_END, err);
  if (end < 0) return 0;
  uint32_t first = first_block(m);
  int64_t len = end > pos_of(m, from) ? end - pos_of(m, from) : 0;
  unsigned char h[FPT_HEADER];
  int64_t fresh = new_header(m->bs, m->flex, h); /* no memo kept: a new file's length */
  int64_t size = !shift ? end : len ? pos_of(m, first) + len : fresh;
  m->next = blocks_for(m, (uint64_t)size);
  xb_put_be32(h, m->next);
  memcpy(m->header, h, FPT_HEADER);
  m->count = 0;
  return xb_platform_file_write_at(m->f, 0, h, header_len(m->flex), err) &&
         xb_platform_file_truncate(m->f, size, err);
}

static int fpt_sync(xb_memo *m, int32_t *err) { return xb_platform_file_sync(m->f, err); }

/* FPT's operations, which DBV files share. */
#define FPT_OPERATIONS \
  .create = fpt_create, \
  .open = fpt_open, \
  .close = fpt_close, \
  .block_size = fpt_block_size, \
  .handle = fpt_handle, \
  .sync = fpt_sync, \
  .read = fpt_read, \
  .write = fpt_write, \
  .write_value = fpt_write_value, \
  .zap = fpt_zap, \
  .pack_begin = fpt_pack_begin, \
  .pack_copy = fpt_pack_copy, \
  .pack_move = fpt_pack_move, \
  .pack_end = fpt_pack_end,

const xb_memo_format xb_memo_fpt = {
    .ext = ".fpt",
    .version = 0xF5,
    .infoType = DB_MEMO_FPT,
    .infoVersion = DB_MEMOVER_FLEX,
    FPT_OPERATIONS
};

const xb_memo_format xb_memo_dbv = {
    .ext = ".dbv",
    .version = XB_MEMO_DBT_VERSION,
    .infoType = DB_MEMO_FPT,
    .infoVersion = DB_MEMOVER_FLEX,
    FPT_OPERATIONS
};

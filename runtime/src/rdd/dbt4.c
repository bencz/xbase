/* dBASE IV's DBT memo files, as Clipper 5.3's DBFMDX writes them (rdd/memo.h; dBASE III's are rdd/dbt.c). Every
 * binary field is little-endian (core/bytes.h):
 *
 *   the header, 24 bytes in a new file: 0-3 the first block of the chain of free runs, 8-15 the table's name (NUL
 *     padded), 18 and 19 1, 20-21 the block size (512); block 1 starts at the block size whatever the header's length;
 *   each memo from the start of a block: FF FF 08 00, its length with these 8 bytes (4 bytes), its text; the file ends
 *     after the last memo's text;
 *   a free run starts with the next run's block (4 bytes) and its size in bytes (4 bytes); the chain ends at a block
 *     past the end of the file, where the next memo goes.
 *
 * Clipper's DBFMDX never takes a run again: a memo that grows past its blocks goes where the chain ends and its old run
 * joins the chain's head; one that fits its blocks is written over them; an empty value leaves the old memo in the
 * file. xbase writes the same in a file open exclusively. Shared, a value always goes where the chain ends, never over
 * a memo another program, thread or area may be reading (Clipper writes over one that fits), and the old memo stays as
 * it is; under the lock of the file's byte XB_DBASE_LOCK, the chain read again (walked only when its head or the
 * file's size changed since this program last wrote). A chain that does not end (a
 * loop, a run that is a memo) or that ends far past the file's end ends at the end of the file. PACK moves the memos
 * kept to block 1 (Clipper's leaves the file as it is). */
#include "rdd/memo.h"

#include "rdd/rdd.h"

#include "core/bytes.h"
#include "core/file.h"
#include "core/shared_file.h"

#include "dbinfo.ch"

#include <stdlib.h>
#include <string.h>

#define DBT4_BLOCK 512           /* the block size of a new file */
#define DBT4_MARK 0x0008FFFFu    /* FF FF 08 00, a memo's first bytes */
#define DBT4_HEAD 8              /* the mark and the length before a memo's text */
#define DBT4_HEADER 24           /* the header of a new file */
#define DBT4_NAME 8              /* the table's name: 8 bytes from here */
#define DBT4_VERSION 18          /* two bytes of 1 */
#define DBT4_BLOCK_SIZE 20       /* the block size (2 bytes) */
#define DBT4_RUN 8               /* a free run's head: the next run's block and its size in bytes */
#define DBT4_LINK 4              /* a block number in the header or a run */

struct xb_memo {
  xb_shared *s;
  xb_file f;         /* s's handle */
  uint32_t size;     /* block size */
  uint32_t next;     /* the block the chain of free runs ends at: where the next memo goes */
  int64_t link;      /* where the chain's last link is: 0, the header, or a run's first byte */
  uint32_t seenHead; /* shared: the chain's head and the file's size when `next` and `link` were found: the chain is */
  int64_t seenEnd;   /* walked again only when another program changed them (seenEnd -1: never) */
};

static int64_t block_pos(const xb_memo *m, uint32_t block) { return (int64_t)block * m->size; }

/* The blocks of a file `end` bytes long (a part of one counting whole), at least 1: block 0 is the header. */
static uint32_t end_block(const xb_memo *m, int64_t end) {
  uint64_t used = ((uint64_t)end + m->size - 1) / m->size;
  return used > UINT32_MAX ? UINT32_MAX : used ? (uint32_t)used : 1;
}

/* Where the chain of free runs ends, and its last link (see the top of the file). */
static int read_chain(xb_memo *m, int32_t *err) {
  unsigned char word[DBT4_RUN];
  int64_t end = xb_platform_file_seek(m->f, 0, FS_END, err);
  if (end < 0 || !xb_file_read_at(m->f, 0, word, DBT4_LINK, err)) return 0;
  uint32_t b = xb_get_le32(word);
  if (b == m->seenHead && end == m->seenEnd) return 1;
  m->seenHead = b;
  m->seenEnd = end;
  int64_t link = 0;
  for (uint64_t steps = 0; b && block_pos(m, b) < end; ++steps) {
    int64_t got =
        steps > (uint64_t)end / m->size ? 0 : xb_file_read_up_to_at(m->f, block_pos(m, b), word, sizeof word, err);
    if (got < 0) return 0;
    if (got < (int64_t)sizeof word || xb_get_le32(word) == DBT4_MARK) {
      b = 0; /* a loop, or a run that is a memo */
      break;
    }
    link = block_pos(m, b);
    b = xb_get_le32(word);
  }
  if (b > end_block(m, end)) b = end_block(m, end); /* never far past the end (a broken header) */
  m->next = b ? b : end_block(m, end);
  m->link = b ? link : 0;
  return 1;
}

/* The chain's last link names where the next memo goes. */
static int write_next(xb_memo *m, int32_t *err) {
  unsigned char word[DBT4_LINK];
  xb_put_le32(word, m->next);
  return xb_platform_file_write_at(m->f, m->link, word, sizeof word, err);
}

static int dbt4_create(const char *path, uint32_t blockSize, int32_t *err) {
  XB_UNUSED(blockSize); /* DBT4_BLOCK, as Clipper's DBFMDX makes them */
  unsigned char header[DBT4_HEADER] = {0};
  xb_put_le32(header, 1);
  char name[DBT4_NAME + 1];
  xb_file_stem(path, name, DBT4_NAME);
  memcpy(header + DBT4_NAME, name, strlen(name));
  header[DBT4_VERSION] = header[DBT4_VERSION + 1] = 1;
  xb_put_le16(header + DBT4_BLOCK_SIZE, DBT4_BLOCK);
  xb_shared *s;
  if (!xb_shared_open(path, 0, 1, XB_SHARED_MAKE, &s, err)) return 0;
  int ok = xb_platform_file_write_at(xb_shared_handle(s), 0, header, sizeof header, err);
  int32_t closeErr = 0;
  if (!xb_shared_close(s, &closeErr) && ok) {
    *err = closeErr;
    ok = 0;
  }
  return ok;
}

static int dbt4_open(const char *path, int readonly, int exclusive, xb_memo **out, int32_t *err) {
  xb_memo *m = calloc(1, sizeof *m);
  if (!m) xb_gc_fatal("out of memory");
  m->seenEnd = -1;
  if (xb_shared_open(path, readonly, exclusive, 0, &m->s, err)) {
    m->f = xb_shared_handle(m->s);
    unsigned char size[2];
    int ok = xb_file_read_at(m->f, DBT4_BLOCK_SIZE, size, sizeof size, err);
    m->size = ok && xb_get_le16(size) ? xb_get_le16(size) : DBT4_BLOCK;
    if (ok && m->size <= DBT4_HEAD) {
      *err = XB_FERR_FAILURE;
      ok = 0;
    }
    if (ok && read_chain(m, err)) {
      *out = m;
      return 1;
    }
    int32_t ignored;
    xb_shared_close(m->s, &ignored);
  }
  free(m);
  return 0;
}

static int dbt4_close(xb_memo *m, int32_t *err) {
  int ok = xb_shared_close(m->s, err);
  free(m);
  return ok;
}

static uint32_t dbt4_block_size(const xb_memo *m) { return m->size; }

static xb_file dbt4_handle(const xb_memo *m) { return m->f; }

static int dbt4_sync(xb_memo *m, int32_t *err) { return xb_platform_file_sync(m->f, err); }

/* The length of the text of the memo at `block` from its head; -1 when the block holds no memo's head. */
static int read_length(xb_memo *m, uint32_t block, int64_t *len, int32_t *err) {
  unsigned char head[DBT4_HEAD];
  int64_t got = xb_file_read_up_to_at(m->f, block_pos(m, block), head, sizeof head, err);
  if (got < 0) return 0;
  *len = got == (int64_t)sizeof head && xb_get_le32(head) == DBT4_MARK ? (int64_t)xb_get_le32(head + 4) - DBT4_HEAD
                                                                        : -1;
  if (*len < -1) *len = 0;
  return 1;
}

/* The text of the memo at `block` in `*text` (malloc'd: not the collector's, so that no collection can move or free it
 * while files are read and written); a block that holds no memo's head, or a length past the file, is a read error. */
static int read_text(xb_memo *m, uint32_t block, char **text, size_t *len, int32_t *err) {
  *text = NULL;
  *len = 0;
  if (block == 0) return 1;
  int64_t length;
  if (!read_length(m, block, &length, err)) return 0;
  int64_t end = xb_platform_file_seek(m->f, 0, FS_END, err);
  if (end < 0) return 0;
  if (length < 0 || length > end - block_pos(m, block) - DBT4_HEAD) {
    *err = XB_FERR_FAILURE;
    return 0;
  }
  *text = (uint64_t)length <= SIZE_MAX - 1 ? malloc((size_t)length + 1) : NULL;
  if (!*text) xb_gc_fatal("out of memory");
  if (!xb_file_read_at(m->f, block_pos(m, block) + DBT4_HEAD, *text, (size_t)length, err)) {
    free(*text);
    *text = NULL;
    return 0;
  }
  *len = (size_t)length;
  return 1;
}

static int dbt4_read(xb_ctx *ctx, xb_memo *m, const xb_memo_ref *ref, xb_item *r, int32_t *err) {
  XB_UNUSED(ctx);
  char *text;
  size_t len;
  if (!read_text(m, ref->block, &text, &len, err)) return 0;
  xb_set_str(r, xb_str_new(text ? text : "", len));
  free(text);
  return 1;
}

/* Writes a memo at `block`: its head and its text. */
static int put(xb_memo *m, uint32_t block, const char *p, size_t n, int32_t *err) {
  unsigned char head[DBT4_HEAD];
  xb_put_le32(head, DBT4_MARK);
  xb_put_le32(head + 4, (uint32_t)(n + DBT4_HEAD));
  return xb_platform_file_write_at(m->f, block_pos(m, block), head, sizeof head, err) &&
         xb_platform_file_write_at(m->f, block_pos(m, block) + DBT4_HEAD, p, n, err);
}

/* The blocks a memo of `n` bytes takes with its head. */
static uint64_t blocks_for(const xb_memo *m, size_t n) { return ((uint64_t)n + DBT4_HEAD + m->size - 1) / m->size; }

/* A new memo where the chain ends, zeros between the file's end and its block. */
static int append(xb_memo *m, const char *p, size_t n, uint32_t *block, int32_t *err) {
  uint64_t blocks = n > UINT32_MAX - DBT4_HEAD ? UINT32_MAX : blocks_for(m, n); /* its length fits its head */
  if (blocks > UINT32_MAX - m->next) {
    *err = XB_FERR_FAILURE;
    return 0;
  }
  int64_t at = block_pos(m, m->next), end = xb_platform_file_seek(m->f, 0, FS_END, err);
  if (end < 0) return 0;
  static const unsigned char zeros[DBT4_BLOCK] = {0};
  for (; end < at; end += DBT4_BLOCK)
    if (!xb_platform_file_write_at(m->f, end, zeros, (size_t)(at - end < DBT4_BLOCK ? at - end : DBT4_BLOCK), err))
      return 0;
  if (!put(m, m->next, p, n, err)) return 0;
  *block = m->next;
  m->next += (uint32_t)blocks;
  return write_next(m, err);
}

/* Over the old memo when it fits its blocks, else where the chain ends, the old memo's run then at the chain's head. */
static int write_memo(xb_memo *m, uint32_t old, const char *p, size_t n, uint32_t *block, int32_t *err) {
  int64_t length = -1, end = 0;
  if (old && (!read_length(m, old, &length, err) || (end = xb_platform_file_seek(m->f, 0, FS_END, err)) < 0)) return 0;
  if (length > end - block_pos(m, old) - DBT4_HEAD) length = -1; /* past the file: no memo (a damaged length) */
  uint64_t room = length >= 0 ? ((uint64_t)length + DBT4_HEAD + m->size - 1) / m->size : 0;
  if (room && blocks_for(m, n) <= room) {
    *block = old;
    return put(m, old, p, n, err);
  }
  if (!append(m, p, n, block, err)) return 0;
  if (!room) return 1; /* no memo there to free (none, or not a memo's head: a damaged record) */
  unsigned char head[DBT4_RUN];
  if (!xb_file_read_at(m->f, 0, head, DBT4_LINK, err)) return 0;
  xb_put_le32(head + DBT4_LINK, room * m->size > UINT32_MAX ? UINT32_MAX : (uint32_t)(room * m->size));
  if (!xb_platform_file_write_at(m->f, block_pos(m, old), head, sizeof head, err)) return 0;
  if (!m->link) m->link = block_pos(m, old); /* the chain ended at the header: it ends at the run now */
  xb_put_le32(head, old);
  return xb_platform_file_write_at(m->f, 0, head, DBT4_LINK, err);
}

static int dbt4_write(xb_memo *m, const xb_memo_ref *old, const char *p, size_t n, xb_memo_ref *ref, int32_t *err) {
  *ref = (xb_memo_ref){0, 0, 0};
  if (!n) return 1;
  if (xb_shared_exclusive(m->s)) return write_memo(m, old->block, p, n, &ref->block, err);
  if (!xb_shared_lock(m->s, XB_DBASE_LOCK, 1, XB_LOCK_WRITE, 1, err)) return 0;
  int ok = read_chain(m, err) && append(m, p, n, &ref->block, err); /* another program may have added memos */
  if (ok) { /* the chain as this write left it */
    unsigned char word[DBT4_LINK];
    int64_t end = xb_platform_file_seek(m->f, 0, FS_END, err);
    ok = end >= 0 && xb_file_read_at(m->f, 0, word, sizeof word, err);
    m->seenHead = xb_get_le32(word);
    m->seenEnd = ok ? end : -1;
  }
  int32_t unlockErr = 0;
  if (!xb_shared_unlock(m->s, XB_DBASE_LOCK, 1, &unlockErr) && ok) {
    *err = unlockErr;
    ok = 0;
  }
  return ok;
}

/* No memo: the 24 bytes of a new file's header, the next memo at block 1. */
static int dbt4_zap(xb_memo *m, int32_t *err) {
  m->next = 1;
  m->link = 0;
  m->seenEnd = -1;
  return xb_platform_file_truncate(m->f, DBT4_HEADER, err) && write_next(m, err);
}

/* PACK (rdd/memo.h): the copies go where the chain ends, the chain and the older memos dropped. */
static int dbt4_pack_begin(xb_memo *m, uint32_t *from, int32_t *err) {
  XB_UNUSED(err);
  m->link = 0;
  m->seenEnd = -1;
  *from = m->next;
  return 1;
}

static int dbt4_pack_copy(xb_memo *m, const xb_memo_ref *ref, uint32_t *copy, int32_t *err) {
  char *text;
  size_t len;
  *copy = 0;
  if (!read_text(m, ref->block, &text, &len, err)) return 0;
  int ok = !len || append(m, text, len, copy, err);
  free(text);
  return ok;
}

static int dbt4_pack_move(xb_memo *m, uint32_t from, uint32_t *shift, int32_t *err) {
  return xb_file_move_tail(m->f, m->size, 1, from, shift, err);
}

static int dbt4_pack_end(xb_memo *m, uint32_t from, uint32_t shift, int32_t *err) {
  if (!shift) return 1;
  int64_t end = xb_platform_file_seek(m->f, 0, FS_END, err);
  if (end < 0) return 0;
  int64_t len = end > block_pos(m, from) ? end - block_pos(m, from) : 0;
  m->next -= shift;
  return xb_platform_file_truncate(m->f, (int64_t)m->size + len, err) && write_next(m, err);
}

const xb_memo_format xb_memo_dbt4 = {
    .ext = ".dbt",
    .newBlock = DBT4_BLOCK,
    .version = 0x8B,
    .infoType = DB_MEMO_DBT,
    .infoVersion = DB_MEMOVER_STD,
    .create = dbt4_create,
    .open = dbt4_open,
    .close = dbt4_close,
    .block_size = dbt4_block_size,
    .handle = dbt4_handle,
    .sync = dbt4_sync,
    .read = dbt4_read,
    .write = dbt4_write,
    .zap = dbt4_zap,
    .pack_begin = dbt4_pack_begin,
    .pack_copy = dbt4_pack_copy,
    .pack_move = dbt4_pack_move,
    .pack_end = dbt4_pack_end,
};

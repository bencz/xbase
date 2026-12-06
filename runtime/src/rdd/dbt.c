/* DBT memo files (rdd/memo.h). Every binary field is little-endian (core/bytes.h):
 *
 *   block 0, the header: 0-3 the block after the last memo written (with room for two end marks); the rest of its
 *     512 bytes zero;
 *   each memo from the start of a block: its text, then one 0x1A.
 *
 * As Clipper 5.3's DBFNTX and DBFNDX write them until a block can be taken again (exclusive): a new file is the header
 * and an empty block; a new value is written over the memo it replaces when its text and two end marks take no more
 * blocks than the old text does; else it goes in the block after the one the file ends in (a file that ends at a
 * block's end leaves that block empty), and the header names the block after its text and two end marks. Where Clipper
 * never takes a block again, a file open exclusively keeps a list of the runs of blocks its memos left (sorted,
 * neighbors joined: the blocks past a value written over a longer one, the blocks of a memo that moved or was emptied),
 * and a value that does not fit its old memo goes in the first run that holds it before it goes past the file's end;
 * PACK moves the memos kept to the start of the file. So memos changed again and again keep the file near the size of
 * what they hold, and every memo still starts a block and ends at its end mark, as Clipper reads them. In a file open
 * shared a value always goes past the file's end, never over a memo another program, thread or area may be reading
 * (Clipper writes over one that fits), no run is kept, and a change is made under the memo file's lock (XB_DB_LOCK). A
 * memo is never written below the file's end but in the old memo's place or in a run, whatever the header says. */
#include "rdd/memo.h"

#include "rdd/rdd.h"

#include "core/bytes.h"
#include "core/file.h"
#include "core/shared_file.h"

#include <stdlib.h>
#include <string.h>

#define DBT_BLOCK 512
#define DBT_END 0x1A
#define DBT_LOCK XB_DB_LOCK /* the byte locked while a shared file changes */
#define DBT_HEAD 4          /* the header's block number */

typedef struct run {
  uint32_t block, count;
} run;

struct xb_memo {
  xb_shared *s;
  xb_file f; /* s's handle */
  run *runs; /* free runs of blocks inside the file, by block (exclusive only) */
  size_t nruns, capRuns;
};

/* Gives back `count` blocks at `block`, joined to the runs next to them. */
static void give_back(xb_memo *m, uint32_t block, uint32_t count) {
  if (!count) return;
  size_t k = 0;
  while (k < m->nruns && m->runs[k].block < block) ++k;
  int overlaps = (k > 0 && m->runs[k - 1].block + m->runs[k - 1].count > block) ||
                 (k < m->nruns && block + count > m->runs[k].block);
  if (overlaps) return; /* free already (two records on one memo: a damaged file): never handed out twice */
  int before = k > 0 && m->runs[k - 1].block + m->runs[k - 1].count == block;
  int after = k < m->nruns && block + count == m->runs[k].block;
  if (before && after) {
    m->runs[k - 1].count += count + m->runs[k].count;
    memmove(&m->runs[k], &m->runs[k + 1], (m->nruns - k - 1) * sizeof *m->runs);
    --m->nruns;
  } else if (before) {
    m->runs[k - 1].count += count;
  } else if (after) {
    m->runs[k].block = block;
    m->runs[k].count += count;
  } else {
    if (m->nruns == m->capRuns) {
      size_t cap = m->capRuns ? m->capRuns * 2 : 16;
      run *grown = realloc(m->runs, cap * sizeof *grown);
      if (!grown) xb_gc_fatal("out of memory");
      m->runs = grown;
      m->capRuns = cap;
    }
    memmove(&m->runs[k + 1], &m->runs[k], (m->nruns - k) * sizeof *m->runs);
    m->runs[k] = (run){block, count};
    ++m->nruns;
  }
}

/* The first block of the first free run of at least `count` blocks, taken from it: 0 when none is. */
static uint32_t take(xb_memo *m, uint32_t count) {
  for (size_t k = 0; k < m->nruns; ++k) {
    if (m->runs[k].count < count) continue;
    uint32_t block = m->runs[k].block;
    m->runs[k].block += count;
    m->runs[k].count -= count;
    if (!m->runs[k].count) {
      memmove(&m->runs[k], &m->runs[k + 1], (m->nruns - k - 1) * sizeof *m->runs);
      --m->nruns;
    }
    return block;
  }
  return 0;
}

static void forget_runs(xb_memo *m) { m->nruns = 0; }

static int64_t block_pos(uint32_t block) { return (int64_t)block * DBT_BLOCK; }

/* The blocks the text of `n` bytes and `marks` end marks take. */
static uint64_t blocks_for(uint64_t n, uint32_t marks) { return (n + marks + DBT_BLOCK - 1) / DBT_BLOCK; }

static int write_head(xb_memo *m, uint32_t block, int32_t *err) {
  unsigned char word[DBT_HEAD];
  xb_put_le32(word, block);
  return xb_platform_file_write_at(m->f, 0, word, sizeof word, err);
}

static int dbt_create(const char *path, uint32_t blockSize, int32_t *err) {
  XB_UNUSED(blockSize); /* always DBT_BLOCK */
  unsigned char file[2 * DBT_BLOCK] = {0}; /* the header and an empty block, as Clipper makes the file */
  xb_put_le32(file, 1);
  xb_shared *s;
  if (!xb_shared_open(path, 0, 1, 1, &s, err)) return 0;
  int ok = xb_platform_file_write_at(xb_shared_handle(s), 0, file, sizeof file, err);
  int32_t closeErr = 0;
  if (!xb_shared_close(s, &closeErr) && ok) {
    *err = closeErr;
    ok = 0;
  }
  return ok;
}

static int dbt_open(const char *path, int readonly, int exclusive, xb_memo **out, int32_t *err) {
  xb_memo *m = calloc(1, sizeof *m);
  if (!m) xb_gc_fatal("out of memory");
  unsigned char word[DBT_HEAD];
  if (xb_shared_open(path, readonly, exclusive, 0, &m->s, err)) {
    m->f = xb_shared_handle(m->s);
    if (xb_file_read_at(m->f, 0, word, sizeof word, err)) { /* a file shorter than its header is none */
      *out = m;
      return 1;
    }
    int32_t ignored;
    xb_shared_close(m->s, &ignored);
  }
  free(m);
  return 0;
}

static int dbt_close(xb_memo *m, int32_t *err) {
  int ok = xb_shared_close(m->s, err);
  free(m->runs);
  free(m);
  return ok;
}

static uint32_t dbt_block_size(const xb_memo *m) {
  XB_UNUSED(m);
  return DBT_BLOCK;
}

static xb_file dbt_handle(const xb_memo *m) { return m->f; }

/* The text of the memo at `block` (the bytes before its first end mark, or before the end of the file), in `*text`
 * (malloc'd: not the collector's, so that no collection can move or free it while files are read and written), read
 * in chunks that double from a few blocks: a short memo costs one read, a long one a few. */
static int read_text(xb_memo *m, uint32_t block, char **text, size_t *len, int32_t *err) {
  size_t cap = 8 * DBT_BLOCK, chunk = cap;
  *len = 0;
  *text = malloc(cap);
  if (!*text) xb_gc_fatal("out of memory");
  if (block == 0) return 1;
  for (int64_t pos = block_pos(block);;) {
    while (cap - *len < chunk) {
      if (cap > SIZE_MAX / 2) { /* no end mark in more than the memory can hold */
        *err = XB_FERR_FAILURE;
        free(*text);
        return 0;
      }
      cap *= 2;
      char *grown = realloc(*text, cap);
      if (!grown) xb_gc_fatal("out of memory");
      *text = grown;
    }
    int64_t got = xb_file_read_up_to_at(m->f, pos, *text + *len, chunk, err);
    if (got < 0) {
      free(*text);
      return 0;
    }
    const char *end = memchr(*text + *len, DBT_END, (size_t)got);
    if (end) {
      *len = (size_t)(end - *text);
      return 1;
    }
    *len += (size_t)got;
    if ((size_t)got < chunk) return 1;
    pos += got;
    if (chunk < (size_t)1 << 20) chunk *= 2;
  }
}

static int dbt_read(xb_memo *m, uint32_t block, xb_item *r, int32_t *err) {
  char *text;
  size_t len;
  if (!read_text(m, block, &text, &len, err)) return 0;
  xb_set_str(r, xb_str_new(text, len));
  free(text);
  return 1;
}

/* Writes the text and its end mark at `block`. */
static int put(xb_memo *m, uint32_t block, const char *p, size_t n, int32_t *err) {
  static const unsigned char end = DBT_END;
  return xb_platform_file_write_at(m->f, block_pos(block), p, n, err) &&
         xb_platform_file_write_at(m->f, block_pos(block) + (int64_t)n, &end, 1, err);
}

/* A new memo where Clipper puts it: in the block after the one the file ends in, the header naming the block after
 * its text and two end marks. */
static int append(xb_memo *m, const char *p, size_t n, uint32_t *block, int32_t *err) {
  int64_t end = xb_platform_file_seek(m->f, 0, FS_END, err);
  if (end < 0) return 0;
  uint64_t at = (uint64_t)end / DBT_BLOCK + 1, next = at + blocks_for(n, 2);
  if (next > UINT32_MAX) {
    *err = XB_FERR_FAILURE;
    return 0;
  }
  static const unsigned char zeros[DBT_BLOCK] = {0}; /* up to the new memo: a block at most */
  if (!xb_platform_file_write_at(m->f, end, zeros, (size_t)(block_pos((uint32_t)at) - end), err) ||
      !put(m, (uint32_t)at, p, n, err))
    return 0;
  *block = (uint32_t)at;
  return write_head(m, (uint32_t)next, err);
}

/* The memo at `old`: the blocks its text and end mark take (none when it is not a memo of the file: the block past
 * the file's end), and whether a text of `n` bytes is written over it (its two end marks within the blocks of the old
 * text, Clipper's rule). */
static int room_of(xb_memo *m, uint32_t old, size_t n, uint32_t *room, int *fits, int32_t *err) {
  *room = 0;
  *fits = 0;
  int64_t end = xb_platform_file_seek(m->f, 0, FS_END, err);
  if (end < 0) return 0;
  if (!old || block_pos(old) >= end) return 1;
  char *text;
  size_t len;
  if (!read_text(m, old, &text, &len, err)) return 0;
  free(text);
  uint64_t blocks = blocks_for(len, 1), inFile = ((uint64_t)end + DBT_BLOCK - 1) / DBT_BLOCK - old;
  *room = (uint32_t)(blocks < inFile ? blocks : inFile);
  *fits = blocks_for(n, 2) <= blocks_for(len, 0);
  return 1;
}

/* A file open exclusively (see the top of the file): over the old memo when the text fits it, else in a free run,
 * else past the file's end; the blocks the old memo leaves are given back once the new one is written. */
static int write_exclusive(xb_memo *m, uint32_t old, const char *p, size_t n, uint32_t *block, int32_t *err) {
  uint32_t room;
  int fits;
  if (!room_of(m, old, n, &room, &fits, err)) return 0;
  if (n && fits) {
    if (!put(m, old, p, n, err)) return 0;
    *block = old;
    uint32_t used = (uint32_t)blocks_for(n, 1);
    if (used < room) give_back(m, old + used, room - used); /* the blocks it no longer takes */
    return 1;
  }
  if (n) { /* written first: the old memo's blocks go back only once the record can point at the new one */
    uint64_t need = blocks_for(n, 1);
    uint32_t at = need <= UINT32_MAX ? take(m, (uint32_t)need) : 0;
    if (at && !put(m, at, p, n, err)) {
      give_back(m, at, (uint32_t)need);
      return 0;
    }
    if (at) *block = at;
    else if (!append(m, p, n, block, err)) return 0;
  }
  give_back(m, old, room);
  return 1;
}

/* An empty value is no memo: nothing is written. */
static int dbt_write(xb_memo *m, uint32_t old, const char *p, size_t n, uint32_t *block, int32_t *err) {
  *block = 0;
  if (xb_shared_exclusive(m->s)) return write_exclusive(m, old, p, n, block, err);
  if (!n) return 1;
  if (!xb_shared_lock(m->s, DBT_LOCK, 1, XB_LOCK_WRITE, 1, err)) return 0;
  int ok = append(m, p, n, block, err); /* never over a memo another program, thread or area may be reading */
  int32_t unlockErr = 0;
  if (!xb_shared_unlock(m->s, DBT_LOCK, 1, &unlockErr) && ok) {
    *err = unlockErr;
    ok = 0;
  }
  return ok;
}

/* ZAP leaves the header alone, naming block 1. */
static int dbt_zap(xb_memo *m, int32_t *err) {
  forget_runs(m);
  return xb_platform_file_truncate(m->f, DBT_BLOCK, err) && write_head(m, 1, err);
}

static int dbt_pack_begin(xb_memo *m, uint32_t *from, int32_t *err) {
  forget_runs(m); /* the copies go past the file's end; the old blocks are cut */
  int64_t end = xb_platform_file_seek(m->f, 0, FS_END, err);
  if (end < 0) return 0;
  *from = (uint32_t)((uint64_t)end / DBT_BLOCK + 1);
  return 1;
}

static int dbt_pack_copy(xb_memo *m, uint32_t block, uint32_t *copy, int32_t *err) {
  char *text;
  size_t len;
  *copy = 0;
  if (!read_text(m, block, &text, &len, err)) return 0;
  int ok = !len || append(m, text, len, copy, err);
  free(text);
  return ok;
}

/* The copies move down to block 1 when they fit before themselves; else they stay where they are. */
static int dbt_pack_move(xb_memo *m, uint32_t from, uint32_t *shift, int32_t *err) {
  *shift = 0;
  int64_t src = block_pos(from), end = xb_platform_file_seek(m->f, 0, FS_END, err);
  if (end < 0) return 0;
  int64_t len = end > src ? end - src : 0;
  if (from <= 1 || len > src - DBT_BLOCK) return 1;
  if (!xb_file_copy_within(m->f, src, DBT_BLOCK, len, err)) return 0;
  *shift = from - 1;
  return 1;
}

static int dbt_pack_end(xb_memo *m, uint32_t from, uint32_t shift, int32_t *err) {
  if (!shift) return 1;
  int64_t end = xb_platform_file_seek(m->f, 0, FS_END, err);
  if (end < 0) return 0;
  int64_t len = end > block_pos(from) ? end - block_pos(from) : 0;
  unsigned char word[DBT_HEAD]; /* the block the last copy's append named, moved down with it */
  if (!xb_file_read_at(m->f, 0, word, sizeof word, err)) return 0;
  uint32_t head = xb_get_le32(word);
  return xb_platform_file_truncate(m->f, DBT_BLOCK + len, err) &&
         write_head(m, len && head > shift ? head - shift : 1, err); /* no memo kept: ZAP's header */
}

static int dbt_sync(xb_memo *m, int32_t *err) { return xb_platform_file_sync(m->f, err); }

const xb_memo_format xb_memo_dbt = {
    .ext = ".dbt",
    .version = 0x83,
    .create = dbt_create,
    .open = dbt_open,
    .close = dbt_close,
    .block_size = dbt_block_size,
    .handle = dbt_handle,
    .sync = dbt_sync,
    .read = dbt_read,
    .write = dbt_write,
    .zap = dbt_zap,
    .pack_begin = dbt_pack_begin,
    .pack_copy = dbt_pack_copy,
    .pack_move = dbt_pack_move,
    .pack_end = dbt_pack_end,
};

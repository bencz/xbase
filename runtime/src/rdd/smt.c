/* SMT memo files (SIx's, the memos of DBFNSX's tables as the reference writes them, byte for byte; rdd/memo.h). Every
 * binary field is little-endian (core/bytes.h):
 *
 *   the header, 512 bytes: 0 the block after the last one taken, 4 the block size, 8 "SIxMemo" and a NUL, 18 the
 *     count of the free runs listed (SMT_RUNS at most), from 20 the runs, 6 bytes each: their blocks (16 bits) and
 *     their first block (32 bits), by size (smallest first); zeros elsewhere;
 *   a memo from the start of a block: a string's bytes as they are, a value of another type in SIx's form (below);
 *     nothing after it: the file ends after the last memo's bytes (or before a block taken later).
 *
 * A record's memo field is 10 bytes, the reference to its memo: the value's type (16 bits; two blanks: none), its
 * bytes (32 bits), its first block (32 bits). An empty string is the type of a string with no bytes and no block.
 *
 * A value in SIx's form: its type byte, then by type: 0 NIL, nothing; 1 a string, its length (16 bits) and bytes (in
 * an array; a memo that is a string holds its bytes alone, type 1 in the field); 2 an integer, 32 bits signed; 3 a
 * number, its width (the whole: with the point and decimals), its decimals and its double; 4 a date, its Julian day
 * (32 bits); 5 a logical, a byte (1 true); 6 an array, its count (16 bits) and its items in this form.
 *
 * A write is the reference's: the blocks of the memo replaced are freed (given back to the end when they end the
 * blocks taken, with the runs that end there then; else joined to the run before or after them, or a run of their
 * own, the list sorted by size; past SMT_RUNS runs, a larger one takes the place of the smallest, which is lost), the
 * new memo takes the first run (the smallest) that holds its blocks, what is left of it staying a run, else the blocks
 * at the end; the header is written, and the file cut when the blocks taken shrank. Shared, a write holds the lock of
 * byte 0 and starts from the header as it is on the disk. */
#include "rdd/memo.h"

#include "rdd/flex.h"

#include "core/bytes.h"
#include "core/file.h"
#include "core/numeric.h"
#include "core/shared_file.h"
#include "types/types.h"

#include "dbinfo.ch"

#include <stdlib.h>
#include <string.h>

#define SMT_HEADER 512
#define SMT_NEXT 0
#define SMT_SIZE 4
#define SMT_MARK 8
#define SMT_COUNT 18
#define SMT_LIST 20
#define SMT_RUN 6             /* a run's blocks (16 bits) and first block (32 bits) */
#define SMT_RUNS 82           /* the runs the header holds: (SMT_HEADER - SMT_LIST) / SMT_RUN */
#define SMT_LOCK 0            /* the byte locked while a shared file changes */
#define SMT_NONE 0x2020       /* a field's type of no memo: two blanks */
#define SMT_FIELD 10          /* a memo field's bytes: type, length, block */
#define SMT_COUNT_MAX UINT16_MAX /* an array's items, a string's bytes in an array */
#define SMT_BLOCK_MAX (1u << 24) /* the largest block size taken: a block's byte offset stays within 64 bits */

enum { SMT_NIL, SMT_STRING, SMT_INT, SMT_DOUBLE, SMT_DATE, SMT_LOGICAL, SMT_ARRAY };

static const char smt_mark[8] = {'S', 'I', 'x', 'M', 'e', 'm', 'o', 0};

typedef struct run {
  uint32_t offset, size; /* in blocks */
} run;

struct xb_memo {
  xb_shared *s;
  xb_file f;
  int exclusive;
  uint32_t bs;
  unsigned char header[SMT_HEADER]; /* as last read or written */
  uint32_t next, before;            /* the block after the last one taken; and when the write began */
  run runs[SMT_RUNS + 1];           /* one over while a write frees blocks */
  uint32_t count;
  int changed;
};

static int64_t pos_of(const xb_memo *m, uint32_t block) { return (int64_t)block * m->bs; }

static uint64_t blocks_for(const xb_memo *m, uint64_t bytes) { return (bytes + m->bs - 1) / m->bs; }

/* The first block a memo can take: the one after the header. */
static uint32_t first_block(const xb_memo *m) { return (uint32_t)blocks_for(m, SMT_HEADER); }

/* A new file's header and its length, as the reference makes it: the header, then zeros up to the first block,
 * measured from the header's end (so it stops short when blocks are over 1024 bytes). */
static int64_t new_header(uint32_t bs, unsigned char *h) {
  uint32_t next = (uint32_t)((SMT_HEADER + (uint64_t)bs - 1) / bs);
  memset(h, 0, SMT_HEADER);
  xb_put_le32(h + SMT_NEXT, next);
  xb_put_le32(h + SMT_SIZE, bs);
  memcpy(h + SMT_MARK, smt_mark, sizeof smt_mark);
  int64_t rest = (int64_t)next * bs - SMT_HEADER;
  return rest > SMT_HEADER ? rest : SMT_HEADER;
}

static int write_new(xb_file f, uint32_t bs, int32_t *err) {
  unsigned char h[SMT_HEADER];
  int64_t size = new_header(bs, h);
  return xb_platform_file_write_at(f, 0, h, SMT_HEADER, err) && xb_platform_file_truncate(f, size, err);
}

static int smt_create(const char *path, uint32_t blockSize, int32_t *err) {
  if (blockSize > SMT_BLOCK_MAX) {
    *err = XB_FERR_FAILURE;
    return 0;
  }
  xb_shared *s;
  if (!xb_shared_open(path, 0, 1, 1, &s, err)) return 0;
  int ok = write_new(xb_shared_handle(s), blockSize ? blockSize : 1, err);
  int32_t closeErr = 0;
  if (!xb_shared_close(s, &closeErr) && ok) {
    *err = closeErr;
    ok = 0;
  }
  return ok;
}

/* By size, smallest first; equal sizes keep their order (the reference's exchanges of neighbours). */
static void sort_runs(xb_memo *m) {
  for (int moved = 1; moved;) {
    moved = 0;
    for (uint32_t i = 0; i + 1 < m->count; ++i) {
      if (m->runs[i].size <= m->runs[i + 1].size) continue;
      run t = m->runs[i];
      m->runs[i] = m->runs[i + 1];
      m->runs[i + 1] = t;
      moved = 1;
    }
  }
}

/* Gives back to the end the runs that end where the blocks taken do, and joins a run to one that starts where it ends
 * (only to one listed after it, as the reference joins them), from the first again after each; then drops the
 * emptied places. */
static void pack_runs(xb_memo *m) {
  for (uint32_t i = 0; i < m->count; ++i) {
    run *r = &m->runs[i];
    if (!r->size) continue;
    uint32_t end = r->offset + r->size;
    int again = 0;
    if (end == m->next) {
      m->next -= r->size;
      r->size = 0;
      again = 1;
    } else {
      for (uint32_t j = i + 1; j < m->count; ++j) {
        if (m->runs[j].size && m->runs[j].offset == end) {
          r->size += m->runs[j].size;
          m->runs[j].size = 0;
          again = 1;
          break;
        }
      }
    }
    if (again) i = UINT32_MAX; /* from the first again */
  }
  uint32_t kept = 0;
  for (uint32_t i = 0; i < m->count; ++i)
    if (m->runs[i].size) m->runs[kept++] = m->runs[i];
  m->count = kept;
}

/* Frees `size` blocks at `offset`. */
static void free_run(xb_memo *m, uint32_t offset, uint32_t size) {
  m->changed = 1;
  if (offset + size == m->next) {
    m->next -= size;
    pack_runs(m);
    return;
  }
  int joined = 0;
  for (uint32_t i = 0; i < m->count && !joined; ++i) {
    run *r = &m->runs[i];
    if (r->offset + r->size == offset) {
      r->size += size;
      joined = 1;
    } else if (r->offset == offset + size) {
      r->offset = offset;
      r->size += size;
      joined = 1;
    }
  }
  if (!joined && m->count <= SMT_RUNS) {
    m->runs[m->count++] = (run){offset, size};
    joined = 1;
  } else if (!joined && m->runs[0].size < size) { /* the list full: the smallest run gives way */
    if (m->next == m->runs[0].offset + m->runs[0].size) m->next -= m->runs[0].size;
    m->runs[0] = (run){offset, size};
    joined = 1;
  }
  if (!joined) return; /* lost, as in the reference: smaller than every run of a full list */
  pack_runs(m);
  sort_runs(m);
}

/* The first block of `size` blocks: from the first run that holds them, else at the end. 0 past 32 bits of blocks. */
static uint32_t take_run(xb_memo *m, uint32_t size) {
  m->changed = 1;
  for (uint32_t i = 0; i < m->count; ++i) {
    run *r = &m->runs[i];
    if (r->size < size) continue;
    uint32_t at = r->offset;
    r->offset += size;
    r->size -= size;
    if (!r->size) {
      memmove(&m->runs[i], &m->runs[i + 1], (m->count - i - 1) * sizeof *m->runs);
      --m->count;
    } else {
      sort_runs(m);
    }
    return at;
  }
  if (size > UINT32_MAX - m->next) return 0;
  uint32_t at = m->next;
  m->next += size;
  return at;
}

/* The header's next block and runs into the memo's fields. */
/* The header's block size, next block and runs into the memo's fields: a block size of none or past SMT_BLOCK_MAX, a
 * next block inside the header or more runs than it holds is a broken file; a run that is no blocks of the file
 * (inside the header, past the blocks taken, over another run) is left out. */
static int load(xb_memo *m, int32_t *err) {
  m->bs = xb_get_le32(m->header + SMT_SIZE);
  m->next = m->before = xb_get_le32(m->header + SMT_NEXT);
  uint32_t n = xb_get_le16(m->header + SMT_COUNT);
  m->changed = 0;
  m->count = 0;
  if (!m->bs || m->bs > SMT_BLOCK_MAX || m->next < first_block(m) || n > SMT_RUNS) {
    *err = XB_FERR_FAILURE;
    return 0;
  }
  for (uint32_t i = 0; i < n; ++i) {
    const unsigned char *p = m->header + SMT_LIST + (size_t)i * SMT_RUN;
    run r = {xb_get_le32(p + 2), xb_get_le16(p)};
    int sound = r.size && r.offset >= first_block(m) && (uint64_t)r.offset + r.size <= m->next;
    for (uint32_t j = 0; sound && j < m->count; ++j)
      sound = r.offset >= m->runs[j].offset + m->runs[j].size || m->runs[j].offset >= r.offset + r.size;
    if (sound) m->runs[m->count++] = r;
  }
  sort_runs(m);
  return 1;
}

static int read_header(xb_memo *m, int32_t *err) {
  return xb_file_read_at(m->f, 0, m->header, SMT_HEADER, err) && load(m, err);
}

/* The runs (the largest SMT_RUNS: a run's size in 16 bits, as the reference keeps it) and the next block into the
 * header, written; the file cut when the blocks taken shrank. */
static int write_header(xb_memo *m, int32_t *err) {
  if (!m->changed) return 1;
  uint32_t n = m->count < SMT_RUNS ? m->count : SMT_RUNS, skip = m->count - n;
  xb_put_le16(m->header + SMT_COUNT, (uint16_t)n);
  memset(m->header + SMT_LIST, 0, SMT_HEADER - SMT_LIST);
  for (uint32_t i = 0; i < n; ++i) {
    unsigned char *p = m->header + SMT_LIST + (size_t)i * SMT_RUN;
    xb_put_le16(p, (uint16_t)m->runs[skip + i].size);
    xb_put_le32(p + 2, m->runs[skip + i].offset);
  }
  xb_put_le32(m->header + SMT_NEXT, m->next);
  m->changed = 0;
  if (!xb_platform_file_write_at(m->f, 0, m->header, SMT_HEADER, err)) return 0;
  return m->next >= m->before || xb_platform_file_truncate(m->f, pos_of(m, m->next), err);
}

static int smt_open(const char *path, int readonly, int exclusive, xb_memo **out, int32_t *err) {
  xb_memo *m = calloc(1, sizeof *m);
  if (!m) xb_gc_fatal("out of memory");
  if (!xb_shared_open(path, readonly, exclusive, 0, &m->s, err)) {
    free(m);
    return 0;
  }
  m->f = xb_shared_handle(m->s);
  m->exclusive = exclusive;
  int ok = xb_shared_lock(m->s, SMT_LOCK, 1, XB_LOCK_READ, 1, err); /* a header another program is not writing */
  if (ok) {
    ok = read_header(m, err);
    int32_t ignored;
    xb_shared_unlock(m->s, SMT_LOCK, 1, &ignored);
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

static int smt_close(xb_memo *m, int32_t *err) {
  int ok = xb_shared_close(m->s, err);
  free(m);
  return ok;
}

static uint32_t smt_block_size(const xb_memo *m) { return m->bs; }

static xb_file smt_handle(const xb_memo *m) { return m->f; }

static int smt_sync(xb_memo *m, int32_t *err) { return xb_platform_file_sync(m->f, err); }

static void smt_get_ref(const unsigned char *field, uint32_t len, xb_memo_ref *ref) {
  *ref = (xb_memo_ref){0, 0, 0};
  uint32_t type = len == SMT_FIELD ? xb_get_le16(field) : SMT_NONE;
  if (type == SMT_NONE) return;
  *ref = (xb_memo_ref){xb_get_le32(field + 6), type, xb_get_le32(field + 2)};
}

static void smt_put_ref(unsigned char *field, uint32_t len, const xb_memo_ref *ref) {
  if (len != SMT_FIELD) return;
  xb_put_le16(field, (uint16_t)ref->type);
  xb_put_le32(field + 2, ref->len);
  xb_put_le32(field + 6, ref->block);
}

/* A value in SIx's form into `r` (rdd/flex.h's cursor: an array's count checked against the bytes left), a root or
 * element `i` of `parent` (reachable): an array is put there before its items are read. */
static int get_value(xb_ctx *ctx, xb_flex_cursor *c, xb_array *parent, size_t i, xb_item *r, unsigned depth);

static int get_items(xb_ctx *ctx, xb_flex_cursor *c, xb_array *a, unsigned depth) {
  for (size_t i = 0, n = xb_array_length(a); i < n; ++i) {
    xb_item v;
    xb_set_nil(&v);
    --c->owed; /* this one */
    if (!get_value(ctx, c, a, i, &v, depth)) return 0;
    xb_array_put(a, i, &v);
  }
  return 1;
}

static int get_value(xb_ctx *ctx, xb_flex_cursor *c, xb_array *parent, size_t i, xb_item *r, unsigned depth) {
  const unsigned char *at;
  if (!xb_flex_take(c, 1, &at)) return 0;
  switch (*at) {
  case SMT_NIL: xb_set_nil(r); return 1;
  case SMT_STRING: {
    if (!xb_flex_take(c, 2, &at)) return 0;
    size_t n = xb_get_le16(at);
    if (!xb_flex_take(c, n, &at)) return 0;
    xb_set_str(r, xb_str_new((const char *)at, n));
    return 1;
  }
  case SMT_INT:
    if (!xb_flex_take(c, 4, &at)) return 0;
    xb_set_int(r, (int32_t)xb_get_le32(at));
    return 1;
  case SMT_DOUBLE: {
    if (!xb_flex_take(c, 10, &at)) return 0;
    xb_set_double(r, xb_get_le_double(at + 2), at[1]);
    r->width = xb_flex_width_of(at[0], at[1]);
    return 1;
  }
  case SMT_DATE:
    if (!xb_flex_take(c, 4, &at)) return 0;
    xb_set_date(r, xb_get_le32(at));
    return 1;
  case SMT_LOGICAL:
    if (!xb_flex_take(c, 1, &at)) return 0;
    xb_set_logical(r, *at != 0);
    return 1;
  case SMT_ARRAY: {
    if (!xb_flex_take(c, 2, &at) || depth + 1 >= XB_FLEX_DEPTH) return 0;
    size_t n = xb_get_le16(at);
    if (!xb_flex_owe(c, n)) return 0;
    xb_array *a = xb_array_alloc(n);
    xb_set_array(r, a);
    if (parent) xb_array_put(parent, i, r);
    return get_items(ctx, c, a, depth + 1);
  }
  default: return 0;
  }
}

/* The memo's `len` bytes at its block, malloc'ed; a length past the file is a broken file. */
static int read_bytes(xb_memo *m, const xb_memo_ref *ref, unsigned char **p, int32_t *err) {
  *p = NULL;
  int64_t end = xb_platform_file_seek(m->f, 0, FS_END, err);
  if (end < 0) return 0;
  if (ref->block < first_block(m) || pos_of(m, ref->block) > end || ref->len > end - pos_of(m, ref->block)) {
    *err = XB_FERR_FAILURE;
    return 0;
  }
  *p = malloc(ref->len ? ref->len : 1);
  if (!*p) xb_gc_fatal("out of memory");
  if (xb_file_read_at(m->f, pos_of(m, ref->block), *p, ref->len, err)) return 1;
  free(*p);
  *p = NULL;
  return 0;
}

static int smt_read(xb_ctx *ctx, xb_memo *m, const xb_memo_ref *ref, xb_item *r, int32_t *err) {
  if (!ref->block) {
    xb_set_str(r, xb_str_empty());
    return 1;
  }
  unsigned char *p;
  if (!read_bytes(m, ref, &p, err)) return 0;
  int ok = 1;
  if (ref->type == SMT_STRING) {
    xb_set_str(r, xb_str_new((const char *)p, ref->len));
  } else { /* a value of another type starts with its type, the field's */
    xb_flex_cursor c = {p, p + ref->len, 0};
    ok = ref->len && p[0] == ref->type && get_value(ctx, &c, NULL, 0, r, 0);
    if (!ok) {
      xb_set_nil(r);
      *err = XB_FERR_FAILURE;
    }
  }
  free(p);
  return ok;
}

/* A value being written in SIx's form: malloc'ed bytes that grow, within a memo's 32-bit length. */
typedef struct writer {
  unsigned char *p;
  size_t len, cap;
} writer;

/* The arrays being written, from the innermost out. */
typedef struct chain {
  const xb_array *array;
  const struct chain *up;
} chain;

/* Room for `n` more bytes: their place, NULL past a memo's 32-bit length. */
static unsigned char *room(writer *w, size_t n) {
  if (n > UINT32_MAX - w->len) return NULL;
  if (w->cap - w->len < n) {
    size_t cap = w->cap ? w->cap : 64;
    while (cap - w->len < n) cap = cap > SIZE_MAX / 2 ? SIZE_MAX : cap * 2;
    unsigned char *grown = realloc(w->p, cap);
    if (!grown) xb_gc_fatal("out of memory");
    w->p = grown;
    w->cap = cap;
  }
  unsigned char *at = w->p + w->len;
  w->len += n;
  return at;
}

static int put_byte(writer *w, unsigned b) {
  unsigned char *at = room(w, 1);
  if (at) *at = (unsigned char)b;
  return at != NULL;
}

/* A number: an integer of 32 bits as one, any other as a double with its width (the whole) and decimals. */
static int put_number(writer *w, const xb_item *v) {
  if ((v->type == XB_T_INT && v->v.i >= INT32_MIN && v->v.i <= INT32_MAX) ||
      (v->type == XB_T_UINT && v->v.u <= INT32_MAX)) {
    unsigned char *at = room(w, 5);
    if (!at) return 0;
    at[0] = SMT_INT;
    xb_put_le32(at + 1, (uint32_t)(v->type == XB_T_INT ? v->v.i : (int64_t)v->v.u));
    return 1;
  }
  int width, dec;
  xb_num_field(v, &width, &dec);
  int whole = dec ? width + dec + 1 : width;
  unsigned char *at = room(w, 11);
  if (!at) return 0;
  at[0] = SMT_DOUBLE;
  at[1] = (unsigned char)(whole < UINT8_MAX ? whole : UINT8_MAX);
  at[2] = (unsigned char)(dec < UINT8_MAX ? dec : UINT8_MAX);
  xb_put_le_double(at + 3, xb_num_value(v));
  return 1;
}

static int put_value(writer *w, const xb_item *v, const chain *up, unsigned depth) {
  switch (v->type) {
  case XB_T_STRING: {
    size_t n = v->v.s->len;
    unsigned char *at = n <= SMT_COUNT_MAX ? room(w, 3 + n) : NULL;
    if (!at) return 0;
    at[0] = SMT_STRING;
    xb_put_le16(at + 1, (uint16_t)n);
    memcpy(at + 3, xb_str_data(v->v.s), n);
    return 1;
  }
  case XB_T_INT:
  case XB_T_UINT:
  case XB_T_DOUBLE: return put_number(w, v);
  case XB_T_DATE: {
    unsigned char *at = v->v.i >= 0 && v->v.i <= UINT32_MAX ? room(w, 5) : NULL;
    if (!at) return 0;
    at[0] = SMT_DATE;
    xb_put_le32(at + 1, (uint32_t)v->v.i);
    return 1;
  }
  case XB_T_LOGICAL: return put_byte(w, SMT_LOGICAL) && put_byte(w, v->v.l ? 1 : 0);
  case XB_T_ARRAY: {
    const xb_array *a = v->v.p;
    if (depth + 1 >= XB_FLEX_DEPTH) return 0;
    for (const chain *c = up; c; c = c->up)
      if (c->array == a) return 0; /* an array holding itself */
    size_t n = xb_array_length(a);
    unsigned char *at = n <= SMT_COUNT_MAX ? room(w, 3) : NULL;
    if (!at) return 0;
    at[0] = SMT_ARRAY;
    xb_put_le16(at + 1, (uint16_t)n);
    chain here = {a, up};
    for (size_t i = 0; i < n; ++i) {
      xb_item it;
      if (!xb_array_get(a, i, &it)) xb_set_nil(&it); /* an array another thread shrank meanwhile */
      if (!put_value(w, &it, &here, depth + 1)) return 0;
    }
    return 1;
  }
  default: /* NIL, and in an array the values SIx has no type for (a codeblock, an object, a hash) */
    return (v->type == XB_T_NIL || depth > 0) && put_byte(w, SMT_NIL);
  }
}

/* The write (see the top of the file): the old memo's blocks freed when they are the file's, the new one's taken. */
static int write_memo(xb_memo *m, const xb_memo_ref *old, uint32_t type, const void *p, size_t n, xb_memo_ref *ref,
                      int32_t *err) {
  *ref = (xb_memo_ref){0, type, (uint32_t)n};
  if (!old->block && !n) return 1;
  uint64_t oldBlocks = blocks_for(m, old->len);
  /* a block that is no memo of the file (in the header, past the blocks taken: a damaged record) is not freed */
  if (old->block >= first_block(m) && oldBlocks && old->block <= m->next && oldBlocks <= m->next - old->block)
    free_run(m, old->block, (uint32_t)oldBlocks);
  if (n) {
    uint64_t need = blocks_for(m, n);
    uint32_t at = need <= UINT32_MAX ? take_run(m, (uint32_t)need) : 0;
    if (!at) {
      *err = XB_FERR_FAILURE;
      return 0;
    }
    if (!xb_platform_file_write_at(m->f, pos_of(m, at), p, n, err)) return 0;
    ref->block = at;
  }
  return write_header(m, err);
}

/* Under the lock of a shared file, from its header on the disk. */
static int locked_write(xb_memo *m, const xb_memo_ref *old, uint32_t type, const void *p, size_t n, xb_memo_ref *ref,
                        int32_t *err) {
  if (m->exclusive) /* from the header as written last, as the reference reads it again for each write */
    return load(m, err) && write_memo(m, old, type, p, n, ref, err);
  if (!old->block && !n) {
    *ref = (xb_memo_ref){0, type, 0};
    return 1;
  }
  if (!xb_shared_lock(m->s, SMT_LOCK, 1, XB_LOCK_WRITE, 1, err)) return 0;
  int ok = read_header(m, err) && write_memo(m, old, type, p, n, ref, err);
  int32_t unlockErr = 0;
  if (!xb_shared_unlock(m->s, SMT_LOCK, 1, &unlockErr) && ok) {
    *err = unlockErr;
    ok = 0;
  }
  return ok;
}

static int smt_write(xb_memo *m, const xb_memo_ref *old, const char *p, size_t n, xb_memo_ref *ref, int32_t *err) {
  if (n > UINT32_MAX) {
    *err = XB_FERR_FAILURE;
    return 0;
  }
  return locked_write(m, old, SMT_STRING, p, n, ref, err);
}

static int smt_write_value(xb_memo *m, const xb_memo_ref *old, const xb_item *v, xb_memo_ref *ref, int *refused,
                           int32_t *err) {
  writer w = {NULL, 0, 0};
  *ref = (xb_memo_ref){0, 0, 0};
  *refused = !put_value(&w, v, NULL, 0);
  int ok = *refused || locked_write(m, old, w.p[0], w.p, w.len, ref, err);
  free(w.p);
  return ok;
}

/* ZAP: a new file's header and length, the block size kept. */
static int smt_zap(xb_memo *m, int32_t *err) {
  return write_new(m->f, m->bs, err) && read_header(m, err);
}

/* PACK (rdd/memo.h): the copies go after the file's end, each at the block after the bytes before it; moved down to
 * the first block, they leave a file as the reference's PACK writes it: a new header, the memos kept in record order,
 * no run free. */
static int smt_pack_begin(xb_memo *m, uint32_t *from, int32_t *err) {
  int64_t end = xb_platform_file_seek(m->f, 0, FS_END, err);
  if (end < 0) return 0;
  uint64_t at = blocks_for(m, (uint64_t)end);
  if (at > UINT32_MAX) {
    *err = XB_FERR_FAILURE;
    return 0;
  }
  *from = (uint32_t)at;
  return 1;
}

static int smt_pack_copy(xb_memo *m, const xb_memo_ref *ref, uint32_t *copy, int32_t *err) {
  *copy = 0;
  if (!ref->len) return 1;
  unsigned char *p;
  if (!read_bytes(m, ref, &p, err)) return 0;
  int64_t end = xb_platform_file_seek(m->f, 0, FS_END, err);
  uint64_t at = end < 0 ? 0 : blocks_for(m, (uint64_t)end);
  int ok = end >= 0 && at + blocks_for(m, ref->len) <= UINT32_MAX;
  if (end >= 0 && !ok) *err = XB_FERR_FAILURE;
  ok = ok && xb_platform_file_write_at(m->f, pos_of(m, (uint32_t)at), p, ref->len, err);
  free(p);
  if (ok) *copy = (uint32_t)at;
  return ok;
}

static int smt_pack_move(xb_memo *m, uint32_t from, uint32_t *shift, int32_t *err) {
  return xb_file_move_tail(m->f, m->bs, first_block(m), from, shift, err);
}

/* The header anew, its next block after the copies (they stayed: after them, the blocks before them lost). */
static int smt_pack_end(xb_memo *m, uint32_t from, uint32_t shift, int32_t *err) {
  int64_t end = xb_platform_file_seek(m->f, 0, FS_END, err);
  if (end < 0) return 0;
  int64_t len = end > pos_of(m, from) ? end - pos_of(m, from) : 0;
  unsigned char h[SMT_HEADER];
  int64_t fresh = new_header(m->bs, h);
  int64_t size = !shift ? end : len ? pos_of(m, first_block(m)) + len : fresh;
  xb_put_le32(h + SMT_NEXT, (uint32_t)blocks_for(m, (uint64_t)size));
  memcpy(m->header, h, SMT_HEADER);
  return xb_platform_file_write_at(m->f, 0, h, SMT_HEADER, err) && xb_platform_file_truncate(m->f, size, err) &&
         load(m, err);
}

const xb_memo_format xb_memo_smt = {
    .ext = ".smt",
    .version = 0xE5,
    .infoType = DB_MEMO_SMT,
    .infoVersion = DB_MEMOVER_SIX,
    .get_ref = smt_get_ref,
    .put_ref = smt_put_ref,
    .create = smt_create,
    .open = smt_open,
    .close = smt_close,
    .block_size = smt_block_size,
    .handle = smt_handle,
    .sync = smt_sync,
    .read = smt_read,
    .write = smt_write,
    .write_value = smt_write_value,
    .zap = smt_zap,
    .pack_begin = smt_pack_begin,
    .pack_copy = smt_pack_copy,
    .pack_move = smt_pack_move,
    .pack_end = smt_pack_end,
};

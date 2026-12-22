/* SIx's functions of tables, memos, locks, encryption, compression and triggers (docs/rdd.md#six-tables), over the
 * work areas, the DBF driver's encrypted tables (rdd/dbf.c), the orders' file locks (rdd/ifile.h) and the codec
 * (rdd/sixcodec.c). The functions built on others are rdd/six.prg. */
#include "rdd/six.h"

#include "rdd/order.h"

#include "core/file.h"
#include "core/shared_file.h"

#include <stdlib.h>
#include <string.h>

#define SIX_LENGTH 4            /* a compressed string's or file's first bytes: its length, 32 bits little-endian */
#define SIX_RAW 0xFFFFFFFFu     /* that length of a string whose bytes follow as they are */
#define SIX_ROOM 253            /* the bytes past a string's own its compression may take, else it goes as it is */
#define SIX_GROUP_IN 17         /* a group of items at its longest: a flags byte and eight matches of two bytes, */
#define SIX_GROUP_OUT (8 * XB_LZSS_MAX) /* which give at most eight matches' bytes */
#define SIX_IO 8192             /* the bytes of a file read or written at a time */
#define SEM_TRIES 25            /* a semaphore's file opened while another program has it: tried again so often, */
#define SEM_PAUSE_MS 10         /* this far apart (the reference's) */

static void set_text(xb_item *ret, const char *s) { xb_set_str(ret, xb_str_new(s, strlen(s))); }

/* Argument `k` as a string of at least a byte, NULL otherwise. */
static const xb_str *text_arg(uint32_t argc, const xb_item *argv, uint32_t k) {
  const xb_str *s = xb_db_str_arg(argc, argv, k);
  return s && s->len ? s : NULL;
}

/* Compression and expansion in memory: no input past what is given; the output as far as its room. */
static int no_more(xb_lzss_io *io) {
  XB_UNUSED(io);
  return 0;
}
static int room_only(xb_lzss_io *io, int last) {
  XB_UNUSED(io);
  return last;
}
/* Whether an expansion gave the length its bytes start with (a file's: its low 32 bits): what tells compressed bytes
 * from others, strings and files alike. */
static int whole_length(uint64_t produced, uint32_t stored) { return (uint32_t)produced == stored; }

/* A string's expansion fills its buffer, of the length stored, exactly. */
static int room_filled(xb_lzss_io *io, int last) {
  return last && whole_length((uint64_t)(io->outAt - io->out), (uint32_t)(io->outEnd - io->out));
}

/* _sx_StrCompress( cString ): its length, then its bytes compressed; when they would take more than SIX_ROOM bytes
 * past its own, SIX_RAW and its bytes (the reference's rule). Another value is given back as it is. */
void xbf__SX_STRCOMPRESS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  if (argc < 1 || argv[0].type != XB_T_STRING) {
    if (argc) *ret = argv[0];
    return;
  }
  const xb_str *s = argv[0].v.s;
  const unsigned char *p = (const unsigned char *)xb_str_data(s);
  size_t n = s->len;
  unsigned char *buf = malloc(SIX_LENGTH + n + SIX_ROOM);
  if (!buf) xb_gc_fatal("out of memory");
  xb_lzss_io io = {p, p + n, no_more, buf + SIX_LENGTH, buf + SIX_LENGTH, buf + SIX_LENGTH + n + SIX_ROOM, room_only,
                   NULL};
  size_t len;
  if (n < SIX_RAW && xb_lzss_compress(&io)) {
    xb_put_le32(buf, (uint32_t)n);
    len = SIX_LENGTH + (size_t)(io.outAt - io.out);
  } else {
    xb_put_le32(buf, SIX_RAW);
    memcpy(buf + SIX_LENGTH, p, n);
    len = SIX_LENGTH + n;
  }
  xb_set_str(ret, xb_str_new((const char *)buf, len));
  free(buf);
}

/* _sx_StrDecompress( cCompressed ): the string _sx_StrCompress() made; anything that is not one (another value, too
 * short, bytes that do not expand to exactly the length they start with) is given back as it is. */
void xbf__SX_STRDECOMPRESS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  if (argc < 1) return;
  *ret = argv[0];
  if (argv[0].type != XB_T_STRING || argv[0].v.s->len < SIX_LENGTH) return;
  const xb_str *s = argv[0].v.s;
  const unsigned char *p = (const unsigned char *)xb_str_data(s);
  size_t m = s->len - SIX_LENGTH;
  uint32_t size = xb_get_le32(p);
  if (size == SIX_RAW) {
    xb_set_str(ret, xb_str_new((const char *)p + SIX_LENGTH, m));
    return;
  }
  if ((uint64_t)size > ((uint64_t)m / SIX_GROUP_IN + 1) * SIX_GROUP_OUT) return; /* more than its bytes can give */
  unsigned char *buf = malloc(size ? size : 1);
  if (!buf) xb_gc_fatal("out of memory");
  xb_lzss_io io = {p + SIX_LENGTH, p + s->len, no_more, buf, buf, buf + size, room_filled, NULL};
  if (xb_lzss_expand(&io)) xb_set_str(ret, xb_str_new((const char *)buf, size));
  free(buf);
}

/* A file compressed or expanded: input and output through buffers of SIX_IO bytes. */
typedef struct file_io {
  xb_lzss_io io;
  xb_file in, out;
  int32_t err;
  uint64_t produced;
  unsigned char inBuf[SIX_IO], outBuf[SIX_IO];
} file_io;

static int file_fill(xb_lzss_io *io) {
  file_io *f = io->arg;
  int64_t n = xb_file_read_up_to(f->in, f->inBuf, SIX_IO, &f->err);
  if (n <= 0) return 0;
  io->in = f->inBuf;
  io->inEnd = f->inBuf + n;
  return 1;
}

static int file_flush(xb_lzss_io *io, int last) {
  XB_UNUSED(last);
  file_io *f = io->arg;
  size_t n = (size_t)(io->outAt - io->out);
  io->outAt = io->out;
  f->produced += n;
  return f->err == 0 && (!n || xb_platform_file_write(f->out, io->out, n, &f->err));
}

/* sx_FCompress() and sx_FDecompress(): the file `argv[0]` (found as SET DEFAULT and SET PATH say) into a new file
 * `argv[1]` (made in SET DEFAULT's directory): compressed after its length, or expanded from what follows its length,
 * which it must give (whole_length; else the target goes). .T. when done; FError() tells why not. */
static void file_codec(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv, int compress) {
  xb_set_logical(ret, 0);
  const xb_str *from = text_arg(argc, argv, 0), *to = text_arg(argc, argv, 1);
  if (!from || !to) return;
  char *src = xb_file_found_path(ctx, xb_str_data(from), from->len, NULL);
  char *dst = xb_file_new_path(ctx, xb_str_data(to), to->len, NULL);
  file_io *f = calloc(1, sizeof *f);
  if (!f) xb_gc_fatal("out of memory");
  int ok = xb_shared_plain_open(src, FO_READ | FO_SHARED, &f->in, &f->err);
  if (ok && xb_file_is(f->in, dst)) { /* made anew, it would be read empty */
    f->err = XB_FERR_ACCESS;
    ok = 0;
    int32_t ignored;
    xb_shared_plain_close(f->in, &ignored);
  } else if (ok && !xb_shared_plain_create(dst, FC_NORMAL, &f->out, &f->err)) {
    int32_t ignored;
    xb_shared_plain_close(f->in, &ignored);
    ok = 0;
  }
  if (ok) {
    unsigned char head[SIX_LENGTH];
    int64_t size = xb_platform_file_seek(f->in, 0, FS_END, &f->err);
    ok = size >= 0 && xb_platform_file_seek(f->in, 0, FS_SET, &f->err) >= 0;
    if (ok && compress) {
      xb_put_le32(head, (uint32_t)size); /* its low 32 bits */
      ok = xb_platform_file_write(f->out, head, SIX_LENGTH, &f->err);
    } else if (ok && xb_file_read_up_to(f->in, head, SIX_LENGTH, &f->err) != SIX_LENGTH) {
      if (!f->err) f->err = XB_FERR_FAILURE;
      ok = 0;
    }
    f->io = (xb_lzss_io){f->inBuf, f->inBuf, file_fill, f->outBuf, f->outBuf, f->outBuf + SIX_IO, file_flush, f};
    ok = ok && (compress ? xb_lzss_compress(&f->io) : xb_lzss_expand(&f->io)) && !f->err;
    if (ok && !compress && !whole_length(f->produced, xb_get_le32(head))) {
      f->err = XB_FERR_FAILURE;
      ok = 0;
    }
    int32_t closeErr = 0;
    if (!xb_shared_plain_close(f->out, &closeErr) && ok) {
      f->err = closeErr;
      ok = 0;
    }
    xb_shared_plain_close(f->in, &closeErr);
    if (!ok) xb_shared_plain_erase(dst, &closeErr); /* no target half made, or of other bytes */
  }
  ctx->env->file_error = ok ? 0 : f->err;
  xb_set_logical(ret, ok);
  free(f);
  free(src);
  free(dst);
}

void xbf_SX_FCOMPRESS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { file_codec(ctx, ret, argc, argv, 1); }

void xbf_SX_FDECOMPRESS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  file_codec(ctx, ret, argc, argv, 0);
}

/* sx_Encrypt( cString, [cPassword] ) and sx_Decrypt(): the string ciphered under the password (its first 8 bytes,
 * NULs after a shorter one), or without one under the current area's key; a value that is no string of a byte at
 * least, or no key, gives the value back. */
static void string_cipher(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv, int back) {
  if (argc < 1) return;
  *ret = argv[0];
  if (argv[0].type != XB_T_STRING || !argv[0].v.s->len) return;
  unsigned char key[XB_SIX_KEY] = {0};
  const xb_str *password = xb_db_str_arg(argc, argv, 1);
  const xb_area *a = xb_area_current(ctx);
  if (password) memcpy(key, xb_str_data(password), password->len < XB_SIX_KEY ? password->len : XB_SIX_KEY);
  else if (!a || !xb_dbf_key(a, key)) return;
  const xb_str *s = argv[0].v.s;
  xb_str *out = xb_str_alloc(s->len);
  s = argv[0].v.s;
  const unsigned char *src = (const unsigned char *)xb_str_data(s);
  unsigned char *dst = (unsigned char *)xb_str_buffer(out);
  if (back) xb_six_decrypt(src, dst, s->len, key);
  else xb_six_encrypt(src, dst, s->len, key);
  xb_set_str(ret, out);
}

void xbf_SX_ENCRYPT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { string_cipher(ctx, ret, argc, argv, 0); }

void xbf_SX_DECRYPT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { string_cipher(ctx, ret, argc, argv, 1); }

/* What a work area is: neutral values with no table (no error). */
void xbf_SX_GETLOCKS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  const xb_area *a = xb_area_current(ctx);
  if (a) xb_db_lock_list(ret, a);
}

void xbf_SX_ISFLOCKED(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  const xb_area *a = xb_area_current(ctx);
  xb_set_logical(ret, a && a->flocked);
}

void xbf_SX_ISSHARED(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  const xb_area *a = xb_area_current(ctx);
  xb_set_logical(ret, a && a->shared);
}

void xbf_SX_ISREADONLY(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  const xb_area *a = xb_area_current(ctx);
  xb_set_logical(ret, a && a->readonly);
}

/* sx_TableName(): the table's path as it was opened; "" with none (or a table of no file). */
void xbf_SX_TABLENAME(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  const xb_area *a = xb_area_current(ctx);
  xb_dbf_facts f;
  set_text(ret, a && xb_dbf_facts_of(ctx, a, &f) ? f.path : "");
}

/* sx_TableType(): 2 for an encrypted table, 1 for another DBF table, 0 with none (or another driver's). */
void xbf_SX_TABLETYPE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  const xb_area *a = xb_area_current(ctx);
  int encrypted = a ? xb_dbf_encrypted(a) : -1;
  xb_set_int(ret, encrypted < 0 ? 0 : encrypted ? 2 : 1);
}

/* sx_IDType(): the same of the current record: 2 when it is encrypted. */
void xbf_SX_IDTYPE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_set_int(ret, 0);
  xb_area *a = xb_area_record(ctx);
  if (!a) return;
  int32_t err = 0;
  int encrypted = xb_dbf_record_encrypted(ctx, a, &err);
  if (encrypted < 0 && err) xb_area_error(ctx, a, EG_READ, 1010, "", err);
  xb_set_int(ret, encrypted < 0 ? 0 : encrypted ? 2 : 1);
}

/* The record an item names: a number from 1, else the current record. */
static uint32_t record_of(const xb_area *a, const xb_item *v) {
  uint32_t recno = xb_recno_of(v && xb_is_number(v) ? xb_num_to_i64(v) : 0);
  return recno ? recno : a->recno;
}

/* sx_Rlock( [nRecord | aRecords] ): the record's lock (the current one's by default) taken, the others kept (each of
 * the array's, a logical for each); .F. with no table. */
void xbf_SX_RLOCK(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_logical(ret, 0);
  xb_area *a = xb_area_record(ctx);
  if (!a) return;
  xb_area_pin(a);
  if (argc > 0 && argv[0].type == XB_T_ARRAY) {
    const xb_array *list = argv[0].v.p;
    xb_array *done = xb_array_alloc(list->len);
    xb_set_array(ret, done);
    for (size_t k = 0; k < done->len && !a->closed && !xb_pending(ctx); ++k) {
      uint32_t recno = k < list->len ? record_of(a, &xb_array_items(list)[k]) : a->recno;
      xb_set_logical(&xb_array_items(done)[k], xb_area_lock(ctx, a, recno, 1));
    }
    for (size_t k = 0; k < done->len; ++k)
      if (xb_array_items(done)[k].type != XB_T_LOGICAL) xb_set_logical(&xb_array_items(done)[k], 0);
  } else {
    xb_set_logical(ret, xb_area_lock(ctx, a, record_of(a, argc > 0 ? &argv[0] : NULL), 1));
  }
  xb_area_unpin(a);
}

/* The lock an item names let go: a record's (a number from 1), else every lock of the area. */
static void unlock_item(xb_ctx *ctx, xb_area *a, const xb_item *v) {
  int64_t n = v && xb_is_number(v) ? xb_num_to_i64(v) : 0;
  xb_area_unlock(ctx, a, xb_recno_of(n));
}

/* sx_Unlock( [nRecord | aRecords] ): the record's lock, each of the array's, or every lock of the area. */
void xbf_SX_UNLOCK(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  xb_area *a = xb_area_current(ctx);
  if (!a) return;
  xb_area_pin(a);
  if (argc > 0 && argv[0].type == XB_T_ARRAY) {
    const xb_array *list = argv[0].v.p;
    for (size_t k = 0; k < list->len && !a->closed && !xb_pending(ctx); ++k)
      unlock_item(ctx, a, &xb_array_items(list)[k]);
  } else {
    unlock_item(ctx, a, argc > 0 ? &argv[0] : NULL);
  }
  xb_area_unpin(a);
}

/* sx_IsLocked( [nRecord] ): whether another user holds the record's lock (the current one's by default): its lock
 * taken and let go again. A lock the area holds, and every record of an exclusive table or under the file lock,
 * answers .F. and stays (the reference lets the area's own lock go). */
void xbf_SX_ISLOCKED(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_logical(ret, 0);
  xb_area *a = xb_area_record(ctx);
  if (!a) return;
  uint32_t recno = record_of(a, argc > 0 ? &argv[0] : NULL);
  if (xb_area_has_lock(a, recno)) return;
  xb_area_pin(a);
  if (xb_area_lock(ctx, a, recno, 1)) {
    if (!a->closed) xb_area_unlock(ctx, a, recno);
  } else {
    xb_set_logical(ret, !xb_pending(ctx));
  }
  xb_area_unpin(a);
}

/* The current record's changes not written dropped in `a` (a record appended and not written: blank again), and with
 * `children` in the areas its relations lead to. Whether done (a DBF table's). */
static int rollback(xb_ctx *ctx, xb_area *a, int children) {
  if (!xb_dbf_rollback(ctx, a)) return 0;
  xb_dbf_facts f;
  a->touched = xb_dbf_facts_of(ctx, a, &f) && f.dirty;
  if (a->endValues) {
    free(a->endValues);
    a->endValues = NULL;
  }
  for (uint32_t k = 0; children && k < a->nrelations; ++k) {
    xb_area *child = xb_area_at(ctx, a->relations[k]->child);
    if (!child || !rollback(ctx, child, 1)) break;
  }
  return 1;
}

/* sx_Rollback( [nArea] ): in the current area, or area nArea; with 0, the current one and the areas its relations
 * lead to. */
void xbf_SX_ROLLBACK(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  int64_t n = argc > 0 && xb_is_number(&argv[0]) ? xb_num_to_i64(&argv[0]) : -1;
  xb_area *a = n > 0 ? xb_area_at(ctx, xb_area_number(n)) : xb_area_current(ctx);
  xb_set_logical(ret, a && rollback(ctx, a, n == 0));
}

/* The memo file written again (sx_MemoPack( [nBlockSize], [bEval], [nEvery] )): an exclusive table's, which its
 * READONLY opening or its sharing refuses with their errors; bEval runs before and after. */
void xbf_SX_MEMOPACK(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_logical(ret, 0);
  xb_area *a = xb_area_record(ctx);
  if (!a || !xb_area_writable(ctx, a) || !xb_area_exclusive(ctx, a)) return;
  const xb_item *block = argc > 1 && argv[1].type == XB_T_BLOCK ? &argv[1] : NULL;
  xb_item r;
  xb_set_nil(&r);
  xb_gc_root_push(ctx, &r);
  xb_area_pin(a);
  int32_t err = 0;
  int ok = (!block || xb_area_eval(ctx, a, block, &r)) && !a->closed && xb_area_cold(ctx, a) && !a->closed;
  int packed = ok ? xb_dbf_memo_pack(ctx, a, &err) : 0;
  if (ok && !packed) xb_area_error(ctx, a, EG_WRITE, 1011, "", err);
  ok = packed > 0 && !a->closed && (!block || xb_area_eval(ctx, a, block, &r));
  xb_area_unpin(a);
  xb_gc_root_pop(ctx, 1);
  xb_set_logical(ret, ok);
}

/* What the next openings take, by driver (xb_env.pendingOpen): a password's key, a trigger; and the innermost opening
 * whose PREUSE event runs. */
typedef struct pending_entry {
  const xb_rdd *rdd;
  int keyed;
  unsigned char key[XB_SIX_KEY];
  const xb_funcref *trigger;
} pending_entry;
struct xb_pending_open {
  xb_six_opening *opening;
  uint32_t n;
  pending_entry at[];
};

/* The flow's entry of driver `rdd`, made when `add` (else NULL for none). */
static pending_entry *pending_of(xb_ctx *ctx, const xb_rdd *rdd, int add) {
  struct xb_pending_open *p = ctx->env->pendingOpen;
  for (uint32_t i = 0; p && i < p->n; ++i)
    if (p->at[i].rdd == rdd) return &p->at[i];
  if (!add) return NULL;
  uint32_t n = p ? p->n : 0;
  p = realloc(p, sizeof *p + (n + 1) * sizeof p->at[0]);
  if (!p) xb_gc_fatal("out of memory");
  if (!n) p->opening = NULL;
  memset(&p->at[n], 0, sizeof p->at[n]);
  p->at[n].rdd = rdd;
  p->n = n + 1;
  ctx->env->pendingOpen = p;
  return &p->at[n];
}

/* A trigger's function by name: a function of the program's or the runtime's, NULL for none. */
static const xb_funcref *trigger_named(const xb_str *name) {
  const xb_symbol_entry *e = name && name->len ? xb_symbol_find(xb_str_data(name), name->len) : NULL;
  return e ? &e->ref : NULL;
}

int xb_six_call(xb_ctx *ctx, const xb_funcref *fn, int event, uint32_t area, uint32_t field, xb_item *value) {
  if (xb_pending(ctx)) return 1; /* the flow unwinds: no program code now */
  xb_item args[4], r;
  xb_set_int(&args[0], event);
  xb_set_int(&args[1], area);
  xb_set_int(&args[2], field);
  xb_set_nil(&args[3]);
  xb_set_nil(&r);
  for (int i = 0; i < 4; ++i) xb_gc_root_push(ctx, &args[i]);
  xb_gc_root_push(ctx, &r);
  if (value) xb_set_ptr(&args[3], XB_T_CELL, xb_cell_new(ctx, value));
  xb_funcref_call(ctx, &r, fn, value ? 4 : 3, args);
  if (value) xb_ref_load(ctx, XB_T_CELL, args[3].v.p, value);
  int ok = !xb_pending(ctx) && r.type == XB_T_LOGICAL && r.v.l;
  xb_gc_root_pop(ctx, 5);
  return ok;
}

int xb_six_trigger(xb_ctx *ctx, xb_area *a, int event, uint32_t field, xb_item *value) {
  if (!xb_six_triggered(a)) return 1;
  xb_area_pin(a);
  int ok = xb_six_call(ctx, a->trigger, event, a->number, field, value) && !a->closed;
  xb_area_unpin(a);
  return ok;
}

int xb_six_preuse(xb_ctx *ctx, const xb_rdd *rdd, xb_six_opening *o, xb_item *name) {
  pending_entry *e = pending_of(ctx, rdd, 0);
  o->rdd = rdd;
  o->trigger = e ? e->trigger : NULL;
  o->on = o->trigger != NULL;
  o->outer = NULL;
  if (!o->trigger) return 1;
  e->trigger = NULL;
  struct xb_pending_open *p = ctx->env->pendingOpen;
  o->outer = p->opening;
  p->opening = o;
  xb_item given = *name;
  xb_gc_root_push(ctx, &given);
  int ok = xb_six_call(ctx, o->trigger, EVENT_PREUSE, ctx->env->areaCurrent, 0, name);
  if (name->type != XB_T_STRING) *name = given; /* no name: the one given */
  xb_gc_root_pop(ctx, 1);
  if (!ok) xb_six_opened(ctx, o, NULL);
  return ok;
}

/* sx_SetPass()'s pending password of driver `rdd` into `key`, taken: 0 for none. */
static int take_password(xb_ctx *ctx, const xb_rdd *rdd, unsigned char *key) {
  pending_entry *e = pending_of(ctx, rdd, 0);
  if (!e || !e->keyed) return 0;
  memcpy(key, e->key, XB_SIX_KEY);
  e->keyed = 0;
  return 1;
}

void xb_six_opened(xb_ctx *ctx, xb_six_opening *o, xb_area *a) {
  struct xb_pending_open *p = ctx->env->pendingOpen;
  if (p && p->opening == o) p->opening = o->outer;
  if (!a) return;
  unsigned char key[XB_SIX_KEY];
  int32_t err = 0;
  xb_area_pin(a);
  if (take_password(ctx, o->rdd, key) && !xb_dbf_set_key(ctx, a, key, &err) && err)
    xb_area_error(ctx, a, EG_WRITE, 1011, "", err);
  a->trigger = o->trigger;
  a->triggerOn = o->trigger && o->on;
  if (!a->closed) xb_six_trigger(ctx, a, EVENT_POSTUSE, 0, NULL);
  xb_area_unpin(a);
}

int xb_six_created(xb_ctx *ctx, const xb_rdd *rdd, const char *path, int opens) {
  pending_entry *e = pending_of(ctx, rdd, 0);
  int32_t err = 0;
  if (!e || !e->keyed) return 1;
  if (!opens) e->keyed = 0; /* else the opening that follows takes it */
  if (!path || xb_dbf_mark_encrypted(path, &err)) return 1;
  xb_error_of(ctx, rdd->name, EG_CREATE, 1004, "", path, err, 0, 0, NULL, 0, NULL);
  return 0;
}

/* sx_SetTrigger( nAction, [cTrigger], [cDriver] ): TRIGGER_ENABLE, TRIGGER_DISABLE, TRIGGER_REMOVE or TRIGGER_INSTALL
 * (cTrigger: a function's name; one of none removes it) on the current area (while a PREUSE event runs, on the
 * table that opens), giving its trigger's name before ("" for none); TRIGGER_PENDING: cTrigger for the next table
 * USE opens with cDriver (the default driver without it; "" none), giving "". */
void xbf_SX_SETTRIGGER(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  set_text(ret, "");
  if (argc < 1 || !xb_is_number(&argv[0])) return;
  int64_t action = xb_num_to_i64(&argv[0]);
  const xb_str *name = xb_db_str_arg(argc, argv, 1);
  if (action == TRIGGER_PENDING) {
    if (!name) return;
    const xb_rdd *rdd = xb_db_driver_arg(ctx, argc, argv, 2);
    if (!rdd) {
      xb_error_of(ctx, XB_DBCMD, EG_ARG, 2019, "SX_SETTRIGGER", NULL, 0, 0, argc, argv, 0, NULL);
      return;
    }
    pending_of(ctx, rdd, 1)->trigger = trigger_named(name);
    return;
  }
  xb_area *a = xb_area_current(ctx);
  xb_six_opening *o = !a && ctx->env->pendingOpen ? ctx->env->pendingOpen->opening : NULL;
  if (!a && !o) return;
  const xb_funcref **trigger = a ? &a->trigger : &o->trigger;
  int *on = a ? &a->triggerOn : &o->on;
  set_text(ret, *trigger ? (*trigger)->name : "");
  switch (action) {
  case TRIGGER_ENABLE: *on = *trigger != NULL; break;
  case TRIGGER_DISABLE: *on = 0; break;
  case TRIGGER_REMOVE:
    *trigger = NULL;
    *on = 0;
    break;
  case TRIGGER_INSTALL:
    if (name) {
      *trigger = trigger_named(name);
      *on = *trigger != NULL;
    }
    break;
  default: break;
  }
}

/* sx_SetPass( cPassword ): the current area's key (its records read and written under it; "" none): whether it took
 * it. sx_SetPass( cPassword, nMode, [cDriver] ): the password of the next table USE opens or dbCreate() makes with
 * cDriver (the default driver without it; "" none): whether there is such a driver. sx_SetPass( 1, "" ): the current
 * area's key (NIL: none). */
void xbf_SX_SETPASS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_logical(ret, 0);
  const xb_str *password = xb_db_str_arg(argc, argv, 0);
  unsigned char key[XB_SIX_KEY];
  if (argc == 1 && password) {
    xb_area *a = xb_area_current(ctx);
    if (!a) return;
    if (password->len) xb_six_password_key(xb_str_data(password), password->len, key);
    int32_t err = 0;
    xb_area_pin(a);
    int ok = xb_dbf_takes_key(a) && xb_area_cold(ctx, a) && !a->closed && /* the record's change written first */
             xb_dbf_set_key(ctx, a, password->len ? key : NULL, &err);
    if (!ok && err) xb_area_error(ctx, a, EG_WRITE, 1011, "", err);
    xb_area_unpin(a);
    xb_set_logical(ret, ok);
  } else if (argc >= 2 && argc <= 4 && password && xb_is_number(&argv[1]) &&
             (argc < 3 || argv[2].type == XB_T_STRING) && (argc < 4 || xb_is_number(&argv[3]))) {
    const xb_rdd *rdd = xb_db_driver_arg(ctx, argc, argv, 2);
    if (!rdd) return;
    pending_entry *e = pending_of(ctx, rdd, 1);
    e->keyed = password->len > 0;
    if (e->keyed) xb_six_password_key(xb_str_data(password), password->len, e->key);
    xb_set_logical(ret, 1);
  } else if (argc == 2 && xb_is_number(&argv[0]) && argv[1].type == XB_T_STRING) {
    const xb_area *a = xb_area_current(ctx);
    if (!a) return;
    xb_set_nil(ret);
    if (xb_num_to_i64(&argv[0]) == 1 && xb_dbf_key(a, key)) xb_set_str(ret, xb_str_new((const char *)key, sizeof key));
  }
}

/* sx_DbfEncrypt( [cPassword] ), sx_DbfDecrypt( [cPassword] ): every record of the current area's table written again
 * encrypted (under the password's key, else the area's) or plain (under the area's key, else the password's), and
 * the table marked so; the table must be exclusive and writable, of plain fields. Whether the table is now encrypted
 * (decrypted). */
static void table_cipher(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv, int on) {
  xb_set_logical(ret, 0);
  xb_area *a = xb_area_record(ctx);
  int encrypted = a ? xb_dbf_encrypted(a) : -1;
  if (encrypted < 0) return;
  if (encrypted == on) {
    xb_set_logical(ret, 1);
    return;
  }
  if (a->shared || a->readonly || !xb_dbf_takes_key(a)) return;
  const xb_str *password = text_arg(argc, argv, 0);
  unsigned char key[XB_SIX_KEY], given[XB_SIX_KEY];
  int keyed = xb_dbf_key(a, key);
  if (password) xb_six_password_key(xb_str_data(password), password->len, given);
  if (password && (on || !keyed)) memcpy(key, given, sizeof key);
  else if (!keyed) return;
  int32_t err = 0;
  xb_area_pin(a);
  int ok = xb_area_cold(ctx, a) && !a->closed;
  if (ok && !((on || xb_dbf_set_key(ctx, a, key, &err)) && xb_dbf_crypt(ctx, a, on, key, &err))) {
    xb_area_error(ctx, a, EG_WRITE, 1011, "", err);
    ok = 0;
  }
  xb_area_unpin(a);
  xb_set_logical(ret, ok);
}

void xbf_SX_DBFENCRYPT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  table_cipher(ctx, ret, argc, argv, 1);
}

void xbf_SX_DBFDECRYPT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  table_cipher(ctx, ret, argc, argv, 0);
}

/* A semaphore's file: the name given (its ASCII letters in lower case, ".sem" added when it has no extension), or
 * the name of the order its arguments name in the current area (0 or none: the controlling one), found as SET
 * DEFAULT and SET PATH say. Malloc'ed, NULL for none. */
static char *sem_path(xb_ctx *ctx, uint32_t argc, xb_item *argv) {
  const xb_str *given = text_arg(argc, argv, 0);
  const char *name = given ? xb_str_data(given) : NULL;
  size_t len = given ? given->len : 0;
  xb_area *a = given ? NULL : xb_area_current(ctx);
  uint32_t n = a ? xb_order_arg(ctx, a, argc, argv, 0) : 0;
  if (n) {
    name = a->orders[n - 1]->name;
    len = strlen(name);
  }
  if (!name) return NULL;
  char *lower = malloc(len + 1);
  if (!lower) xb_gc_fatal("out of memory");
  for (size_t i = 0; i < len; ++i) lower[i] = xb_ascii_lower(name[i]);
  char *path = xb_file_found_path(ctx, lower, len, ".sem");
  free(lower);
  return path;
}

/* Opens a semaphore's file exclusive (made when it is not there with `create`), tried again a while when another
 * program or flow has it. */
static int sem_open(const char *path, int create, xb_shared **s, int32_t *err) {
  for (int tries = 1;; ++tries) {
    if (xb_shared_open(path, 0, 1, create ? XB_SHARED_KEEP : 0, s, err)) return 1;
    if ((*err != XB_FERR_SHARING && *err != XB_FERR_LOCKED && *err != XB_FERR_ACCESS) || tries == SEM_TRIES) return 0;
    xb_shared_pause(SEM_PAUSE_MS);
  }
}

/* A semaphore's count of users (its file's first 2 bytes, a signed 16-bit little-endian number) changed by `step`:
 * the count after, -1 after a failure. A new file (made by sx_MakeSem()) starts at 0; the last user's sx_KillSem()
 * erases it. */
static int64_t sem_count(xb_ctx *ctx, uint32_t argc, xb_item *argv, int step) {
  char *path = sem_path(ctx, argc, argv);
  if (!path) return -1;
  xb_shared *s;
  int32_t err = 0;
  int64_t users = -1;
  if (sem_open(path, step > 0, &s, &err)) {
    unsigned char count[2];
    int64_t n = xb_file_read_up_to_at(xb_shared_handle(s), 0, count, sizeof count, &err);
    if (n == 0 && step > 0) xb_put_le16(count, 0);
    if (n == sizeof count || (n == 0 && step > 0)) {
      users = (int16_t)xb_get_le16(count) + step;
      xb_put_le16(count, (uint16_t)users);
      if (!xb_platform_file_write_at(xb_shared_handle(s), 0, count, sizeof count, &err)) users = -1;
    }
    int32_t ignored;
    xb_shared_close(s, &ignored);
    if (users == 0 && step < 0) xb_shared_plain_erase(path, &ignored);
  }
  free(path);
  return users;
}

/* sx_MakeSem( [cName | nOrder] ), sx_KillSem(): a user more (less) of the semaphore: their count after, -1 when the
 * semaphore's file cannot be had. sx_IsSem(): whether its file is there and can be had. */
void xbf_SX_MAKESEM(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_int(ret, sem_count(ctx, argc, argv, 1));
}

void xbf_SX_KILLSEM(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_int(ret, sem_count(ctx, argc, argv, -1));
}

void xbf_SX_ISSEM(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_logical(ret, 0);
  char *path = sem_path(ctx, argc, argv);
  xb_shared *s;
  int32_t err = 0;
  if (path && sem_open(path, 0, &s, &err)) {
    xb_shared_close(s, &err);
    xb_set_logical(ret, 1);
  }
  free(path);
}

/* The file of the order the arguments name in the current area (sx_ROXLock() and the others: 0 is none, none the
 * controlling order), NULL for none. */
static xb_order_bag *rox_bag(xb_ctx *ctx, xb_area **area, uint32_t argc, xb_item *argv) {
  xb_area *a = *area = xb_area_current(ctx);
  uint32_t n = a ? xb_order_arg(ctx, a, argc, argv, 1) : 0;
  return n && a->orders[n - 1]->bag->bag ? a->orders[n - 1]->bag : NULL;
}

/* sx_ROXLock( [xOrder], [cBag] ): the read lock of the order's file held for the program, across its operations,
 * until sx_ROXUnlock() (holds count; the file's close lets them go): other users may read it, none may change it
 * meanwhile (their changes wait). Whether it is held. */
void xbf_SX_ROXLOCK(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_area *a;
  xb_order_bag *b = rox_bag(ctx, &a, argc, argv);
  int32_t err = 0;
  int held = b && b->format->hold(ctx, b->bag, 0, &err);
  if (held) ++b->rox;
  else if (b && err) xb_area_error(ctx, a, EG_LOCK, 1038, "", err);
  xb_set_logical(ret, held);
}

void xbf_SX_ROXUNLOCK(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  xb_area *a;
  xb_order_bag *b = rox_bag(ctx, &a, argc, argv);
  int32_t err = 0;
  if (!b || !b->rox) return;
  --b->rox;
  if (!b->format->let_go(ctx, b->bag, &err)) xb_area_error(ctx, a, EG_WRITE, 1011, "", err);
}

/* sx_IsMyROX( [xOrder], [cBag] ): whether the program holds the order file's read lock; sx_IsROXLock(): whether
 * anyone does (or a change of another user holds the file now). */
void xbf_SX_ISMYROX(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_area *a;
  const xb_order_bag *b = rox_bag(ctx, &a, argc, argv);
  xb_set_logical(ret, b && b->rox);
}

void xbf_SX_ISROXLOCK(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_area *a;
  const xb_order_bag *b = rox_bag(ctx, &a, argc, argv);
  int32_t err = 0;
  xb_set_logical(ret, b && (b->rox || (b->format->busy && b->format->busy(b->bag, &err))));
}

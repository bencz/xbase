/* What the information functions tell of a work area's table, its records and fields (dbInfo(), dbRecordInfo(),
 * dbFieldInfo(), AFields(); dbinfo.ch), and the copies of a field into a file and back (dbFileGet(), dbFilePut()).
 * dbOrderInfo() is with the order functions (rdd/ordcmd.c). */
#include "rdd/rdd.h"

#include "rdd/flex.h"
#include "rdd/index.h"
#include "rdd/memo.h"

#include "core/file.h"
#include "core/shared_file.h"

#include "dbinfo.ch"
#include "dbstruct.ch"
#include "fileio.ch"
#include "set.ch"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void set_text(xb_item *ret, const char *s) { xb_set_str(ret, xb_str_new(s, strlen(s))); }

/* An information function's argument error (a code that is not a number, ...): DBCMD/`subcode`. */
static void info_arg_error(xb_ctx *ctx, int32_t subcode, const char *fn, uint32_t argc, xb_item *argv) {
  xb_error_of(ctx, XB_DBCMD, EG_ARG, subcode, fn, NULL, 0, 0, argc, argv, 0, NULL);
}

/* A code the driver does not know: its Operation not supported (no operation, as Clipper's). */
static void unsupported(xb_ctx *ctx, const xb_area *a) {
  xb_error_of(ctx, a->rdd->name, EG_UNSUPPORTED, 0, "", NULL, 0, 0, 0, NULL, 0, NULL);
}

/* The runtime's version as dbInfo() tells it, with the driver's name when `detailed`. */
static void version(xb_item *ret, const char *driver, int detailed) {
  char text[64];
  int n = snprintf(text, sizeof text, "%d.%d.%d", XB_VERSION_MAJOR, XB_VERSION_MINOR, XB_VERSION_PATCH);
  if (detailed && n > 0 && (size_t)n < sizeof text) snprintf(text + n, sizeof text - (size_t)n, " (%s)", driver);
  set_text(ret, text);
}

/* A block number (a BLOB pointer) of an argument: 0 for none or what is not one. */
static uint32_t pointer_of(const xb_item *v) {
  int64_t n = v && xb_is_number(v) ? xb_num_to_i64(v) : 0;
  return n > 0 && n <= UINT32_MAX ? (uint32_t)n : 0;
}

/* A pointer as Clipper gives it: an integer of 10 columns (stored so in an array: rdd/flex.h). */
static void set_pointer(xb_item *r, uint32_t block) {
  xb_set_int(r, block);
  r->width = XB_NUM_WIDTH;
}

/* Element `k` (0-based) of dbInfo()'s argument array `x`, NULL past it. */
static const xb_item *element(uint32_t argc, const xb_item *argv, size_t k) {
  const xb_array *list = argc > 1 && argv[1].type == XB_T_ARRAY ? argv[1].v.p : NULL;
  return list && k < list->len ? &xb_array_items(list)[k] : NULL;
}

/* The part of a string BLOBGet() and BLOBDirectGet() give, as Clipper's: from byte `start` (none or 0: the first; a
 * negative one counted from the end, before the first: nothing), `count` bytes (none, 0 or negative: to the end). */
static void cut(xb_item *v, const xb_item *start, const xb_item *count) {
  if (v->type != XB_T_STRING) return;
  const xb_str *s = v->v.s;
  int64_t from = start && xb_is_number(start) ? xb_num_to_i64(start) : 0;
  int64_t n = count && xb_is_number(count) ? xb_num_to_i64(count) : 0;
  int64_t len = (int64_t)s->len;
  if (from < 0) from = from < -len ? len : len + from;
  else if (from > 0) from = from - 1 < len ? from - 1 : len;
  size_t take = (size_t)(len - from);
  if (n > 0 && (uint64_t)n < take) take = (size_t)n;
  if (take != s->len) xb_set_str(v, xb_str_new(xb_str_data(s) + from, take));
}

/* The value of the memo at `block` into `r` (0: ""), the area's read error raised when it cannot be read. */
static int value_at(xb_ctx *ctx, const xb_area *a, const xb_dbf_facts *f, uint32_t block, xb_item *r) {
  int32_t err = 0;
  if (f->memoFormat->read(ctx, f->memo, block, r, &err)) return 1;
  xb_set_nil(r);
  xb_area_error(ctx, a, EG_READ, 1010, "", err);
  return 0;
}

/* `v` stored in place of the memo at `old` (a value the format does not hold: the driver's Operation not supported, as
 * for a memo field), or as the root (`root`); its block in *block. 0 after an error (raised). */
static int store(xb_ctx *ctx, const xb_area *a, const xb_dbf_facts *f, uint32_t old, const xb_item *v, int root,
                 uint32_t *block) {
  uint32_t type;
  unsigned char *bytes;
  size_t n;
  if (!xb_flex_encode(v, xb_fpt_room(f->memo), &type, &bytes, &n)) {
    xb_area_flex_refused(ctx, a, f);
    return 0;
  }
  int32_t err = 0;
  int ok = root ? xb_fpt_put_root(f->memo, type, bytes, n, block, &err)
                : xb_fpt_put(f->memo, old, type, bytes, n, block, &err);
  free(bytes);
  if (!ok) xb_area_error(ctx, a, EG_WRITE, 1011, "", err);
  return ok;
}

static int write_out(xb_ctx *ctx, const char *driver, const xb_str *name, int append, const void *p, size_t n);
static xb_str *read_in(xb_ctx *ctx, const char *driver, const xb_str *name, const char *fn);

/* dbInfo()'s DBI_BLOB_ codes (blob.ch's BLOBDirect*() and BLOBRoot*()) on a FlexFile memo file: values by pointer
 * (block numbers) without a field, and the root, a value the file keeps for the program. NIL for an area without one
 * (DBT memos), as Clipper's DBFNTX. `a` pinned by the caller: an error's handler may close it. */
static void blob_info(xb_ctx *ctx, xb_area *a, int64_t info, uint32_t argc, xb_item *argv, xb_item *ret) {
  xb_dbf_facts f;
  xb_memo *m = xb_area_flex(ctx, a, &f);
  if (!m) return;
  const xb_item *x = argc > 1 ? &argv[1] : NULL;
  uint32_t block = 0, type = 0, len = 0;
  int32_t err = 0;
  switch (info) {
  case DBI_BLOB_DIRECT_GET: /* { nPointer, [nStart], [nCount] } */
    if (value_at(ctx, a, &f, pointer_of(element(argc, argv, 0)), ret))
      cut(ret, element(argc, argv, 1), element(argc, argv, 2));
    break;
  case DBI_BLOB_DIRECT_PUT: /* { nOldPointer, xValue }: the new pointer, 0 for "" */
    if (xb_area_writable(ctx, a) && element(argc, argv, 1) &&
        store(ctx, a, &f, pointer_of(element(argc, argv, 0)), element(argc, argv, 1), 0, &block))
      set_pointer(ret, block);
    break;
  case DBI_BLOB_DIRECT_EXPORT: { /* { nPointer, cFile, nMode } */
    const xb_item *file = element(argc, argv, 1), *mode = element(argc, argv, 2);
    unsigned char *p = NULL;
    size_t n = 0;
    if (!file || file->type != XB_T_STRING) break;
    block = pointer_of(element(argc, argv, 0));
    if (block && !xb_fpt_payload(m, block, &type, &p, &n, &err)) {
      xb_area_error(ctx, a, EG_READ, 1010, "", err);
      break;
    }
    int append = mode && xb_is_number(mode) && xb_num_to_i64(mode) == BLOB_EXPORT_APPEND;
    xb_set_logical(ret, write_out(ctx, a->rdd->name, file->v.s, append, p, n));
    free(p);
    break;
  }
  case DBI_BLOB_DIRECT_IMPORT: { /* { nOldPointer, cFile }: the new pointer */
    const xb_item *file = element(argc, argv, 1);
    if (!file || file->type != XB_T_STRING || !xb_area_writable(ctx, a)) break;
    xb_item bytes;
    xb_set_nil(&bytes);
    xb_gc_root_push(ctx, &bytes);
    xb_str *s = read_in(ctx, a->rdd->name, file->v.s, "DBINFO");
    if (s) xb_set_str(&bytes, s);
    if (s && !a->closed && store(ctx, a, &f, pointer_of(element(argc, argv, 0)), &bytes, 0, &block))
      set_pointer(ret, block);
    xb_gc_root_pop(ctx, 1);
    break;
  }
  case DBI_BLOB_ROOT_GET:
    if (!xb_fpt_root(m, &block, &err)) xb_area_error(ctx, a, EG_READ, 1010, "", err);
    else if (block) value_at(ctx, a, &f, block, ret);
    break;
  case DBI_BLOB_ROOT_PUT: /* shared, under the root's lock (Lock required, as Clipper's) */
    if (!xb_area_writable(ctx, a)) break;
    if (!xb_fpt_root_held(m)) xb_area_error(ctx, a, EG_UNLOCKED, 1022, "", 0);
    else xb_set_logical(ret, x && store(ctx, a, &f, 0, x, 1, &block));
    break;
  case DBI_BLOB_ROOT_LOCK:
  case DBI_BLOB_ROOT_UNLOCK: xb_set_logical(ret, xb_fpt_lock_root(m, info == DBI_BLOB_ROOT_LOCK, &err)); break;
  case DBI_BLOB_DIRECT_LEN: /* a value's stored length, its type's letter as Clipper's ("?" for none) */
  case DBI_BLOB_DIRECT_TYPE:
    block = pointer_of(x);
    if (block && !xb_fpt_head(m, block, &type, &len, &err)) block = len = 0; /* no memo of the file: none */
    if (info == DBI_BLOB_DIRECT_LEN) xb_set_int(ret, len);
    else set_text(ret, block ? xb_flex_type_letter(type) : "?");
    break;
  case DBI_BLOB_INTEGRITY:
  case DBI_BLOB_RECOVER: { /* whether the free list is sound; RECOVER writes it again with its sound areas (NIL) */
    int sound = 0;
    int recover = info == DBI_BLOB_RECOVER;
    if (recover && !xb_area_writable(ctx, a)) break;
    if (!xb_fpt_sound(m, recover, &sound, &err)) xb_area_error(ctx, a, recover ? EG_WRITE : EG_READ,
                                                                recover ? 1011 : 1010, "", err);
    else if (!recover) xb_set_logical(ret, sound);
    break;
  }
  default: break; /* DBI_BLOB_OFFSET: NIL, as Clipper's */
  }
}

/* dbInfo( nInfo, [xNew] ): what dbinfo.ch's DBI_ codes tell of the current area's table (xNew changes nothing; it
 * asks for the detailed version of DBI_DB_VERSION and DBI_RDD_VERSION when 1), and the values by pointer of a FlexFile
 * memo file (DBI_BLOB_*: blob_info, xNew their arguments); a code of none, NIL. What only a DBF table has (its path,
 * handles, memo file) is NIL for a table of another driver, but DBFBLOB's memo file. */
void xbf_DBINFO(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  if (argc < 1 || !xb_is_number(&argv[0])) {
    info_arg_error(ctx, 1034, "DBINFO", argc, argv);
    return;
  }
  xb_area *a = xb_db_record(ctx, "DBINFO");
  if (!a) return;
  xb_dbf_facts f;
  int dbf = xb_dbf_facts_of(ctx, a, &f);
  int memo = dbf || xb_blob_facts_of(a, &f);
  int64_t info = xb_num_to_i64(&argv[0]);
  int detailed = argc > 1 && xb_is_number(&argv[1]) && xb_num_to_i64(&argv[1]) == 1;
  switch (info) {
  case DBI_ISDBF:
  case DBI_CANPUTREC: xb_set_logical(ret, dbf); break;
  case DBI_GETHEADERSIZE: xb_set_int(ret, a->rdd->header_size(ctx, a)); break;
  case DBI_LASTUPDATE: xb_set_date(ret, a->rdd->last_update(ctx, a)); break;
  case DBI_GETRECSIZE: xb_set_int(ret, a->rdd->record_size(ctx, a)); break;
  case DBI_GETLOCKARRAY: xb_db_lock_list(ret, a); break;
  case DBI_TABLEEXT: set_text(ret, a->rdd->ext); break;
  case DBI_FULLPATH:
    if (dbf) set_text(ret, f.path);
    break;
  case DBI_ISFLOCK: xb_set_logical(ret, a->flocked); break;
  case DBI_CHILDCOUNT: xb_set_int(ret, a->nrelations); break;
  case DBI_FILEHANDLE:
    if (dbf) xb_set_int(ret, (int64_t)f.handle);
    break;
  case DBI_BOF: xb_set_logical(ret, a->bof); break;
  case DBI_EOF: xb_set_logical(ret, xb_area_eof_shown(a)); break;
  case DBI_DBFILTER: *ret = a->filter_text; break;
  case DBI_FOUND: xb_set_logical(ret, a->found); break;
  case DBI_FCOUNT: xb_set_int(ret, a->nfields); break;
  case DBI_LOCKCOUNT: xb_set_int(ret, a->nlocks); break;
  case DBI_VALIDBUFFER:
    if (dbf) xb_set_logical(ret, f.loaded);
    break;
  case DBI_ALIAS: set_text(ret, a->alias); break;
  case DBI_SHARED: xb_set_logical(ret, a->shared); break;
  case DBI_MEMOEXT:
    if (memo) set_text(ret, f.memoExt);
    break;
  case DBI_MEMOHANDLE:
    if (memo && f.hasMemo) xb_set_int(ret, (int64_t)f.memoHandle);
    break;
  case DBI_MEMOBLOCKSIZE:
    if (memo && f.hasMemo) xb_set_int(ret, f.memoBlock);
    break;
  case DBI_LOCKSCHEME:
    if (dbf) xb_set_int(ret, a->scheme ? a->scheme->number : xb_lock_scheme_default(a->rdd));
    break;
  case DBI_DB_VERSION: version(ret, "DBF", detailed); break;
  case DBI_RDD_VERSION: version(ret, a->rdd->name, detailed); break;
  default: /* NIL for the other codes and none */
    xb_area_pin(a);
    blob_info(ctx, a, info, argc, argv, ret);
    xb_area_unpin(a);
    break;
  }
}

/* The record of argument `k` (NIL or none: the current one), 0 for one that is not a number. */
static int record_arg(const xb_area *a, uint32_t argc, const xb_item *argv, uint32_t k, uint32_t *recno) {
  if (argc <= k || argv[k].type == XB_T_NIL) {
    *recno = a->recno;
    return 1;
  }
  if (!xb_is_number(&argv[k])) return 0;
  int64_t n = xb_num_to_i64(&argv[k]);
  *recno = n > 0 && n <= UINT32_MAX ? (uint32_t)n : 0;
  return 1;
}

/* Whether record `recno` is deleted: the current record's mark, another's read from the table (the current record's
 * change written first), the driver left on the current record again. -1 after an error (raised). */
static int deleted_at(xb_ctx *ctx, xb_area *a, uint32_t recno) {
  if (recno == a->recno) return xb_area_load(ctx, a) && !a->closed ? a->rdd->deleted(ctx, a) : -1;
  if (!recno || recno > a->rdd->lastrec(ctx, a, recno)) return 0;
  int32_t err = 0;
  xb_area_pin(a);
  int ok = xb_area_cold(ctx, a) && !a->closed;
  if (ok && !a->rdd->flush(ctx, a, 0, &err)) {
    xb_area_error(ctx, a, EG_WRITE, 1011, "", err);
    ok = 0;
  }
  int deleted = 0;
  if (ok && a->rdd->go(ctx, a, recno, &err) && a->rdd->load(ctx, a, &err)) {
    deleted = a->rdd->deleted(ctx, a);
  } else if (ok) {
    ok = 0;
    xb_area_error(ctx, a, EG_READ, 1010, "", err);
  }
  int32_t ignored = 0;
  if (!a->closed) a->rdd->go(ctx, a, a->recno, &ignored);
  xb_area_unpin(a);
  return ok ? deleted : -1;
}

/* dbRecordInfo( nInfo, [nRecord], [xNew] ): what dbinfo.ch's DBRI_ codes tell of the record (the current one by
 * default; xNew changes nothing): its deleted mark, whether the area holds its lock, the record's length, its number,
 * whether it changed since it was written; a code of none, NIL. */
void xbf_DBRECORDINFO(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_area *a = argc > 0 && xb_is_number(&argv[0]) ? xb_db_record(ctx, "DBRECORDINFO") : NULL;
  uint32_t recno = 0;
  if (a && !record_arg(a, argc, argv, 1, &recno)) a = NULL;
  if (!a) {
    if (!xb_pending(ctx)) info_arg_error(ctx, 1032, "DBRECORDINFO", argc, argv);
    return;
  }
  xb_dbf_facts f;
  switch (xb_num_to_i64(&argv[0])) {
  case DBRI_DELETED: {
    int deleted = deleted_at(ctx, a, recno);
    if (deleted >= 0) xb_set_logical(ret, deleted);
    break;
  }
  case DBRI_LOCKED: xb_set_logical(ret, xb_area_has_lock(a, recno)); break;
  case DBRI_RECSIZE: xb_set_int(ret, a->rdd->record_size(ctx, a)); break;
  case DBRI_RECNO: xb_set_int(ret, recno); break;
  case DBRI_UPDATED: xb_set_logical(ret, recno == a->recno && xb_dbf_facts_of(ctx, a, &f) && f.dirty); break;
  default: break;
  }
}

/* The 0-based field of a number argument, -1 for none of the area's. */
static int64_t field_of(const xb_area *a, const xb_item *v) {
  int64_t n = xb_num_to_i64(v);
  return n >= 1 && n <= a->nfields ? n - 1 : -1;
}

/* dbFieldInfo( nInfo, nField, [xNew] ): what dbstruct.ch's DBS_ codes (the field's name, type, length, decimals; NIL
 * for a field of none) and dbinfo.ch's DBS_BLOB_ codes tell of the field: of a memo of a FlexFile memo file, its value
 * (a string's bytes from nStart, nCount of them, xNew being { [nStart], [nCount] }: cut), its stored length, its
 * type's letter as DBI_BLOB_DIRECT_TYPE gives it and its block (DBS_BLOB_POINTER, which the BLOBDirect*() functions
 * take). Another code, and a BLOB code of another field, are Operation not supported, as Clipper's. */
void xbf_DBFIELDINFO(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  if (argc < 2 || !xb_is_number(&argv[0]) || !xb_is_number(&argv[1])) {
    info_arg_error(ctx, 1031, "DBFIELDINFO", argc, argv);
    return;
  }
  xb_area *a = xb_db_record(ctx, "DBFIELDINFO");
  if (!a) return;
  int64_t k = field_of(a, &argv[1]), info = xb_num_to_i64(&argv[0]);
  const xb_field_info *fi = k >= 0 ? &a->fields[k] : NULL;
  int memo = fi && fi->type == 'M';
  switch (info) {
  case DBS_NAME:
    if (fi) set_text(ret, fi->name);
    break;
  case DBS_TYPE:
    if (fi) xb_set_str(ret, xb_str_new(&fi->type, 1));
    break;
  case DBS_LEN:
    if (fi) xb_set_int(ret, fi->len);
    break;
  case DBS_DEC:
    if (fi) xb_set_int(ret, fi->dec);
    break;
  case DBS_BLOB_GET:
  case DBS_BLOB_LEN:
  case DBS_BLOB_TYPE:
  case DBS_BLOB_POINTER: {
    xb_dbf_facts f;
    xb_memo *m = memo ? xb_area_flex(ctx, a, &f) : NULL;
    if (!m) {
      unsupported(ctx, a);
      break;
    }
    if (info == DBS_BLOB_GET) {
      const xb_array *range = argc > 2 && argv[2].type == XB_T_ARRAY ? argv[2].v.p : NULL;
      if (xb_area_field_get(ctx, a, (uint32_t)k, ret))
        cut(ret, range && range->len > 0 ? &xb_array_items(range)[0] : NULL,
            range && range->len > 1 ? &xb_array_items(range)[1] : NULL);
      break;
    }
    if (!xb_area_load(ctx, a)) break; /* the block the record holds, read from the memo file */
    uint32_t block = xb_dbf_memo_block(a->rdd->field_bytes(ctx, a, (uint32_t)k), fi->len), type = 0, len = 0;
    int32_t err = 0;
    if (block && info != DBS_BLOB_POINTER && !xb_fpt_head(m, block, &type, &len, &err)) {
      xb_area_error(ctx, a, EG_READ, 1010, "", err);
      break;
    }
    if (info == DBS_BLOB_POINTER) set_pointer(ret, block);
    else if (info == DBS_BLOB_LEN) xb_set_int(ret, len);
    else set_text(ret, block ? xb_flex_type_letter(type) : "C");
    break;
  }
  default: unsupported(ctx, a); break; /* DBS_BLOB_OFFSET too, as Clipper's */
  }
}

/* Stores `v` (rooted) in element k of argument `arg` when that is an array (the arrays AFields() fills). */
static void fill(uint32_t argc, xb_item *argv, uint32_t arg, uint32_t k, const xb_item *v) {
  if (argc > arg && argv[arg].type == XB_T_ARRAY) xb_array_put(argv[arg].v.p, k, v);
}

/* AFields( [aNames], [aTypes], [aLengths], [aDecimals] ): fills the arrays given with the current table's fields'
 * names, types, lengths and decimals, as many as the table has and the shortest of them holds; that count (0 with no
 * table). Arguments that are not arrays are left out. */
void xbf_AFIELDS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  const xb_area *a = xb_area_current(ctx);
  uint32_t n = a ? a->nfields : 0;
  for (uint32_t k = 0; k < argc && k < 4; ++k)
    if (argv[k].type == XB_T_ARRAY && xb_array_length(argv[k].v.p) < n) n = (uint32_t)xb_array_length(argv[k].v.p);
  xb_item v;
  xb_set_nil(&v);
  xb_gc_root_push(ctx, &v);
  for (uint32_t i = 0; i < n; ++i) {
    const xb_field_info *fi = &a->fields[i];
    xb_set_str(&v, xb_str_new(fi->name, strlen(fi->name)));
    fill(argc, argv, 0, i, &v);
    xb_set_str(&v, xb_str_new(&fi->type, 1));
    fill(argc, argv, 1, i, &v);
    xb_set_int(&v, fi->len);
    fill(argc, argv, 2, i, &v);
    xb_set_int(&v, fi->dec);
    fill(argc, argv, 3, i, &v);
  }
  xb_gc_root_pop(ctx, 1);
  xb_set_int(ret, n);
}

/* The field argument of dbFileGet() and dbFilePut(): its 0-based number, -1 after the driver's Data type error for
 * none of the table's. */
static int64_t file_field(xb_ctx *ctx, xb_area *a, const xb_item *v, const char *fn) {
  int64_t k = field_of(a, v);
  if (k < 0) xb_error_of(ctx, a->rdd->name, EG_DATATYPE, 1020, fn, NULL, 0, 0, 0, NULL, 0, NULL);
  return k;
}

/* Raises the driver's error of a file that could not be opened or made (`gencode`), which may be retried: whether to
 * try again. */
static int file_error(xb_ctx *ctx, const char *driver, int32_t gencode, const char *path, int32_t err,
                      uint16_t tries) {
  return xb_error_of(ctx, driver, gencode, 0, "", path, err, XB_ERR_RETRY | XB_ERR_DEFAULT, 0, NULL, tries,
                     NULL) == 2;
}

/* Writes `n` bytes into the file `name` (found as SET DEFAULT and SET PATH say, else made in SET DEFAULT's
 * directory), made anew or added at its end (`append`; the file made when there is none); none writes nothing. 1 when
 * done, 0 after a file that could not be made (the `driver`'s Create error, which may be retried: its handler may
 * close the area) or written. */
static int write_out(xb_ctx *ctx, const char *driver, const xb_str *name, int append, const void *p, size_t n) {
  if (!n) return 1;
  char *path = xb_file_found_path(ctx, xb_str_data(name), name->len, NULL);
  xb_file file = 0;
  int32_t err = 0;
  int ok = 1;
  for (uint16_t tries = 1; ok; ++tries) {
    err = 0;
    int opened = append && xb_shared_plain_open(path, FO_WRITE | FO_EXCLUSIVE, &file, &err);
    if (opened && xb_platform_file_seek(file, 0, FS_END, &err) < 0) {
      int32_t ignored;
      xb_shared_plain_close(file, &ignored);
      opened = 0;
    }
    int create = !opened && (!append || err == XB_FERR_NOT_FOUND);
    if (opened || (create && xb_shared_plain_create(path, FC_NORMAL, &file, &err))) break;
    ok = file_error(ctx, driver, EG_CREATE, path, err, tries);
  }
  if (ok) {
    ok = xb_platform_file_write(file, p, n, &err);
    int32_t closeErr = 0;
    ok = xb_shared_plain_close(file, &closeErr) && ok;
    if (!ok) xb_error_of(ctx, driver, EG_WRITE, 0, "", path, err ? err : closeErr, 0, 0, NULL, 0, NULL);
  }
  free(path);
  return ok;
}

/* The bytes of the file `name` (found as SET DEFAULT and SET PATH say) as a new string, NULL after a file that could
 * not be opened (the `driver`'s Open error, which may be retried: its handler may close the area) or read. */
static xb_str *read_in(xb_ctx *ctx, const char *driver, const xb_str *name, const char *fn) {
  char *path = xb_file_found_path(ctx, xb_str_data(name), name->len, NULL);
  xb_file file = 0;
  int32_t err = 0;
  for (uint16_t tries = 1;; ++tries) {
    err = 0;
    if (xb_shared_plain_open(path, FO_READ | FO_SHARED, &file, &err)) break;
    if (!file_error(ctx, driver, EG_OPEN, path, err, tries)) {
      free(path);
      return NULL;
    }
  }
  int64_t size = xb_platform_file_seek(file, 0, FS_END, &err);
  xb_str *bytes = size >= 0 ? xb_str_try_alloc((uint64_t)size) : NULL; /* none: a file larger than the memory */
  int ok = bytes && xb_file_read_at(file, 0, xb_str_buffer(bytes), bytes->len, &err);
  int32_t closeErr = 0;
  xb_shared_plain_close(file, &closeErr);
  if (!ok && size >= 0 && !bytes) xb_area_memory_error(ctx, fn);
  else if (!ok)
    xb_error_of(ctx, driver, EG_READ, 0, "", path, err ? err : XB_FERR_FAILURE, 0, 0, NULL, 0, NULL);
  free(path);
  return ok ? bytes : NULL;
}

/* dbFileGet( nField, cFile, nMode ): writes the current record's value of a character or memo field into the file
 * (write_out: FILEGET_OVERWRITE, or FILEGET_APPEND); an empty value writes nothing. .T. when done. A field that is no
 * text, or none of the table's, is the driver's Data type error (1020). */
void xbf_DBFILEGET(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_logical(ret, 0);
  if (argc < 3 || !xb_is_number(&argv[0]) || argv[1].type != XB_T_STRING || !xb_is_number(&argv[2])) {
    info_arg_error(ctx, 1042, "DBFILEGET", argc, argv);
    return;
  }
  xb_area *a = xb_db_record(ctx, "DBFILEGET");
  int64_t k = a ? file_field(ctx, a, &argv[0], "DBFILEGET") : -1;
  if (k < 0) return;
  xb_item v;
  xb_set_nil(&v);
  xb_gc_root_push(ctx, &v);
  xb_area_pin(a); /* a trigger's GET event may close it */
  int ok = xb_area_field_get(ctx, a, (uint32_t)k, &v);
  if (ok && v.type != XB_T_STRING) {
    xb_error_of(ctx, a->rdd->name, EG_DATATYPE, 1020, "DBFILEGET", NULL, 0, 0, 0, NULL, 0, NULL);
    ok = 0;
  }
  ok = ok && write_out(ctx, a->rdd->name, argv[1].v.s, xb_num_to_i64(&argv[2]) == FILEGET_APPEND, xb_str_data(v.v.s),
                       v.v.s->len);
  xb_area_unpin(a);
  xb_gc_root_pop(ctx, 1);
  xb_set_logical(ret, ok);
}

/* dbFilePut( nField, cFile ): the bytes of the file (read_in) become the current record's value of the field, written
 * as an assignment writes it (a character field takes as many as it holds; its errors raised). .T. when done, .F. at
 * the end of the table and after a file that could not be read. */
void xbf_DBFILEPUT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_logical(ret, 0);
  if (argc < 2 || !xb_is_number(&argv[0]) || argv[1].type != XB_T_STRING) {
    info_arg_error(ctx, 1041, "DBFILEPUT", argc, argv);
    return;
  }
  xb_area *a = xb_db_record(ctx, "DBFILEPUT");
  int64_t k = a ? file_field(ctx, a, &argv[0], "DBFILEPUT") : -1;
  if (k < 0 || a->eof) return;
  xb_area_pin(a);
  xb_str *bytes = read_in(ctx, a->rdd->name, argv[1].v.s, "DBFILEPUT");
  if (bytes && !a->closed) {
    xb_item v;
    xb_set_str(&v, bytes);
    xb_gc_root_push(ctx, &v);
    xb_set_logical(ret, xb_area_field_put(ctx, a, (uint32_t)k, &v));
    xb_gc_root_pop(ctx, 1);
  }
  xb_area_unpin(a);
}

/* rddInfo( nInfo, [xNew], [cDriver] ): what the driver (the default one without cDriver) tells, by the reference's
 * codes (RDDI_*, dbinfo.ch). The settings among them (STRICTREAD, OPTIMIZE, AUTOOPEN, AUTOORDER, AUTOSHARE, a FlexFile
 * driver's MEMOBLOCKSIZE) are Set()'s, for every driver, and xNew sets them; the others are the driver's and read only.
 * A code of none, or one a driver has nothing for, NIL; a driver of no name, DBCMD/2019 (the reference's). */
void xbf_RDDINFO(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  if (argc < 1 || !xb_is_number(&argv[0])) {
    info_arg_error(ctx, 2019, "RDDINFO", argc, argv);
    return;
  }
  const xb_rdd *rdd = xb_db_driver_arg(ctx, argc, argv, 2);
  if (!rdd) {
    info_arg_error(ctx, 2019, "RDDINFO", argc, argv);
    return;
  }
  rdd = xb_rdd_dbfmemo_now(rdd);
  const xb_memo_format *mf = rdd->memo;
  const xb_index_format *ix = rdd->index;
  int dbf = !rdd->text && strcmp(rdd->ext, ".dbf") == 0;
  const xb_item *xnew = argc > 1 ? &argv[1] : NULL;
  switch (xb_num_to_i64(&argv[0])) {
  case RDDI_ISDBF:
  case RDDI_CANPUTREC: xb_set_logical(ret, dbf); break;
  case RDDI_DELIMITER: set_text(ret, rdd->delimited ? "\"" : ""); break;
  case RDDI_SEPARATOR: set_text(ret, rdd->delimited ? "," : ""); break;
  case RDDI_TABLEEXT: set_text(ret, rdd->ext ? rdd->ext : ""); break;
  case RDDI_MEMOEXT: set_text(ret, mf ? xb_dbf_memo_ext(ctx, mf) : ""); break;
  case RDDI_ORDBAGEXT:
  case RDDI_ORDEREXT: set_text(ret, ix ? ix->ext : ""); break;
  case RDDI_ORDSTRUCTEXT: set_text(ret, ix && ix->tagged ? ix->ext : ""); break;
  case RDDI_LOCAL: xb_set_logical(ret, 1); break;
  case RDDI_REMOTE:
  case RDDI_LARGEFILE: xb_set_logical(ret, 0); break;
  case RDDI_TABLETYPE:
    if (dbf) xb_set_int(ret, DB_DBF_STD);
    break;
  case RDDI_MEMOTYPE: xb_set_int(ret, !mf ? DB_MEMO_NONE : mf->write_typed ? DB_MEMO_FPT : DB_MEMO_DBT); break;
  case RDDI_MEMOVERSION:
    if (mf) xb_set_int(ret, mf->write_typed ? DB_MEMOVER_FLEX : DB_MEMOVER_STD);
    break;
  case RDDI_MEMOBLOCKSIZE:
    if (rdd == &xb_rdd_dbfblob) xb_set_int(ret, XB_BLOB_BLOCK);
    else if (mf && !mf->newBlock) xb_db_setting(ctx, _SET_MBLOCKSIZE, xnew, ret);
    else if (mf) xb_set_int(ret, mf->newBlock);
    break;
  case RDDI_MEMOREUSE: xb_set_logical(ret, mf != NULL); break;
  case RDDI_LOCKSCHEME:
    if (dbf) xb_set_int(ret, xb_lock_scheme_default(rdd));
    break;
  case RDDI_STRUCTORD:
  case RDDI_MULTITAG: xb_set_logical(ret, ix && ix->tagged); break;
  case RDDI_SORTRECNO: xb_set_logical(ret, ix && ix->tiesByRecord); break;
  case RDDI_MULTIKEY: xb_set_logical(ret, ix && ix->custom); break;
  case RDDI_BLOB_SUPPORT: xb_set_logical(ret, rdd == &xb_rdd_dbfblob); break;
  case RDDI_STRICTREAD: xb_db_setting(ctx, _SET_STRICTREAD, xnew, ret); break;
  case RDDI_OPTIMIZE: xb_db_setting(ctx, _SET_OPTIMIZE, xnew, ret); break;
  case RDDI_AUTOOPEN: xb_db_setting(ctx, _SET_AUTOPEN, xnew, ret); break;
  case RDDI_AUTOORDER: xb_db_setting(ctx, _SET_AUTORDER, xnew, ret); break;
  case RDDI_AUTOSHARE: xb_db_setting(ctx, _SET_AUTOSHARE, xnew, ret); break;
  default: break;
  }
}

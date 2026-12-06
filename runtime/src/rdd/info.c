/* What the information functions tell of a work area's table, its records and fields (dbInfo(), dbRecordInfo(),
 * dbFieldInfo(), AFields(); dbinfo.ch), and the copies of a field into a file and back (dbFileGet(), dbFilePut()).
 * dbOrderInfo() is with the order functions (rdd/ordcmd.c). */
#include "rdd/rdd.h"

#include "core/file.h"
#include "core/shared_file.h"

#include "dbinfo.ch"
#include "dbstruct.ch"
#include "fileio.ch"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void set_text(xb_item *ret, const char *s) { xb_set_str(ret, xb_str_new(s, strlen(s))); }

/* An information function's argument error (a code that is not a number, ...): DBCMD/`subcode`. */
static void info_arg_error(xb_ctx *ctx, int32_t subcode, const char *fn, uint32_t argc, xb_item *argv) {
  xb_error_of(ctx, XB_DBCMD, EG_ARG, subcode, fn, NULL, 0, 0, argc, argv, 0, NULL);
}

/* A code the driver does not know: its Operation not supported. */
static void unsupported(xb_ctx *ctx, const xb_area *a, const char *fn) {
  xb_error_of(ctx, a->rdd->name, EG_UNSUPPORTED, 0, fn, NULL, 0, 0, 0, NULL, 0, NULL);
}

/* The runtime's version as dbInfo() tells it, with the driver's name when `detailed`. */
static void version(xb_item *ret, const char *driver, int detailed) {
  char text[64];
  int n = snprintf(text, sizeof text, "%d.%d.%d", XB_VERSION_MAJOR, XB_VERSION_MINOR, XB_VERSION_PATCH);
  if (detailed && n > 0 && (size_t)n < sizeof text) snprintf(text + n, sizeof text - (size_t)n, " (%s)", driver);
  set_text(ret, text);
}

/* dbInfo( nInfo, [xNew] ): what dbinfo.ch's DBI_ codes tell of the current area's table (xNew changes nothing; it
 * asks for the detailed version of DBI_DB_VERSION and DBI_RDD_VERSION when 1); a code of none, NIL, as are the memo
 * files' objects by pointer (DBI_BLOB_*), which no driver here keeps. What only a DBF table has (its path, handles,
 * memo file) is NIL for a table of another driver. */
void xbf_DBINFO(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  if (argc < 1 || !xb_is_number(&argv[0])) {
    info_arg_error(ctx, 1034, "DBINFO", argc, argv);
    return;
  }
  xb_area *a = xb_db_record(ctx, "DBINFO");
  if (!a) return;
  xb_dbf_facts f;
  int dbf = xb_dbf_facts_of(ctx, a, &f);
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
    if (dbf) set_text(ret, f.memoExt);
    break;
  case DBI_MEMOHANDLE:
    if (dbf && f.hasMemo) xb_set_int(ret, (int64_t)f.memoHandle);
    break;
  case DBI_MEMOBLOCKSIZE:
    if (dbf && f.hasMemo) xb_set_int(ret, f.memoBlock);
    break;
  case DBI_DB_VERSION: version(ret, "DBF", detailed); break;
  case DBI_RDD_VERSION: version(ret, a->rdd->name, detailed); break;
  default: break; /* DBI_GETDELIMITER, DBI_SETDELIMITER, DBI_GETSCOPE, DBI_LOCKOFFSET, DBI_BLOB_* and none */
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

/* dbFieldInfo( nInfo, nField, [xNew] ): what dbstruct.ch's DBS_ codes (the field's name, type, length, decimals) and
 * dbinfo.ch's DBS_BLOB_ codes (a memo's length, its value's type letter, its bytes from nStart, nCount of them, xNew
 * being { [nStart], [nCount] }) tell of the field; NIL for a field of none, a memo code on another field, and the memo
 * files' objects by pointer (DBS_BLOB_POINTER, DBS_BLOB_OFFSET). Another code is Operation not supported. */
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
  case DBS_BLOB_TYPE: {
    if (!memo || !xb_area_field_get(ctx, a, (uint32_t)k, ret) || ret->type != XB_T_STRING) break;
    const xb_str *s = ret->v.s;
    if (info == DBS_BLOB_LEN) {
      xb_set_int(ret, (int64_t)s->len);
    } else if (info == DBS_BLOB_TYPE) {
      set_text(ret, "C");
    } else {
      const xb_array *range = argc > 2 && argv[2].type == XB_T_ARRAY ? argv[2].v.p : NULL;
      const xb_item *start = range && range->len > 0 ? &xb_array_items(range)[0] : NULL;
      const xb_item *count = range && range->len > 1 ? &xb_array_items(range)[1] : NULL;
      int64_t from = start && xb_is_number(start) ? xb_num_to_i64(start) : 1;
      int64_t n = count && xb_is_number(count) ? xb_num_to_i64(count) : (int64_t)s->len;
      if (from < 1) from = 1;
      size_t at = (uint64_t)from - 1 < s->len ? (size_t)(from - 1) : s->len;
      size_t len = n < 0 ? 0 : (uint64_t)n < s->len - at ? (size_t)n : s->len - at;
      xb_set_str(ret, xb_str_new(xb_str_data(s) + at, len));
    }
    break;
  }
  case DBS_BLOB_POINTER:
  case DBS_BLOB_OFFSET: break;
  default: unsupported(ctx, a, "DBFIELDINFO"); break;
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
static int file_error(xb_ctx *ctx, const xb_area *a, int32_t gencode, const char *path, int32_t err, uint16_t tries) {
  return xb_error_of(ctx, a->rdd->name, gencode, 0, "", path, err, XB_ERR_RETRY | XB_ERR_DEFAULT, 0, NULL, tries,
                     NULL) == 2;
}

/* dbFileGet( nField, cFile, nMode ): writes the current record's value of a character or memo field into the file
 * (found as SET DEFAULT and SET PATH say, else made in SET DEFAULT's directory), made anew (FILEGET_OVERWRITE) or
 * added at its end (FILEGET_APPEND, the file made when there is none); an empty value writes nothing. .T. when done,
 * .F. after a file that could not be made (the driver's Create error, which may be retried) or written. A field that
 * is no text, or none of the table's, is the driver's Data type error (1020). */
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
  int ok = xb_area_field_get(ctx, a, (uint32_t)k, &v);
  if (ok && v.type != XB_T_STRING) {
    xb_error_of(ctx, a->rdd->name, EG_DATATYPE, 1020, "DBFILEGET", NULL, 0, 0, 0, NULL, 0, NULL);
    ok = 0;
  }
  if (ok && v.v.s->len == 0) {
    xb_gc_root_pop(ctx, 1);
    xb_set_logical(ret, 1);
    return;
  }
  char *path = xb_file_found_path(ctx, xb_str_data(argv[1].v.s), argv[1].v.s->len, NULL);
  int append = xb_num_to_i64(&argv[2]) == FILEGET_APPEND;
  xb_file file = 0;
  int32_t err = 0;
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
    ok = file_error(ctx, a, EG_CREATE, path, err, tries);
  }
  if (ok) {
    const xb_str *s = v.v.s;
    ok = xb_platform_file_write(file, xb_str_data(s), s->len, &err);
    int32_t closeErr = 0;
    ok = xb_shared_plain_close(file, &closeErr) && ok;
    if (!ok) xb_error_of(ctx, a->rdd->name, EG_WRITE, 0, "", path, err ? err : closeErr, 0, 0, NULL, 0, NULL);
  }
  free(path);
  xb_gc_root_pop(ctx, 1);
  xb_set_logical(ret, ok);
}

/* dbFilePut( nField, cFile ): the bytes of the file (found as SET DEFAULT and SET PATH say) become the current record's
 * value of the field, written as an assignment writes it (a character field takes as many as it holds; its errors
 * raised). .T. when done, .F. at the end of the table and after a file that could not be opened (the driver's Open
 * error, which may be retried) or read. */
void xbf_DBFILEPUT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_logical(ret, 0);
  if (argc < 2 || !xb_is_number(&argv[0]) || argv[1].type != XB_T_STRING) {
    info_arg_error(ctx, 1041, "DBFILEPUT", argc, argv);
    return;
  }
  xb_area *a = xb_db_record(ctx, "DBFILEPUT");
  int64_t k = a ? file_field(ctx, a, &argv[0], "DBFILEPUT") : -1;
  if (k < 0 || a->eof) return;
  char *path = xb_file_found_path(ctx, xb_str_data(argv[1].v.s), argv[1].v.s->len, NULL);
  xb_file file = 0;
  int32_t err = 0;
  for (uint16_t tries = 1;; ++tries) {
    err = 0;
    if (xb_shared_plain_open(path, FO_READ | FO_SHARED, &file, &err)) break;
    if (!file_error(ctx, a, EG_OPEN, path, err, tries)) {
      free(path);
      return;
    }
  }
  int64_t size = xb_platform_file_seek(file, 0, FS_END, &err);
  xb_str *bytes = size >= 0 ? xb_str_try_alloc((uint64_t)size) : NULL; /* none: a file larger than the memory */
  int ok = bytes && xb_file_read_at(file, 0, xb_str_buffer(bytes), bytes->len, &err);
  int32_t closeErr = 0;
  xb_shared_plain_close(file, &closeErr);
  if (!ok && size >= 0 && !bytes) xb_area_memory_error(ctx, "DBFILEPUT");
  else if (!ok)
    xb_error_of(ctx, a->rdd->name, EG_READ, 0, "", path, err ? err : XB_FERR_FAILURE, 0, 0, NULL, 0, NULL);
  free(path);
  if (!ok) return;
  xb_item v;
  xb_set_str(&v, bytes);
  xb_gc_root_push(ctx, &v);
  xb_set_logical(ret, xb_area_field_put(ctx, a, (uint32_t)k, &v));
  xb_gc_root_pop(ctx, 1);
}

/* The DBF table (dBASE III, as Clipper writes it), with its memos in a DBT file (rdd/dbt.c). Every binary field is
 * little-endian (core/bytes.h):
 *
 *   header, 32 bytes: 0 version (0x03, 0x83 with memo fields; with another memo format, that format's: 0xF5 FPT, 0x8B
 *     dBASE IV's DBT), 1-3 the date of the last update (the year's last two digits as Clipper writes them, or dBASE's
 *     year - 1900 from 100 on; month, day), 4-7 the record count, 8-9 the header's length, 10-11 the record's length,
 *     29 the codepage byte, the rest zero;
 *   a 32-byte descriptor per field: 0-10 the name (NUL-padded), 11 the type, 16 the length, 17 the decimals (a
 *     character field's length takes both bytes, the decimals byte its high byte), the rest zero;
 *   0x0D and 0x00 after the descriptors (the header's length counts both);
 *   the records, each a deletion flag (' ' or '*') and the fields' text, back to back (a memo field: the number of
 *     the memo's first block, right-aligned in 10 characters; blanks for an empty memo);
 *   0x1A after the last record.
 *
 * SIx's encrypted tables (rdd/six.h): the version byte's low half 6 (0x06 for a table of plain fields); a record
 * written under a key has the flag 'E' ('D' deleted), the rest of its bytes ciphered. */
#include "rdd/rdd.h"

#include "rdd/index.h"
#include "rdd/memo.h"
#include "rdd/pages.h"
#include "rdd/six.h"

#include "core/bytes.h"
#include "core/file.h"
#include "core/grow.h"
#include "core/shared_file.h"

#include "dbinfo.ch"

#include <stdlib.h>
#include <string.h>

#define DBF_HEADER 32
#define DBF_FIELD 32
#define DBF_VERSION 0x03         /* a table without memo fields; with them, the memo format's (rdd/memo.h) */
#define DBF_FIELDS_END 0x0D
#define DBF_EOF 0x1A
#define DBF_DELETED '*'
#define DBF_MAX_FIELDS 2046      /* descriptors that fit the 16-bit header length */
#define DBF_MAX_NUMBER 255       /* the length byte of a number */
#define DBF_DATE_LEN 8           /* YYYYMMDD */
#define DBF_MEMO_LEN 10          /* a memo's block number, in digits */
#define DBF_MEMO_BINARY 4        /* the same as a 32-bit little-endian number (FPT tables) */
#define DBF_AHEAD 65536          /* bytes of records read at once when records are read in order */
#define DBF_PAGE 4096            /* bytes of records (whole ones, at least one) a page of the record cache holds */
#define DBF_PAGES 1024           /* pages of records an exclusive table keeps at most, made as they come, */
#define DBF_PAGES_BYTES (4u << 20) /* while they take less than this (pages of one wide record take more each) */
#define DBF_PAGES_MIN 65536      /* bytes of them a table keeps whatever the process's budget (rdd/pages.h) */
#define DBF_UPDATED 1            /* the header's date of the last update (3 bytes), then */
#define DBF_COUNT 4              /* its record count (4 bytes, little-endian) */
#define DBF_STAMP_LEN 7          /* the two, what an APPEND changes */
#define DBF_FLAGS 28             /* the header's flags byte */
#define DBF_HAS_PRODUCTION 0x01  /* the table has a production order file (FoxPro's) */
#define DBF_KIND 0x0F            /* the version byte's low half: */
#define DBF_KIND_PLAIN 0x03      /* a table's, */
#define DBF_KIND_ENCRYPTED 0x06  /* SIx's encrypted table's */
#define DBF_SEALED 'E'           /* the flag of a record written encrypted, */
#define DBF_SEALED_DELETED 'D'   /* deleted */

typedef struct dbf {
  xb_shared *s;
  xb_file f;               /* s's handle */
  char *path;              /* as opened (malloc'ed) */
  char *memoPath;          /* its memo file's, as opened (malloc'ed; NULL for none) */
  int shared;              /* opened shared: the count and records are read again, the header written on append */
  int readonly;            /* shared READONLY: it writes nothing, its locks are had without the OS */
  uint32_t count;          /* records */
  uint32_t headerLen, recordLen;
  unsigned char header[DBF_HEADER];
  unsigned char *record;   /* the current record, and the end mark after it (written with the last record) */
  uint32_t recno;          /* its number (count + 1: the blank record after the last) */
  int loaded;              /* the record's bytes are read (navigation reads them when they are first used) */
  int dirty;               /* the record changed since it was read */
  int appended;            /* exclusive: it was appended and is not written yet */
  int changed;             /* the table changed: the header gets the date and count */
  int hasMemo;             /* the table has memo fields, and `memo` is open */
  const xb_memo_format *memoFormat;
  xb_memo *memo;
  char memoExt[XB_MEMO_EXT_MOST + 1]; /* the extension its memo file was opened with */
  unsigned char *ahead;    /* records read ahead: aheadCount of them from aheadFirst */
  uint32_t aheadFirst, aheadCount, lastRead;
  unsigned char *behind;   /* exclusive: the last records, written at the end and not to the file yet (behindCount
                              of them from behindFirst), then written together (drain) */
  uint32_t behindFirst, behindCount;
  /* Exclusive: records read out of order, by pages of perPage records (page k, from 0, holds records k * perPage + 1
     on, keyed k + 1), page[s - 1] the bytes of slot s and how many of its records the file had when it was read. */
  xb_pages pages;
  struct dbf_page {
    unsigned char *bytes;
    uint32_t held;
  } *page;
  uint32_t perPage;
  unsigned char key[XB_SIX_KEY]; /* the records' key while `keyed` (sx_SetPass()): written encrypted under it */
  int keyed;
  int sealed;              /* the current record is encrypted in the file (or will be, written under the key) */
  int keyNeeded;           /* an encrypted record read without a key is a read error (the runtime's own openings, which
                              copy what they read: xb_dbf_key_needed) */
  unsigned char *out;      /* the current record encrypted as the file gets it, the end mark after it (malloc'ed) */
} dbf;

static dbf *state(xb_area *a) { return a->state; }

/* The record buffer as a blank record: blanks, a memo block number in 4 bytes as 0. */
static void blank(const xb_area *a, dbf *d) {
  memset(d->record, ' ', d->recordLen);
  for (uint32_t k = 0; k < a->nfields; ++k)
    if (a->fields[k].type == 'M' && a->fields[k].len == DBF_MEMO_BINARY)
      memset(d->record + a->fields[k].offset, 0, DBF_MEMO_BINARY);
  d->sealed = 0;
}

/* Whether a record's flag as the file has it is a deleted record's. */
static int deleted_mark(unsigned char flag) { return flag == DBF_DELETED || flag == DBF_SEALED_DELETED; }

/* A record read: an encrypted one deciphered under the area's key (without one its bytes stay as they are), its
 * flag the plain one. */
static void unseal(dbf *d) {
  unsigned char flag = d->record[0];
  d->sealed = flag == DBF_SEALED || flag == DBF_SEALED_DELETED;
  if (!d->sealed) return;
  if (d->keyed) xb_six_decrypt(d->record + 1, d->record + 1, d->recordLen - 1u, d->key);
  d->record[0] = flag == DBF_SEALED_DELETED ? DBF_DELETED : ' ';
}

/* The current record as the file gets it: under the area's key, encrypted; a record read encrypted without a key
 * keeps its flag (the bytes it was read with stay what the key deciphers); else as it is. */
static const unsigned char *sealed(dbf *d) {
  if (d->keyed) d->sealed = 1;
  if (!d->sealed) return d->record;
  if (!d->out) {
    d->out = malloc(d->recordLen + 1u);
    if (!d->out) xb_gc_fatal("out of memory");
    d->out[d->recordLen] = DBF_EOF;
  }
  d->out[0] = d->record[0] == DBF_DELETED ? DBF_SEALED_DELETED : DBF_SEALED;
  if (d->keyed) xb_six_encrypt(d->record + 1, d->out + 1, d->recordLen - 1u, d->key);
  else memcpy(d->out + 1, d->record + 1, d->recordLen - 1u);
  return d->out;
}

static int64_t record_pos(const dbf *d, uint32_t recno) {
  return (int64_t)d->headerLen + (int64_t)(recno - 1) * d->recordLen;
}

#define DBF_TWO_DIGITS 100 /* a header's year below it is two digits (Clipper's); from it, years since 1900 (dBASE's) */

void xb_dbf_put_today(unsigned char *p) {
  int y, m, d;
  xb_platform_local_date(&y, &m, &d);
  p[0] = (unsigned char)(y % DBF_TWO_DIGITS);
  p[1] = (unsigned char)m;
  p[2] = (unsigned char)d;
}

/* The lengths a field of type `type` can have here; the date and logical ones are fixed. */
static int field_fits(char type, uint32_t len, uint32_t dec) {
  switch (type) {
  case 'C': return len >= 1 && len <= UINT16_MAX && dec == 0;
  case 'N': case 'F': return len >= 1 && len <= DBF_MAX_NUMBER && (dec == 0 || dec + 1 < len);
  case 'D': return len == DBF_DATE_LEN && dec == 0;
  case 'L': return len == 1 && dec == 0;
  case 'M': return len == DBF_MEMO_LEN && dec == 0;
  default: return 0; /* other types come with their drivers */
  }
}



/* Whether a field of another program's table can be read and written: a known type, at least a byte, a whole date
 * and memo block number. */
static int field_readable(char type, uint32_t len) {
  return strchr("CNFDLM", type) && type && len >= 1 && (type != 'D' || len == DBF_DATE_LEN) &&
         (type != 'M' || len == DBF_MEMO_LEN || len == DBF_MEMO_BINARY);
}

const char *xb_dbf_memo_ext(xb_ctx *ctx, const xb_memo_format *mf) {
  const char *chosen = ctx->env->settings->db.memoExt;
  return mf->infoType == DB_MEMO_FPT && chosen[0] ? chosen : mf->ext;
}

char *xb_dbf_memo_path(xb_ctx *ctx, const char *path, const xb_memo_format *mf) {
  char ext[XB_MEMO_EXT_MOST + 1];
  const char *chosen = xb_dbf_memo_ext(ctx, mf);
  size_t n = 0;
  for (; chosen[n] && n < XB_MEMO_EXT_MOST; ++n) ext[n] = xb_ascii_lower(chosen[n]);
  ext[n] = '\0';
  return xb_file_path_replace_ext(path, ext);
}

/* Opens the memo file of the table at `path` (xb_dbf_memo_path), found in another letter case too, as every file. Its
 * name in `*tried` (malloc'ed) when it fails. */
static int open_memo(xb_ctx *ctx, dbf *d, const char *path, int readonly, int32_t *err, char **tried) {
  const xb_memo_format *mf = d->memoFormat;
  *tried = xb_dbf_memo_path(ctx, path, mf);
  return mf->open(*tried, readonly, !d->shared, &d->memo, err);
}

/* The format of a table's memos by its version byte: its driver's when the byte is its format's (DBFMEMO's DBV, whose
 * byte is DBT's), else the format of the byte; a table of plain fields has its driver's; NULL for one of a format not
 * here. */
static const xb_memo_format *memo_format_of(const xb_rdd *rdd, unsigned char version) {
  if (rdd->memo && version == rdd->memo->version) return rdd->memo;
  if (version == xb_memo_dbt.version) return &xb_memo_dbt;
  if (version == xb_memo_dbt4.version) return &xb_memo_dbt4;
  if (version == xb_memo_fpt.version) return &xb_memo_fpt;
  if (version == xb_memo_smt.version) return &xb_memo_smt;
  return version == DBF_VERSION ? rdd->memo : NULL;
}

static int has_memo(const xb_field_info *fields, uint32_t count) {
  for (uint32_t k = 0; k < count; ++k)
    if (fields[k].type == 'M') return 1;
  return 0;
}

int xb_dbf_check(xb_ctx *ctx, const xb_rdd *rdd, xb_field_info *fields, uint32_t count) {
  XB_UNUSED(ctx);
  uint32_t recordLen = 1;
  if (!count || count > DBF_MAX_FIELDS) return 0;
  for (uint32_t k = 0; k < count; ++k) {
    xb_field_info *fi = &fields[k];
    if (fi->type == 'C' || fi->type == 'D' || fi->type == 'L' || fi->type == 'M') fi->dec = 0;
    if (fi->type == 'D') fi->len = DBF_DATE_LEN;
    if (fi->type == 'L') fi->len = 1;
    /* An FPT table's memo field holds the block number in 4 bytes when that is the width asked for. */
    int binary = fi->type == 'M' && rdd->memo == &xb_memo_fpt && fi->len == DBF_MEMO_BINARY;
    if (fi->type == 'M' && !binary) fi->len = DBF_MEMO_LEN;
    if (!binary && !field_fits(fi->type, fi->len, fi->dec)) return 0;
    recordLen += fi->len;
    if (recordLen > UINT16_MAX) return 0;
  }
  return 1;
}

static int dbf_create(xb_ctx *ctx, const xb_rdd *rdd, const char *path, const xb_field_info *fields, uint32_t count,
                      int32_t *err) {
  size_t headerLen = DBF_HEADER + (size_t)count * DBF_FIELD + 2;
  unsigned char *h = calloc(headerLen + 1, 1);
  if (!h) xb_gc_fatal("out of memory");
  uint32_t recordLen = 1;
  for (uint32_t k = 0; k < count; ++k) {
    unsigned char *d = h + DBF_HEADER + (size_t)k * DBF_FIELD;
    memcpy(d, fields[k].name, strlen(fields[k].name));
    d[11] = (unsigned char)fields[k].type;
    if (fields[k].type == 'C') {
      xb_put_le16(d + 16, (uint16_t)fields[k].len);
    } else {
      d[16] = (unsigned char)fields[k].len;
      d[17] = (unsigned char)fields[k].dec;
    }
    recordLen += fields[k].len;
  }
  int memo = has_memo(fields, count);
  h[0] = memo ? rdd->memo->version : DBF_VERSION;
  xb_dbf_put_today(h + DBF_UPDATED);
  xb_put_le16(h + 8, (uint16_t)headerLen);
  xb_put_le16(h + 10, (uint16_t)recordLen);
  h[headerLen - 2] = DBF_FIELDS_END;
  h[headerLen] = DBF_EOF;
  xb_shared *s;
  int32_t closeErr = 0;
  int ok = xb_shared_open(path, 0, 1, XB_SHARED_MAKE, &s, err);
  if (ok) {
    ok = xb_platform_file_write_at(xb_shared_handle(s), 0, h, headerLen + 1, err);
    if (!xb_shared_close(s, &closeErr) && ok) {
      *err = closeErr;
      ok = 0;
    }
  }
  free(h);
  if (ok && memo) {
    char *memoPath = xb_dbf_memo_path(ctx, path, rdd->memo);
    ok = rdd->memo->create(memoPath, ctx->env->settings->db.memoBlock, err);
    free(memoPath);
  }
  return ok;
}

static int dbf_open(xb_ctx *ctx, xb_area *a, const char *path, int readonly, int exclusive, xb_open_failure *why) {
  int32_t *err = &why->oscode;
  dbf *d = calloc(1, sizeof *d);
  if (!d) xb_gc_fatal("out of memory");
  if (!xb_shared_open(path, readonly, exclusive, 0, &d->s, err)) {
    free(d);
    return 0;
  }
  d->f = xb_shared_handle(d->s);
  d->shared = !exclusive;
  d->readonly = readonly;
  unsigned char *h = NULL;
  xb_field_info *fields = NULL;
  uint32_t n = 0;
  if (!xb_file_read_at(d->f, 0, d->header, DBF_HEADER, err)) goto fail;
  d->count = xb_get_le32(d->header + DBF_COUNT);
  d->headerLen = xb_get_le16(d->header + 8);
  d->recordLen = xb_get_le16(d->header + 10);
  if (d->headerLen < DBF_HEADER + 1 || d->recordLen < 1) goto corrupt;
  h = malloc(d->headerLen);
  fields = malloc(((d->headerLen - DBF_HEADER) / DBF_FIELD + 1) * sizeof *fields);
  if (!h || !fields) xb_gc_fatal("out of memory");
  if (!xb_file_read_at(d->f, 0, h, d->headerLen, err)) goto fail;
  uint32_t offset = 1;
  for (size_t at = DBF_HEADER; at + DBF_FIELD <= d->headerLen && h[at] != DBF_FIELDS_END; at += DBF_FIELD) {
    const unsigned char *fd = h + at;
    xb_field_info *fi = &fields[n++];
    memset(fi->name, 0, sizeof fi->name);
    for (size_t i = 0; i < XB_FIELD_NAME_SIZE - 1 && fd[i]; ++i) fi->name[i] = xb_ascii_upper((char)fd[i]);
    fi->type = (char)fd[11];
    fi->len = fi->type == 'C' ? xb_get_le16(fd + 16) : fd[16];
    fi->dec = fi->type == 'C' ? 0 : fd[17];
    fi->offset = offset;
    offset += fi->len;
    if (!field_readable(fi->type, fi->len)) goto corrupt;
  }
  if (offset > d->recordLen) goto corrupt;
  d->memoFormat = memo_format_of(a->rdd, d->header[0]);
  if (has_memo(fields, n) && !d->memoFormat) {
    why->gencode = EG_CORRUPTION; /* memos of a format not here */
    why->subcode = 1012;
    goto fail;
  }
  if (has_memo(fields, n)) {
    char *memoPath;
    if (!open_memo(ctx, d, path, readonly, err, &memoPath)) {
      why->subcode = 1002;
      why->file = memoPath;
      goto fail;
    }
    d->memoPath = memoPath;
    d->hasMemo = 1;
    const char *ext = xb_dbf_memo_ext(ctx, d->memoFormat); /* at most XB_MEMO_EXT_MOST bytes; d is calloc'ed */
    memcpy(d->memoExt, ext, strlen(ext));
  }
  d->record = malloc(d->recordLen + 1u);
  if (!d->record) xb_gc_fatal("out of memory");
  d->record[d->recordLen] = DBF_EOF;
  a->fields = fields;
  a->nfields = n;
  blank(a, d);
  d->recno = d->count + 1;
  d->loaded = 1;
  d->path = malloc(strlen(path) + 1);
  if (!d->path) xb_gc_fatal("out of memory");
  strcpy(d->path, path);
  free(h);
  a->state = d;
  return 1;
corrupt:
  *err = XB_FERR_FAILURE;
fail:
  free(h);
  free(fields);
  int32_t ignored;
  xb_shared_close(d->s, &ignored);
  free(d);
  return 0;
}

/* Writes the header with today's date and the record count: whole in an exclusive table; in a shared one the date
 * and the count alone (an APPEND's), so that what another program changed since the table was opened here (its flags,
 * DBF_FLAGS, which dbf_set_production writes alone; its language byte after them) stays. */
static int write_header(dbf *d, int32_t *err) {
  xb_dbf_put_today(d->header + DBF_UPDATED);
  xb_put_le32(d->header + DBF_COUNT, d->count);
  int ok = d->shared ? xb_platform_file_write_at(d->f, DBF_UPDATED, d->header + DBF_UPDATED, DBF_STAMP_LEN, err)
                     : xb_platform_file_write_at(d->f, 0, d->header, DBF_HEADER, err);
  if (!ok) return 0;
  d->changed = 0;
  return 1;
}

/* The record cache's key of the page holding record `recno` (from 1), and where in that page the record is. */
static uint32_t page_key(const dbf *d, uint32_t recno) { return (recno - 1) / d->perPage + 1; }
static uint32_t page_index(const dbf *d, uint32_t recno) { return (recno - 1) % d->perPage; }

/* Exclusive, the slot of the record cache whose page holds record `recno` as the table has it (0: none). */
static uint16_t page_of(const dbf *d, uint32_t recno) {
  if (!d->page) return 0;
  uint16_t s = xb_pages_find(&d->pages, page_key(d, recno));
  return s && page_index(d, recno) < d->page[s - 1].held ? s : 0;
}

/* Record `recno`'s bytes in slot s's page (page_of). */
static unsigned char *page_record(const dbf *d, uint16_t s, uint32_t recno) {
  return d->page[s - 1].bytes + (size_t)page_index(d, recno) * d->recordLen;
}

/* Reads record `recno` (out of order, exclusive, every record on the file) with its page into the record cache; when
 * the page cannot be read whole (a file shorter than its header says), the record alone. */
static int read_page(dbf *d, uint32_t recno, int32_t *err) {
  if (!d->page) {
    d->perPage = DBF_PAGE / d->recordLen ? DBF_PAGE / d->recordLen : 1;
    xb_pages_init(&d->pages, DBF_PAGES);
    if (!(d->page = calloc(DBF_PAGES, sizeof *d->page))) xb_gc_fatal("out of memory");
  }
  uint32_t key = page_key(d, recno), first = (key - 1) * d->perPage + 1;
  uint32_t n = d->count - first + 1 < d->perPage ? d->count - first + 1 : d->perPage;
  size_t bytes = (size_t)d->perPage * d->recordLen;
  uint16_t s = xb_pages_find(&d->pages, key); /* one read before the records appended since */
  if (!s) {
    int grow = d->pages.bytes < DBF_PAGES_MIN ? XB_PAGES_NEED
               : d->pages.bytes < DBF_PAGES_BYTES ? XB_PAGES_GROW : XB_PAGES_KEEP;
    s = xb_pages_spare(&d->pages, grow, bytes);
  }
  if (!s) s = xb_pages_oldest(&d->pages); /* pages are copies: any one goes */
  struct dbf_page *p = &d->page[s - 1];
  if (!p->bytes && !(p->bytes = malloc(bytes))) xb_gc_fatal("out of memory");
  xb_pages_place(&d->pages, s, 0);
  p->held = 0;
  if (!xb_file_read_at(d->f, record_pos(d, first), p->bytes, (size_t)n * d->recordLen, err))
    return xb_file_read_at(d->f, record_pos(d, recno), d->record, d->recordLen, err);
  p->held = n;
  xb_pages_place(&d->pages, s, key);
  xb_pages_use(&d->pages, s);
  memcpy(d->record, page_record(d, s, recno), d->recordLen);
  return 1;
}

/* The record cache dropped (the records moved: PACK, ZAP). */
static void drop_pages(dbf *d) {
  if (!d->page) return;
  for (uint32_t s = 1; s <= d->pages.count; ++s) {
    xb_pages_place(&d->pages, (uint16_t)s, 0);
    d->page[s - 1].held = 0;
  }
}

/* Writes the records kept behind, the end mark after the last one. */
static int drain(dbf *d, int32_t *err) {
  if (!d->behindCount) return 1;
  size_t n = (size_t)d->behindCount * d->recordLen;
  if (d->behindFirst + d->behindCount - 1 == d->count) d->behind[n++] = DBF_EOF;
  d->behindCount = 0;
  if (xb_platform_file_write_at(d->f, record_pos(d, d->behindFirst), d->behind, n, err)) return 1;
  drop_pages(d); /* the records' copies are what the file did not get */
  return 0;
}

/* Writes the current record, `rec` its bytes as the file gets them (the end mark after them). Exclusive, a record at
 * the end is kept behind with the ones before it, which go to the file together: appends cost one write a chunk
 * instead of one a record. */
static int write_record(dbf *d, const unsigned char *rec, int32_t *err) {
  uint32_t r = d->recno;
  size_t len = d->recordLen;
  if (!d->shared && d->behindCount && r - d->behindFirst < d->behindCount) {
    memcpy(d->behind + (size_t)(r - d->behindFirst) * len, rec, len);
    return 1;
  }
  if (!d->shared && r == d->count && len + 1 <= DBF_AHEAD) {
    if (d->behindCount && (r != d->behindFirst + d->behindCount || (d->behindCount + 1) * len + 1 > DBF_AHEAD) &&
        !drain(d, err))
      return 0;
    if (!d->behind && !(d->behind = malloc(DBF_AHEAD))) xb_gc_fatal("out of memory");
    if (!d->behindCount) d->behindFirst = r;
    memcpy(d->behind + (size_t)d->behindCount++ * len, rec, len);
    return 1;
  }
  if (!drain(d, err)) return 0;
  /* The last record: the end mark after it; shared, another program's record may follow it (append wrote it). */
  return xb_platform_file_write_at(d->f, record_pos(d, r), rec, len + (r == d->count && !d->shared ? 1u : 0u), err);
}

static int dbf_flush(xb_ctx *ctx, xb_area *a, int header, int32_t *err) {
  XB_UNUSED(ctx);
  dbf *d = state(a);
  if (d->dirty) {
    const unsigned char *rec = sealed(d);
    if (!write_record(d, rec, err)) return 0;
    if (d->recno - d->aheadFirst < d->aheadCount) /* the copy read ahead too */
      memcpy(d->ahead + (size_t)(d->recno - d->aheadFirst) * d->recordLen, rec, d->recordLen);
    uint16_t s = page_of(d, d->recno); /* and the record cache's */
    if (s) memcpy(page_record(d, s, d->recno), rec, d->recordLen);
    d->dirty = d->appended = 0;
  }
  if (header && !drain(d, err)) return 0;
  return !header || !d->changed || d->shared || write_header(d, err); /* shared: only append writes it */
}

static int dbf_sync(xb_ctx *ctx, xb_area *a, int32_t *err) {
  XB_UNUSED(ctx);
  dbf *d = state(a);
  if (d->readonly) return 1;
  return xb_platform_file_sync(xb_shared_handle(d->s), err) && (!d->hasMemo || d->memoFormat->sync(d->memo, err));
}

static int dbf_close(xb_ctx *ctx, xb_area *a, int32_t *err) {
  XB_UNUSED(ctx);
  dbf *d = state(a);
  int ok = dbf_flush(ctx, a, 1, err);
  int32_t closeErr = 0;
  if (!xb_shared_close(d->s, &closeErr) && ok) {
    *err = closeErr;
    ok = 0;
  }
  if (d->hasMemo && !d->memoFormat->close(d->memo, &closeErr) && ok) {
    *err = closeErr;
    ok = 0;
  }
  free(d->record);
  free(d->out);
  free(d->path);
  free(d->memoPath);
  free(d->ahead);
  free(d->behind);
  if (d->page) {
    for (uint32_t s = 0; s < d->pages.count; ++s) free(d->page[s].bytes);
    free(d->page);
    xb_pages_free(&d->pages);
  }
  free(d);
  free(a->fields);
  a->state = NULL;
  a->fields = NULL;
  return ok;
}

/* Shared: the record count from the file's size, which other programs' appends make grow before the header says
 * so. 0 when the size cannot be had (the count stays). */
static int count_again(dbf *d, int32_t *err) {
  int64_t size = xb_platform_file_seek(d->f, 0, FS_END, err);
  if (size < 0) return 0;
  if (size < (int64_t)d->headerLen) return 1;
  int64_t n = (size - d->headerLen) / d->recordLen;
  d->count = n > UINT32_MAX ? UINT32_MAX : (uint32_t)n;
  return 1;
}

static uint32_t dbf_lastrec(xb_ctx *ctx, xb_area *a, uint32_t upTo) {
  XB_UNUSED(ctx);
  dbf *d = state(a);
  int32_t ignored;
  if (d->shared && !a->snapshot && d->count < upTo) count_again(d, &ignored);
  return d->count;
}

/* Reads record `recno` into the record buffer: from the records read ahead, or with the ones after it when the
 * records are read in order, when `ahead` allows (a shared table: under the file lock only); exclusive, a record read
 * out of order comes with its page into the record cache. */
static int read_record(dbf *d, uint32_t recno, int ahead, int32_t *err) {
  if (d->behindCount && recno - d->behindFirst < d->behindCount) {
    memcpy(d->record, d->behind + (size_t)(recno - d->behindFirst) * d->recordLen, d->recordLen);
    return 1;
  }
  if (ahead && recno - d->aheadFirst < d->aheadCount) {
    memcpy(d->record, d->ahead + (size_t)(recno - d->aheadFirst) * d->recordLen, d->recordLen);
    return 1;
  }
  if (!d->shared) {
    uint16_t s = page_of(d, recno);
    if (s) {
      xb_pages_use(&d->pages, s);
      memcpy(d->record, page_record(d, s, recno), d->recordLen);
      return 1;
    }
  }
  if (!drain(d, err)) return 0; /* the file has every record before it is read */
  uint32_t n = DBF_AHEAD / d->recordLen;
  int inOrder = recno == d->lastRead + 1 && n >= 2;
  if (!inOrder && !d->shared) return read_page(d, recno, err);
  if (!inOrder || !ahead) return xb_file_read_at(d->f, record_pos(d, recno), d->record, d->recordLen, err);
  if (n > d->count - recno + 1) n = d->count - recno + 1;
  if (!d->ahead && !(d->ahead = malloc(DBF_AHEAD))) xb_gc_fatal("out of memory");
  d->aheadCount = 0;
  if (!xb_file_read_at(d->f, record_pos(d, recno), d->ahead, (size_t)n * d->recordLen, err)) return 0;
  d->aheadFirst = recno;
  d->aheadCount = n;
  memcpy(d->record, d->ahead, d->recordLen);
  return 1;
}

/* Makes record `recno` current; its bytes are read when first used (dbf_load). */
static int dbf_go(xb_ctx *ctx, xb_area *a, uint32_t recno, int32_t *err) {
  XB_UNUSED(ctx);
  XB_UNUSED(err);
  dbf *d = state(a);
  if (recno >= 1 && recno <= d->count) {
    if (recno != d->recno || d->shared) d->loaded = 0;
    d->recno = recno;
    return 1;
  }
  d->recno = d->count + 1; /* the blank record after the last */
  blank(a, d);
  d->loaded = 1;
  return 1;
}

static int dbf_load(xb_ctx *ctx, xb_area *a, int32_t *err) {
  XB_UNUSED(ctx);
  dbf *d = state(a);
  if (d->loaded) return 1;
  if (!read_record(d, d->recno, !d->shared || a->flocked || a->snapshot, err)) { /* else the blank record */
    d->recno = d->count + 1;
    blank(a, d);
    d->loaded = 1;
    return 0;
  }
  unseal(d);
  if (d->sealed && !d->keyed && d->keyNeeded) { /* its bytes are no values: the blank record after the last */
    *err = XB_FERR_ACCESS;
    d->recno = d->count + 1;
    blank(a, d);
    d->loaded = 1;
    return 0;
  }
  d->lastRead = d->recno;
  d->loaded = 1;
  return 1;
}

/* The bytes of record `recno`'s lock (0: the file lock's) and of the append lock, by the area's scheme. */
static void lock_range(const xb_area *a, const dbf *d, uint32_t recno, int high, uint64_t *pos, uint64_t *len) {
  const xb_lock_scheme *s = a->scheme;
  if (s->kind == XB_LOCKS_DBASE) {
    *pos = !recno ? XB_DBASE_LOCK : recno < XB_DBASE_LOCK ? XB_DBASE_LOCK - recno : 0u;
    *len = recno ? 1 : XB_DBASE_FILE;
    return;
  }
  if (s->kind == XB_LOCKS_FOXPRO && high) {
    *pos = (uint64_t)XB_FOX_HIGH_LOCK - (recno ? recno : XB_FOX_HIGH_FILE);
    *len = recno ? 1 : XB_FOX_HIGH_FILE;
    return;
  }
  if (s->kind == XB_LOCKS_FOXPRO) {
    *pos = recno ? XB_FOX_LOCK + (uint64_t)(recno - 1) * d->recordLen + d->headerLen : XB_FOX_LOCK + 1u;
    *len = recno ? 1 : XB_FOX_LOCK - 3u;
    return;
  }
  *pos = s->base + (recno ? recno : 1u);
  *len = recno ? 1 : s->fileLen;
}

static uint64_t append_lock(const xb_area *a) {
  const xb_lock_scheme *s = a->scheme;
  if (s->kind == XB_LOCKS_DBASE) return XB_DBASE_APPEND;
  if (s->kind != XB_LOCKS_FOXPRO) return s->base;
  return xb_area_production_open(a) ? XB_FOX_HIGH_LOCK : XB_FOX_LOCK;
}

/* dBASE IV's header lock (`len` bytes from XB_DBASE_LOCK: 1, or the file lock's), not waiting but tried a few times:
 * another program holds it a moment to take its own locks (Clipper's DBFMDX, seen in its system calls). */
static int dbase_header(dbf *d, uint64_t len, int32_t *err) {
  int had = 0;
  for (int tries = 0; !had && tries < XB_DBASE_TRIES; ++tries)
    had = xb_shared_lock(d->s, XB_DBASE_LOCK, len, XB_LOCK_WRITE, 0, err);
  return had;
}

/* Takes (`on`) or releases the locks that guard the header's writes: the append lock (waiting), or dBASE IV's append
 * lock (not waiting: another program's file lock holds it, and Clipper's DBFMDX then reports NetErr()) and header lock
 * after it. dBASE IV's file lock holds both: nothing to take or release under it. */
static int header_locks(const xb_area *a, dbf *d, int on, int32_t *err) {
  int dbase = a->scheme->kind == XB_LOCKS_DBASE;
  if (dbase && a->flocked) return 1;
  if (!on) {
    int32_t ignored = 0;
    int ok = !dbase || xb_shared_unlock(d->s, XB_DBASE_LOCK, 1, err);
    return xb_shared_unlock(d->s, append_lock(a), 1, ok ? err : &ignored) && ok;
  }
  if (!xb_shared_lock(d->s, append_lock(a), 1, XB_LOCK_WRITE, !dbase, err)) return 0;
  if (!dbase || dbase_header(d, 1, err)) return 1;
  int32_t ignored;
  xb_shared_unlock(d->s, append_lock(a), 1, &ignored);
  return 0;
}

/* Shared: under the header's locks, the record written at once after the last one in the file now, locked (unless the
 * file is), and the header with the new count. */
static int append_shared(xb_area *a, dbf *d, int32_t *err) {
  if (!header_locks(a, d, 1, err)) return 0;
  int ok = count_again(d, err);
  uint32_t recno = d->count + 1;
  int locked = !a->flocked;
  if (ok && recno == 0) { /* no record number left */
    *err = XB_FERR_FAILURE;
    ok = 0;
  }
  uint64_t pos, len;
  lock_range(a, d, recno, xb_area_production_open(a), &pos, &len);
  ok = ok && (!locked || xb_shared_lock(d->s, pos, len, XB_LOCK_WRITE, 0, err));
  if (ok) {
    blank(a, d);
    d->record[d->recordLen] = DBF_EOF;
    d->sealed = d->keyed;
    ok = xb_platform_file_write_at(d->f, record_pos(d, recno), sealed(d), d->recordLen + 1u, err);
    if (ok) {
      d->count = recno;
      ok = write_header(d, err);
    }
    int32_t ignored;
    if (!ok && locked) xb_shared_unlock(d->s, pos, len, &ignored);
  }
  int32_t unlockErr = 0;
  if (!header_locks(a, d, 0, &unlockErr) && ok) {
    *err = unlockErr;
    ok = 0;
  }
  if (ok) d->recno = recno;
  return ok;
}

static int dbf_append(xb_ctx *ctx, xb_area *a, uint32_t *recno, int32_t *err) {
  XB_UNUSED(ctx);
  dbf *d = state(a);
  if (!dbf_flush(ctx, a, 0, err)) return 0;
  if (d->shared) {
    if (!append_shared(a, d, err)) return 0;
    d->loaded = 1;
  } else {
    d->recno = ++d->count;
    blank(a, d);
    d->loaded = d->dirty = d->changed = d->appended = 1;
  }
  d->sealed = d->keyed;
  *recno = d->recno;
  return 1;
}

static void dbf_refresh(xb_ctx *ctx, xb_area *a) {
  XB_UNUSED(ctx);
  dbf *d = state(a);
  if (d->shared && !d->dirty && d->recno <= d->count) d->loaded = 0;
}

/* dBASE IV's lock of record `recno` (0: the file's), not waiting: a record's taken while the header's lock is (which
 * another program's file lock holds); the file's had when no record's is (their bytes taken and let go). */
static int dbase_lock(xb_area *a, dbf *d, uint32_t recno, int32_t *err) {
  uint64_t pos, len;
  lock_range(a, d, recno, 0, &pos, &len);
  if (!dbase_header(d, recno ? 1 : len, err)) return 0;
  int32_t ignored = 0;
  if (recno) {
    int ok = xb_shared_lock(d->s, pos, len, XB_LOCK_WRITE, 0, err);
    return xb_shared_unlock(d->s, XB_DBASE_LOCK, 1, ok ? err : &ignored) && ok;
  }
  int ok = count_again(d, err);
  uint32_t n = d->count < XB_DBASE_LOCK ? d->count : XB_DBASE_LOCK;
  if (ok && n)
    ok = xb_shared_lock(d->s, XB_DBASE_LOCK - n, n, XB_LOCK_WRITE, 0, err) &&
         xb_shared_unlock(d->s, XB_DBASE_LOCK - n, n, err);
  if (!ok) xb_shared_unlock(d->s, pos, len, &ignored);
  return ok;
}

/* Record `recno`'s lock (0: the file's), taken (`on`) or released; held by nobody else: 1, else 0 with 33. A lock
 * had on the current record (or the file) makes it read again: what was read before may be another program's past.
 * Records read ahead are dropped when the file lock comes or goes. */
static int dbf_lock(xb_ctx *ctx, xb_area *a, uint32_t recno, int on, int32_t *err) {
  XB_UNUSED(ctx);
  dbf *d = state(a);
  if (!d->shared || d->readonly) return 1;
  uint64_t pos, len;
  int high = xb_area_production_open(a);
  lock_range(a, d, recno, high, &pos, &len);
  if (!recno) d->aheadCount = 0;
  if (on && a->scheme->kind == XB_LOCKS_DBASE) {
    int ok = dbase_lock(a, d, recno, err);
    if (ok && (!recno || recno == d->recno) && d->recno <= d->count) d->loaded = 0;
    return ok;
  }
  if (!on) { /* FoxPro's: the production file may have opened or closed since the lock was taken; a range not held is
                nothing to release */
    int ok = xb_shared_unlock(d->s, pos, len, err);
    if (a->scheme->kind != XB_LOCKS_FOXPRO) return ok;
    lock_range(a, d, recno, !high, &pos, &len);
    return xb_shared_unlock(d->s, pos, len, err) && ok;
  }
  int ok = xb_shared_lock(d->s, pos, len, XB_LOCK_WRITE, 0, err);
  if (ok && (!recno || recno == d->recno) && d->recno <= d->count) d->loaded = 0;
  return ok;
}

/* The block number a memo field of `len` bytes holds (digits after blanks; 4 bytes: a 32-bit little-endian number),
 * 0 for none. */
static uint32_t memo_block(const char *p, uint32_t len) {
  if (len == DBF_MEMO_BINARY) return xb_get_le32((const unsigned char *)p);
  uint64_t n = 0;
  size_t i = 0;
  while (i < DBF_MEMO_LEN && p[i] == ' ') ++i;
  for (; i < DBF_MEMO_LEN && p[i] >= '0' && p[i] <= '9' && n <= UINT32_MAX; ++i) n = n * 10 + (uint64_t)(p[i] - '0');
  return n <= UINT32_MAX ? (uint32_t)n : 0;
}

uint32_t xb_dbf_memo_block(const unsigned char *field, uint32_t len) { return memo_block((const char *)field, len); }

/* Writes `block` as a memo field's text: right-aligned digits, blanks for 0 (4 bytes: the number). */
static void put_memo_block(char *p, uint32_t len, uint32_t block) {
  if (len == DBF_MEMO_BINARY) {
    xb_put_le32((unsigned char *)p, block);
    return;
  }
  memset(p, ' ', DBF_MEMO_LEN);
  for (int i = DBF_MEMO_LEN - 1; block && i >= 0; --i, block /= 10) p[i] = (char)('0' + block % 10);
}

/* The memo a field of `len` bytes names (rdd/memo.h): its format's reference, else the block it holds. */
static void memo_ref(const xb_memo_format *mf, const char *p, uint32_t len, xb_memo_ref *ref) {
  if (mf->get_ref) mf->get_ref((const unsigned char *)p, len, ref);
  else *ref = (xb_memo_ref){memo_block(p, len), 0, 0};
}

static void put_memo_ref(const xb_memo_format *mf, char *p, uint32_t len, const xb_memo_ref *ref) {
  if (mf->put_ref) mf->put_ref((unsigned char *)p, len, ref);
  else put_memo_block(p, len, ref->block);
}

static int dbf_get(xb_ctx *ctx, xb_area *a, uint32_t field, xb_item *r, int32_t *err) {
  dbf *d = state(a);
  if (!dbf_load(ctx, a, err)) return 0;
  const xb_field_info *fi = &a->fields[field];
  const char *p = (const char *)d->record + fi->offset;
  if (fi->type != 'M') {
    xb_field_decode(fi, p, r);
    return 1;
  }
  xb_memo_ref ref;
  memo_ref(d->memoFormat, p, fi->len, &ref);
  if (!d->memoFormat->read(ctx, d->memo, &ref, r, err)) return 0;
  if (r->type == XB_T_STRING) r->width = XB_STR_MEMO;
  return 1;
}

static int dbf_put(xb_ctx *ctx, xb_area *a, uint32_t field, const xb_item *v, int32_t *err) {
  dbf *d = state(a);
  if (!dbf_load(ctx, a, err)) return XB_PUT_FAILED;
  const xb_field_info *fi = &a->fields[field];
  char *p = (char *)d->record + fi->offset;
  int r = XB_PUT_OK;
  if (fi->type != 'M') {
    r = xb_field_encode(fi, p, v);
    if (r == XB_PUT_TYPE) return r;
  } else { /* the memo file is written at once; an empty memo is none */
    const xb_memo_format *mf = d->memoFormat;
    xb_memo_ref old, ref;
    memo_ref(mf, p, fi->len, &old);
    if (v->type == XB_T_STRING) {
      if (!mf->write(d->memo, &old, xb_str_data(v->v.s), v->v.s->len, &ref, err)) return XB_PUT_FAILED;
    } else { /* a value of another type in a format of values (rdd/flex.h, rdd/smt.c); one it does not hold: the
                area's error */
      int refused = 1;
      if (mf->write_value && !mf->write_value(d->memo, &old, v, &ref, &refused, err)) return XB_PUT_FAILED;
      if (refused) return XB_PUT_TYPE;
    }
    put_memo_ref(mf, p, fi->len, &ref);
  }
  d->dirty = d->changed = 1;
  return r;
}

static const unsigned char *dbf_field_bytes(xb_ctx *ctx, xb_area *a, uint32_t field) {
  XB_UNUSED(ctx);
  return state(a)->record + a->fields[field].offset;
}

static const unsigned char *dbf_record_bytes(xb_ctx *ctx, xb_area *a) { XB_UNUSED(ctx); return state(a)->record + 1; }

static int dbf_put_record_bytes(xb_ctx *ctx, xb_area *a, const unsigned char *bytes, int32_t *err) {
  XB_UNUSED(ctx);
  dbf *d = state(a);
  if (!dbf_load(ctx, a, err)) return 0;
  memcpy(d->record + 1, bytes, d->recordLen - 1);
  d->dirty = d->changed = 1;
  return 1;
}

static int dbf_deleted(xb_ctx *ctx, xb_area *a) { XB_UNUSED(ctx); return state(a)->record[0] == DBF_DELETED; }

static void dbf_set_deleted(xb_ctx *ctx, xb_area *a, int deleted) {
  XB_UNUSED(ctx);
  dbf *d = state(a);
  d->record[0] = deleted ? DBF_DELETED : ' ';
  d->dirty = d->changed = 1;
}

/* Cuts the file after `count` records and puts the end mark there. */
static int cut(dbf *d, int32_t *err) {
  int64_t end = record_pos(d, d->count + 1);
  unsigned char eof = DBF_EOF;
  d->changed = 1;
  return xb_platform_file_truncate(d->f, end, err) && xb_platform_file_write_at(d->f, end, &eof, 1, err);
}

/* Copies the memos of the current record after the last memo: the block of each copy in `blocks`, one per memo
 * field (0: none). */
static int copy_memos(xb_area *a, uint32_t *blocks, int32_t *err) {
  dbf *d = state(a);
  for (uint32_t k = 0; k < a->nfields; ++k) {
    if (a->fields[k].type != 'M') continue;
    xb_memo_ref ref;
    memo_ref(d->memoFormat, (const char *)d->record + a->fields[k].offset, a->fields[k].len, &ref);
    *blocks = 0;
    if (ref.block && !d->memoFormat->pack_copy(d->memo, &ref, blocks, err)) return 0;
    ++blocks;
  }
  return 1;
}

/* The memo fields of the current record: the blocks in `blocks`, less `shift` (none: 0). */
static void set_memos(xb_area *a, const uint32_t *blocks, uint32_t shift) {
  dbf *d = state(a);
  for (uint32_t k = 0; k < a->nfields; ++k) {
    if (a->fields[k].type != 'M') continue;
    char *p = (char *)d->record + a->fields[k].offset;
    xb_memo_ref ref;
    memo_ref(d->memoFormat, p, a->fields[k].len, &ref);
    uint32_t block = blocks ? *blocks++ : ref.block;
    if (!ref.block && !block) continue; /* no memo: the field as it is */
    ref.block = block ? block - shift : 0;
    put_memo_ref(d->memoFormat, p, a->fields[k].len, &ref);
  }
}

/* The memo blocks of a record's bytes added to the list `*blocks` (`*n` of them, room for `*cap`). */
static void add_memos(const xb_area *a, const unsigned char *record, uint32_t **blocks, size_t *n, size_t *cap) {
  for (uint32_t k = 0; k < a->nfields; ++k) {
    uint32_t block = a->fields[k].type == 'M' ? memo_block((const char *)record + a->fields[k].offset, a->fields[k].len)
                                              : 0;
    if (!block) continue;
    *blocks = xb_grow_for_one(*blocks, *n, cap, sizeof **blocks);
    (*blocks)[(*n)++] = block;
  }
}

/* PACK with memos goes in steps that each leave every record on a whole memo, so that a failure (a full disk) at any
 * of them loses nothing (rdd/memo.h): the memos of the records kept are copied after every older memo; the records
 * kept move to the front with their copies' blocks; the copies move to the first block when they fit before
 * themselves, the records follow, and the older memos are cut. A FlexFile file's memos stay where they are, as
 * Clipper's (values by pointer may be anywhere: in the root, in a table's numbers): the memos of the records removed
 * are freed once the records are gone. With `keepAll` every record stays, deleted ones too (sx_MemoPack()): only the
 * memos move. */
static int pack(xb_area *a, int keepAll, int32_t *err) {
  dbf *d = state(a);
  uint32_t memos = 0, kept = 0, from = 0, shift = 0;
  for (uint32_t k = 0; k < a->nfields; ++k) memos += a->fields[k].type == 'M';
  int stay = memos && xb_memo_typed(d->memoFormat, d->memo);
  uint32_t *removed = NULL;
  size_t nRemoved = 0, capRemoved = 0;
  if (stay) memos = 0;
  if (memos && d->count > SIZE_MAX / sizeof(uint32_t) / memos) {
    *err = XB_FERR_FAILURE;
    return 0;
  }
  size_t len = d->recordLen, per = DBF_AHEAD / len ? DBF_AHEAD / len : 1; /* records read at a time */
  unsigned char *in = malloc(per * len), *out = malloc(per * len);
  uint32_t *blocks = memos ? malloc(((size_t)d->count * memos + 1) * sizeof *blocks) : NULL;
  if (!in || !out || (memos && !blocks)) xb_gc_fatal("out of memory");
  int ok = !memos || d->memoFormat->pack_begin(d->memo, &from, err);
  for (uint32_t k = 1; ok && memos && k <= d->count; k += (uint32_t)per) {
    size_t n = d->count - k + 1 < per ? d->count - k + 1 : per;
    ok = xb_file_read_at(d->f, record_pos(d, k), in, n * len, err);
    for (size_t j = 0; ok && j < n; ++j) {
      if (!keepAll && deleted_mark(in[j * len])) continue;
      memcpy(d->record, in + j * len, len);
      ok = copy_memos(a, blocks + (size_t)kept++ * memos, err);
    }
  }
  /* The records kept move to the front: each written no later than read (the block read whole first), so the moves
   * never write over a record still to read; the ones before the first deleted stay where they are. */
  kept = 0;
  size_t pending = 0;
  uint32_t first = 0; /* where the records pending in `out` go */
  for (uint32_t k = 1; ok && k <= d->count; k += (uint32_t)per) {
    size_t n = d->count - k + 1 < per ? d->count - k + 1 : per;
    ok = xb_file_read_at(d->f, record_pos(d, k), in, n * len, err);
    for (size_t j = 0; ok && j < n; ++j) {
      if (!keepAll && deleted_mark(in[j * len])) {
        if (stay) add_memos(a, in + j * len, &removed, &nRemoved, &capRemoved);
        continue;
      }
      memcpy(d->record, in + j * len, len);
      if (memos) set_memos(a, blocks + (size_t)kept * memos, 0);
      ++kept;
      if (kept == k + j && !memos) continue;
      if (!pending) first = kept;
      memcpy(out + pending++ * len, d->record, len);
      if (pending == per) {
        ok = xb_platform_file_write_at(d->f, record_pos(d, first), out, pending * len, err);
        pending = 0;
      }
    }
  }
  if (ok && pending) ok = xb_platform_file_write_at(d->f, record_pos(d, first), out, pending * len, err);
  free(blocks);
  if (ok) {
    d->count = kept;
    ok = cut(d, err) && (!memos || d->memoFormat->pack_move(d->memo, from, &shift, err));
  }
  for (size_t k = 0; ok && k < nRemoved; ++k) {
    xb_memo_ref gone = {removed[k], 0, 0}, none;
    ok = d->memoFormat->write(d->memo, &gone, NULL, 0, &none, err);
  }
  free(removed);
  for (uint32_t k = 1; ok && shift && k <= d->count; k += (uint32_t)per) { /* the memo blocks moved down by `shift` */
    size_t n = d->count - k + 1 < per ? d->count - k + 1 : per;
    ok = xb_file_read_at(d->f, record_pos(d, k), in, n * len, err);
    for (size_t j = 0; ok && j < n; ++j) {
      memcpy(d->record, in + j * len, len);
      set_memos(a, NULL, shift);
      memcpy(in + j * len, d->record, len);
    }
    ok = ok && xb_platform_file_write_at(d->f, record_pos(d, k), in, n * len, err);
  }
  free(in);
  free(out);
  return ok && (!memos || d->memoFormat->pack_end(d->memo, from, shift, err));
}

static int dbf_pack(xb_ctx *ctx, xb_area *a, int32_t *err) {
  XB_UNUSED(ctx);
  dbf *d = state(a);
  d->aheadCount = 0;
  drop_pages(d);
  int ok = dbf_flush(ctx, a, 0, err) && drain(d, err) && pack(a, 0, err);
  d->recno = d->count + 1; /* the record read last is no longer the current one */
  blank(a, d);
  d->loaded = 1;
  return ok;
}

static int dbf_zap(xb_ctx *ctx, xb_area *a, int32_t *err) {
  XB_UNUSED(ctx);
  dbf *d = state(a);
  d->aheadCount = 0;
  drop_pages(d);
  d->behindCount = 0; /* records ZAP removes */
  d->dirty = d->appended = 0;
  d->count = 0;
  d->recno = 1; /* the blank record after the last */
  blank(a, d);
  d->loaded = 1;
  return cut(d, err) && (!d->hasMemo || d->memoFormat->zap(d->memo, err));
}

static uint32_t dbf_header_size(xb_ctx *ctx, xb_area *a) { XB_UNUSED(ctx); return state(a)->headerLen; }
static uint32_t dbf_record_size(xb_ctx *ctx, xb_area *a) { XB_UNUSED(ctx); return state(a)->recordLen; }

/* The date of the last update a header tells (0, the empty date, for none that is valid): a year of two digits is the
 * latest year ending in them that is not past the next one (a file stamped by a clock a little ahead; Clipper reads
 * 1900 and them: its own 26 of 2026 as 1926). */
static int64_t header_date(const unsigned char *h) {
  int year = 1900 + h[DBF_UPDATED];
  if (h[DBF_UPDATED] < DBF_TWO_DIGITS) {
    int y, m, d;
    xb_platform_local_date(&y, &m, &d);
    year = y - y % DBF_TWO_DIGITS + h[DBF_UPDATED];
    if (year > y + 1) year -= DBF_TWO_DIGITS;
  }
  return xb_date_encode(year, h[DBF_UPDATED + 1], h[DBF_UPDATED + 2]);
}

static int64_t dbf_last_update(xb_ctx *ctx, xb_area *a) {
  XB_UNUSED(ctx);
  return header_date(state(a)->header);
}

/* __DbfHeader( cFile ): { nRecords, dLastUpdate } as the header of the file at that path tells them, read as bytes
 * whatever the file is (DIR's list of tables, rtl/files.prg); { 0, the empty date } when it has fewer bytes than the
 * two or cannot be read. */
void xbf___DBFHEADER(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  unsigned char h[DBF_UPDATED + DBF_STAMP_LEN] = {0}; /* the header up to the end of its date and count */
  const char *path = argc > 0 && argv[0].type == XB_T_STRING ? xb_item_cstr(&argv[0]) : NULL;
  xb_file f;
  int32_t err = 0;
  if (path && xb_shared_plain_open(path, FO_READ | FO_SHARED, &f, &err)) {
    if (!xb_file_read_at(f, 0, h, sizeof h, &err)) memset(h, 0, sizeof h);
    xb_shared_plain_close(f, &err);
  }
  xb_array *a = xb_array_alloc(2);
  xb_set_array(ret, a);
  xb_set_int(&xb_array_items(a)[0], xb_get_le32(h + DBF_COUNT));
  xb_set_date(&xb_array_items(a)[1], header_date(h));
}

/* The flag is written with the header (its date and count too) in an exclusive table, alone in a shared one. */
static int dbf_set_production(xb_ctx *ctx, xb_area *a, int on, int32_t *err) {
  XB_UNUSED(ctx);
  dbf *d = state(a);
  unsigned char flags = (unsigned char)(on ? d->header[DBF_FLAGS] | DBF_HAS_PRODUCTION
                                           : d->header[DBF_FLAGS] & ~DBF_HAS_PRODUCTION);
  if (flags == d->header[DBF_FLAGS] || d->readonly || a->readonly) return 1;
  d->header[DBF_FLAGS] = flags;
  if (!d->shared) return write_header(d, err);
  if (!header_locks(a, d, 1, err)) return 0;
  int ok = xb_platform_file_write_at(d->f, DBF_FLAGS, &flags, 1, err);
  int32_t unlockErr = 0;
  if (!header_locks(a, d, 0, &unlockErr) && ok) {
    *err = unlockErr;
    ok = 0;
  }
  return ok;
}

/* The DBF driver's state of an area, NULL for another driver's. */
static dbf *dbf_of(const xb_area *a) { return a->rdd->open == dbf_open ? a->state : NULL; }

int xb_dbf_facts_of(xb_ctx *ctx, const xb_area *a, xb_dbf_facts *f) {
  const dbf *d = dbf_of(a);
  if (!d) return 0;
  const xb_memo_format *mf = d->hasMemo ? d->memoFormat : a->rdd->memo;
  f->path = d->path;
  f->handle = d->f;
  f->loaded = d->loaded;
  f->dirty = d->dirty;
  f->hasProduction = (d->header[DBF_FLAGS] & DBF_HAS_PRODUCTION) != 0;
  f->memoExt = d->hasMemo ? d->memoExt : xb_dbf_memo_ext(ctx, mf);
  f->hasMemo = d->hasMemo;
  f->memoHandle = d->hasMemo ? mf->handle(d->memo) : 0;
  f->memo = d->hasMemo ? d->memo : NULL;
  f->memoPath = d->memoPath;
  f->memoFormat = mf;
  f->memoBlock = d->hasMemo ? mf->block_size(d->memo) : 0;
  return 1;
}

int xb_dbf_takes_key(const xb_area *a) {
  const dbf *d = dbf_of(a);
  unsigned char kind = d ? d->header[0] & DBF_KIND : 0;
  return d && !d->hasMemo && (kind == DBF_KIND_PLAIN || kind == DBF_KIND_ENCRYPTED);
}

int xb_dbf_set_key(xb_ctx *ctx, xb_area *a, const unsigned char *key, int32_t *err) {
  dbf *d = dbf_of(a);
  if (!xb_dbf_takes_key(a)) return 0;
  if (!dbf_flush(ctx, a, 0, err)) return 0;
  d->keyed = key != NULL;
  if (key) memcpy(d->key, key, XB_SIX_KEY);
  if (d->recno <= d->count) d->loaded = 0; /* read again under the key */
  return 1;
}

void xb_dbf_key_needed(xb_area *a) {
  dbf *d = dbf_of(a);
  if (d) d->keyNeeded = 1;
}

int xb_dbf_key(const xb_area *a, unsigned char *key) {
  const dbf *d = dbf_of(a);
  if (!d || !d->keyed) return 0;
  memcpy(key, d->key, XB_SIX_KEY);
  return 1;
}

int xb_dbf_encrypted(const xb_area *a) {
  const dbf *d = dbf_of(a);
  return d ? (d->header[0] & DBF_KIND) == DBF_KIND_ENCRYPTED : -1;
}

int xb_dbf_record_encrypted(xb_ctx *ctx, xb_area *a, int32_t *err) {
  dbf *d = dbf_of(a);
  if (!d) return -1;
  return dbf_load(ctx, a, err) ? d->sealed : -1;
}

int xb_dbf_crypt(xb_ctx *ctx, xb_area *a, int on, const unsigned char *key, int32_t *err) {
  dbf *d = dbf_of(a);
  if (!xb_dbf_takes_key(a) || (!on && !d->keyed)) return 0;
  if (!dbf_flush(ctx, a, 1, err)) return 0;
  d->aheadCount = 0;
  drop_pages(d);
  size_t len = d->recordLen, per = DBF_AHEAD / len ? DBF_AHEAD / len : 1; /* records read at a time */
  unsigned char *chunk = malloc(per * len);
  if (!chunk) xb_gc_fatal("out of memory");
  int ok = 1;
  for (uint32_t k = 1; ok && k <= d->count; k += (uint32_t)per) {
    size_t n = d->count - k + 1 < per ? d->count - k + 1 : per;
    ok = xb_file_read_at(d->f, record_pos(d, k), chunk, n * len, err);
    for (size_t j = 0; ok && j < n; ++j) {
      memcpy(d->record, chunk + j * len, len);
      unseal(d); /* under the key read with */
      int keyed = d->keyed;
      unsigned char old[XB_SIX_KEY];
      memcpy(old, d->key, XB_SIX_KEY);
      d->keyed = on;
      if (on) memcpy(d->key, key, XB_SIX_KEY);
      d->sealed = 0;
      memcpy(chunk + j * len, sealed(d), len);
      d->keyed = keyed;
      memcpy(d->key, old, XB_SIX_KEY);
    }
    ok = ok && xb_platform_file_write_at(d->f, record_pos(d, k), chunk, n * len, err);
  }
  free(chunk);
  if (!ok) return 0;
  d->keyed = on;
  if (on) memcpy(d->key, key, XB_SIX_KEY);
  d->header[0] = (unsigned char)((d->header[0] & ~DBF_KIND) | (on ? DBF_KIND_ENCRYPTED : DBF_KIND_PLAIN));
  d->changed = 1;
  if (d->recno <= d->count) d->loaded = 0;
  else blank(a, d);
  return dbf_flush(ctx, a, 1, err);
}

int xb_dbf_rollback(xb_ctx *ctx, xb_area *a) {
  XB_UNUSED(ctx);
  dbf *d = dbf_of(a);
  if (!d) return 0;
  if (!d->dirty) return 1;
  if (d->appended) { /* blank again, written so */
    blank(a, d);
    d->sealed = d->keyed;
    return 1;
  }
  d->dirty = 0;
  d->loaded = 0;
  return 1;
}

int xb_dbf_memo_pack(xb_ctx *ctx, xb_area *a, int32_t *err) {
  dbf *d = dbf_of(a);
  if (!d) return -1;
  if (!d->hasMemo || xb_memo_typed(d->memoFormat, d->memo)) return dbf_flush(ctx, a, 1, err);
  d->aheadCount = 0;
  drop_pages(d);
  int ok = dbf_flush(ctx, a, 0, err) && drain(d, err) && pack(a, 1, err) && dbf_flush(ctx, a, 1, err);
  if (d->recno <= d->count) d->loaded = 0; /* its memo blocks moved */
  else blank(a, d);                        /* PACK's steps used the record's buffer */
  return ok;
}

int xb_dbf_mark_encrypted(const char *path, int32_t *err) {
  xb_shared *s;
  if (!xb_shared_open(path, 0, 1, 0, &s, err)) return 0;
  unsigned char version;
  int ok = xb_file_read_at(xb_shared_handle(s), 0, &version, 1, err);
  if (ok && version == DBF_VERSION) {
    version = (unsigned char)((version & ~DBF_KIND) | DBF_KIND_ENCRYPTED);
    ok = xb_platform_file_write_at(xb_shared_handle(s), 0, &version, 1, err);
  }
  int32_t closeErr = 0;
  if (!xb_shared_close(s, &closeErr) && ok) {
    *err = closeErr;
    ok = 0;
  }
  return ok;
}

/* The DBF drivers: the same table code, each with its memo, order and lock formats. */
#define DBF_DRIVER(NAME, MEMO, INDEX, LOCKS)                                                                          \
  {.name = NAME,                                                                                                      \
   .ext = ".dbf",                                                                                                     \
   .memo = MEMO,                                                                                                      \
   .index = INDEX,                                                                                                    \
   .lockScheme = LOCKS,                                                                                               \
   .check = xb_dbf_check,                                                                                             \
   .create = dbf_create,                                                                                              \
   .open = dbf_open,                                                                                                  \
   .close = dbf_close,                                                                                                \
   .lastrec = dbf_lastrec,                                                                                            \
   .go = dbf_go,                                                                                                      \
   .flush = dbf_flush,                                                                                                \
   .sync = dbf_sync,                                                                                                  \
   .append = dbf_append,                                                                                              \
   .lock = dbf_lock,                                                                                                  \
   .get = dbf_get,                                                                                                    \
   .put = dbf_put,                                                                                                    \
   .field_bytes = dbf_field_bytes,                                                                                    \
   .record_bytes = dbf_record_bytes,                                                                                  \
   .put_record_bytes = dbf_put_record_bytes,                                                                          \
   .load = dbf_load,                                                                                                  \
   .refresh = dbf_refresh,                                                                                            \
   .deleted = dbf_deleted,                                                                                            \
   .set_deleted = dbf_set_deleted,                                                                                    \
   .pack = dbf_pack,                                                                                                  \
   .zap = dbf_zap,                                                                                                    \
   .header_size = dbf_header_size,                                                                                    \
   .record_size = dbf_record_size,                                                                                    \
   .last_update = dbf_last_update,                                                                                    \
   .set_production = dbf_set_production}

const xb_rdd xb_rdd_dbf = DBF_DRIVER("DBFNTX", &xb_memo_dbt, &xb_index_ntx, XB_LOCKS_CLIPPER);
const xb_rdd xb_rdd_dbfndx = DBF_DRIVER("DBFNDX", &xb_memo_dbt, &xb_index_ndx, XB_LOCKS_CLIPPER);
const xb_rdd xb_rdd_dbfcdx = DBF_DRIVER("DBFCDX", &xb_memo_fpt, &xb_index_cdx, XB_LOCKS_CLIPPER);
const xb_rdd xb_rdd_dbfmdx = DBF_DRIVER("DBFMDX", &xb_memo_dbt4, &xb_index_mdx, XB_LOCKS_DBASE);
/* _DBFCDX, Clipper's DBFCDX without its memos (its DBFCDX is DBFMEMO over it): CDX orders and DBFCDX's locks, the
 * memos of the tables it creates DBT files, as Clipper's. */
const xb_rdd xb_rdd_dbfcdx_plain = DBF_DRIVER("_DBFCDX", &xb_memo_dbt, &xb_index_cdx, XB_LOCKS_CLIPPER);
/* DBFMEMO over DBFNTX, its super driver until MemoSetSuper() names another (rdd/blob.c). */
const xb_rdd xb_rdd_dbfmemo = DBF_DRIVER("DBFMEMO", &xb_memo_dbv, &xb_index_ntx, XB_LOCKS_CLIPPER);
/* The reference's drivers of tables with memos and no orders of their own: FPT, DBT and SMT memos. */
const xb_rdd xb_rdd_dbffpt = DBF_DRIVER("DBFFPT", &xb_memo_fpt, NULL, XB_LOCKS_CLIPPER);
const xb_rdd xb_rdd_dbfdbt = DBF_DRIVER("DBFDBT", &xb_memo_dbt, NULL, XB_LOCKS_CLIPPER);
const xb_rdd xb_rdd_dbfsmt = DBF_DRIVER("DBFSMT", &xb_memo_smt, NULL, XB_LOCKS_CLIPPER);
/* DBFNSX, SIx's driver: NSX orders, SMT memos for the tables it creates, Clipper's locks. */
const xb_rdd xb_rdd_dbfnsx = DBF_DRIVER("DBFNSX", &xb_memo_smt, &xb_index_nsx, XB_LOCKS_CLIPPER);
/* SIXCDX, SIx's CDX driver: CDX orders in SIx's form, FPT memos for the tables it creates, FoxPro's locks. */
const xb_rdd xb_rdd_sixcdx = DBF_DRIVER("SIXCDX", &xb_memo_fpt, &xb_index_sixcdx, XB_LOCKS_FOXPRO);

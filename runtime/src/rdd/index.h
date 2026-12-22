/* Order files of the DBF drivers: NTX (Clipper's, one order per file; rdd/ntx.c), NDX (dBASE III's, one order per
 * file; rdd/ndx.c), CDX (FoxPro's, orders as the tags of one file, and SIx's form of it; rdd/cdx.c), MDX (dBASE IV's,
 * tags too; rdd/mdx.c) and NSX (SIx's, tags too; rdd/nsx.c), one interface. A file is a bag; each order in it a tag,
 * which keeps a cursor on one entry that navigation moves without searching again. Every operation works in the
 * order's own order (a descending order's first entry is its greatest key), whatever the file stores. */
#ifndef XB_INDEX_H
#define XB_INDEX_H

#include "xbrt_int.h"

#include <string.h>

#define XB_INDEX_KEY_MAX 256  /* bytes of a key, and of the key and condition expressions' text */
#define XB_INDEX_NAME_MAX 10  /* characters of an order's name, as NTX and CDX keep them */
/* The `err` of a format's failure whose error is raised already (a format of no files: the driver's own), so that the
 * work area raises no second one. */
#define XB_INDEX_RAISED (-1)
/* The batches of marked records (marked()) a work area takes before it reads an order as it stands. */
#define XB_MARK_ROUNDS 16

typedef struct xb_bag xb_bag;
typedef struct xb_tag xb_tag;

/* What an order is: its expressions' text, its key's type (C N D L), length and decimals, its flags. */
typedef struct xb_index_info {
  char key[XB_INDEX_KEY_MAX + 1];  /* the key expression's text */
  char cond[XB_INDEX_KEY_MAX + 1]; /* the FOR condition's text, "" for none */
  char type;                       /* 0 until the key was evaluated */
  uint32_t keyLen, keyDec;
  int unique, descend;
  int partial;                     /* records may lack their entries: built from some only (WHILE, NEXT, RECORD, REST,
                                      USECURRENT; CDX notes it), chilled or made custom since */
  int whole;                       /* a build's: every record was offered to it (no scope, WHILE or EVAL stopped it) */
  int custom;                      /* its entries are the program's (ordKeyAdd(), ordKeyDel()), not kept by changes */
  int production;                  /* in the table's production file: MDX notes it in the file's header */
} xb_index_info;

/* A place among the entries: before the first whose key's first `len` bytes come at or after `key` (`past`: after
 * them), or, with `whole`, before the entry (key, recno) (keyLen bytes compared). */
typedef struct xb_index_bound {
  const unsigned char *key;
  size_t len;
  uint32_t recno;
  int whole, past;
} xb_index_bound;

struct xb_ifile_locks; /* rdd/ifile.h */

/* An order format. The operations that may run the program's code get the context, and opening and building the
 * work area too: those of the orders of drivers written in xBase (rdd/objindex.c) are messages to the driver's table;
 * the files' formats use neither. */
typedef struct xb_index_format {
  const char *ext;    /* ".ntx" */
  int lockScheme;     /* the lock scheme (rdd.h) of its files and tables by default: its number */
  int tagged;         /* a file holds several orders, named: REINDEX makes the file anew with all of them */
  uint32_t keyMax;    /* the longest key */
  int tiesByRecord;   /* a bulk build orders equal keys by record number, not in the order they were collected */
  int custom;         /* its files keep custom orders (info.custom): NTX's do not, so it makes none */
  /* dBASE III's NDX: its keys are C, N or D only; an order takes no FOR condition, no WHILE, NEXT, RECORD or REST and
   * no DESCENDING (making one is the driver's Operation not supported); a SEEK of a value of another type than the
   * key's is the driver's Data type error (1020); a build gets its entries in the order they were collected and adds
   * them one by one, as Clipper's DBFNDX makes the file. */
  int dbase3;
  const char *types;  /* the key types its orders take (NULL: C N D L) */
  int32_t typeError;  /* the subcode of a key of another type (0: 1026) */
  int alwaysOpens;    /* the production file opens with the table whatever SET AUTOPEN, none of its orders controlling
                         whatever SET AUTORDER (Clipper's DBFMDX) */
  int keepsPlace;     /* a tag replaced by one of its name keeps its place among its file's tags (NSX's slots): its
                         order keeps its place in the area's list too */
  int customQuiet;    /* ordKeyAdd() and ordKeyDel() of an order that is not custom do nothing and give .F. (SIx's
                         CDX), not the driver's Argument error */
  int productionOnPath; /* a table named without a directory finds its production file in SET DEFAULT's directory
                           and SET PATH's too when it is not beside it (SIx's CDX) */
  int noFiles;        /* its bags are no files (the orders of drivers written in xBase): none is erased or looked for
                         on the disk (a missing one opens as XB_FERR_NOT_FOUND). Its callbacks run the driver's code,
                         whose error handlers may close the area: one that ends with the area closed fails (0, or -1
                         for a cursor's), touching neither the tag nor the bag; the caller then touches no order */

  /* Keys. The length and decimals of a key of value `v` (its type known); a value's key (`*used`: the bytes a SEEK
   * compares, fewer for a shorter string), 0 when its type is not the order's; a key's value again (a number with
   * `dec` decimals when the key keeps none); keys compared in the order's order (the first `len` bytes). */
  void (*key_shape)(const xb_item *v, char type, uint32_t *len, uint32_t *dec);
  int (*value_key)(const xb_index_info *info, const xb_item *v, unsigned char *out, size_t *used);
  void (*key_value)(const xb_index_info *info, const unsigned char *key, uint16_t dec, xb_item *r);
  int (*compare)(const xb_index_info *info, const unsigned char *a, const unsigned char *b, size_t len);
  /* The order of a bulk build's entries: whether `info`'s file keeps them by key the other way round (an NTX
   * descending order) rather than ascending. */
  int (*stored_descending)(const xb_index_info *info);

  /* Files. Opening gives the bag and its tags (tag_at: in the bag's order, with their names; NULL: the file's name).
   * Building makes tag `name` (upper case, at most XB_INDEX_NAME_MAX characters) from `count` entries sorted as
   * stored_descending says (dbase3: in the order collected; unique already applied, the first collected of equal
   * keys kept), of a table of `records` records: in `*bag` when it is open,
   * else in the file at `path`, opened (`fresh`: made anew, else the tag is added or replaced); the tag in `*tag`.
   * Removing takes a tag out of its bag (ordDestroy()); a bag left without tags, and an untagged format's, is the
   * caller's to erase once closed. `locks`: the file's shared locks, its table's lock scheme's (rdd.h). */
  int (*open)(xb_ctx *ctx, struct xb_area *a, const char *path, int readonly, int exclusive,
              const struct xb_ifile_locks *locks, xb_bag **out, int32_t *err);
  uint32_t (*tag_count)(const xb_bag *b);
  xb_tag *(*tag_at)(xb_bag *b, uint32_t i, xb_index_info *info, const char **name);
  int (*build)(xb_ctx *ctx, struct xb_area *a, xb_bag **bag, const char *path, const char *name, int fresh,
               const xb_index_info *info, const unsigned char *keys, const uint32_t *recnos, uint32_t count,
               uint32_t records, int readonly, int exclusive, const struct xb_ifile_locks *locks, xb_tag **tag,
               int32_t *err);
  int (*remove)(xb_ctx *ctx, xb_bag *b, xb_tag *t, int32_t *err);
  /* Makes the tag custom or not (info.custom) in its file, under the write lock; a format without custom orders has
   * none. */
  int (*set_custom)(xb_ctx *ctx, xb_tag *t, int on, int32_t *err);
  /* The key type, once the order's key was evaluated on opening (CDX trims keys by it). */
  void (*set_type)(xb_tag *t, char type);
  /* Holds the bag's lock (shared: `write` or read) across several operations of its tags, which then take it no
   * more themselves, until let go (what changed is written then); nested holds count and keep the first's kind (a
   * change inside a read hold takes the write lock for its time: rdd/ifile.h). 0 after an error. */
  int (*hold)(xb_ctx *ctx, xb_bag *b, int write, int32_t *err);
  int (*let_go)(xb_ctx *ctx, xb_bag *b, int32_t *err);
  /* Whether another user holds the bag's lock now (sx_IsROXLock(): rdd/ifile.h's xb_ifile_busy); NULL for bags of no
   * files. */
  int (*busy)(xb_bag *b, int32_t *err);
  /* Writes the pages and the header that changed; flush and close the bag. */
  int (*flush)(xb_ctx *ctx, xb_bag *b, int32_t *err);
  /* Has the system write the file to the disk (COMMIT, after flush; nothing for a bag open read-only). */
  int (*sync)(xb_ctx *ctx, xb_bag *b, int32_t *err);
  int (*close)(xb_ctx *ctx, xb_bag *b, int32_t *err);
  /* The file's handle (dbOrderInfo( DBOI_FILEHANDLE )). */
  xb_file (*handle)(const xb_bag *b);

  /* The cursor of a tag. Each returns 1 on an entry (its record number in `recno`), 0 when there is none there (an
   * empty order, past either end), -1 after a file error (in `err`). */
  int (*first)(xb_ctx *ctx, xb_tag *t, uint32_t *recno, int32_t *err);
  int (*last)(xb_ctx *ctx, xb_tag *t, uint32_t *recno, int32_t *err);
  int (*next)(xb_ctx *ctx, xb_tag *t, uint32_t *recno, int32_t *err);
  int (*prev)(xb_ctx *ctx, xb_tag *t, uint32_t *recno, int32_t *err);
  /* The first entry whose key's first `len` bytes come at or after `key` (`last`: the last one whose first `len`
   * bytes come at or before it). */
  int (*seek)(xb_ctx *ctx, xb_tag *t, const unsigned char *key, size_t len, int last, uint32_t *recno, int32_t *err);
  /* The entry (key, recno), or the first after where it would be. */
  int (*find)(xb_ctx *ctx, xb_tag *t, const unsigned char *key, uint32_t recno, uint32_t *found, int32_t *err);
  /* The entries not before `lo` and before `hi` (NULL: no bound that side); not before `lo` and before the cursor's
   * entry; the cursor on entry `k` (from 0) of those not before `lo`. */
  int (*count)(xb_ctx *ctx, xb_tag *t, const xb_index_bound *lo, const xb_index_bound *hi, uint64_t *n, int32_t *err);
  int (*count_before)(xb_ctx *ctx, xb_tag *t, const xb_index_bound *lo, uint64_t *n, int32_t *err);
  int (*select)(xb_ctx *ctx, xb_tag *t, const xb_index_bound *lo, uint64_t k, uint32_t *recno, int32_t *err);
  /* The key of the entry the cursor is on (keyLen bytes; NULL when it is on none), until the cursor moves; whether
   * the cursor is on record `recno`'s entry with nothing changed since it got there. */
  const unsigned char *(*key)(xb_tag *t);
  int (*at)(const xb_tag *t, uint32_t recno);
  /* A record's entry changes: the one of key `old` goes, one of `key` comes (NULL: none), in one operation; the
   * cursor is then on none. Adding an entry a unique order has the key of is nothing. */
  int (*replace)(xb_ctx *ctx, xb_tag *t, const unsigned char *old, const unsigned char *key, uint32_t recno,
                 int32_t *err);
  /* A format of no files: records whose entries are no longer their keys (rows another program wrote, which keeps no
   * order), a batch of them in `*recnos` (malloc'ed; `*n` 0: none, nothing allocated); the work area makes their
   * entries again (replace()), then asks again (xb_order_settle_marks(), which the format calls when a cursor's answer
   * says there are some). NULL: never. 0 after an error. */
  int (*marked)(xb_ctx *ctx, xb_tag *t, uint32_t **recnos, uint32_t *n, int32_t *err);
} xb_index_format;

extern const xb_index_format xb_index_ntx;
extern const xb_index_format xb_index_ndx;
extern const xb_index_format xb_index_cdx;
extern const xb_index_format xb_index_sixcdx;  /* rdd/cdx.c: SIx's CDX files (SIXCDX) */
extern const xb_index_format xb_index_mdx;
extern const xb_index_format xb_index_nsx;     /* rdd/nsx.c: SIx's NSX files (DBFNSX) */
extern const xb_index_format xb_index_object; /* rdd/objindex.c */

/* A number's key in CDX files and NDX keys in memory: its double, big-endian, the sign bit set for one not below zero
 * (minus zero is zero), every bit turned for a negative one, so that bytes compare as the numbers do. */
#define XB_INDEX_SIGN 0x80
#define XB_INDEX_NUMBER_LEN 8

/* The keys of CDX and NDX (rdd/index.c): a string's bytes (padded with blanks or cut), a number's and a date's day
 * number's double as above (a key of another length, a file whose key is not a number, takes none), a logical's T or
 * F (NDX keeps none). */
void xb_index_double_key_shape(const xb_item *v, char type, uint32_t *len, uint32_t *dec);
int xb_index_double_value_key(const xb_index_info *info, const xb_item *v, unsigned char *out, size_t *used);
void xb_index_double_key_value(const xb_index_info *info, const unsigned char *key, uint16_t dec, xb_item *r);
/* Their order (CDX's, the orders of drivers written in xBase): the bytes', the other way round for a descending order,
 * stored ascending. */
int xb_index_bytes_compare(const xb_index_info *info, const unsigned char *a, const unsigned char *b, size_t len);
int xb_index_stored_ascending(const xb_index_info *info);
/* An expression's text (or a name) from an index file's header into `out` (room for `max` bytes and a NUL): up to a
 * NUL, `max` bytes at most (and XB_INDEX_KEY_MAX), trailing blanks left out (CDX, MDX, NSX). */
void xb_index_header_text(const unsigned char *h, size_t max, char *out);

static inline void xb_index_number_key(double d, unsigned char *out) {
  if (d == 0) d = 0; /* minus zero */
  uint64_t bits;
  memcpy(&bits, &d, sizeof bits);
  for (int i = 0; i < XB_INDEX_NUMBER_LEN; ++i) out[i] = (unsigned char)(bits >> 8 * (XB_INDEX_NUMBER_LEN - 1 - i));
  if (out[0] & XB_INDEX_SIGN) {
    for (int i = 0; i < XB_INDEX_NUMBER_LEN; ++i) out[i] = (unsigned char)~out[i];
  } else {
    out[0] ^= XB_INDEX_SIGN;
  }
}

static inline double xb_index_key_number(const unsigned char *k) {
  unsigned char b[XB_INDEX_NUMBER_LEN];
  memcpy(b, k, sizeof b);
  if (b[0] & XB_INDEX_SIGN) {
    b[0] ^= XB_INDEX_SIGN;
  } else {
    for (size_t i = 0; i < sizeof b; ++i) b[i] = (unsigned char)~b[i];
  }
  uint64_t bits = 0;
  for (size_t i = 0; i < sizeof b; ++i) bits = bits << 8 | b[i];
  double d;
  memcpy(&d, &bits, sizeof d);
  return d;
}

#endif

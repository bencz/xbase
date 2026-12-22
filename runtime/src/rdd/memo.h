/* Memo files of the DBF driver's M fields: DBT (dBASE III and Clipper, rdd/dbt.c; dBASE IV, rdd/dbt4.c), FPT
 * (FoxPro, rdd/fpt.c), DBV (Clipper's DBFMEMO and DBFBLOB, FPT's format) and SMT (SIx's, rdd/smt.c), one interface. A
 * memo is found by the number of its first block, kept in the record (0: none); an SMT record keeps the value's type
 * and length beside it. */
#ifndef XB_MEMO_H
#define XB_MEMO_H

#include "xbrt_int.h"

typedef struct xb_memo xb_memo;

/* What a record's memo field names: the memo's first block (0: none); SMT's also the value's type and its bytes. */
typedef struct xb_memo_ref {
  uint32_t block, type, len;
} xb_memo_ref;

#define XB_MEMO_DBT_VERSION 0x83 /* a table's version byte with DBT memos, and with DBFMEMO's DBV memos */

typedef struct xb_memo_format {
  const char *ext;        /* ".dbt", ".fpt" */
  unsigned char version;  /* the version byte of a table with memo fields in this format */
  uint32_t newBlock;      /* the block size of a new file (0: SET MBLOCKSIZE's, a FlexFile format's and SMT's) */
  int infoType;           /* rddInfo()'s RDDI_MEMOTYPE and RDDI_MEMOVERSION of its files (dbinfo.ch's DB_MEMO_*, */
  int infoVersion;        /* DB_MEMOVER_*) */
  /* A format whose records name a memo with more than its block (SMT: binary fields): the reference a memo field's
   * `len` bytes hold, and those bytes for a reference; NULL for the others, whose field holds the block's digits, or
   * the block in 4 bytes (rdd/dbf.c). */
  void (*get_ref)(const unsigned char *field, uint32_t len, xb_memo_ref *ref);
  void (*put_ref)(unsigned char *field, uint32_t len, const xb_memo_ref *ref);
  /* Creates an empty memo file (emptying one of the name nobody uses), of blocks of `blockSize` bytes where the format
   * lets the program choose (FPT; SET MBLOCKSIZE). */
  int (*create)(const char *path, uint32_t blockSize, int32_t *err);
  /* Opens it, `exclusive` or shared (the format's lock taken when it changes). */
  int (*open)(const char *path, int readonly, int exclusive, xb_memo **out, int32_t *err);
  int (*close)(xb_memo *m, int32_t *err);
  /* The file's block size and handle (dbInfo()). */
  uint32_t (*block_size)(const xb_memo *m);
  xb_file (*handle)(const xb_memo *m);
  /* Has the system write the file to the disk (COMMIT; the memo of a table open for writing). */
  int (*sync)(xb_memo *m, int32_t *err);
  /* The value of the memo `ref` names in `r`, a root: a string, or in a format of values (FlexFile's, SMT's) any
   * value it holds (rdd/flex.h, rdd/smt.c; SET DECIMALS for a double's decimals). */
  int (*read)(xb_ctx *ctx, xb_memo *m, const xb_memo_ref *ref, xb_item *r, int32_t *err);
  /* A record's memo becomes the text of `n` bytes: the memo `old` names (block 0: none) is replaced, the new one named
   * in `ref` (block 0: none, an empty text being no memo where the format writes none). */
  int (*write)(xb_memo *m, const xb_memo_ref *old, const char *p, size_t n, xb_memo_ref *ref, int32_t *err);
  /* A format of values: a value of another type than a string it holds replaces the memo `old` names, the new one in
   * `ref`; `*refused` for a value it does not hold (nothing written). NULL for a format of text alone (and an FPT
   * file without the FlexFile mark refuses every one). The FlexFile formats' files the xb_fpt_ functions take. */
  int (*write_value)(xb_memo *m, const xb_memo_ref *old, const xb_item *v, xb_memo_ref *ref, int *refused,
                     int32_t *err);
  /* Leaves the file with no memo. */
  int (*zap)(xb_memo *m, int32_t *err);
  /* PACK, in steps that each leave every record on a whole memo: copies of the memos kept go after every older one,
   * from block `from` (pack_begin) in the order given (pack_copy: the copy's block); the records take the copies'
   * blocks; the copies move down to the file's first memo block when they fit before themselves (pack_move: every
   * block then `shift` less, 0 when they stay), the records follow, and what is before the copies, or the old memos
   * when they stayed, is dropped (pack_end). */
  int (*pack_begin)(xb_memo *m, uint32_t *from, int32_t *err);
  int (*pack_copy)(xb_memo *m, const xb_memo_ref *ref, uint32_t *copy, int32_t *err);
  int (*pack_move)(xb_memo *m, uint32_t from, uint32_t *shift, int32_t *err);
  int (*pack_end)(xb_memo *m, uint32_t from, uint32_t shift, int32_t *err);
} xb_memo_format;

extern const xb_memo_format xb_memo_dbt;
extern const xb_memo_format xb_memo_dbt4; /* dBASE IV's DBT (DBFMDX) */
extern const xb_memo_format xb_memo_fpt;
/* DBV files (Clipper's DBFMEMO and DBFBLOB): FPT files under another extension, their table's version byte DBT's. */
extern const xb_memo_format xb_memo_dbv;
/* SMT files (SIx's, DBFNSX's): values of every type SIx keeps, their type and length in the record. */
extern const xb_memo_format xb_memo_smt;

/* What a FlexFile file (of xb_memo_fpt or xb_memo_dbv, with the FlexFile mark) also keeps: its root (the block of a
 * value the program put there, 0 for none; read again from the header when shared), the root's lock (its 4 bytes in
 * the header, not waiting), and its memos by block: their type and length. Each gives 0 on an I/O failure (*err),
 * xb_fpt_head also for a block that is no memo of the file (XB_FERR_FAILURE). */
int xb_fpt_flex(const xb_memo *m);
/* Whether the memo file `m` of format `mf` is a FlexFile one (FPT or DBV with the mark): the one test of a file that
 * keeps values of every type, values by pointer and a root. */
int xb_memo_typed(const xb_memo_format *mf, const xb_memo *m);
/* The payload bytes a new memo of a FlexFile file may still take: what its list's 32-bit offsets reach past its end. */
uint64_t xb_fpt_room(const xb_memo *m);
int xb_fpt_root(xb_memo *m, uint32_t *block, int32_t *err);
/* A value by pointer of `type` and payload replaces the memo at `old` (BLOBDirectPut()); `block` its block. */
int xb_fpt_put(xb_memo *m, uint32_t old, uint32_t type, const unsigned char *p, size_t n, uint32_t *block,
               int32_t *err);
/* The value of `type` and payload becomes the root, the old root's memo freed; `block` its block. */
int xb_fpt_put_root(xb_memo *m, uint32_t type, const unsigned char *p, size_t n, uint32_t *block, int32_t *err);
int xb_fpt_lock_root(xb_memo *m, int on, int32_t *err);
/* Whether the root may be replaced: an exclusive file, or the root's lock held. */
int xb_fpt_root_held(const xb_memo *m);
int xb_fpt_head(xb_memo *m, uint32_t block, uint32_t *type, uint32_t *len, int32_t *err);
/* The type and payload of the memo at `block` (malloc'ed, *len bytes). */
int xb_fpt_payload(xb_memo *m, uint32_t block, uint32_t *type, unsigned char **p, size_t *len, int32_t *err);
/* Whether the free list is sound: its areas within the file, apart from each other and from the header
 * (DBI_BLOB_INTEGRITY); with `repair`, a list that is not is written again with the areas that are sound
 * (DBI_BLOB_RECOVER). */
int xb_fpt_sound(xb_memo *m, int repair, int *sound, int32_t *err);

#endif

/* What the SIx functions of tables (rdd/sixtables.c) share with the DBF driver and the work areas: SIx's compression
 * and cipher (rdd/sixcodec.c, byte for byte as the reference writes them) and the triggers (docs/rdd.md#six-tables). */
#ifndef XB_RDD_SIX_H
#define XB_RDD_SIX_H

#include "rdd/rdd.h"

#include "six.ch" /* the triggers' events and actions */

/* SIx's LZSS: a ring of XB_LZSS_RING bytes, starting as blanks, and items of a byte or of a match of XB_LZSS_MIN to
 * XB_LZSS_MAX bytes found in it (the low byte of its 11-bit place; then its high bits over the length less
 * XB_LZSS_MIN), each group of eight items after a byte whose bits, from the lowest, tell a byte (1) from a match (0).
 * The bytes move through an xb_lzss_io: `fill` gives more input (in .. inEnd; 0 at its end or after an error), `flush`
 * takes the output written (out .. outAt, then outAt back to out; `last` once at the end; 0 when it cannot take it). */
#define XB_LZSS_RING 2048
#define XB_LZSS_MIN 3
#define XB_LZSS_MAX 18
typedef struct xb_lzss_io xb_lzss_io;
struct xb_lzss_io {
  const unsigned char *in, *inEnd;
  int (*fill)(xb_lzss_io *io);
  unsigned char *out, *outAt, *outEnd;
  int (*flush)(xb_lzss_io *io, int last);
  void *arg;
};
/* 1 when the input went through and every byte was taken; 0 when `flush` refused or `fill` failed (io->arg's). */
int xb_lzss_compress(xb_lzss_io *io);
int xb_lzss_expand(xb_lzss_io *io);

/* SIx's cipher of `n` bytes from `src` into `dst` (which may be `src`) under an 8-byte key, and back; a password's key
 * (up to 8 bytes, NULs after a shorter one) is the password ciphered under itself. */
#define XB_SIX_KEY 8
void xb_six_encrypt(const unsigned char *src, unsigned char *dst, size_t n, const unsigned char *key);
void xb_six_decrypt(const unsigned char *src, unsigned char *dst, size_t n, const unsigned char *key);
void xb_six_password_key(const char *password, size_t len, unsigned char *key);

/* The DBF driver's encrypted tables (rdd/dbf.c): records under a key, the table's version byte telling it. A table of
 * memo fields, or of a version byte whose low half is neither a plain table's (3) nor an encrypted one's (6), takes no
 * key (xb_dbf_takes_key: 0 for it and for another driver's). */
int xb_dbf_takes_key(const xb_area *a);
/* The area's key (NULL: none, records written as they are); 0 for a table that takes none (memo fields, another
 * driver). The record's change is written first, under the key it was read with. */
int xb_dbf_set_key(xb_ctx *ctx, xb_area *a, const unsigned char *key, int32_t *err);
/* An area the runtime opened for itself (rdd/transfer.c: copies, the data layer's areas), which gets no password: a
 * record read encrypted without a key is a read error (5), never its ciphered bytes taken as values. */
void xb_dbf_key_needed(xb_area *a);
/* The area's key into `key`: 0 for none. */
int xb_dbf_key(const xb_area *a, unsigned char *key);
/* Whether the table is marked encrypted (its version byte), and whether the current record was read encrypted: -1 for
 * an area of another driver. */
int xb_dbf_encrypted(const xb_area *a);
int xb_dbf_record_encrypted(xb_ctx *ctx, xb_area *a, int32_t *err);
/* Every record written again under `key` (`on`) or plain (the key the table was read with: the area's), and the
 * table's mark; the area's key is `key` (on) or none after. The table is exclusive and writable. */
int xb_dbf_crypt(xb_ctx *ctx, xb_area *a, int on, const unsigned char *key, int32_t *err);
/* The current record's changes not yet written are dropped (a record appended and not written: blank again): 0 for an
 * area of another driver. */
int xb_dbf_rollback(xb_ctx *ctx, xb_area *a);
/* The memo file written again with the memos of every record, in record order, from its first block (sx_MemoPack()):
 * a FlexFile file keeps its memos where they are (values by pointer may be anywhere). 0 after an error (in *err); -1
 * for an area of another driver. */
int xb_dbf_memo_pack(xb_ctx *ctx, xb_area *a, int32_t *err);
/* The table just made at `path` marked encrypted, when it has no memo fields. */
int xb_dbf_mark_encrypted(const char *path, int32_t *err);

/* Calls trigger `fn` for `event` in area `area`, with the field (1-based; 0: none) and, for the events that pass one
 * (PREUSE, PUT, GET), the value by reference (`value`, NULL for none), which the trigger may change. 1 when the
 * operation goes on (the trigger returned .T.), 0 when the trigger refused it (any other value) or raised an error
 * (pending). */
int xb_six_call(xb_ctx *ctx, const xb_funcref *fn, int event, uint32_t area, uint32_t field, xb_item *value);
/* The same with area `a`'s trigger, when it has one turned on (1 when not); 0 also when the trigger closed the area.
 * The caller pins `a` when it uses it after. */
int xb_six_trigger(xb_ctx *ctx, xb_area *a, int event, uint32_t field, xb_item *value);
static inline int xb_six_triggered(const xb_area *a) { return a->trigger && a->triggerOn; }
/* An opening the program asks for (USE, dbUseArea(), dbCreate()) with driver `rdd`: xb_six_preuse takes the trigger
 * sx_SetTrigger( TRIGGER_PENDING ) left for it (once) and calls its PREUSE event with the table's name as given
 * (`name`, which it may change): 0 when it refused the opening or raised an error. While it runs, sx_SetTrigger()
 * acts on the opening's trigger (no table is open yet). Then xb_six_opened with the area the table opened in (NULL:
 * none): the trigger is the area's, sx_SetPass()'s pending password its key (taken once), and its POSTUSE event
 * comes. */
typedef struct xb_six_opening {
  const xb_rdd *rdd;            /* the driver asked for (its pending password's) */
  const xb_funcref *trigger;
  int on;
  struct xb_six_opening *outer; /* an opening its trigger's code began */
} xb_six_opening;
int xb_six_preuse(xb_ctx *ctx, const xb_rdd *rdd, xb_six_opening *o, xb_item *name);
void xb_six_opened(xb_ctx *ctx, xb_six_opening *o, xb_area *a);
/* A table dbCreate() made at `path`: with a pending password for `rdd`, marked encrypted (when it has no memo fields);
 * the password is taken, unless the table `opens` at once: that opening takes it (its area's key). With `path` NULL
 * the pending password just goes (the opening failed). 0 after an error (raised). */
int xb_six_created(xb_ctx *ctx, const xb_rdd *rdd, const char *path, int opens);

#endif

/* Work areas and database drivers (docs/rdd.md). A work area belongs to a task (xb_ctx.areas); its driver does what
 * a table does (raw navigation, records, fields), and the work area adds what the language asks on top: deleted and
 * filtered records skipped, BOF and EOF, the errors. */
#ifndef XB_RDD_H
#define XB_RDD_H

#include "xbrt_int.h"

#include "core/registry.h"

#define XB_AREA_MAX 65535      /* work areas are numbered 1 to this */
#define XB_DBCMD "DBCMD"       /* the subsystem of the database functions' errors */

typedef struct xb_order xb_order;

/* A relation (SET RELATION) from a parent area into a child: when the parent's record changes, the child goes where
 * the expression, evaluated in the parent, says (a SEEK of its value in the child's controlling order, within a scope
 * of that key when `scoped`; without an order, the record of that number). The block and its text are roots. */
typedef struct xb_relation {
  uint64_t id;    /* among the parent's relations, never reused */
  uint32_t child;
  xb_item block, text;
  int scoped;
} xb_relation;

/* Clipper's file protocol of shared tables, NTX and NDX indexes and DBT memos (docs/rdd.md): record n's lock is the
 * byte XB_DB_LOCK + n, the file lock the XB_DB_LOCK bytes after XB_DB_LOCK, and XB_DB_LOCK itself a table's append
 * lock, an index's read and write lock and a memo file's lock. FoxPro's, which a driver written in C may choose
 * (XB_LOCKS_FOXPRO), places a table's locks from XB_FOX_LOCK by the records' offsets; while the table's production
 * order file is open, below XB_FOX_HIGH_LOCK: record n's is the byte XB_FOX_HIGH_LOCK - n, the file lock the
 * XB_FOX_HIGH_FILE bytes before XB_FOX_HIGH_LOCK, which is the append lock.
 * dBASE IV's (DBFMDX): record n's lock is the byte XB_DBASE_LOCK - n, taken while XB_DBASE_LOCK is held; the file lock
 * XB_DBASE_LOCK and the byte after it, the append lock that byte; XB_DBASE_LOCK itself is the header's lock, and an MDX
 * or DBT file's. */
#define XB_DB_LOCK 1000000000u
#define XB_FOX_LOCK 0x40000000u
#define XB_FOX_HIGH_LOCK 0x7FFFFFFEu
#define XB_FOX_HIGH_FILE 0x07FFFFFFu
#define XB_DBASE_LOCK 0xEFFFFFFEu
#define XB_DBASE_APPEND (XB_DBASE_LOCK + 1u) /* the byte after it: the append lock */
#define XB_DBASE_FILE 2u                     /* the file lock's bytes, from XB_DBASE_LOCK */
#define XB_DBASE_TRIES 22                    /* tries at the header's lock of a record or file lock, back to back
                                                (Clipper's DBFMDX, seen in its system calls) */
/* Clipper 5.3's CDX order files (and the reference's scheme 2): a writer's gate, and the XB_CDX_READERS bytes after it,
 * one of them a reader's. */
#define XB_CDX_GATE 0xFFFEFFFFu
#define XB_CDX_READERS 0x10000u
/* The reference's schemes past 32 bits of records (its numbers 4 and 6): record n's lock at XB_HIGH_LOCK + n, the file
 * lock the XB_HIGH_FILE bytes after it; and of 64-bit files (5): record n's at XB_WIDE_LOCK + n, the file lock the
 * XB_WIDE_FILE bytes after it, its order files' gate XB_WIDE_INDEX. */
#define XB_HIGH_LOCK 4000000000u
#define XB_HIGH_FILE 294967295u
#define XB_WIDE_LOCK UINT64_C(0x7F00000000000000)
#define XB_WIDE_FILE 0xFFFFFFFEu
#define XB_WIDE_INDEX UINT64_C(0x7FFFFFFF00000001)

/* A lock scheme a table opened in an area follows (SET DBFLOCKSCHEME, docs/rdd.md#sharing-locks-and-concurrency), by
 * the numbers dbinfo.ch gives them (DB_DBFLOCK_*, as the reference numbers them; 7 dBASE IV's): the table's `kind`
 * (XB_LOCKS_CLIPPER: record n's lock the byte `base` + n, the file lock the `fileLen` bytes after `base`, the append
 * lock `base` itself; FoxPro's and dBASE IV's have offsets of their own, above), and its order files' lock: with no
 * `pool`, the byte `indexPos`, read and written under it; else a writer's gate at `indexPos` and the `pool` bytes
 * after it, one of them a reader's. */
typedef struct xb_lock_scheme {
  int number;
  int kind;
  uint64_t base, fileLen;
  uint64_t indexPos, pool;
} xb_lock_scheme;
enum { XB_LOCK_SCHEME_DEFAULT = 0, XB_LOCK_SCHEME_MOST = 7 };
/* Scheme `number` (1 to XB_LOCK_SCHEME_MOST), NULL for another number. */
const xb_lock_scheme *xb_lock_scheme_of(int64_t number);
/* The scheme `rdd`'s tables follow by default: its table locks' kind, its order format's lock. */
int xb_lock_scheme_default(const xb_rdd *rdd);
/* The order file locks a scheme gives (rdd/ifile.h). */
struct xb_ifile_locks;
void xb_lock_scheme_index(const xb_lock_scheme *s, struct xb_ifile_locks *l);

/* ordCondSet()'s settings for the next order made in an area: the condition (block and text), WHILE, the EVAL block
 * and its interval (roots), the record to start at, NEXT, RECORD (0: none), REST, DESCENDING, ADDITIVE, USECURRENT
 * and CUSTOM. */
typedef struct xb_order_conditions {
  xb_item cond, condText, whileBlock, evalBlock;
  int64_t every, start, next, record;
  int rest, descend, additive, current, custom;
} xb_order_conditions;

struct xb_area {
  uint32_t number;          /* in the task's table of areas, from 1 */
  char *alias;              /* upper case, malloc'ed */
  const xb_rdd *rdd;
  const xb_lock_scheme *scheme; /* the lock scheme of its table and order files: SET DBFLOCKSCHEME's when the table
                                  opened, else its driver's own */
  void *state;              /* the driver's */
  xb_field_info *fields;    /* the driver's */
  uint32_t nfields;
  uint32_t recno;
  int bof, eof, found;
  int endHidden;            /* a backward skip found no record that shows: at the end, but Eof() false */
  xb_item *endValues;       /* the fields assigned at the end (the blank record), by field (NIL: none), never written;
                               malloc'ed on the first one, freed when the area moves */
  int readonly;             /* opened READONLY: writes are "Write not allowed" */
  int shared;               /* opened shared: writes need the record's or the file's lock */
  uint32_t *locks;          /* shared: the records this area locked, in the order it locked them (malloc'ed) */
  uint32_t nlocks, lockCap;
  uint32_t *lockSet;        /* the same records, found by number: open addressing (0 a free slot), malloc'ed */
  uint32_t lockSetMask;
  int flocked;              /* shared: the file lock is held */
  uint32_t pins;            /* code that runs blocks over the area (xb_area_pin) */
  int closed;               /* closed while pinned: no driver state, freed by the last unpin */
  uint64_t generation;      /* a different number for each table opened (from 1): field caches compare it */
  uint32_t packs;           /* the PACKs and ZAPs of its table, which renumber its records (USE QUERY compares it) */
  xb_item filter;           /* SET FILTER: a codeblock or NIL (a root) */
  xb_item filter_text;      /* its text, "" without one (a root) */
  uint8_t *recordMap;       /* hs_Filter()'s records (rdd/hsx.c): record n shows only when bit (n - 1) % 8 of byte
                               (n - 1) / 8 is set; NULL: no map (malloc'ed, mapBytes long) */
  uint32_t mapBytes;
  xb_item locate;           /* the FOR block of the last LOCATE, for CONTINUE (a root) */
  xb_item object;           /* its WorkArea object (rdd/tables.prg) once asked for, NIL before (a root) */
  xb_item six;              /* the sections of its table's INI file _sx_IniInit() read (a hash), NIL before (a root) */
  xb_order **orders;        /* the orders open (rdd/order.h), malloc'ed */
  uint32_t norders, order;  /* order: the controlling one, from 1; 0 for the record order */
  int hot;                  /* the current record changes: the orders keep its keys from before (xb_area_hot) */
  uint32_t hotRecno;
  xb_order_conditions pending; /* ordCondSet()'s, for the next order made */
  uint32_t keying;          /* key, condition or filter blocks running: the orders may not change meanwhile */
  uint32_t keysIncluded;    /* the keys the order being made has taken so far (DBOI_KEYSINCLUDED), 0 otherwise */
  xb_order *making;         /* the order being made (INDEX ON, REINDEX, PACK, ZAP: rdd/order.c), NULL otherwise */
  int64_t makingEvery;      /* its EVERY (sx_Step()) */
  uint32_t remaking;        /* the area's orders are being made again (REINDEX, PACK, ZAP: sx_IsReindex()) */
  int turbo;                /* sx_TurboArea(): 0 as sx_SetTurbo() says, 1 off, 2 on; kept and told only */
  char *placedDir;          /* opened through a database (SET DATABASE, USE ... DATABASE): the directory part of the
                               path it gave the table ("" for none), where its order bags named without one are; else
                               NULL */
  char *production;         /* a tagged order format's: the table's production order file, named as the table and
                               opened with it (malloc'ed); NULL for none */
  xb_relation **relations;  /* the relations from this area, in the order they were set (each malloc'ed) */
  uint32_t nrelations;
  uint32_t parents;         /* the relations into this area */
  uint64_t relationIds;     /* the last relation's id */
  const xb_relation *relPending; /* a parent's record changed: the move the area makes before its next use */
  uint32_t relParent;       /* that parent's number */
  int settling;             /* that move is being made: the expression's own moves make no other */
  int closing;              /* xb_area_close runs: no relation is added from or into the area */
  int snapshot;             /* a copy reads the table in order (__dbTrans): shared, its records are read ahead and
                               counted once, as under the file lock */
  const xb_funcref *trigger; /* its trigger function (sx_SetTrigger(), rdd/six.h), called while `triggerOn`; NULL:
                                none */
  int triggerOn;
  int touched;              /* the current record changed since it was last written: its UPDATE event is due */
};

/* The drivers by name ("DBF", "DBFNTX"); NULL for an unknown one. The default (RddSetDefault()). The names and
 * drivers in the registry's order (core/registry.h): the first `cap` into `out`, how many there are. */
const xb_rdd *xb_rdd_find(const char *name, size_t len);
const xb_rdd *xb_rdd_default(xb_ctx *ctx);
size_t xb_rdd_list(xb_registered *out, size_t cap);

/* The work area numbered `n` (1-based), NULL when none is open there; the current one. */
xb_area *xb_area_at(xb_ctx *ctx, uint32_t n);
xb_area *xb_area_current(xb_ctx *ctx);
/* The same with its pending relational move made (xb_area_settle; an error raised meanwhile stays pending): for what
 * reads or changes the record (its position, fields, deleted mark, locks; the filter, scope walks, order builds). */
xb_area *xb_area_settled(xb_ctx *ctx, uint32_t n);
xb_area *xb_area_record(xb_ctx *ctx);
/* `n` as a work area's number, 0 when it is none (below 1 or past XB_AREA_MAX). */
uint32_t xb_area_number(int64_t n);
/* The area a name gives (as SELECT, Select() and alias-> read it): digits after blanks are its number (0 included;
 * what follows them is ignored), else, trailing blanks aside, one of the letters A to K is area 1 to 11, else an
 * alias (any letter case); -1 for none. */
int64_t xb_area_named(xb_ctx *ctx, const char *s, size_t len);
/* The number of the open area whose alias is `len` bytes of `name` (any letter case), 0 for none: an alias alone, not
 * a number nor a letter A to K. */
uint32_t xb_area_aliased(xb_ctx *ctx, const char *name, size_t len);
/* The WorkArea object (rdd/tables.prg) of open area `n` into `r`, made the first time and the same while the table
 * stays open: 1, or 0 after an error (raised). */
int xb_area_object(xb_ctx *ctx, uint32_t n, xb_item *r);
/* The lowest number with no table open. */
uint32_t xb_area_free(xb_ctx *ctx);
/* Opens a table in area `n` (closing what is open there) under an alias (trailing blanks dropped): a name that is not
 * one is DBCMD/1010, one another area has, or a letter that names an area (A to K, M), DBCMD/1011; the table is then
 * closed again. Returns 1, or 0 after the error (raised). */
int xb_area_open(xb_ctx *ctx, uint32_t n, const xb_rdd *rdd, const char *path, const char *alias, size_t aliasLen,
                 int readonly, int exclusive);
/* A text file's opening (xb_area_open_with): its fields, `create`d to be written or read, DELIM's delimiter. */
typedef struct xb_text_open {
  const xb_field_info *fields;
  uint32_t count;
  int create;
  const xb_item *delimiter;
} xb_text_open;
/* rdd/objdriver.c: sends `message` to the table object of an area of a driver written in xBase, its value into `r`
 * (rooted by the caller): 1 when no error is pending after it (rdd/objindex.c's orders). */
int xb_obj_table_send(xb_ctx *ctx, xb_area *a, const char *message, xb_item *r, uint32_t argc, const xb_item *args);
/* A message to such a table whose value tells whether it did: anything but .F. after no error. */
int xb_obj_table_done(xb_ctx *ctx, xb_area *a, const char *message, uint32_t argc, const xb_item *args);
/* Opens a table (`text` NULL) or a text file in area `n` without an alias, for the copies between files (COPY TO,
 * APPEND FROM): as xb_area_open otherwise; a text file that cannot be created is a Create error (1004). */
int xb_area_open_with(xb_ctx *ctx, uint32_t n, const xb_rdd *rdd, const char *path, int readonly, int exclusive,
                      const xb_text_open *text);
/* Opens the file at `path` in the lowest free area that is not the current one (code run meanwhile with the current
 * area current reads its own), without an alias, as xb_area_open_with does (`text` NULL: a table); the current area
 * stays current. The area's number, 0 after an error (raised). The copies between files and the data layer's own areas
 * (rdd/query.c). */
/* Whether `s` is a name an alias (and a field) can have: a letter or `_`, then letters, digits and `_`. */
int xb_area_name_legal(const char *s, size_t len);
uint32_t xb_area_open_own(xb_ctx *ctx, const char *path, const xb_rdd *rdd, int readonly, int exclusive,
                          const xb_text_open *text);
/* Writes what is pending and closes the table of area `n`, which is free before a close error is raised. Its trigger's
 * PRECLOSE event may refuse a close the program asks for, or an opening over it (xb_area_close_asked: whether the area
 * is free after), never the runtime's own (the end of the flow). */
void xb_area_close(xb_ctx *ctx, uint32_t n);
int xb_area_close_asked(xb_ctx *ctx, uint32_t n);
void xb_area_close_all(xb_ctx *ctx);

/* While code holding `a` runs a block that may close it: the area stays allocated (`closed` tells whether it was
 * closed meanwhile) until the matching unpin. */
void xb_area_pin(xb_area *a);
void xb_area_unpin(xb_area *a);

/* Whether the table can be written; "Write not allowed" (raised) when it was opened READONLY. Whether the current
 * record can be changed: shared, it needs its lock or the file's ("Lock required", DBFNTX/1022). Whether the table
 * is exclusive, as PACK, ZAP and REINDEX need ("Exclusive required", DBFNTX/1023). */
int xb_area_writable(xb_ctx *ctx, xb_area *a);
int xb_area_record_writable(xb_ctx *ctx, xb_area *a);
/* Whether the area may change record `recno`: an exclusive table, the file lock, or the record's lock held. */
int xb_area_has_lock(const xb_area *a, uint32_t recno);
int xb_area_exclusive(xb_ctx *ctx, xb_area *a);

/* Locks of a shared table (docs/rdd.md; an exclusive one's cost nothing and are always had): record `recno`'s (0: the
 * file's, which releases the record locks first); `add` keeps the other record locks (dbRLock()), else they go
 * (RLock()). With the file lock held every lock is had. 1 when had, 0 when another user holds it (or after an
 * error, raised). A change of the current record is written before any lock goes. */
int xb_area_lock(xb_ctx *ctx, xb_area *a, uint32_t recno, int add);
/* Releases record `recno`'s lock, or with 0 every lock of the area; its record locks. */
int xb_area_unlock(xb_ctx *ctx, xb_area *a, uint32_t recno);
int xb_area_unlock_records(xb_ctx *ctx, xb_area *a);
/* APPEND BLANK: a new blank record, current; shared, the area's record locks go (unless not `release`) and the new
 * record is locked (when that cannot be: DBFNTX/1024, which NetErr() reports under the default error handler). */
int xb_area_append(xb_ctx *ctx, xb_area *a, int release);

/* The current record is about to change (`fresh`: it is a new one): its keys now, for the orders (rdd/order.c);
 * the change is done: entries move where keys changed. Before the driver writes the record. 0 after an error
 * (raised). */
int xb_area_hot(xb_ctx *ctx, xb_area *a, int fresh);
int xb_area_cold(xb_ctx *ctx, xb_area *a);
/* COMMIT of the orders: writes their pages and has the system write their files to the disk. 0 after an error
 * (raised). */
int xb_area_orders_commit(xb_ctx *ctx, xb_area *a);
/* Closes the orders all (the record order is controlling then). 0 after an error (raised). */
int xb_area_orders_close(xb_ctx *ctx, xb_area *a);
/* Whether the table's production order file is open. */
int xb_area_production_open(const xb_area *a);
/* SEEK in the controlling order: to the first record (`last`: the last) whose key starts with the value's, skipping
 * those that do not show; else, with `soft`, the first after where it would be, or the end. Found() tells. 0 after
 * an error (raised). */
int xb_area_seek(xb_ctx *ctx, xb_area *a, const xb_item *v, int soft, int last);
/* The controlling order, NULL for the record order. */
xb_order *xb_area_order(xb_area *a);

/* Navigation as the language sees it: deleted records skipped under SET DELETED, records the filter rejects skipped;
 * Found() false; 0 after an error (raised), or when the filter closed the area. */
int xb_area_goto(xb_ctx *ctx, xb_area *a, uint32_t recno);
/* Record `recno` read as the current one, raw, the relations' child areas left where they are: a look at a record
 * (an order's key computed) that puts the area back where it was afterwards (the flags its caller keeps). */
int xb_area_visit(xb_ctx *ctx, xb_area *a, uint32_t recno);
int xb_area_top(xb_ctx *ctx, xb_area *a);
int xb_area_bottom(xb_ctx *ctx, xb_area *a);
int xb_area_skip(xb_ctx *ctx, xb_area *a, int64_t n);
/* Goes to record `recno` (0: the blank record after the last), then to the first that shows from it going `dir` (1
 * forward, -1 back: BOF on the first record when none before it shows). 0 after an error (raised). */
int xb_area_arrive(xb_ctx *ctx, xb_area *a, uint32_t recno, int dir);
/* Raw navigation in the controlling order (the record order without one; the scope applies), all records showing:
 * to its first (`dir` 1) or last (-1) record, or one step (none from a record the order has no entry for). 1 on a
 * record, 0 when there is none (the blank record after the last), -1 after an error (raised); the caller pins the
 * area. */
int xb_area_edge_raw(xb_ctx *ctx, xb_area *a, int dir);
int xb_area_step_raw(xb_ctx *ctx, xb_area *a, int dir);
/* Whether the current record shows (SET DELETED, the record map, the filter); -1 after an error in the filter, or when
 * it closed the area (pinned by the caller). */
int xb_area_visible(xb_ctx *ctx, xb_area *a);
/* The record map of the filter (hs_Filter()): made anew, empty (the records shown are those added), a record added,
 * the records in it; dropped with the filter (SET FILTER, dbClearFilter()) and when PACK or ZAP renumbers records. */
void xb_area_map_start(xb_area *a);
void xb_area_map_add(xb_area *a, uint32_t recno);
uint64_t xb_area_map_count(const xb_area *a);
void xb_area_map_drop(xb_area *a);

/* Reads the current record's bytes when navigation left them unread: 0 after the error (DBFNTX/1010, raised). */
int xb_area_load(xb_ctx *ctx, xb_area *a);
/* Reading a field (a memo that cannot be read: DBFNTX/1010, NIL); writing one, with the errors raised (READONLY, a
 * wrong type, a number too wide, a memo that cannot be written). */
/* The area leaves its record: the end's hidden state and the values assigned at the end go. */
void xb_area_left(xb_area *a);
int xb_area_field_get(xb_ctx *ctx, xb_area *a, uint32_t field, xb_item *r);

/* The field `name` (upper case) of the current work area into `r`, as xb_mv_field reads an undeclared name: 0 when the
 * area has none of that name (or no area is open). */
int xb_field_try(xb_ctx *ctx, xb_item *r, const char *name, xb_field_cache *cache);
int xb_area_field_put(xb_ctx *ctx, xb_area *a, uint32_t field, const xb_item *v);
/* Whether the field takes the value as xb_area_field_put would (its errors raised, a default taken counting as yes),
 * nothing written. */
int xb_area_field_check(xb_ctx *ctx, xb_area *a, uint32_t field, const xb_item *v);
/* A field's value from its bytes as a table stores them, and into them (XB_PUT_OK, XB_PUT_TYPE: nothing written,
 * XB_PUT_WIDTH: stars written): C, N, D (YYYYMMDD), L; not memos (rdd/field.c). */
void xb_field_decode(const xb_field_info *fi, const char *p, xb_item *r);
int xb_field_encode(const xb_field_info *fi, char *p, const xb_item *v);
/* Whether a field takes a value (XB_PUT_*): a memo a string (its bytes the driver's: nothing written), the others as
 * xb_field_encode writes them into `p`. */
int xb_field_store(const xb_field_info *fi, char *p, const xb_item *v);
/* The 0-based position of a field (any letter case), or -1. */
int64_t xb_area_field_index(const xb_area *a, const char *name, size_t len);

/* Relations (rdd/relation.c). The parent's record changed: its children, and theirs, make their move at their next
 * use. Makes the area's pending move: 0 after an error (raised). Makes it when the relation is scoped (its scope is
 * about to be read or bound a move). A move that does not start from the current record (GO, GO TOP, GO BOTTOM,
 * SEEK, APPEND) drops the pending one, after making a scoped one. */
void xb_area_sync_children(xb_ctx *ctx, xb_area *a);
int xb_area_settle(xb_ctx *ctx, xb_area *a);
int xb_area_settle_scoped(xb_ctx *ctx, xb_area *a);
int xb_area_drop_pending(xb_ctx *ctx, xb_area *a);
/* Adds a relation from `a` into `child`, whose move is then pending: refused (0) when `child` is `a` or leads back
 * to it through its own relations, or when either area is closing. */
int xb_area_relation_add(xb_ctx *ctx, xb_area *a, xb_area *child, const xb_item *block, const xb_item *text,
                         int scoped);
/* Removes the area's relations: a child whose move one left pending makes it, a scoped one's scope goes. The relations
 * of other areas into `a` (it closes). */
void xb_area_relations_clear(xb_ctx *ctx, xb_area *a);
void xb_area_relations_detach(xb_ctx *ctx, xb_area *a);

/* The error of a failed driver operation (`gencode`, `subcode`, the file's FError() code). */
void xb_area_error(xb_ctx *ctx, const xb_area *a, int32_t gencode, int32_t subcode, const char *operation,
                   int32_t oscode);
/* "Workarea not in use" (DBCMD/2001) of the function `fn`. */
void xb_area_unused_error(xb_ctx *ctx, const char *fn);
/* BASE/9032 Memory low inside `operation` (INDEX, SORT: a table too large for the memory); the error block's value, if
 * it returns, goes nowhere: the operation fails. */
void xb_area_memory_error(xb_ctx *ctx, const char *operation);

/* The number of the work area an item names (an alias as xb_area_named reads it, or a number from 1; open or not):
 * 1, or 0 after the error for a name of no area (BASE/1002, raised; the error block did not ask to try again). */
int xb_area_lookup(xb_ctx *ctx, const xb_item *area, uint32_t *n);
/* Evaluates `block` with area `a` current: 1 with its value in `r` (rooted by the caller), 0 after an error. The area
 * current before comes back unless the block made another one current. */
int xb_area_eval(xb_ctx *ctx, xb_area *a, const xb_item *block, xb_item *r);

/* Makes the work area an item names current (an alias as xb_area_named reads it, or a number from 1; for alias->(
 * expr )): 1, with the area current before in `before`; 0 after the error (BASE/1002, raised; the error block did not
 * ask to try again). */
int xb_area_enter(xb_ctx *ctx, const xb_item *area, uint32_t *before);

/* The database functions' arguments (rdd/dbcmd.c): argument `k` as a string (NULL otherwise), whether it is .T. (a
 * number: xb_num_arg); the current area, or NULL after "Workarea not in use" for the function `fn`. */
const xb_str *xb_db_str_arg(uint32_t argc, const xb_item *argv, uint32_t k);
int xb_db_logical_arg(uint32_t argc, const xb_item *argv, uint32_t k);
xb_area *xb_db_used(xb_ctx *ctx, const char *fn);
/* The driver argument `k` names (none or "": the default), NULL for a name of none. */
const xb_rdd *xb_db_driver_arg(xb_ctx *ctx, uint32_t argc, const xb_item *argv, uint32_t k);
/* A table's or file's name as a command uses it (docs/data.md#work-areas-and-queries): under SET DATABASE, a name
 * without a directory, given without a driver, is the database's: its Placed( cName, lWrite ) gives the path there,
 * the driver a table opens through, and whether its tables are read-only; else the name and the driver given (none
 * or "": the default). `held` keeps a path the database gave: the caller roots it (xb_gc_root_push) first. */
typedef struct xb_db_place {
  const xb_str *name; /* NULL: none given */
  const xb_rdd *rdd;  /* NULL: a driver of no name */
  int readonly;
  xb_item held;
} xb_db_place;
/* `name` and `driver` (NULL: none) placed, for writing a file with `write` (a read-only database's refusal, raised);
 * with `table` 0 a file of a table's (an order bag), its driver untouched. 1, or 0 after Placed()'s error (raised).
 * Placed() is the program's code: an area the caller holds must be pinned across the call (xb_area_pin). */
int xb_db_place_name(xb_ctx *ctx, const xb_str *name, const xb_str *driver, int table, int write, xb_db_place *p);
/* A structure as dbCreate() takes it (an array of { cName, cType, nLength, [nDecimals] }, names unique; a name in upper
 * case, the blanks around it left out, as Clipper's): its fields (malloc'ed, not checked by a driver; none for an empty
 * array), or 0 when it is none.
 * Creates the file with the driver, the Create error (1004) raised and retried as the error block asks: 1, or 0. */
int xb_db_struct(const xb_item *spec, xb_field_info **fields, uint32_t *count);
int xb_db_create(xb_ctx *ctx, const xb_rdd *rdd, const char *path, const xb_field_info *fields, uint32_t count);
/* The record locks area `a` holds (NULL: none), in the order they were taken, as dbRLockList() gives them into `r`,
 * which the caller roots. */
void xb_db_lock_list(xb_item *r, const xb_area *a);
/* Fields as dbStruct() gives them ({ cName, cType, nLength, nDecimals } each) into `r`, which the caller roots. */
void xb_db_struct_list(xb_item *r, const xb_field_info *fields, uint32_t count);
/* The scope of a command (FOR, WHILE, NEXT, RECORD, REST: the arguments from `k`): `visit` for each record of it
 * that the FOR block takes, until it returns 0 (stop) or -1 (error). The scope starts at the top unless WHILE, NEXT,
 * RECORD or REST says otherwise; NEXT n ends on its last record (none for n below 1). It is 0 after an error, or when
 * a block closed the area (`a` pinned by the caller). */
int xb_db_scope(xb_ctx *ctx, xb_area *a, uint32_t argc, const xb_item *argv, uint32_t k,
                int (*visit)(xb_ctx *, xb_area *, void *), void *arg);
/* xb_db_used, with the area's pending relational move made (xb_area_record). */
xb_area *xb_db_record(xb_ctx *ctx, const char *fn);

/* A codeblock from `n` bytes of an expression's text (an order's key or condition, a HiPer-SEEK index's key): NIL
 * after the error (raised; rdd/order.c). */
void xb_db_block_of(xb_ctx *ctx, const char *text, size_t n, xb_item *r);

/* No conditions: every record, ascending, the other orders closed. */
void xb_order_conditions_clear(xb_order_conditions *c);

/* Marks the items of an environment's work areas for the collector. */
void xb_areas_mark(xb_env *env, int (*mark)(xb_item *));
/* The HiPer-SEEK indexes a flow has open (xb_env.hsx, rdd/hsx.c): their items marked; all of them written and closed
 * (when the flow ends). */
void xb_hsx_mark(xb_env *env, int (*mark)(xb_item *));
void xb_hsx_close_all(xb_env *env);

/* The structures a DBF table can have (a field at least; completing the lengths of dates, logicals and memos), which
 * text files share: the DBF driver's check. */
int xb_dbf_check(xb_ctx *ctx, const xb_rdd *rdd, xb_field_info *fields, uint32_t count);
/* A number as a record's (or a memo block's) number: 0 for none (below 1, past 32 bits). */
static inline uint32_t xb_recno_of(int64_t n) { return n > 0 && n <= UINT32_MAX ? (uint32_t)n : 0; }
/* Eof() and dbInfo( DBI_EOF ). */
static inline int xb_area_eof_shown(const xb_area *a) { return a->eof && !a->endHidden; }
/* Whether a byte is a true logical's in a table or a text file: T, t, Y or y. */
static inline int xb_field_true(char c) { return c == 'T' || c == 't' || c == 'Y' || c == 'y'; }
/* Whether `n` bytes are a number's text with `dec` decimals: an optional minus, digits, and with decimals a dot and
 * that many digits (what a number field stores, its leading blanks aside). */
int xb_field_number_text(const char *s, size_t n, uint32_t dec);

/* What dbInfo() tells of a table of the DBF driver (rdd/dbf.c): its path as opened, its file's handle, whether the
 * current record's bytes are read and whether they changed since, whether its header tells of a production order
 * file, the extension of its memo file (or of one its driver would make), and when it has one, that file's handle and
 * block size, the file and its format (rdd/memo.h). 0 for a table of another driver. */
typedef struct xb_dbf_facts {
  const char *path;
  xb_file handle;
  int loaded, dirty;
  int hasProduction;
  const char *memoExt;
  int hasMemo;
  xb_file memoHandle;
  uint32_t memoBlock;
  struct xb_memo *memo;
  const struct xb_memo_format *memoFormat;
  const char *memoPath;
} xb_dbf_facts;
int xb_dbf_facts_of(xb_ctx *ctx, const xb_area *a, xb_dbf_facts *f);
/* The same of a DBFBLOB file (rdd/blob.c): its memo file's facts alone; 0 for an area of another driver. */
int xb_blob_facts_of(const xb_area *a, xb_dbf_facts *f);
/* The FlexFile memo file of the area (rdd/memo.h, xb_memo_typed), its facts in *f: its table's FPT or DBV file with
 * the FlexFile mark, or DBFBLOB's; NULL for none (DBT memos, a file without the mark, no memo file). */
struct xb_memo *xb_area_flex(xb_ctx *ctx, const xb_area *a, xb_dbf_facts *f);
/* A value such a file does not hold (rdd/flex.h): the driver's Operation not supported (1020), as Clipper's, with the
 * memo file's name; 1 when the error block took the default. */
int xb_area_flex_refused(xb_ctx *ctx, const xb_area *a, const xb_dbf_facts *f);
/* The block number a memo field's bytes (`len` of them, as the table stores them) hold, 0 for none. */
uint32_t xb_dbf_memo_block(const unsigned char *field, uint32_t len);
/* A setting of Set() for the information functions (dbOrderInfo(), rddInfo()): its value into `ret`, `v` set when
 * given (NULL: none). */
void xb_db_setting(xb_ctx *ctx, int which, const xb_item *v, xb_item *ret);
/* The extension of a table's memo file of format `mf`: the format's (".dbt"), or for FlexFile files (FPT, DBV) the one
 * SET MFILEEXT gives. */
const char *xb_dbf_memo_ext(xb_ctx *ctx, const struct xb_memo_format *mf);
/* The path of the memo file of format `mf` of the table at `path` (malloc'ed): its extension (the format's; SET
 * MFILEEXT's for FlexFile files), in lower case as the formats' are, in the name's case (core/file.h). */
char *xb_dbf_memo_path(xb_ctx *ctx, const char *path, const struct xb_memo_format *mf);
/* Today's date in a header's 3 bytes, as Clipper writes a table's (the year's last two digits, month, day). */
void xb_dbf_put_today(unsigned char *p);
/* The driver a table opened by `rdd` gets: DBFMEMO's over the super driver MemoSetSuper() named, else `rdd`. */
const xb_rdd *xb_rdd_dbfmemo_now(const xb_rdd *rdd);

/* The DBF drivers (rdd/dbf.c), and the text files' drivers. */
extern const xb_rdd xb_rdd_dbf;    /* DBFNTX: DBT memos, NTX orders */
extern const xb_rdd xb_rdd_dbfndx; /* DBFNDX: DBT memos, NDX orders */
extern const xb_rdd xb_rdd_dbfcdx; /* DBFCDX: FPT memos, CDX orders */
extern const xb_rdd xb_rdd_dbfmdx; /* DBFMDX: dBASE IV's DBT memos, MDX orders */
extern const xb_rdd xb_rdd_dbfcdx_plain; /* _DBFCDX: DBT memos, CDX orders */
extern const xb_rdd xb_rdd_dbfmemo; /* DBFMEMO over DBFNTX: DBV memos, NTX orders */
extern const xb_rdd xb_rdd_dbffpt; /* DBFFPT: FPT memos, no orders */
extern const xb_rdd xb_rdd_dbfdbt; /* DBFDBT: DBT memos, no orders */
extern const xb_rdd xb_rdd_dbfsmt; /* DBFSMT: SMT memos, no orders */
extern const xb_rdd xb_rdd_dbfnsx; /* DBFNSX: SMT memos, NSX orders */
extern const xb_rdd xb_rdd_sixcdx; /* SIXCDX: FPT memos, CDX orders in SIx's form */
extern const xb_rdd xb_rdd_dbfblob; /* DBFBLOB: a DBV file alone (rdd/blob.c) */
#define XB_BLOB_BLOCK 1                     /* a DBFBLOB file's block size, whatever SET MBLOCKSIZE says */
extern const xb_rdd xb_rdd_sdf;    /* SDF and DELIM text files (rdd/text.c) */
extern const xb_rdd xb_rdd_delim;

#endif

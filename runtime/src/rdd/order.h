/* Orders (indexes) of a work area (rdd/order.c): a record's key, the entries kept up to date as records change, and
 * the operations navigation and SEEK use. An order is a tag of an order file (a bag) of the driver's format
 * (rdd/index.h). */
#ifndef XB_ORDER_H
#define XB_ORDER_H

#include "rdd/index.h"
#include "rdd/rdd.h"

/* An order file the area has open, shared by its orders. */
typedef struct xb_order_bag {
  char *path;                    /* malloc'ed */
  const xb_index_format *format;
  xb_bag *bag;
  uint32_t orders;               /* the area's orders in it */
  int production;                /* the table's production file (a tagged format's, named as the table) */
  xb_file_id id;                 /* the file's identity, when `known` (a format of files, the file there) */
  int known;
  uint32_t rox;                  /* holds of its read lock the program took (sx_ROXLock()), let go when it closes */
} xb_order_bag;

/* A file named to find among the area's order files (xb_bag_name_of): its path and, when the file is there, its
 * identity, looked up once, so that a file is the same bag whatever its spelling (the letter case of a system that
 * tells none apart, another way to its directory). */
typedef struct xb_bag_name {
  const char *path;
  xb_file_id id;
  int known;
} xb_bag_name;
void xb_bag_name_of(xb_bag_name *n, const char *path);
/* Whether bag `b` is the file `n` names: the same path, or the same file. */
int xb_bag_is(const xb_order_bag *b, const xb_bag_name *n);
/* The area's bag of the file `n` names (xb_bag_is); NULL when none of its orders is in it. */
xb_order_bag *xb_area_bag_named(const xb_area *a, const xb_bag_name *n);

/* A bound of an order's scope: the value as given (a root; a codeblock gives it when evaluated) and its key (`used`
 * bytes compared; `set` 0: none). */
typedef struct xb_order_scope {
  int set;
  xb_item value;
  size_t used;
  unsigned char key[XB_INDEX_KEY_MAX];
} xb_order_scope;

struct xb_order {
  xb_order_bag *bag;
  xb_tag *tag;
  const xb_index_format *format; /* the bag's */
  char *name;              /* the order's name: its tag's, or the file's name without directories and extension;
                              upper case, its first XB_INDEX_NAME_MAX characters */
  xb_index_info info;      /* info.type: the key's type, C N D L */
  xb_item key;             /* the key expression's codeblock (a root) */
  xb_item cond;            /* the FOR condition's codeblock, NIL without one (a root) */
  int64_t field;           /* the key is this character field's bytes as they are; -1 otherwise */
  unsigned char old[XB_INDEX_KEY_MAX]; /* the current record's key before it changed (xb_area_hot) */
  int oldIn;               /* whether the record had an entry then */
  unsigned char now[XB_INDEX_KEY_MAX]; /* its key after (xb_area_cold), applied once every order's is known */
  int nowIn;
  xb_order_scope scope[2]; /* the top and the bottom of the records navigation reaches (ordScope()) */
  int flip;                /* SET DESCENDING turned it (ordDescend()): navigation walks it the other way round */
  int chill;               /* sx_Chill(): a change moves the entries records have, and gives none to a record without
                              one (an appended record too), until sx_Warm() or a build */
};

/* The key of a value for order `o`: `out` gets keyLen bytes; `*used` the bytes a SEEK compares (a shorter string:
 * its length). 0 when the value's type is not the order's. */
int xb_order_value_key(const xb_order *o, const xb_item *v, unsigned char *out, size_t *used);

/* Builds an order from the area's records (the condition's, when it has one; the area's pending ordCondSet()
 * settings select them): tag `name` (NULL: the file's) of the order file at `path` in the driver's format
 * (rdd/index.h), that file made anew when `fresh`, else the tag added or replaced; the file is the one the area has
 * open when it has. NULL after the error (raised). */
xb_order *xb_order_create(xb_ctx *ctx, xb_area *a, const char *path, const char *name, int fresh,
                          const xb_str *keyText, const xb_item *keyBlock, int unique);
/* Whether the area's pending ordCondSet() settings are ones its format's orders take (NDX takes no FOR, WHILE,
 * NEXT, RECORD, REST or DESCENDING): else 0, the driver's Operation not supported raised. */
int xb_order_conditions_taken(xb_ctx *ctx, const xb_area *a);
/* The area's order of tag `t` given its marked records' keys (index.h, marked()): 1 when it was, 0 when there was
 * nothing to do (none of the area's orders, a read-only area), -1 after an error (raised). */
int xb_order_settle_marks(xb_ctx *ctx, xb_area *a, const xb_tag *t);
/* Opens an order file: its orders in `*out` (malloc'ed), their count returned; 0 after the error (raised). */
uint32_t xb_order_open(xb_ctx *ctx, xb_area *a, const char *path, xb_order ***out);
/* Builds every order's file of the area again from all the records, as each describes itself, with an EVAL block
 * run as a new order's (NULL: none); the first one that cannot be is closed (its error raised), with the orders
 * after it in its file when that is a file of tags (made anew, it holds them no more), and the others after it stay
 * as they were. 0 after an error. */
int xb_area_orders_rebuild(xb_ctx *ctx, xb_area *a, const xb_item *evalBlock, int64_t every);
/* Writes what is pending and frees the order. 0 after the error (raised). */
int xb_order_close(xb_ctx *ctx, xb_area *a, xb_order *o);

/* ordDestroy(): takes the order out of its file and closes it; a file left without orders is erased, and the table's
 * header no longer tells of a production file when it was that. 0 after an error (raised). */
int xb_order_destroy(xb_ctx *ctx, xb_area *a, xb_order *o);
/* Erases the order file at `path`, which the area no longer has open (`*erased`: whether it went; a file another
 * program still has open stays), and when it was the table's production file (`production`), the table's header tells
 * of none any more. 0 after an error writing the header (raised). */
int xb_order_file_erase(xb_ctx *ctx, xb_area *a, const char *path, int production, int *erased);
/* The area's bag of the order file a name gives (found as ordListAdd() finds it: SET DEFAULT, SET PATH, the format's
 * extension; one look at the disk), NULL when none of its orders is in it. */
xb_order_bag *xb_area_bag_of_name(xb_ctx *ctx, const xb_area *a, const xb_str *name);
/* Closes the area's orders of the order file at `path` and erases it (xb_order_file_erase): whether some were open
 * and the file went. Not while the area's key or condition blocks run (DBCMD/1050 for `fn`); 0 after an error
 * (raised). */
int xb_area_bag_drop(xb_ctx *ctx, xb_area *a, const char *path, const char *fn);
/* Closes the area's orders but those of the production file and of bag `keep` (NULL: none); none is controlling then.
 * 0 after an error (raised). */
int xb_area_orders_clear(xb_ctx *ctx, xb_area *a, const xb_order_bag *keep);
/* Adds an order to the area's list: after the others of its file, else a production file's first and another's
 * last. Its position, from 1. */
uint32_t xb_area_add_order(xb_area *a, xb_order *o);
/* The same, the order placed before its file's order of place `rank` among them (from 0; past them: after them). */
uint32_t xb_area_add_order_at(xb_area *a, xb_order *o, uint32_t rank);
/* USE: opens the table's production order file when there is one, unless SET AUTOPEN is off (with sx_StrXCheck() on,
 * a DBF table's when its header says it has one); SET AUTORDER's order of it controlling (none when there is no such
 * order; an error raised). 0 when the file the header names could not be opened (the error raised): the USE fails. */
int xb_area_open_production(xb_ctx *ctx, xb_area *a);
/* The order a function's first two arguments name in area `a` (rdd/ordcmd.c): a position from 1, or a name (any
 * letter case) in the file the second names when it does; NIL or none the controlling order, and so is 0 unless
 * `zeroNone`. Its position from 1, 0 for none. */
uint32_t xb_order_arg(xb_ctx *ctx, const xb_area *a, uint32_t argc, const xb_item *argv, int zeroNone);
/* The area's order named by `len` bytes of `name` (any letter case; the name an order gets from them), in bag `bag`
 * (NULL: any): its position from 1, 0 for none. */
uint32_t xb_area_order_named(const xb_area *a, const char *name, size_t len, const xb_order_bag *bag);

/* The first (`dir` 1) or last (-1) record of the order, or the one after (before) the current record: 1 with it in
 * `recno`, 0 for none, -1 after an error (raised). */
int xb_order_edge(xb_ctx *ctx, xb_area *a, xb_order *o, int dir, uint32_t *recno);
int xb_order_step(xb_ctx *ctx, xb_area *a, xb_order *o, int dir, uint32_t *recno);
/* As xb_order_step, but from a record the order has no entry for there is no step (raw navigation). */
int xb_order_step_raw(xb_ctx *ctx, xb_area *a, xb_order *o, int dir, uint32_t *recno);
/* The first record whose key starts with `key` (`used` bytes; `last`: the last such), or the first after where it
 * would be (`last`: the last before it), in the scope: an entry before the scope gives its first one, one past it
 * none. 1 with it, 0 for none, -1 after an error (raised); `*match` whether its key starts so. */
int xb_order_seek(xb_ctx *ctx, xb_area *a, xb_order *o, const unsigned char *key, size_t used, int last,
                  uint32_t *recno, int *match);
/* ordWildSeek()'s walk: from the current record's entry (`inclusive`: that entry too; a record without one: from
 * where it would be; the end: none forward, the last entry back) to the first entry going `dir` in the scope whose
 * key starts with a match of `mask` (xb_wild_match's XB_WILD_PREFIX), the entries' keys as they are in the order (a
 * custom order's, the program's). The mask's bytes before its first `*` or `?` take the walk straight to the keys
 * that start so, and end it past them. 1 with its record in `recno`, 0 for none, -1 after an error (raised). */
int xb_order_wild(xb_ctx *ctx, xb_area *a, xb_order *o, const char *mask, size_t maskLen, int dir, int inclusive,
                  uint32_t *recno);
/* Whether the key of the entry the cursor is on (the current record's) starts with `key`. */
int xb_order_cursor_matches(xb_order *o, const unsigned char *key, size_t used);

/* Sets a bound of the scope (0 top, 1 bottom) to a value, or to a codeblock evaluated again before each navigation;
 * NIL, or a value of another type than the key's, clears it. 0 after an error in the block (raised). */
int xb_order_set_scope(xb_ctx *ctx, xb_area *a, xb_order *o, int bound, const xb_item *v);
/* The entries in the scope; the current record's position among them (0: not there); the record of the n-th one
 * (0: none). 0 after an error (raised). */
int xb_order_count(xb_ctx *ctx, xb_area *a, xb_order *o, uint64_t *n);
int xb_order_position(xb_ctx *ctx, xb_area *a, xb_order *o, uint64_t *n);
int xb_order_nth(xb_ctx *ctx, xb_area *a, xb_order *o, uint64_t n, uint32_t *recno);
/* ordSkipUnique(): from the current record to the first record of the next key (`dir` 1), or to the last of the key
 * before (-1), in the scope; then to the first that shows going that way. Forward past the last key: the end; back
 * past the first: the first record, with BOF. 0 after an error (raised). */
int xb_order_skip_unique(xb_ctx *ctx, xb_area *a, xb_order *o, int dir);
/* The current record's key (`*in`: whether it has an entry); 0 after an error (raised). */
int xb_order_record_key(xb_ctx *ctx, xb_area *a, xb_order *o, unsigned char *key, int *in);
/* A key's value: a string of the key's length, a number (with the key's width and decimals, or `dec` decimals when the
 * format keeps none), a date, a logical. */
void xb_order_key_value(const xb_order *o, const unsigned char *key, uint16_t dec, xb_item *r);

/* ordKeyAdd(), ordKeyDel(): the current record's entry of key `value` (NULL: the record's key) comes into (`add`) or
 * leaves the order when the record meets its condition; an entry that is there already (that is not there), and a
 * value of another type than the key's, change nothing. `*done`: always for an addition, whether an entry went for a
 * removal. 0 after an error (raised). */
int xb_order_key_change(xb_ctx *ctx, xb_area *a, xb_order *o, const xb_item *value, int add, int *done);

/* Marks the order's items for the collector. */
void xb_order_mark(xb_order *o, int (*mark)(xb_item *));

#endif

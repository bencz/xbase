/* dborder.ch - what a driver written in xBase whose tables keep orders (a class that inherits DriverTable, its
 * driver's Orders() .T.) uses: its order messages' arrays and codes (rdd/drivers.prg,
 * docs/rdd.md#drivers-written-in-xbase).
 *
 * Only #define lines and C comments: the runtime (C, rdd/objindex.c) includes this same file, so the values are
 * defined once. */

#ifndef XB_DBORDER_CH
#define XB_DBORDER_CH

/* An order of a bag (DriverTable:OrderBag()): its elements */
#define ORDER_HANDLE       1 /* the driver's number of the order, which the other messages get */
#define ORDER_TAG          2 /* its name */
#define ORDER_KEY          3 /* its key's expression */
#define ORDER_FOR          4 /* its FOR condition ("": none) */
#define ORDER_UNIQUE       5 /* whether it keeps one record of each key */
#define ORDER_DESCEND      6 /* whether it is descending */
#define ORDER_KEYLEN       7 /* its key's length in bytes, as it was made */
#define ORDER_KEYDEC       8 /* its key's decimals, as it was made */
#define ORDER_SIZE         8

/* A cursor message's answer (DriverTable:OrderMove(), :OrderSeek(), :OrderFind(), :OrderSelect()): NIL for no entry,
 * else its elements. With ORDER_ENTRY_MARKED .T. records of the order are marked (:OrderMarked()): the work area gives
 * them their keys and sends the message again; the entry is then the one the order has as it stands (NIL elements:
 * none). */
#define ORDER_ENTRY_RECNO  1
#define ORDER_ENTRY_KEY    2 /* its key's bytes in hexadecimal */
#define ORDER_ENTRY_MARKED 3 /* optional */

/* A count's answer (DriverTable:OrderCount(), :OrderCountBefore()): the number, or with records of the order marked,
 * these elements (the count as the order stands) */
#define ORDER_COUNT_VALUE  1
#define ORDER_COUNT_MARKED 2

/* A move (DriverTable:OrderMove()) */
#define ORDER_MOVE_FIRST   1 /* the first entry */
#define ORDER_MOVE_LAST    2 /* the last one */
#define ORDER_MOVE_NEXT    3 /* the one after an entry */
#define ORDER_MOVE_PREV    4 /* the one before it */

/* A bound of a count or a selection (DriverTable:OrderCount(), :OrderCountBefore(), :OrderSelect()): its elements */
#define ORDER_BOUND_KEY    1 /* a key's bytes in hexadecimal */
#define ORDER_BOUND_LEN    2 /* how many of its bytes count */
#define ORDER_BOUND_RECNO  3 /* the record number of the entry ORDER_BOUND_WHOLE names */
#define ORDER_BOUND_WHOLE  4 /* the place before the entry (key, record number) */
#define ORDER_BOUND_PAST   5 /* else the place after the entries whose key starts with the bytes (.F.: before them) */
#define ORDER_BOUND_SIZE   5

#endif

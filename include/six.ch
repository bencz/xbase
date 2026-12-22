/* six.ch - the constants of SIx's functions of tables: the events a trigger is called for, sx_SetTrigger()'s actions
 * and sx_File2Blob()'s (docs/rdd.md#six-tables), by the numbers SIx's programs use.
 *
 * Only #define lines and C comments: the runtime (C, rdd/sixtables.c) includes this same file, so the values are
 * defined once. */

#ifndef XB_SIX_CH
#define XB_SIX_CH

/* A trigger's events (its first argument) */
#define EVENT_PREUSE       1 /* a table is about to open: its name as given, which the trigger may change */
#define EVENT_POSTUSE      2 /* it opened */
#define EVENT_UPDATE       3 /* a changed record is about to be written */
#define EVENT_APPEND       4 /* a record is about to be added */
#define EVENT_DELETE       5 /* the record is about to be deleted */
#define EVENT_RECALL       6 /* the record is about to be recalled */
#define EVENT_PACK         7 /* PACK is about to run */
#define EVENT_ZAP          8 /* ZAP is about to run */
#define EVENT_PUT          9 /* a field is about to be written: its number, the value, which the trigger may change */
#define EVENT_GET          10 /* a field was read: its number, the value, which the trigger may change */
#define EVENT_PRECLOSE     11 /* the table is about to close */
#define EVENT_POSTCLOSE    12 /* it closed */
#define EVENT_PREMEMOPACK  13 /* SIx's numbers of two events no operation gives (nor the reference's) */
#define EVENT_POSTMEMOPACK 14

/* sx_SetTrigger()'s actions */
#define TRIGGER_ENABLE     1 /* the area's trigger is called again */
#define TRIGGER_DISABLE    2 /* it is not called until enabled */
#define TRIGGER_REMOVE     3 /* the area has none */
#define TRIGGER_INSTALL    4 /* the function named is the area's trigger */
#define TRIGGER_PENDING    5 /* the function named is the trigger of the next table opened */

/* sx_File2Blob()'s actions */
#define BLOB_FILECOMPRESS  1
#define BLOB_FILEENCRYPT   2

#endif

/* Rows of queries (rtl/rows.c, docs/data.md#queries). */
#ifndef XB_ROWS_H
#define XB_ROWS_H

#include "xbrt_int.h"

/* Whether `v` is a row: an object of one of the runtime's ROW classes, whose variables are its columns. */
int xb_row_is(const xb_item *v);
/* A new row of the columns of the row `like` (its values NIL), or NULL when `like` is no row. */
xb_object *xb_row_like(const xb_item *like);

#endif

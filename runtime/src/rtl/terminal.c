/* The natives of TerminalDriver (rtl/terminal.prg, docs/terminal.md#drivers-written-in-xbase): its registration, and
 * the screen's changed rows a driver written in xBase shows. */
#include "xbrt_int.h"

#include "core/codepage.h"
#include "term/objdriver.h"
#include "term/screen.h"

#include <stdlib.h>

/* __TermRegister( oDriver, cName, lDefault ): registers the driver written in xBase (term/objdriver.h): whether it
 * could (an object and a name). */
void xbf___TERMREGISTER(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  int ok = argc >= 3 && argv[0].type == XB_T_OBJECT && argv[1].type == XB_T_STRING && argv[1].v.s->len;
  if (ok)
    xb_object_driver_register(&argv[0], xb_str_data(argv[1].v.s), argv[1].v.s->len,
                              argv[2].type == XB_T_LOGICAL && argv[2].v.l);
  xb_set_logical(ret, ok);
}

/* A cell's text: its character (none for a wide one's second half) and its mark, in UTF-8. */
static xb_str *cell_text(const xb_screen_cell *c) {
  char bytes[8];
  size_t n = 0;
  if (c->part != XB_CELL_WIDE_SECOND) {
    n = xb_cp_encode(xb_codepage_utf8(), c->ch, bytes);
    if (c->mark) n += xb_cp_encode(xb_codepage_utf8(), c->mark, bytes + n);
  }
  return xb_str_new(bytes, n);
}

/* __ScreenChanged( lWhole ): the rows that changed since the last read (every row with lWhole), each { nRow, aChars,
 * cAttrs } (TerminalDriver:Changes()); none while the driver in use is not written in xBase, whose rows they are. */
void xbf___SCREENCHANGED(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  if (!xb_term_object()) {
    xb_array_new(ctx, ret, 0, NULL);
    return;
  }
  xb_screen_frame f;
  xb_screen_view v = {0};
  xb_screen_read(&f, &v, argc && argv[0].type == XB_T_LOGICAL && argv[0].v.l);
  xb_item work[4]; /* a row's three elements, then its array: rooted while the strings are made */
  for (int k = 0; k < 4; ++k) {
    xb_set_nil(&work[k]);
    xb_gc_root_push(ctx, &work[k]);
  }
  xb_array_new(ctx, ret, 0, NULL);
  for (int32_t r = 0; r < f.rows; ++r) {
    if (!v.changed[r]) continue;
    const xb_screen_cell *row = v.cells + (size_t)r * (size_t)f.cols;
    xb_set_int(&work[0], r);
    xb_array_new(ctx, &work[1], 0, NULL);
    char *attrs = malloc((size_t)f.cols);
    if (!attrs) xb_gc_fatal("out of memory");
    for (int32_t c = 0; c < f.cols; ++c) {
      attrs[c] = (char)row[c].attr;
      xb_set_str(&work[3], cell_text(&row[c]));
      xb_array_append(ctx, work[1].v.p, &work[3]);
    }
    xb_set_str(&work[2], xb_str_new(attrs, (size_t)f.cols));
    free(attrs);
    xb_array_new(ctx, &work[3], 3, work);
    xb_array_append(ctx, ret->v.p, &work[3]);
  }
  xb_gc_root_pop(ctx, 4);
  free(v.cells);
  free(v.changed);
}

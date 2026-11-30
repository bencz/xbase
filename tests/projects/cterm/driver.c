/* The terminal driver of the test library CTERM, written in C against xbrt.h: it writes to the standard output the
 * size it opens at, the rows of the screen that changed (as text) with the cursor, and its end. */
#include "xbrt.h"

#include <stdio.h>

static xb_screen_view view;

static int cterm_open(void) {
  int32_t rows, cols;
  xb_screen_size(&rows, &cols);
  printf("[cterm] open %dx%d\n", (int)rows, (int)cols);
  return 1;
}

static void cterm_show(void) {
  xb_screen_frame f;
  xb_screen_read(&f, &view, 0);
  for (int32_t r = 0; r < f.rows; ++r) {
    const xb_screen_cell *row = view.cells + (size_t)r * (size_t)f.cols;
    int32_t end = f.cols;
    while (end > 0 && row[end - 1].ch == ' ') --end;
    if (!view.changed[r] || !end) continue;
    printf("[cterm] row %d \"", (int)r);
    for (int32_t c = 0; c < end; ++c) {
      char bytes[4];
      if (row[c].part != XB_CELL_WIDE_SECOND)
        fwrite(bytes, 1, xb_cp_encode(xb_codepage_utf8(), row[c].ch, bytes), stdout);
    }
    printf("\"\n");
  }
  printf("[cterm] cursor %d, %d\n", (int)f.row, (int)f.col);
}

static void cterm_end(void) { printf("[cterm] end\n"); }

static const xb_term_driver kDriver = {.name = "CTERM", .open = cterm_open, .show = cterm_show, .end = cterm_end};

void XB_LIBRARY_NATIVE(CTERM, CTERMREGISTER)(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  (void)ctx;
  (void)argc;
  (void)argv;
  xb_term_register(&kDriver, 1);
  xb_set_nil(ret);
}

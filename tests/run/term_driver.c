/* A terminal driver written in C against xbrt.h, for the term_driver tests: "LOG" writes what each of its functions
 * is given to the standard output (the rows of the screen that changed, as text), tells a size of 30 x 100 when it
 * opens, and replaces nothing; "DUMP" replaces the runtime's Dump driver with the same functions, labeled.
 * TermDriverRegister( lLogDefault ) registers both, LOG as the default when asked. */
#include "xbrt.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static const char *label = "?";
static xb_screen_view view;

static int log_open(void) {
  int32_t rows, cols;
  xb_screen_size(&rows, &cols);
  printf("[%s] open %dx%d\n", label, (int)rows, (int)cols);
  return 1;
}

static int log_size(int32_t *rows, int32_t *cols) {
  *rows = 30;
  *cols = 100;
  return 1;
}

static void log_resizable(int on) { printf("[%s] resizable %d\n", label, on); }

static int log_console(const struct xb_codepage *cp, const char *text, size_t len) {
  (void)cp;
  printf("[%s] console \"", label);
  for (size_t k = 0; k < len; ++k) putchar(text[k] == '\n' ? '/' : text[k]);
  printf("\"\n");
  return 0; /* the model takes it as the caller writes it */
}

/* The rows that changed, as UTF-8 text (trailing blanks left out). */
static void log_show(int force) {
  (void)force;
  xb_screen_frame f;
  xb_screen_read(&f, &view, 0);
  for (int32_t r = 0; r < f.rows; ++r) {
    if (!view.changed[r]) continue;
    const xb_screen_cell *row = view.cells + (size_t)r * (size_t)f.cols;
    int32_t end = f.cols;
    while (end > 0 && row[end - 1].ch == ' ') --end;
    if (!end) continue;
    printf("[%s] row %d \"", label, (int)r);
    for (int32_t c = 0; c < end; ++c) {
      char bytes[4];
      if (row[c].part == XB_CELL_WIDE_SECOND) continue;
      fwrite(bytes, 1, xb_cp_encode(xb_codepage_utf8(), row[c].ch, bytes), stdout);
    }
    printf("\"\n");
  }
  printf("[%s] cursor %d, %d\n", label, (int)f.row, (int)f.col);
}

static void log_title(const char *title) { printf("[%s] title \"%s\"\n", label, title); }

static void log_end(void) { printf("[%s] end\n", label); }

static const xb_term_driver kLog = {.name = "LOG", .open = log_open, .size = log_size, .console = log_console,
                                    .show = log_show, .resizable = log_resizable, .title = log_title, .end = log_end};
static const xb_term_driver kDump = {.name = "dump", .open = log_open, .size = log_size, .console = log_console,
                                     .show = log_show, .resizable = log_resizable, .title = log_title,
                                     .end = log_end};

void xbf_TERMDRIVERREGISTER(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  (void)ctx;
  int logDefault = argc && argv[0].type == XB_T_LOGICAL && argv[0].v.l;
  label = logDefault ? "LOG" : "DUMP";
  xb_term_register(&kLog, logDefault);
  xb_term_register(&kDump, 0);
  xb_set_nil(ret);
}

/* The natives of TerminalDriver and TerminalDevice (rtl/terminal.prg, docs/terminal.md#drivers-written-in-xbase):
 * a driver's registration, the screen's frame and changed rows it shows, the events it posts; the terminal's
 * functions. */
#include "xbrt_int.h"

#include "core/codepage.h"
#include "core/sync.h"
#include "core/text.h"
#include "term/objdriver.h"
#include "term/screen.h"

#include "terminal.ch"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* __TermRegister( oDriver, cName, lDefault, lKeep ): registers the driver written in xBase (term/objdriver.h), with
 * lKeep unless another driver has the name: whether it was (an object and a name). */
void xbf___TERMREGISTER(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  int ok = argc >= 3 && argv[0].type == XB_T_OBJECT && argv[1].type == XB_T_STRING && argv[1].v.s->len;
  if (ok)
    ok = xb_object_driver_register(&argv[0], xb_str_data(argv[1].v.s), argv[1].v.s->len,
                                   argv[2].type == XB_T_LOGICAL && argv[2].v.l,
                                   argc > 3 && argv[3].type == XB_T_LOGICAL && argv[3].v.l);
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

/* The frame's elements (terminal.ch's TERM_FRAME_*) into the array `a`, grown to TERM_FRAME_LEN when shorter. */
static void frame_into(xb_ctx *ctx, xb_array *a, const xb_screen_frame *f) {
  xb_item e[TERM_FRAME_LEN];
  xb_set_int(&e[TERM_FRAME_ROWS - 1], f->rows);
  xb_set_int(&e[TERM_FRAME_COLS - 1], f->cols);
  xb_set_int(&e[TERM_FRAME_ROW - 1], f->row);
  xb_set_int(&e[TERM_FRAME_COL - 1], f->col);
  xb_set_int(&e[TERM_FRAME_SHAPE - 1], f->shape);
  xb_set_logical(&e[TERM_FRAME_BLINK - 1], f->blink);
  xb_set_int(&e[TERM_FRAME_HELD - 1], f->held);
  xb_set_logical(&e[TERM_FRAME_DIRECT - 1], f->direct);
  xb_set_int(&e[TERM_FRAME_VERSION - 1], f->version);
  xb_set_int(&e[TERM_FRAME_SCROLLED - 1], f->scrolled);
  if (xb_array_length(a) < TERM_FRAME_LEN) xb_array_resize_any(ctx, a, TERM_FRAME_LEN);
  for (uint32_t k = 0; k < TERM_FRAME_LEN; ++k) xb_array_put(a, k, &e[k]);
}

/* __TermFrame(): the screen's frame (TerminalDriver:Frame()). */
void xbf___TERMFRAME(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_screen_frame f;
  xb_screen_read(&f, NULL, 0);
  xb_array_new(ctx, ret, 0, NULL);
  frame_into(ctx, ret->v.p, &f);
}

/* __ScreenChanged( lWhole, aFrame ): the rows that changed since the last read (every row with lWhole), each { nRow,
 * aChars, cAttrs }, and the frame as it was when they were read into aFrame when it is an array
 * (TerminalDriver:Changes()); none while the driver in use is not written in xBase, whose rows they are. */
void xbf___SCREENCHANGED(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  if (!xb_term_object()) {
    xb_array_new(ctx, ret, 0, NULL);
    return;
  }
  xb_screen_frame f;
  xb_screen_view v = {0};
  xb_screen_read(&f, &v, argc && argv[0].type == XB_T_LOGICAL && argv[0].v.l);
  if (argc > 1 && argv[1].type == XB_T_ARRAY) frame_into(ctx, argv[1].v.p, &f);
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
    xb_set_array(&work[1], xb_array_alloc((uint64_t)f.cols)); /* the row's cells, put in place */
    char *attrs = malloc((size_t)f.cols);
    if (!attrs) xb_gc_fatal("out of memory");
    for (int32_t c = 0; c < f.cols; ++c) {
      attrs[c] = (char)row[c].attr;
      xb_set_str(&work[3], cell_text(&row[c]));
      xb_array_put(work[1].v.p, (size_t)c, &work[3]);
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

/* TerminalInUse(): the object of the terminal driver in use when it is written in xBase (for what only it has: a
 * window's font), else NIL. */
void xbf_TERMINALINUSE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  if (!xb_term_object_in_use(ret)) xb_set_nil(ret);
}

/* Whether the first argument is the object of the driver in use: only it tells what its device does. */
static int driver_in_use(uint32_t argc, const xb_item *argv) {
  xb_item self;
  return argc && argv[0].type == XB_T_OBJECT && xb_term_object_in_use(&self) && self.v.p == argv[0].v.p;
}

/* __TermWholeScreen( oDriver ): the driver in use took the whole screen (xb_term_whole_screen); whether it is the one
 * in use. */
void xbf___TERMWHOLESCREEN(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  int ok = driver_in_use(argc, argv);
  if (ok) xb_term_whole_screen();
  xb_set_logical(ret, ok);
}

/* A whole number argument within INT32's range into `*n`; whether it is one. */
static int int32_arg(uint32_t argc, const xb_item *argv, uint32_t k, int32_t *n) {
  if (k >= argc || !xb_is_number(&argv[k])) return 0;
  int64_t v = xb_num_to_i64(&argv[k]);
  if (v < INT32_MIN || v > INT32_MAX) return 0;
  *n = (int32_t)v;
  return 1;
}

/* __TermPostKey( oDriver, nKey ): a key or another event's code posted to the queue by the driver in use
 * (xb_term_post_key); whether it was (a number of an event). */
void xbf___TERMPOSTKEY(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  int32_t key;
  xb_set_logical(ret, driver_in_use(argc, argv) && int32_arg(argc, argv, 1, &key) && xb_term_post_key(key));
}

/* __TermPostMouse( oDriver, nAction, nButton, nRow, nCol ): a mouse's report (terminal.ch's TERM_MOUSE_*) posted by
 * the driver in use (xb_term_post_mouse); whether it was (numbers of those). */
void xbf___TERMPOSTMOUSE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  int32_t action, button, row, col;
  int ok = driver_in_use(argc, argv) && int32_arg(argc, argv, 1, &action) && int32_arg(argc, argv, 2, &button) &&
           int32_arg(argc, argv, 3, &row) && int32_arg(argc, argv, 4, &col) && action >= TERM_MOUSE_MOVE &&
           action <= TERM_MOUSE_RELEASE && button >= TERM_MOUSE_LEFT && button <= TERM_MOUSE_OTHER;
  if (ok) xb_term_post_mouse(action, button, row, col);
  xb_set_logical(ret, ok);
}

/* __TermResized( oDriver, nRows, nCols ): the device's new size, told by the driver in use (xb_term_resized); whether
 * it was (a size). */
void xbf___TERMRESIZED(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  int32_t rows, cols;
  int ok = driver_in_use(argc, argv) && int32_arg(argc, argv, 1, &rows) && int32_arg(argc, argv, 2, &cols) &&
           rows > 0 && cols > 0;
  if (ok) xb_term_resized(rows, cols);
  xb_set_logical(ret, ok);
}

/* TerminalDevice (rtl/terminal.prg): the terminal the program runs in, for a terminal driver written in xBase, over
 * the platform's functions (platform.h: xb_platform_tty_*). */

/* __TtyOpen(), __TtyClose(): the terminal taken, whether it could be (both the standard input and output a terminal,
 * the program in its foreground), and given back as it was found. */
void xbf___TTYOPEN(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_set_logical(ret, xb_platform_tty_open());
}

void xbf___TTYCLOSE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_platform_tty_close();
  xb_set_nil(ret);
}

/* The texts of __TtyMode(), which the platform writes from a signal's handler until the next call: two sets, each
 * call filling the one the platform does not hold (a handler that runs meanwhile reads the other), under the output
 * lock (threads may set modes at once: a driver's Show() and Input()). */
static struct {
  char *text[2][3];
  int next;
} modes;

typedef struct mode_change {
  int mode;
  char *text[3]; /* malloc'ed copies, NULL: none */
} mode_change;

/* A copy of a string argument, malloc'ed; NULL for another value. */
static char *mode_text(uint32_t argc, const xb_item *argv, uint32_t k) {
  if (k >= argc || argv[k].type != XB_T_STRING) return NULL;
  size_t len = argv[k].v.s->len;
  char *p = malloc(len + 1);
  if (!p) xb_gc_fatal("out of memory");
  memcpy(p, xb_str_data(argv[k].v.s), len);
  p[len] = '\0';
  return p;
}

static void change_mode(void *p) {
  const mode_change *c = p;
  xb_output_lock();
  char **set = modes.text[modes.next];
  modes.next ^= 1;
  for (int k = 0; k < 3; ++k) {
    free(set[k]);
    set[k] = c->text[k];
  }
  xb_platform_tty_mode(c->mode, set[0], set[1], set[2]);
  xb_output_unlock();
}

/* __TtyMode( nMode, cEnter, cStop, cEnd ): the input's mode (terminal.ch's TERM_TTY_*), and what is written when the
 * program continues after a stop, when it stops, and when a signal ends it (NIL: nothing). A blocking operation (the
 * terminal's output drains first). */
void xbf___TTYMODE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  int64_t mode = argc && xb_is_number(&argv[0]) ? xb_num_to_i64(&argv[0]) : TERM_TTY_FOUND;
  mode_change c = {mode == TERM_TTY_KEYS || mode == TERM_TTY_RAW ? (int)mode : TERM_TTY_FOUND,
                   {mode_text(argc, argv, 1), mode_text(argc, argv, 2), mode_text(argc, argv, 3)}};
  xb_blocking_run(change_mode, &c);
  xb_set_nil(ret);
}

/* __TtySize(): the terminal's size, { nRows, nCols }, NIL when it tells none. */
void xbf___TTYSIZE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  int32_t rows, cols;
  if (!xb_platform_tty_size(&rows, &cols)) {
    xb_set_nil(ret);
    return;
  }
  xb_item size[2];
  xb_set_int(&size[0], rows);
  xb_set_int(&size[1], cols);
  xb_array_new(ctx, ret, 2, size);
}

/* __TtyErase(): the byte its Backspace sends. __TtyErrorIsTerminal(): whether the standard error is the terminal too.
 * __TtyEvents(): what happened since the last call (terminal.ch's TERM_TTY_RESIZED, TERM_TTY_CONTINUED). */
void xbf___TTYERASE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_set_int(ret, xb_platform_tty_erase());
}

void xbf___TTYERRORISTERMINAL(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_set_logical(ret, xb_platform_tty_stderr());
}

void xbf___TTYEVENTS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_set_int(ret, xb_platform_tty_events());
}

/* __TtyRead( nMilliseconds ): the standard input's bytes once some are there, waiting up to nMilliseconds (0: not at
 * all): "" when none came, NIL when the input has ended (xb_platform_input_read, a wait of its own). */
void xbf___TTYREAD(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  char buf[256];
  int64_t ms = argc && xb_is_number(&argv[0]) ? xb_num_to_i64(&argv[0]) : 0;
  int64_t ns = ms <= 0 ? 0 : ms > INT64_MAX / XB_NS_PER_MS ? INT64_MAX : ms * XB_NS_PER_MS;
  int64_t got = xb_platform_input_read(buf, sizeof buf, ns);
  if (got < 0) xb_set_nil(ret);
  else xb_set_str(ret, xb_str_new(buf, (size_t)got));
}

typedef struct tty_write {
  const char *p;
  size_t len;
} tty_write;

static void write_output(void *p) {
  const tty_write *w = p;
  xb_output_lock();
  fwrite(w->p, 1, w->len, stdout);
  fflush(stdout);
  xb_output_unlock();
}

/* __TtyWrite( cBytes ): the bytes to the terminal (the standard output) at once, whole (under the output lock), as a
 * blocking operation. */
void xbf___TTYWRITE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  xb_set_nil(ret);
  if (!argc || argv[0].type != XB_T_STRING || !argv[0].v.s->len) return;
  char in_place[XB_TEXT_IN_PLACE];
  xb_buffer copy = {in_place, 0, sizeof in_place, 0}; /* the string may move while the write blocks */
  xb_buffer_put(&copy, xb_str_data(argv[0].v.s), argv[0].v.s->len);
  tty_write w = {copy.p, copy.len};
  xb_blocking_run(write_output, &w);
  xb_buffer_free(&copy);
}

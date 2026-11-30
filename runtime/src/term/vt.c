/* The VT driver (docs/terminal.md#the-vt-driver): xbase's own, for the terminals that follow xterm's sequences (ECMA-48
 * with xterm's private modes), on the systems whose platform has the terminal (platform.h: xb_platform_tty_open).
 *
 * It starts in line mode: the console's text goes to the terminal as the program writes it, as the Stream driver's
 * does. The first time the program writes on the screen otherwise (@ SAY, CLS, SetPos, a box, a restored screen), it
 * takes the whole terminal: the shell's lines go up into the scrollback, and from then on the terminal shows the model,
 * each change as the bytes that make it (the cells of the rows that changed, a scroll of the whole screen as the
 * terminal's own). When the program ends the terminal keeps the last screen, as a DOS screen did, the cursor on a line
 * of its own. Everything here runs under the output lock. */
#include "term/vt.h"

#include "term/screen.h"

#include "core/codepage.h"
#include "core/text.h"
#include "xbrt_int.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CSI "\x1b["

/* The modes of the whole terminal: no wrap at the right edge; the mouse's buttons, drags and moves reported in SGR's
 * form; pasted text bracketed. Their leaving also gives back the colors, the cursor's shape and the cursor. */
#define FULL_ENTER CSI "?7l" CSI "?1000h" CSI "?1002h" CSI "?1003h" CSI "?1006h" CSI "?2004h"
#define FULL_LEAVE \
  CSI "0m" CSI "?2004l" CSI "?1006l" CSI "?1003l" CSI "?1002l" CSI "?1000l" CSI "?7h" CSI "0 q" CSI "?25h"
/* The terminal's title kept (xterm's title stack) before the program's own is shown, and given back at the end. */
#define TITLE_PUSH CSI "22;2t"
#define TITLE_POP CSI "23;2t"

/* What puts the terminal back at the end, by mode (line mode, the whole terminal) and whether a title was shown; while
 * the program is stopped the title stays. */
static const char *const kEnd[2][2] = {{NULL, TITLE_POP}, {FULL_LEAVE, FULL_LEAVE TITLE_POP}};

/* The pictures DOS shows for the control characters (CP437's glyphs), by code; 0x7F's is the house. */
static const uint16_t kControlGlyphs[32] = {
    0x0020, 0x263A, 0x263B, 0x2665, 0x2666, 0x2663, 0x2660, 0x2022, 0x25D8, 0x25CB, 0x25D9,
    0x2642, 0x2640, 0x266A, 0x266B, 0x263C, 0x25BA, 0x25C4, 0x2195, 0x203C, 0x00B6, 0x00A7,
    0x25AC, 0x21A8, 0x2191, 0x2193, 0x2192, 0x2190, 0x221F, 0x2194, 0x25B2, 0x25BC};
#define GLYPH_DEL 0x2302u
/* What the C1 controls (U+0080 to U+009F, which a terminal would obey) show as. */
#define GLYPH_C1 0xFFFDu

/* Clipper's colors (N, B, G, BG, R, RB, GR, W) as the ANSI colors' numbers. */
static const unsigned char kAnsiColors[8] = {0, 4, 2, 6, 1, 5, 3, 7};

/* DECSCUSR's shapes for SetCursor()'s (1 normal: an underline; 2 insert, 3 and 4 special: a block). */
static const char *const kShapes[5] = {NULL, CSI "4 q", CSI "2 q", CSI "2 q", CSI "2 q"};

/* A cell no model cell is: what the terminal shows there is not known. */
#define UNKNOWN UINT32_MAX

enum { LINES, FULL };

static struct {
  int mode, input, suspended, titled, ended, erase;
  int wrapPending; /* line mode: the terminal's cursor stays on the last column written, the model's at the next line */
  xb_screen_view view;   /* the model's rows that changed */
  xb_screen_cell *front; /* what the terminal shows */
  size_t frontCap;
  int32_t rows, cols;    /* the front's size: 0 when the terminal is to be drawn anew */
  int blink;
  uint32_t seen;         /* the model's version shown */
  int64_t scrolled;      /* the model's scrolls shown */
  int attr, shape, cursorOn; /* as the terminal has them: -1 not known */
  xb_buffer out;
} vt;

static void put(const char *text) { xb_buffer_put(&vt.out, text, strlen(text)); }

static void put_number(int64_t n) {
  char text[24];
  int len = snprintf(text, sizeof text, "%lld", (long long)n);
  if (len > 0) xb_buffer_put(&vt.out, text, (size_t)len);
}

static void put_char(uint32_t ch) {
  char bytes[4];
  xb_buffer_put(&vt.out, bytes, xb_cp_encode(xb_codepage_utf8(), ch, bytes));
}

static void flush_out(void) {
  if (vt.out.len) fwrite(vt.out.p, 1, vt.out.len, stdout);
  vt.out.len = 0;
  fflush(stdout);
}

/* The input's mode and the texts the platform writes when the program stops, continues or ends by a signal. */
static void set_modes(void) {
  int full = vt.mode == FULL;
  xb_platform_tty_mode(vt.input, full ? FULL_ENTER : NULL, full ? FULL_LEAVE : NULL, kEnd[full][vt.titled]);
}

static void move_to(int32_t row, int32_t col) {
  put(CSI);
  put_number(row + 1);
  put(";");
  put_number(col + 1);
  put("H");
}

static void color(unsigned attr) {
  if ((int)attr == vt.attr) return;
  vt.attr = (int)attr;
  unsigned fg = attr & 15u, bg = (attr >> 4) & 15u;
  int blinking = vt.blink && (bg & 8u);
  if (blinking) bg &= 7u;
  put(CSI "0;");
  put_number((fg & 8u ? 90 : 30) + kAnsiColors[fg & 7u]);
  put(";");
  put_number((bg & 8u ? 100 : 40) + kAnsiColors[bg & 7u]);
  put(blinking ? ";5m" : "m");
}

static void glyph(uint32_t ch) {
  put_char(ch < 0x20u ? kControlGlyphs[ch] : ch == 0x7Fu ? GLYPH_DEL : ch < 0xA0u && ch >= 0x80u ? GLYPH_C1 : ch);
}

static int same(const xb_screen_cell *a, const xb_screen_cell *b) {
  return a->ch == b->ch && a->mark == b->mark && a->attr == b->attr && a->part == b->part;
}

static void forget_rows(int32_t from, int32_t to) {
  for (int32_t r = from; r <= to; ++r)
    for (int32_t c = 0; c < vt.cols; ++c)
      vt.front[(size_t)r * (size_t)vt.cols + (size_t)c] = (xb_screen_cell){UNKNOWN, 0, 0, XB_CELL_WHOLE};
}

/* The terminal to be drawn whole: the front sized as the model and not known, the screen cleared. */
static void draw_anew(const xb_screen_frame *f) {
  size_t n = (size_t)f->rows * (size_t)f->cols;
  if (n > vt.frontCap) {
    xb_screen_cell *grown = realloc(vt.front, n * sizeof(xb_screen_cell));
    if (!grown) xb_gc_fatal("out of memory");
    vt.front = grown;
    vt.frontCap = n;
  }
  vt.rows = f->rows;
  vt.cols = f->cols;
  vt.blink = f->blink;
  vt.scrolled = f->scrolled;
  forget_rows(0, vt.rows - 1);
  vt.attr = -1;
  put(CSI "0m" CSI "H" CSI "2J");
}

/* The model's scrolls of the whole screen since the last drawing, as the terminal's: rows deleted at the top (up) or
 * inserted there (down), which every terminal of xterm's kind and the Linux console have; the rows that come in are
 * not known until the model's are drawn there. */
static void scroll_front(const xb_screen_frame *f) {
  int64_t d = f->scrolled - vt.scrolled;
  vt.scrolled = f->scrolled;
  if (!d) return;
  size_t width = (size_t)vt.cols;
  int32_t n = (int32_t)(d > 0 ? d : -d), keep = vt.rows - n;
  vt.attr = -1;
  put(CSI "0m" CSI "H" CSI);
  put_number(n);
  put(d > 0 ? "M" : "L");
  if (d > 0) {
    memmove(vt.front, vt.front + (size_t)n * width, (size_t)keep * width * sizeof(xb_screen_cell));
    forget_rows(keep, vt.rows - 1);
  } else {
    memmove(vt.front + (size_t)n * width, vt.front, (size_t)keep * width * sizeof(xb_screen_cell));
    forget_rows(0, n - 1);
  }
}

/* A row's cells that changed, from the first to the last, drawn (a wide character whole). */
static void draw_row(int32_t r) {
  const xb_screen_cell *b = vt.view.cells + (size_t)r * (size_t)vt.cols;
  xb_screen_cell *front = vt.front + (size_t)r * (size_t)vt.cols;
  int32_t first = 0, last = vt.cols - 1;
  while (first < vt.cols && same(&b[first], &front[first])) ++first;
  if (first == vt.cols) return;
  while (last > first && same(&b[last], &front[last])) --last;
  if (first > 0 && b[first].part == XB_CELL_WIDE_SECOND) --first;
  if (last + 1 < vt.cols && b[last].part == XB_CELL_WIDE_FIRST) ++last;
  move_to(r, first);
  for (int32_t c = first; c <= last; ++c) {
    const xb_screen_cell *x = &b[c];
    if (x->part == XB_CELL_WIDE_SECOND) continue;
    color(x->attr);
    glyph(x->ch);
    if (x->mark) put_char(x->mark);
    if (x->part == XB_CELL_WIDE_FIRST && c + 2 <= last) move_to(r, c + 2); /* the terminal may think it narrower */
  }
  memcpy(front + first, b + first, (size_t)(last - first + 1) * sizeof(xb_screen_cell));
}

static void draw_cursor(const xb_screen_frame *f) {
  int on = f->shape > 0 && f->row >= 0 && f->row < f->rows && f->col >= 0 && f->col <= f->cols;
  if (on) {
    move_to(f->row, f->col < f->cols ? f->col : f->cols - 1);
    int shape = f->shape <= 4 ? f->shape : 1;
    if (shape != vt.shape) put(kShapes[shape]);
    vt.shape = shape;
  }
  if (on != vt.cursorOn) put(on ? CSI "?25h" : CSI "?25l");
  vt.cursorOn = on;
}

/* The whole terminal taken: its input raw, the shell's lines up into the scrollback (a new line for each row), its
 * modes set. */
static void take_terminal(const xb_screen_frame *f) {
  vt.mode = FULL;
  vt.input = XB_TTY_RAW;
  set_modes();
  for (int32_t r = 0; r < f->rows; ++r) put("\n");
  put(FULL_ENTER);
  vt.rows = 0;
  vt.shape = vt.cursorOn = -1;
}

/* The model's changes drawn, once the program writes on the screen other than through the console and no update is
 * held (DispBegin()), unless `force` (an error's report, the program's end). */
static void show_locked(int force) {
  if (vt.suspended || vt.ended) return;
  xb_screen_frame f;
  xb_screen_read(&f, NULL, 0);
  if ((f.held && !force) || (vt.mode == LINES && !f.direct)) return;
  if (vt.mode == LINES) take_terminal(&f);
  if (f.version == vt.seen && vt.rows) return;
  xb_screen_read(&f, &vt.view, 0);
  int64_t d = f.scrolled - vt.scrolled;
  if (f.rows != vt.rows || f.cols != vt.cols || f.blink != vt.blink || d >= f.rows || d <= -f.rows) {
    xb_screen_read(&f, &vt.view, 1); /* every row, to draw them all */
    draw_anew(&f);
  } else {
    scroll_front(&f);
  }
  for (int32_t r = 0; r < vt.rows; ++r)
    if (vt.view.changed[r]) draw_row(r);
  draw_cursor(&f);
  vt.seen = f.version;
  flush_out();
}

/* What the signals' handlers told: a new size (the model takes it, a K_RESIZE comes), a continue after a stop (the
 * terminal drawn anew). */
static void events_locked(void) {
  unsigned events = xb_platform_tty_events();
  if (events & XB_TTY_RESIZED) {
    int32_t rows, cols, modelRows, modelCols;
    xb_screen_size(&modelRows, &modelCols);
    if (xb_platform_tty_size(&rows, &cols) && (rows != modelRows || cols != modelCols)) xb_term_resized(rows, cols);
    vt.rows = 0; /* the terminal reflowed its lines, even when it came back to the size it had */
  }
  if (events & XB_TTY_CONTINUED) {
    vt.rows = 0;
    vt.attr = vt.shape = vt.cursorOn = -1;
  }
  if (events) show_locked(0);
}

static void vt_show(void) {
  events_locked();
  show_locked(0);
}

/* Text for the terminal in line mode: in UTF-8, a single-byte codepage's characters converted (the control bytes as
 * they are). */
static void line_text(const xb_codepage *cp, const char *text, size_t len) {
  if (!cp->chars) {
    xb_buffer_put(&vt.out, text, len);
    return;
  }
  for (size_t at = 0, n = 0; at < len; at += n) {
    uint32_t ch = xb_cp_decode(cp, text, len, at, &n);
    if (ch < 0x80u) xb_buffer_put(&vt.out, text + at, 1);
    else put_char(ch);
  }
}

/* A Chr(8) in line mode: the model's console takes it (a character back, blanked; at a line's start the last of the
 * line before), and the terminal blanks the same cells, which its own BS, which only goes back one column and stops at
 * the left edge, would not. */
static void line_backspace(const xb_codepage *cp) {
  int32_t row, col, rowAfter, colAfter, rows, cols;
  xb_screen_cursor(&row, &col);
  xb_screen_console(cp, "\b", 1);
  xb_screen_cursor(&rowAfter, &colAfter);
  xb_screen_size(&rows, &cols);
  int pending = vt.wrapPending;
  vt.wrapPending = 0;
  if (rowAfter == row && colAfter == col) return; /* the top left: nothing */
  int32_t width = rowAfter == row ? col - colAfter : cols - colAfter;
  if (rowAfter == row) {
    for (int32_t k = 0; k < width; ++k) put("\b");
  } else {
    if (!pending) put(CSI "A"); /* a pending wrap is on that line already */
    put(CSI);
    put_number(colAfter + 1);
    put("G");
  }
  for (int32_t k = 0; k < width; ++k) put(" ");
  put(CSI);
  put_number(colAfter + 1);
  put("G");
}

/* In line mode the console's text, on the terminal at once (`?` writes its new line first: the line it writes shows
 * while the program goes on) and on the model; else the model's alone (the caller's). */
static int vt_console(const xb_codepage *cp, const char *text, size_t len) {
  if (vt.mode != LINES || vt.ended) return 0;
  for (const char *end = text + len, *bs; text < end; text = bs + 1) {
    bs = memchr(text, '\b', (size_t)(end - text));
    if (!bs) bs = end;
    if (bs > text) {
      size_t n = (size_t)(bs - text);
      int32_t row, col;
      line_text(cp, text, n);
      xb_screen_console(cp, text, n);
      xb_screen_cursor(&row, &col);
      vt.wrapPending = col == 0 && text[n - 1] != '\r' && text[n - 1] != '\n'; /* the last column was written */
    }
    if (bs < end) line_backspace(cp);
  }
  flush_out();
  return 1;
}

/* The standard output's and error's text (the error's when it is the terminal too): in line mode as the console's
 * goes to the terminal, but not on the model (as the Stream driver's); while the driver has the whole terminal, on the
 * screen at the cursor, as the console writes, so that the terminal and the model stay one, shown even while updates
 * are held (Clipper's go straight to the screen). */
static int vt_stream(const xb_codepage *cp, int err, const char *text, size_t len) {
  if (vt.ended || vt.suspended || (err && !xb_platform_tty_stderr())) return 0;
  if (vt.mode == LINES) {
    line_text(cp, text, len);
    if (err) { /* after the standard output's text, as both go to the terminal */
      fflush(stdout);
      fwrite(vt.out.p, 1, vt.out.len, stderr);
      fflush(stderr);
      vt.out.len = 0;
    } else {
      flush_out();
    }
    vt.wrapPending = 0;
    return 1;
  }
  xb_screen_console(cp, text, len);
  show_locked(1);
  return 1;
}

static void before_input(void *p) {
  (void)p;
  xb_output_lock();
  if (vt.input != XB_TTY_RAW) { /* before the prompt shows, so no key typed after it is the line discipline's */
    vt.input = XB_TTY_RAW;
    set_modes();
  }
  fflush(stdout); /* a prompt the console wrote shows before the keys are read */
  events_locked();
  xb_output_unlock();
}

static void after_input(void *p) {
  (void)p;
  xb_output_lock();
  events_locked();
  xb_output_unlock();
}

static int64_t vt_input(void *buf, size_t n, int64_t ns) {
  xb_blocking_run(before_input, NULL);
  int64_t got = xb_platform_input_read(buf, n, ns);
  if (got == 0) xb_blocking_run(after_input, NULL);
  return got;
}

static int vt_erase(void) { return vt.erase; }

/* The terminal taken at the start: its size, and its input's keys as typed from then on (a key typed before the
 * program reads one is not the line discipline's), Ctrl+C still the system's until the program reads a key. */
static int vt_open(void) {
  if (!xb_platform_tty_open()) return 0;
  int32_t rows, cols;
  if (xb_platform_tty_size(&rows, &cols)) xb_screen_set_size(rows, cols);
  vt.mode = LINES;
  vt.input = XB_TTY_KEYS;
  vt.erase = xb_platform_tty_erase();
  vt.attr = vt.shape = vt.cursorOn = -1;
  set_modes();
  return 1;
}

/* A terminal cannot be given another size by the program: only the one it has is had. */
static int vt_set_size(int32_t rows, int32_t cols) {
  int32_t r, c;
  xb_screen_size(&r, &c);
  return rows == r && cols == c;
}

static void vt_suspend(int suspended) {
  if (vt.ended) return;
  if (suspended) {
    show_locked(0);
    if (vt.mode == FULL) {
      xb_screen_frame f;
      xb_screen_read(&f, NULL, 0);
      draw_cursor(&f);
      put(FULL_LEAVE);
    }
    flush_out();
    xb_platform_tty_mode(XB_TTY_FOUND, NULL, NULL, kEnd[0][vt.titled]);
    vt.suspended = 1;
    return;
  }
  vt.suspended = 0;
  if (vt.mode == FULL) put(FULL_ENTER);
  if (vt.rows) forget_rows(0, vt.rows - 1); /* what the command wrote is not known: a row the program writes is drawn */
  vt.attr = vt.shape = vt.cursorOn = -1;
  set_modes();
  flush_out();
  show_locked(0);
}

static void vt_title(const char *title) {
  if (vt.ended) return;
  if (!vt.titled) put(TITLE_PUSH);
  vt.titled = 1;
  put("\x1b]2;");
  put(title);
  put("\x07");
  set_modes();
  flush_out();
}

static void end(void *p) {
  (void)p;
  xb_output_lock();
  if (vt.mode == FULL) {
    show_locked(1);
    xb_screen_frame f;
    xb_screen_read(&f, NULL, 0);
    int32_t row = f.row < 0 ? 0 : f.row >= f.rows ? f.rows - 1 : f.row;
    put(CSI "0m");
    move_to(row, f.col <= 0 ? 0 : f.col < f.cols ? f.col : f.cols - 1);
    if (f.col > 0) put("\r\n"); /* the shell's prompt on a line of its own */
  }
  const char *text = kEnd[vt.mode == FULL][vt.titled];
  if (text) put(text);
  flush_out();
  vt.ended = 1; /* a thread still running shows nothing more */
  xb_platform_tty_mode(XB_TTY_FOUND, NULL, NULL, NULL);
  xb_platform_tty_close();
  xb_buffer_free(&vt.out);
  xb_output_unlock();
}

static void vt_end(void) { xb_blocking_run(end, NULL); }

const xb_term_driver xb_term_vt = {.name = "VT",
                                   .open = vt_open,
                                   .console = vt_console,
                                   .show = vt_show,
                                   .stream = vt_stream,
                                   .input = vt_input,
                                   .erase = vt_erase,
                                   .set_size = vt_set_size,
                                   .suspend = vt_suspend,
                                   .title = vt_title,
                                   .end = vt_end,
                                   .keyboard = 1,
                                   .mouse = 1};

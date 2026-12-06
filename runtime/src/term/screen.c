/* The screen model (docs/terminal.md): a grid of cells, each a character with the mark that may follow it and a color
 * attribute, and the cursor. A wide character takes two cells: its first holds it, its second continues it; a write, a
 * clear or a move that leaves either half alone blanks it. The rows are a ring in storage: a scroll of the whole
 * screen (the console's, once per line past the bottom) turns it and blanks one row instead of moving all of them. */
#include "term/screen.h"

#include "core/codepage.h"
#include "core/text.h"
#include "xbrt_int.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { WHOLE = XB_CELL_WHOLE, WIDE_FIRST = XB_CELL_WIDE_FIRST, WIDE_SECOND = XB_CELL_WIDE_SECOND };

typedef xb_screen_cell cell;

/* SetColor()'s defaults: W/N,N/W,N/N,N/N,N/W. */
#define XB_DEFAULT_COLORS {{XB_ATTR_STANDARD, 0}, {XB_ATTR_INVERSE, 0}, {0, 0}, {0, 0}, {XB_ATTR_INVERSE, 0}}

/* Sizes SetMode may ask for: a screen of more cells is refused. */
#define XB_SCREEN_MOST_CELLS ((int64_t)1 << 22)

static struct {
  uint32_t lock;
  int32_t rows, cols;
  int32_t top;               /* the row of storage that holds the screen's first row */
  cell *cells;
  int32_t row, col;          /* the cursor */
  int32_t markRow, markCol;  /* the cell of the character a mark goes on, -1: none (it was not shown) */
  char pending[4];           /* the bytes of a UTF-8 character the console's last text ended inside of */
  uint8_t pendingLen;
  cell *blanks;              /* a row of blanks in `blanksAttr`, `blanksLen` of them, that fills copy */
  size_t blanksLen;
  unsigned blanksAttr;
  xb_color colors[XB_COLOR_PAIRS]; /* SetColor()'s pairs */
  int pairs;                       /* the pairs in use: five, or as many as a string gave since */
  int selected;              /* ColorSelect()'s */
  int blink;                 /* SetBlink() */
  int32_t held;              /* DispBegin()'s depth */
  int shape;                 /* SetCursor() */
  /* What a driver that shows the screen reads (xb_screen_read): a count of the changes, the whole-screen scrolls up
   * (down: less), whether the program wrote on the screen other than through the console, and the rows of storage
   * whose cells changed since (one flag a row: a turn of the ring moves none). */
  uint32_t version;
  int64_t scrolled;
  int direct;
  uint8_t *dirty;
} screen = {.markRow = -1, .colors = XB_DEFAULT_COLORS, .pairs = XB_COLORS, .blink = 1, .shape = 1};

static const xb_color kDefaultColors[XB_COLORS] = XB_DEFAULT_COLORS;

static unsigned selected_attr(void) { return screen.colors[screen.selected].attr; }

static void lock(void) { xb_word_lock(&screen.lock); }
static void unlock(void) { xb_word_unlock(&screen.lock); }

static cell blank(unsigned attr) { return (cell){' ', 0, (uint8_t)attr, WHOLE}; }

static cell *row_cells(int32_t row) {
  int32_t stored = row + screen.top;
  if (stored >= screen.rows) stored -= screen.rows;
  return &screen.cells[(size_t)stored * (size_t)screen.cols];
}

static cell *at(int32_t row, int32_t col) { return row_cells(row) + col; }

/* Rows `from` to `to` (within the screen) changed. */
static void changed_rows(int32_t from, int32_t to) {
  if (from < 0) from = 0;
  for (int32_t r = from; r <= to && r < screen.rows; ++r) {
    int32_t stored = r + screen.top;
    screen.dirty[stored >= screen.rows ? stored - screen.rows : stored] = 1;
  }
}

/* The flags of the rows changed, for `rows` rows, all set (a new screen). */
static void all_changed(int32_t rows) {
  uint8_t *dirty = realloc(screen.dirty, (size_t)rows);
  if (!dirty) xb_gc_fatal("out of memory");
  memset(dirty, 1, (size_t)rows);
  screen.dirty = dirty;
}

/* `n` blanks from `c`, at most a row of them: copied from the row of blanks (made again for another attribute or a
 * wider screen). */
static void fill(cell *c, size_t n, unsigned attr) {
  if (n > screen.blanksLen || attr != screen.blanksAttr) {
    size_t len = n > screen.blanksLen ? n : screen.blanksLen;
    cell *row = realloc(screen.blanks, len * sizeof(cell));
    if (!row) xb_gc_fatal("out of memory");
    for (size_t k = 0; k < len; ++k) row[k] = blank(attr);
    screen.blanks = row;
    screen.blanksLen = len;
    screen.blanksAttr = attr;
  }
  memcpy(c, screen.blanks, n * sizeof(cell));
}

/* The model exists from the first operation on: Clipper's size until a driver or SetMode says another. */
static void ensure(void) {
  if (screen.cells) return;
  screen.cells = malloc((size_t)XB_SCREEN_ROWS * XB_SCREEN_COLS * sizeof(cell));
  if (!screen.cells) xb_gc_fatal("out of memory");
  screen.rows = XB_SCREEN_ROWS;
  screen.cols = XB_SCREEN_COLS;
  all_changed(screen.rows);
  for (int32_t r = 0; r < screen.rows; ++r) fill(row_cells(r), (size_t)screen.cols, XB_ATTR_STANDARD);
}

/* Under the lock: the screen changed (`direct`: other than through the console), which the driver shows when the
 * function of the language that changed it asks (xb_term_refresh). */
static void touch_locked(int direct) {
  ++screen.version;
  if (direct) screen.direct = 1;
}

/* In columns `from` to `to` of a row: a half of a wide character whose other half is gone becomes a blank. */
static void repair_span(int32_t row, int32_t from, int32_t to) {
  for (int32_t c = from; c <= to; ++c) {
    cell *x = at(row, c);
    if (x->part == WIDE_SECOND && (c == 0 || at(row, c - 1)->part != WIDE_FIRST)) *x = blank(x->attr);
    else if (x->part == WIDE_FIRST && (c + 1 == screen.cols || at(row, c + 1)->part != WIDE_SECOND))
      *x = blank(x->attr);
  }
}

/* Before columns `left` to `right` of a row change: a wide character that crosses either edge loses its outer half. */
static void cut_edges(int32_t row, int32_t left, int32_t right) {
  if (left > 0 && at(row, left - 1)->part == WIDE_FIRST) *at(row, left - 1) = blank(at(row, left - 1)->attr);
  if (right + 1 < screen.cols && at(row, right + 1)->part == WIDE_SECOND)
    *at(row, right + 1) = blank(at(row, right + 1)->attr);
}

/* Writes a character of width 1 or 2 at a position within the screen (both cells, for a wide one); a mark after it
 * goes on it. */
static void put(int32_t row, int32_t col, uint32_t ch, int width, unsigned attr) {
  int32_t last = col + width - 1;
  changed_rows(row, row);
  cut_edges(row, col, last);
  *at(row, col) = (cell){ch, 0, (uint8_t)attr, width == 2 ? WIDE_FIRST : WHOLE};
  if (width == 2) *at(row, last) = (cell){0, 0, (uint8_t)attr, WIDE_SECOND};
  screen.markRow = row;
  screen.markCol = col;
}

/* Where a mark at the start of a text goes: on the character before the cursor, when that one is on the screen. */
static void mark_before_cursor(void) {
  screen.markRow = -1;
  if (screen.row < 0 || screen.row >= screen.rows || screen.col <= 0 || screen.col > screen.cols) return;
  int32_t c = screen.col - 1;
  if (at(screen.row, c)->part == WIDE_SECOND) --c;
  screen.markRow = screen.row;
  screen.markCol = c;
}

static void add_mark(uint32_t ch) {
  if (screen.markRow < 0) return;
  cell *x = at(screen.markRow, screen.markCol);
  if (!x->mark) x->mark = ch; /* one mark a character: later ones go */
  changed_rows(screen.markRow, screen.markRow);
}

static void scroll_locked(int32_t top, int32_t left, int32_t bottom, int32_t right, int32_t rows, int32_t cols,
                          unsigned attr) {
  if (top < 0) top = 0;
  if (left < 0) left = 0;
  if (bottom >= screen.rows) bottom = screen.rows - 1;
  if (right >= screen.cols) right = screen.cols - 1;
  if (top > bottom || left > right) return;
  int32_t height = bottom - top + 1;
  size_t width = (size_t)(right - left + 1);
  int whole = top == 0 && bottom == screen.rows - 1 && cols == 0 && left == 0 && right == screen.cols - 1 &&
              rows < height && rows > -height && rows != 0;
  if (!whole) changed_rows(top, bottom); /* a turn of the ring changes only the rows that come in blank */
  if (rows == 0 && cols == 0) {
    for (int32_t r = top; r <= bottom; ++r) {
      cut_edges(r, left, right);
      fill(at(r, left), width, attr);
    }
    return;
  }
  if (cols == 0 && left == 0 && right == screen.cols - 1) { /* whole rows move: no wide character is cut */
    if (rows >= height || rows <= -height) {
      for (int32_t r = top; r <= bottom; ++r) fill(row_cells(r), width, attr);
    } else if (top == 0 && bottom == screen.rows - 1) { /* the whole screen: the ring turns */
      int32_t n = rows > 0 ? rows : -rows;
      int32_t from = rows > 0 ? 0 : screen.rows - n; /* the rows that come back blank at the other end */
      for (int32_t r = from; r < from + n; ++r) fill(row_cells(r), width, attr);
      changed_rows(from, from + n - 1);
      screen.top = (int32_t)(((int64_t)screen.top + rows + screen.rows) % screen.rows);
      screen.scrolled += rows;
    } else if (rows > 0) {
      for (int32_t r = top; r <= bottom - rows; ++r) memcpy(row_cells(r), row_cells(r + rows), width * sizeof(cell));
      for (int32_t r = bottom - rows + 1; r <= bottom; ++r) fill(row_cells(r), width, attr);
    } else {
      for (int32_t r = bottom; r >= top - rows; --r) memcpy(row_cells(r), row_cells(r + rows), width * sizeof(cell));
      for (int32_t r = top; r < top - rows; ++r) fill(row_cells(r), width, attr);
    }
    return;
  }
  cell *old = malloc(width * (size_t)height * sizeof(cell));
  if (!old) xb_gc_fatal("out of memory");
  for (int32_t r = 0; r < height; ++r) {
    cell *src = old + (size_t)r * width;
    memcpy(src, at(top + r, left), width * sizeof(cell));
    if (src[0].part == WIDE_SECOND) src[0] = blank(src[0].attr); /* halves whose other half is outside */
    if (src[width - 1].part == WIDE_FIRST) src[width - 1] = blank(src[width - 1].attr);
  }
  for (int32_t r = top; r <= bottom; ++r) {
    cut_edges(r, left, right);
    for (int32_t c = left; c <= right; ++c) {
      int64_t sr = (int64_t)r + rows, sc = (int64_t)c + cols;
      *at(r, c) = sr >= top && sr <= bottom && sc >= left && sc <= right
                      ? old[(size_t)(sr - top) * width + (size_t)(sc - left)]
                      : blank(attr);
    }
    repair_span(r, left, right);
  }
  free(old);
}

/* Past the bottom row the screen scrolls up one: the ring turns, its first row becoming the blank last one. */
static void new_line(void) {
  screen.col = 0;
  if (++screen.row < screen.rows) return;
  screen.row = screen.rows - 1;
  fill(row_cells(0), (size_t)screen.cols, selected_attr());
  changed_rows(0, 0);
  if (++screen.top == screen.rows) screen.top = 0;
  ++screen.scrolled;
}

/* A byte that is a character of width 1 in every codepage, which no console rule changes: printable ASCII. */
static int plain_byte(unsigned char b) { return b >= 0x20 && b < 0x7F; }

static void console_char(uint32_t ch) {
  if (ch == '\r') {
    screen.col = 0;
  } else if (ch == '\n') {
    new_line();
  } else if (ch == '\b') { /* a character back (at a line's start: the last of the line before), blanking it */
    if (screen.col > 0) {
      --screen.col;
    } else if (screen.row > 0) {
      --screen.row;
      screen.col = screen.cols - 1;
    } else {
      return;
    }
    if (screen.col > 0 && at(screen.row, screen.col)->part == WIDE_SECOND) --screen.col; /* a wide one: both columns */
    put(screen.row, screen.col, ' ', 1, selected_attr());
    screen.markRow = -1; /* a mark after it goes on no blank */
  } else if (ch != 7) {
    int width = xb_cp_width(ch);
    if (!width) {
      add_mark(ch);
      return;
    }
    if (width > screen.cols) { /* wider than the screen: not shown */
      screen.markRow = -1;
      return;
    }
    if (screen.col + width > screen.cols) new_line();
    put(screen.row, screen.col, ch, width, selected_attr());
    screen.col += width;
    if (screen.col >= screen.cols) new_line();
  }
}

/* The bytes the console's last text ended inside of shown, in CP437 (no text finished them: another output came,
 * or the program ends). */
static void show_pending_locked(void) {
  if (!screen.pendingLen) return;
  const xb_codepage *cp437 = xb_codepage_cp437();
  for (uint8_t k = 0; k < screen.pendingLen; ++k) console_char(cp437->chars[(unsigned char)screen.pending[k]]);
  screen.pendingLen = 0;
}

const xb_codepage *xb_screen_console_codepage(const xb_codepage *cp, const char *text, size_t len) {
  if (cp->chars) return cp;
  char pending[sizeof screen.pending];
  lock();
  size_t pendingLen = screen.pendingLen;
  memcpy(pending, screen.pending, pendingLen);
  unlock();
  if (!pendingLen) return xb_codepage_shown(cp, text, xb_cp_utf8_whole(text, len));
  char *joined = malloc(pendingLen + len);
  if (!joined) xb_gc_fatal("out of memory");
  memcpy(joined, pending, pendingLen);
  memcpy(joined + pendingLen, text, len);
  const xb_codepage *shown = xb_codepage_shown(cp, joined, xb_cp_utf8_whole(joined, pendingLen + len));
  free(joined);
  return shown;
}

void xb_screen_console_end(void) {
  lock();
  show_pending_locked();
  unlock();
}

void xb_screen_console(const xb_codepage *cp, const char *text, size_t len) {
  lock();
  ensure();
  if (screen.row < 0) screen.row = 0;
  if (screen.row >= screen.rows) screen.row = screen.rows - 1;
  if (screen.col < 0) screen.col = 0;
  if (screen.col >= screen.cols) screen.col = screen.cols - 1;
  mark_before_cursor();
  int utf8 = !cp->chars;
  char *joined = NULL;
  if (screen.pendingLen) { /* the character the last text ended inside of comes first (in CP437 when this text is) */
    joined = malloc(screen.pendingLen + len);
    if (!joined) xb_gc_fatal("out of memory");
    memcpy(joined, screen.pending, screen.pendingLen);
    memcpy(joined + screen.pendingLen, text, len);
    len += screen.pendingLen;
    text = joined;
  }
  size_t whole = utf8 ? xb_cp_utf8_whole(text, len) : len;
  memcpy(screen.pending, text + whole, len - whole);
  screen.pendingLen = (uint8_t)(len - whole);
  for (size_t at_byte = 0, n = 0; at_byte < whole; at_byte += n) {
    if (!plain_byte((unsigned char)text[at_byte])) {
      console_char(xb_cp_decode(cp, text, whole, at_byte, &n));
      continue;
    }
    /* A run of plain bytes on the cursor's row, up to its end: each in its cell. */
    cell *line = row_cells(screen.row);
    int32_t col = screen.col;
    uint8_t attr = (uint8_t)selected_attr();
    changed_rows(screen.row, screen.row);
    size_t k = at_byte;
    for (; k < whole && col < screen.cols && plain_byte((unsigned char)text[k]); ++k, ++col) {
      if (line[col].part != WHOLE) cut_edges(screen.row, col, col);
      line[col] = (cell){(unsigned char)text[k], 0, attr, WHOLE};
    }
    n = k - at_byte;
    screen.markRow = screen.row;
    screen.markCol = col - 1;
    screen.col = col;
    if (col >= screen.cols) new_line();
  }
  free(joined);
  touch_locked(0);
  unlock();
}

void xb_screen_say(const xb_codepage *cp, const char *text, size_t len, unsigned attr) {
  cp = xb_codepage_shown(cp, text, len);
  lock();
  ensure();
  show_pending_locked();
  mark_before_cursor();
  int shown = screen.row >= 0 && screen.row < screen.rows;
  for (size_t at_byte = 0, n = 0; at_byte < len; at_byte += n) {
    uint32_t ch = xb_cp_decode(cp, text, len, at_byte, &n);
    int width = xb_cp_width(ch);
    if (!width) {
      add_mark(ch);
      continue;
    }
    int64_t next = (int64_t)screen.col + width;
    if (shown && screen.col >= 0 && next <= screen.cols) put(screen.row, screen.col, ch, width, attr);
    else screen.markRow = -1;
    screen.col = next < INT32_MAX ? (int32_t)next : INT32_MAX; /* past the edge too, as Clipper's Col() counts */
  }
  touch_locked(1);
  unlock();
}

size_t xb_screen_colors(const char *spec, size_t len, char *was) {
  xb_color read[XB_COLOR_PAIRS];
  int given[XB_COLOR_PAIRS] = {0}, last = 0;
  for (size_t at_byte = 0, k = 0; spec && len && k < XB_COLOR_PAIRS && at_byte <= len; ++k) {
    const char *comma = memchr(spec + at_byte, ',', len - at_byte);
    size_t end = comma ? (size_t)(comma - spec) : len;
    given[k] = xb_color_read(spec + at_byte, end - at_byte, &read[k]);
    if (given[k]) last = (int)k + 1;
    at_byte = end + 1;
  }
  size_t n = 0;
  lock();
  for (int k = 0; k < screen.pairs; ++k) {
    if (k) was[n++] = ',';
    n += xb_color_write(&screen.colors[k], was + n);
  }
  if (spec) {
    if (!len) memcpy(screen.colors, kDefaultColors, sizeof kDefaultColors);
    for (int k = 0; k < XB_COLOR_PAIRS; ++k)
      if (given[k]) screen.colors[k] = read[k];
    if (last > screen.pairs) screen.pairs = last;
    if (given[XB_COLOR_ENHANCED] && !given[XB_COLOR_UNSELECTED])
      screen.colors[XB_COLOR_UNSELECTED] = screen.colors[XB_COLOR_ENHANCED];
    screen.selected = XB_COLOR_STANDARD;
  }
  unlock();
  return n;
}

int xb_screen_colors_default(void) {
  lock();
  int same = memcmp(screen.colors, kDefaultColors, sizeof kDefaultColors) == 0;
  unlock();
  return same;
}

unsigned xb_screen_color(void) {
  lock();
  unsigned attr = selected_attr();
  unlock();
  return attr;
}

unsigned xb_screen_color_of(const char *spec, size_t len) {
  const char *comma = memchr(spec, ',', len);
  xb_color pair;
  int given = xb_color_read(spec, comma ? (size_t)(comma - spec) : len, &pair);
  lock();
  const xb_color *none = len ? &screen.colors[XB_COLOR_STANDARD] : &kDefaultColors[XB_COLOR_STANDARD];
  unsigned attr = given ? pair.attr : none->attr;
  screen.selected = XB_COLOR_STANDARD;
  unlock();
  return attr;
}

void xb_screen_select_color(int64_t n) {
  if (n < 0 || n >= XB_COLOR_PAIRS) return;
  lock();
  screen.selected = (int)n;
  unlock();
}

int xb_screen_blink(int on) {
  lock();
  int was = screen.blink;
  int changes = on >= 0 && on != was;
  if (changes) screen.blink = on;
  if (changes) touch_locked(0);
  unlock();
  return was;
}

void xb_screen_cursor(int32_t *row, int32_t *col) {
  lock();
  *row = screen.row;
  *col = screen.col;
  unlock();
}

void xb_screen_set_cursor(int32_t row, int32_t col) {
  lock();
  show_pending_locked();
  screen.row = row;
  screen.col = col;
  touch_locked(1);
  unlock();
}

void xb_screen_size(int32_t *rows, int32_t *cols) {
  lock();
  ensure();
  *rows = screen.rows;
  *cols = screen.cols;
  unlock();
}

int xb_screen_set_size(int32_t rows, int32_t cols) {
  if (rows < 1 || cols < 1 || (int64_t)rows * cols > XB_SCREEN_MOST_CELLS) return 0;
  cell *cells = malloc((size_t)rows * (size_t)cols * sizeof(cell));
  if (!cells) return 0;
  lock();
  ensure();
  show_pending_locked();
  for (int32_t r = 0; r < rows; ++r)
    for (int32_t c = 0; c < cols; ++c)
      cells[(size_t)r * (size_t)cols + (size_t)c] = r < screen.rows && c < screen.cols ? *at(r, c)
                                                                                      : blank(XB_ATTR_STANDARD);
  free(screen.cells);
  screen.cells = cells;
  screen.rows = rows;
  screen.cols = cols;
  screen.top = 0;
  all_changed(rows);
  for (int32_t r = 0; r < rows; ++r) repair_span(r, cols - 1, cols - 1);
  if (screen.row >= rows) screen.row = rows - 1;
  if (screen.col >= cols) screen.col = cols - 1;
  touch_locked(0);
  unlock();
  return 1;
}

void xb_screen_scroll(int32_t top, int32_t left, int32_t bottom, int32_t right, int32_t rows, int32_t cols,
                      unsigned attr) {
  lock();
  ensure();
  show_pending_locked();
  scroll_locked(top, left, bottom, right, rows, cols, attr);
  touch_locked(1);
  unlock();
}

/* A rectangle's corners sorted: top above bottom, left before right. */
static void sort_corners(int32_t *top, int32_t *left, int32_t *bottom, int32_t *right) {
  if (*top > *bottom) {
    int32_t t = *top;
    *top = *bottom;
    *bottom = t;
  }
  if (*left > *right) {
    int32_t t = *left;
    *left = *right;
    *right = t;
  }
}

void xb_screen_box(int32_t top, int32_t left, int32_t bottom, int32_t right, const uint32_t frame[9], unsigned attr) {
  sort_corners(&top, &left, &bottom, &right);
  lock();
  ensure();
  show_pending_locked();
  for (int32_t r = top > 0 ? top : 0; r <= bottom && r < screen.rows; ++r) {
    for (int32_t c = left > 0 ? left : 0; c <= right && c < screen.cols; ++c) {
      uint32_t ch;
      if (top == bottom) ch = frame[1];
      else if (left == right) ch = frame[3];
      else if (r == top) ch = c == left ? frame[0] : c == right ? frame[2] : frame[1];
      else if (r == bottom) ch = c == left ? frame[6] : c == right ? frame[4] : frame[5];
      else if (c == left) ch = frame[7];
      else if (c == right) ch = frame[3];
      else if (frame[8]) ch = frame[8];
      else continue;
      put(r, c, xb_cp_width(ch) == 1 ? ch : ' ', 1, attr);
    }
  }
  touch_locked(1);
  unlock();
}

/* The rectangle's corners sorted and brought within the screen. */
static void within(int32_t *top, int32_t *left, int32_t *bottom, int32_t *right) {
  sort_corners(top, left, bottom, right);
  int32_t *v[4] = {top, left, bottom, right};
  for (int k = 0; k < 4; ++k) {
    int32_t most = (k % 2 ? screen.cols : screen.rows) - 1;
    if (*v[k] < 0) *v[k] = 0;
    if (*v[k] > most) *v[k] = most;
  }
}

/* A saved screen's characters are in the codepage when it takes one byte a character, else in CP437. */
static const xb_codepage *saved_codepage(const xb_codepage *cp) { return cp->chars ? cp : xb_codepage_cp437(); }

/* The records of a saved screen (term/screen.h): their data bytes, each saved in a cell's character byte with a 0 in
 * its attribute byte, so that a program changing the attribute bytes (a shadow) leaves them whole: the mark, then
 * the records, then their count and the xb_hash_bytes of the records and the count. */
static const char kSavedMark[2] = {'X', 'S'};
enum { SAVED_RECORD = 14, SAVED_TRAILER = 8 };

static void put_saved(xb_buffer *out, const unsigned char *data, size_t n) {
  for (size_t k = 0; k < n; ++k) {
    char pair[2] = {(char)data[k], 0};
    xb_buffer_put(out, pair, 2);
  }
}

void xb_screen_save(int32_t top, int32_t left, int32_t bottom, int32_t right, const xb_codepage *cp,
                    xb_buffer *out) {
  const xb_codepage *table = saved_codepage(cp);
  xb_buffer records = {0};
  uint32_t count = 0, k = 0;
  lock();
  ensure();
  within(&top, &left, &bottom, &right);
  size_t cells = (size_t)(right - left + 1) * (size_t)(bottom - top + 1);
  unsigned char *pairs = malloc(2 * cells);
  if (!pairs) xb_gc_fatal("out of memory");
  for (int32_t r = top; r <= bottom; ++r) {
    const cell *line = row_cells(r);
    for (int32_t c = left; c <= right; ++c, ++k) {
      const cell *x = &line[c];
      char bytes[4];
      /* ASCII is its own byte in every codepage of one byte a character and in CP437 */
      int one = x->part == WHOLE;
      if (one && x->ch < 0x80) bytes[0] = (char)x->ch;
      else if (one) one = xb_cp_encode(table, x->ch, bytes) == 1;
      unsigned char *pair = pairs + 2 * (size_t)k;
      pair[0] = one ? (unsigned char)bytes[0] : '?';
      pair[1] = x->attr;
      if (one && !x->mark) continue;
      unsigned char record[SAVED_RECORD];
      xb_put_le32(record, k);
      record[4] = pair[0];
      xb_put_le32(record + 5, x->ch);
      xb_put_le32(record + 9, x->mark);
      record[13] = x->part;
      xb_buffer_put(&records, (const char *)record, sizeof record);
      ++count;
    }
  }
  unlock();
  xb_buffer_put(out, (const char *)pairs, 2 * cells);
  free(pairs);
  if (count) {
    unsigned char trailer[SAVED_TRAILER];
    xb_put_le32(trailer, count);
    xb_buffer_put(&records, (const char *)trailer, 4);
    xb_put_le32(trailer + 4, xb_hash_bytes(records.p, records.len));
    put_saved(out, (const unsigned char *)kSavedMark, sizeof kSavedMark);
    put_saved(out, (const unsigned char *)records.p, records.len);
    put_saved(out, trailer + 4, 4);
  }
  xb_buffer_free(&records);
}

/* A record's cell as it could have been saved: a code point of the width its part says, a mark of no width. */
static int saved_cell_valid(uint32_t ch, uint32_t mark, unsigned part) {
  int valid = ch <= 0x10FFFF && (ch < 0xD800 || ch > 0xDFFF);
  if (part == WIDE_SECOND) return ch == 0 && !mark;
  if (!valid || xb_cp_width(ch) != (part == WIDE_FIRST ? 2 : 1)) return 0;
  return !mark || (mark <= 0x10FFFF && xb_cp_width(mark) == 0);
}

/* The records after a saved screen's `cells` (their data bytes gathered into `data`), when they are whole: their
 * count, or 0. */
static size_t saved_records(const unsigned char *bytes, size_t len, size_t cells, xb_buffer *data) {
  size_t extra = len - 2 * cells;
  if (len <= 2 * cells || extra % 2) return 0;
  for (size_t k = 0; k < extra / 2; ++k) xb_buffer_put(data, (const char *)&bytes[2 * cells + 2 * k], 1);
  const unsigned char *d = (const unsigned char *)data->p;
  size_t n = data->len;
  if (n < sizeof kSavedMark + SAVED_TRAILER || memcmp(d, kSavedMark, sizeof kSavedMark)) return 0;
  size_t count = (n - sizeof kSavedMark - SAVED_TRAILER) / SAVED_RECORD;
  if (sizeof kSavedMark + count * SAVED_RECORD + SAVED_TRAILER != n) return 0;
  const unsigned char *trailer = d + n - SAVED_TRAILER;
  if (xb_get_le32(trailer) != count) return 0;
  if (xb_get_le32(trailer + 4) != xb_hash_bytes((const char *)d + sizeof kSavedMark, n - sizeof kSavedMark - 4))
    return 0;
  return count;
}

void xb_screen_restore(int32_t top, int32_t left, int32_t bottom, int32_t right, const xb_codepage *cp,
                       const char *text, size_t len) {
  const xb_codepage *table = saved_codepage(cp);
  const unsigned char *bytes = (const unsigned char *)text;
  xb_buffer data = {0};
  lock();
  ensure();
  show_pending_locked();
  within(&top, &left, &bottom, &right);
  int32_t width = right - left + 1;
  size_t cells = (size_t)width * (size_t)(bottom - top + 1);
  changed_rows(top, bottom);
  for (int32_t r = top; r <= bottom; ++r) cut_edges(r, left, right);
  for (size_t k = 0; k < cells; ++k) { /* bytes past the string's end are zeros */
    size_t n;
    char ch = 2 * k < len ? (char)bytes[2 * k] : 0;
    cell *x = at(top + (int32_t)(k / (size_t)width), left + (int32_t)(k % (size_t)width));
    *x = (cell){xb_cp_decode(table, &ch, 1, 0, &n), 0, 2 * k + 1 < len ? bytes[2 * k + 1] : 0, WHOLE};
  }
  size_t count = saved_records(bytes, len, cells, &data);
  const unsigned char *d = (const unsigned char *)data.p + sizeof kSavedMark;
  for (size_t j = 0; j < count; ++j, d += SAVED_RECORD) { /* the characters the bytes do not give */
    uint32_t k = xb_get_le32(d), ch = xb_get_le32(d + 5), mark = xb_get_le32(d + 9);
    if (k >= cells || bytes[2 * (size_t)k] != d[4] || d[13] > WIDE_SECOND || !saved_cell_valid(ch, mark, d[13]))
      continue; /* a cell whose character byte the program changed keeps that one */
    cell *x = at(top + (int32_t)(k / (uint32_t)width), left + (int32_t)(k % (uint32_t)width));
    x->ch = ch;
    x->mark = mark;
    x->part = d[13];
  }
  for (int32_t r = top; r <= bottom; ++r) repair_span(r, left > 0 ? left - 1 : 0, right);
  touch_locked(1);
  unlock();
  xb_buffer_free(&data);
}

int32_t xb_screen_hold(int32_t by) {
  lock();
  int64_t held = (int64_t)screen.held + by;
  screen.held = held < 0 ? 0 : held > INT32_MAX ? INT32_MAX : (int32_t)held;
  int32_t now = screen.held;
  unlock();
  return now;
}

int xb_screen_cursor_shape(int shape) {
  lock();
  int was = screen.shape;
  int changes = shape >= 0 && shape != was;
  if (changes) {
    screen.shape = shape;
    touch_locked(0);
  }
  unlock();
  return was;
}

void xb_screen_read(xb_screen_frame *f, xb_screen_view *v, int whole) {
  lock();
  ensure();
  f->rows = screen.rows;
  f->cols = screen.cols;
  f->row = screen.row;
  f->col = screen.col;
  f->shape = screen.shape;
  f->blink = screen.blink;
  f->direct = screen.direct;
  f->held = screen.held;
  f->version = screen.version;
  f->scrolled = screen.scrolled;
  if (v) {
    size_t n = (size_t)screen.rows * (size_t)screen.cols;
    if (n > v->cap) {
      xb_screen_cell *grown = realloc(v->cells, n * sizeof(xb_screen_cell));
      if (!grown) xb_gc_fatal("out of memory");
      v->cells = grown;
      v->cap = n;
    }
    if ((size_t)screen.rows > v->rowsCap) {
      uint8_t *grown = realloc(v->changed, (size_t)screen.rows);
      if (!grown) xb_gc_fatal("out of memory");
      v->changed = grown;
      v->rowsCap = (size_t)screen.rows;
    }
    for (int32_t r = 0; r < screen.rows; ++r) {
      int32_t stored = r + screen.top;
      if (stored >= screen.rows) stored -= screen.rows;
      v->changed[r] = (uint8_t)(whole || screen.dirty[stored]);
      if (v->changed[r])
        memcpy(v->cells + (size_t)r * (size_t)screen.cols, row_cells(r), (size_t)screen.cols * sizeof(xb_screen_cell));
    }
    memset(screen.dirty, 0, (size_t)screen.rows);
  }
  unlock();
}

static void put_text(xb_buffer *out, const char *text) { xb_buffer_put(out, text, strlen(text)); }

/* A character as the dump shows it: a control character as its Unicode picture (U+2400 on). */
static void dump_char(xb_buffer *out, uint32_t ch) {
  if (ch < 0x20) ch += 0x2400;
  else if (ch == 0x7F) ch = 0x2421;
  char bytes[4];
  xb_buffer_put(out, bytes, xb_cp_encode(xb_codepage_utf8(), ch, bytes));
}

/* A row's number, right-aligned in `digits` columns, and the bar after it. */
static void dump_row_number(xb_buffer *out, int digits, int32_t row) {
  char text[16];
  int n = snprintf(text, sizeof text, "%d", (int)row);
  for (; n < digits; ++n) put_text(out, " ");
  put_text(out, text);
  put_text(out, "|");
}

void xb_screen_dump(xb_buffer *out) {
  lock();
  ensure();
  char text[96];
  snprintf(text, sizeof text, "screen %d x %d, cursor %d, %d\n", (int)screen.rows, (int)screen.cols,
           (int)screen.row, (int)screen.col);
  put_text(out, text);
  int digits = 2;
  for (int32_t n = screen.rows - 1; n >= 100; n /= 10) ++digits;
  for (int32_t r = 0; r < screen.rows; ++r) {
    int32_t end = screen.cols;
    while (end > 0 && at(r, end - 1)->ch == ' ' && !at(r, end - 1)->mark) --end;
    dump_row_number(out, digits, r);
    for (int32_t c = 0; c < end; ++c) {
      const cell *x = at(r, c);
      if (x->part == WIDE_SECOND) continue;
      dump_char(out, x->ch);
      if (x->mark) dump_char(out, x->mark);
    }
    put_text(out, "\n");
  }
  int header = 0;
  for (int32_t r = 0; r < screen.rows; ++r) {
    int plain = 1;
    for (int32_t c = 0; c < screen.cols && plain; ++c) plain = at(r, c)->attr == XB_ATTR_STANDARD;
    if (plain) continue;
    if (!header) put_text(out, "colors\n");
    header = 1;
    dump_row_number(out, digits, r);
    for (int32_t c = 0; c < screen.cols;) {
      int32_t run = c;
      while (run < screen.cols && at(r, run)->attr == at(r, c)->attr) ++run;
      snprintf(text, sizeof text, "%s%02X*%d", c ? " " : "", (unsigned)at(r, c)->attr, (int)(run - c));
      put_text(out, text);
      c = run;
    }
    put_text(out, "\n");
  }
  unlock();
}

/* The line output (term/lines.h, docs/terminal.md#the-line-output). */
#include "term/lines.h"

#include "term/screen.h"

#include "core/codepage.h"
#include "core/sync.h"
#include "core/text.h"
#include "xbrt_int.h"

#include <stdio.h>
#include <string.h>

#define CSI "\x1b["

static struct {
  /* The terminal's cursor stays on the last column written, where the model's went on to the next line's start: a
   * Chr(8) right after goes back on the line written, not on the one before. */
  int wrapPending;
  xb_buffer out;
  /* The bytes of a UTF-8 character the console's last text ended inside of, which the next text finishes (or shows in
   * CP437 with it), as the screen keeps them (term/screen.c). */
  char pending[4];
  size_t pendingLen;
} lines;

static void put(const char *text) { xb_buffer_put(&lines.out, text, strlen(text)); }

static void put_number(int64_t n) {
  char text[24];
  int len = snprintf(text, sizeof text, "%lld", (long long)n);
  if (len > 0) xb_buffer_put(&lines.out, text, (size_t)len);
}

static void flush_to(FILE *f) {
  if (lines.out.len) fwrite(lines.out.p, 1, lines.out.len, f);
  lines.out.len = 0;
  fflush(f);
}

/* Text for the terminal: in UTF-8, a single-byte codepage's characters converted (the control bytes as they are). */
static void text_out(const xb_codepage *cp, const char *text, size_t len) {
  if (!cp->chars) {
    xb_buffer_put(&lines.out, text, len);
    return;
  }
  for (size_t at = 0, n = 0; at < len; at += n) {
    uint32_t ch = xb_cp_decode(cp, text, len, at, &n);
    char bytes[4];
    if (ch < 0x80u) xb_buffer_put(&lines.out, text + at, 1);
    else xb_buffer_put(&lines.out, bytes, xb_cp_encode(xb_codepage_utf8(), ch, bytes));
  }
}

/* A Chr(8): the model's console takes it (a character back, blanked; at a line's start the last of the line before),
 * and the terminal blanks the same cells. */
static void backspace(const xb_codepage *cp) {
  int32_t row, col, rowAfter, colAfter, rows, cols;
  xb_screen_cursor(&row, &col);
  xb_screen_console(cp, "\b", 1);
  xb_screen_cursor(&rowAfter, &colAfter);
  xb_screen_size(&rows, &cols);
  int pending = lines.wrapPending;
  lines.wrapPending = 0;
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

/* The console's text for the terminal (text_out), after the bytes its last text ended inside of; in UTF-8, the bytes
 * of a character it ends inside of kept for the next one. */
static void console_out(const xb_codepage *cp, const char *text, size_t len) {
  char joined[sizeof lines.pending + 256];
  while (lines.pendingLen && len) { /* the pending bytes go first, with as much text as the buffer takes */
    size_t take = len < sizeof joined - lines.pendingLen ? len : sizeof joined - lines.pendingLen;
    memcpy(joined, lines.pending, lines.pendingLen);
    memcpy(joined + lines.pendingLen, text, take);
    size_t n = lines.pendingLen + take;
    lines.pendingLen = 0;
    text += take;
    len -= take;
    if (len) {
      text_out(cp, joined, n);
    } else {
      console_out(cp, joined, n);
      return;
    }
  }
  size_t whole = cp->chars ? len : xb_cp_utf8_whole(text, len);
  text_out(cp, text, whole);
  memcpy(lines.pending, text + whole, len - whole);
  lines.pendingLen = len - whole;
}

void xb_lines_console(const xb_codepage *cp, const char *text, size_t len) {
  for (const char *end = text + len, *bs; text < end; text = bs + 1) {
    bs = memchr(text, '\b', (size_t)(end - text));
    if (!bs) bs = end;
    if (bs > text) {
      size_t n = (size_t)(bs - text);
      int32_t row, col;
      console_out(cp, text, n);
      xb_screen_console(cp, text, n);
      xb_screen_cursor(&row, &col);
      lines.wrapPending = col == 0 && text[n - 1] != '\r' && text[n - 1] != '\n'; /* the last column was written */
    }
    if (bs < end) backspace(cp);
  }
  flush_to(stdout);
}

void xb_lines_stream(const xb_codepage *cp, int err, const char *text, size_t len) {
  text_out(cp, text, len);
  if (err) fflush(stdout); /* after the standard output's text, as both go to the terminal */
  flush_to(err ? stderr : stdout);
  lines.wrapPending = 0;
}

void xb_lines_end(int on) {
  xb_output_lock();
  if (on && lines.pendingLen) { /* no text finished them: in CP437, as the screen shows them */
    text_out(xb_codepage_cp437(), lines.pending, lines.pendingLen);
    lines.pendingLen = 0;
    flush_to(stdout);
  }
  xb_buffer_free(&lines.out);
  xb_output_unlock();
}

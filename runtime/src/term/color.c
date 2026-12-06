/* Clipper's color strings (docs/terminal.md#colors): reading a pair into an attribute, and writing one back. A pair
 * is read in order over one attribute, a side at a time (the foreground first): what each character does depends on
 * what came before it. */
#include "term/screen.h"

#include "xbrt_int.h"

#include <string.h>

/* The names of the eight colors, by their bits (blue 1, green 2, red 4). */
static const char *const kNames[8] = {"N", "B", "G", "BG", "R", "BR", "GR", "W"};

typedef struct reading {
  unsigned side[2];   /* the values of the foreground (0) and the background (1): the colors' bits and the 8 */
  int u[2];           /* the side was written U: a flag letters keep, which leaves its colors alone */
  int at;             /* the side the next character is for */
  int plus, star;     /* a + was given, a * was given */
} reading;

/* A side's colors (the low three bits) changed, its 8 and its U kept. */
static void set_colors(reading *r, unsigned colors) {
  r->side[r->at] = (r->side[r->at] & 8u) | (colors & 7u);
}

/* A character that is a color's: what it does (1), or 0 for any other, which counts for nothing. */
static int color_char(reading *r, char c) {
  switch (c) {
  case 'N': set_colors(r, 0); return 1;
  case 'B': set_colors(r, r->side[r->at] | 1u); return 1;
  case 'G': set_colors(r, r->side[r->at] | 2u); return 1;
  case 'R': set_colors(r, r->side[r->at] | 4u); return 1;
  case 'W': set_colors(r, 7); return 1;
  case 'U': r->u[r->at] = 1; return 1;
  case 'X': /* both sides black, their 8 too (+ and * kept), the background read next */
    r->side[0] = r->side[1] = 0;
    r->u[0] = r->u[1] = 0;
    r->at = 1;
    return 1;
  case 'I': /* black on white so far, the background read next */
    r->side[0] = 0;
    r->side[1] = 7;
    r->u[0] = r->u[1] = 0;
    r->at = 1;
    return 1;
  case '/': /* past the background, the background's value becomes the foreground's */
    if (r->at) {
      r->side[0] = r->side[1];
      r->u[0] = r->u[1];
      r->side[1] = 0;
      r->u[1] = 0;
    }
    r->at = 1;
    return 1;
  case '+': r->plus = 1; return 1;
  case '*': r->star = 1; return 1;
  default: return 0;
  }
}

int xb_color_read(const char *text, size_t len, xb_color *out) {
  reading r = {{0, 0}, {0, 0}, 0, 0, 0};
  int written = 0;
  for (size_t i = 0; i < len; ++i) {
    char c = xb_ascii_upper(text[i]);
    if (c >= '0' && c <= '9') { /* a number: the side's whole value, its colors and its 8 */
      unsigned n = 0;
      for (; i < len && text[i] >= '0' && text[i] <= '9'; ++i) n = (n * 10 + (unsigned)(text[i] - '0')) & 0xFFu;
      --i;
      r.side[r.at] = n & 15u;
      r.u[r.at] = 0;
      written = 1;
    } else {
      written |= color_char(&r, c);
    }
  }
  if (!written) return 0;
  /* A foreground's 8 brightens as + does; a background's 8 is only written back. A foreground written U on black
   * colors on a black background is blue (Clipper's underline); a background written U adds nothing. */
  unsigned fore = r.side[0] & 7u, back = r.side[1] & 7u;
  if (r.u[0] && !fore && !back) fore = 1;
  out->attr = (uint8_t)(back << 4 | (r.star ? 0x80u : 0) | fore | (r.plus || r.side[0] & 8u ? 8u : 0));
  out->flags = (uint8_t)((r.u[0] ? XB_COLOR_U_FORE : 0) | (r.u[1] ? XB_COLOR_U_BACK : 0) |
                         (r.side[1] & 8u ? XB_COLOR_BACK_8 : 0));
  return 1;
}

size_t xb_color_write(const xb_color *c, char out[XB_COLOR_TEXT]) {
  const char *fg = c->flags & XB_COLOR_U_FORE ? "U" : kNames[c->attr & 7u];
  const char *bg = c->flags & XB_COLOR_U_BACK ? "U" : kNames[(c->attr >> 4) & 7u];
  size_t n = 0;
  memcpy(out + n, fg, strlen(fg));
  n += strlen(fg);
  if (c->attr & 0x80u) out[n++] = '*'; /* Clipper's: before the + */
  if (c->attr & 8u) out[n++] = '+';
  out[n++] = '/';
  memcpy(out + n, bg, strlen(bg));
  n += strlen(bg);
  if (c->flags & XB_COLOR_BACK_8) out[n++] = '*';
  return n;
}

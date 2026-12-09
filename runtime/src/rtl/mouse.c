/* The mouse's functions (docs/terminal.md#the-mouse), over its state (term/mouse.h). MRow() and MCol() give the cell of
 * the mouse event Inkey() or NextKey() returned last, or of the report read after it; MLeftDown() and MRightDown() read
 * a terminal first, without waiting, so a loop over them (a drag) sees the mouse move. */
#include "xbrt_int.h"

#include "core/numeric.h"
#include "term/keys.h"
#include "term/mouse.h"
#include "term/screen.h"

#include <stdio.h>
#include <string.h>

/* MSaveState()'s string: this word, then the position, the bounds and the visibility. */
#define SAVED_WORD "XBMOUSE"

/* The state, the terminal read first (`poll`). */
static void state(xb_ctx *ctx, xb_mouse_state *s, int poll) {
  if (poll) xb_keys_poll(ctx);
  xb_mouse_get(s);
}

/* MRow(), MCol(): the mouse's row and column, within its bounds. */
void xbf_MROW(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_mouse_state s;
  state(ctx, &s, 0);
  xb_set_int(ret, s.row);
}

void xbf_MCOL(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_mouse_state s;
  state(ctx, &s, 0);
  xb_set_int(ret, s.col);
}

/* MLeftDown(), MRightDown(), the reference's MMiddleDown(): whether the button is down, as the device last reported
 * it. */
void xbf_MLEFTDOWN(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_mouse_state s;
  state(ctx, &s, 1);
  xb_set_logical(ret, s.leftDown);
}

void xbf_MRIGHTDOWN(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_mouse_state s;
  state(ctx, &s, 1);
  xb_set_logical(ret, s.rightDown);
}

void xbf_MMIDDLEDOWN(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_mouse_state s;
  state(ctx, &s, 1);
  xb_set_logical(ret, s.middleDown);
}

/* MPresent(): whether the driver has a mouse (the VT driver's terminal; the Dump driver's input, for tests). */
void xbf_MPRESENT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_set_logical(ret, xb_term_has_mouse());
}

/* MSetPos( nRow, nCol ): the position MRow() and MCol() give, within the bounds (a number not given: the one there
 * is); NIL. */
void xbf_MSETPOS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_mouse_state s;
  state(ctx, &s, 0);
  xb_mouse_set_pos(xb_num_arg(argc, argv, 0, s.row), xb_num_arg(argc, argv, 1, s.col));
  xb_set_nil(ret);
}

/* MSetBounds( [nTop], [nLeft], [nBottom], [nRight] ): the part of the screen the mouse is kept in (0, 0, MaxRow(),
 * MaxCol() for those not given), within the screen; a top below the bottom or a left past the right changes nothing.
 * NIL. A new size of the screen makes the bounds the whole screen again. */
void xbf_MSETBOUNDS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  int32_t rows, cols;
  xb_screen_size(&rows, &cols);
  xb_mouse_set_bounds(xb_num_arg(argc, argv, 0, 0), xb_num_arg(argc, argv, 1, 0), xb_num_arg(argc, argv, 2, rows - 1),
                      xb_num_arg(argc, argv, 3, cols - 1));
  xb_set_nil(ret);
}

/* MSetCursor( [lVisible] ): whether the mouse's pointer is shown (.F. at the start) before the call; then lVisible
 * when it is a logical. A terminal shows its own pointer: the setting is kept for the program. */
void xbf_MSETCURSOR(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  xb_set_logical(ret, xb_mouse_visible(argc && argv[0].type == XB_T_LOGICAL ? argv[0].v.l : -1));
}

/* MShow( [nShape] | [nCol, nRow, [lPixels]] ): the pointer shown; with nShape (llibg.ch's LLM_CURSOR_*, -1 to -9) that
 * shape, with nCol and nRow (in cells, unless lPixels is .T.: not used) that position. The shape before the call. */
void xbf_MSHOW(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  int64_t shape = argc == 1 ? xb_num_arg(argc, argv, 0, 0) : 0;
  if (argc >= 2 && xb_is_number(&argv[0]) && xb_is_number(&argv[1]) &&
      !(argc > 2 && argv[2].type == XB_T_LOGICAL && argv[2].v.l))
    xb_mouse_set_pos(xb_num_to_i64(&argv[1]), xb_num_to_i64(&argv[0]));
  xb_mouse_visible(1);
  xb_set_int(ret, xb_mouse_shape(shape >= -9 && shape <= -1 ? (int32_t)shape : 0));
}

/* MHide(): the pointer hidden; NIL. */
void xbf_MHIDE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_mouse_visible(0);
  xb_set_nil(ret);
}

/* MDblClk( [nMilliseconds] ): the longest time between the two presses of a double click (168 at the start, as
 * Clipper's), after a number given set it (a negative one: 0; a fraction cut). */
void xbf_MDBLCLK(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  int64_t ms = xb_num_arg(argc, argv, 0, -1);
  xb_set_int(ret, xb_mouse_dblclk(argc && xb_is_number(&argv[0]) && ms < 0 ? 0 : ms));
}

/* MSaveState(): the mouse's position, bounds and visibility, as a string MRestState() takes. */
void xbf_MSAVESTATE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_mouse_state s;
  state(ctx, &s, 0);
  char text[128];
  int n = snprintf(text, sizeof text, SAVED_WORD " %ld %ld %ld %ld %ld %ld %d", (long)s.row, (long)s.col, (long)s.top,
                   (long)s.left, (long)s.bottom, (long)s.right, s.visible);
  xb_set_str(ret, xb_str_new(text, n > 0 ? (size_t)n : 0));
}

/* The numbers of a string MSaveState() made, `n` of them after its word, each after one blank, into `v` (each held
 * within 32 bits); 0 when it is no such string. */
static int saved_numbers(const char *s, size_t len, int32_t *v, size_t n) {
  size_t at = sizeof SAVED_WORD - 1;
  if (len < at || memcmp(s, SAVED_WORD, at) != 0) return 0;
  for (size_t k = 0; k < n; ++k) {
    if (at >= len || s[at++] != ' ') return 0;
    int negative = at < len && s[at] == '-';
    at += (size_t)negative;
    size_t digits = at;
    int64_t x = 0;
    for (; at < len && s[at] >= '0' && s[at] <= '9'; ++at)
      if (x <= INT32_MAX) x = x * 10 + (s[at] - '0');
    if (at == digits) return 0;
    v[k] = xb_clamp_i32(negative ? -x : x);
  }
  return at == len;
}

/* MRestState( cState ): the state MSaveState() gave back (a string it did not make changes nothing); NIL. */
void xbf_MRESTSTATE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  xb_set_nil(ret);
  int32_t v[7];
  if (!argc || argv[0].type != XB_T_STRING || !saved_numbers(xb_str_data(argv[0].v.s), argv[0].v.s->len, v, 7) ||
      (v[6] != 0 && v[6] != 1))
    return;
  xb_mouse_state s = {v[0], v[1], v[2], v[3], v[4], v[5], v[6], 0, 0, 0};
  xb_mouse_restore(&s);
}

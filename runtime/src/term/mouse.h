/* The mouse (docs/terminal.md#the-mouse): its position and buttons as the device last reported them, the bounds that
 * keep it in a part of the screen, its visibility and shape, and the double-click time. The program's, under a word
 * lock of its own (taken under the keyboard queue's lock, never the other way round). */
#ifndef XB_TERM_MOUSE_H
#define XB_TERM_MOUSE_H

#include <stdint.h>

/* What a device's report says: the mouse moved, or a button was pressed or released. */
enum { XB_MOUSE_MOVE, XB_MOUSE_PRESS, XB_MOUSE_RELEASE };
/* The buttons a report names: Clipper's have events, the others (the middle one, the wheel) move the mouse only. */
enum { XB_MOUSE_LEFT, XB_MOUSE_MIDDLE, XB_MOUSE_RIGHT, XB_MOUSE_OTHER };

/* Clipper's default double-click time (MDblClk()), in milliseconds. */
#define XB_MOUSE_DBLCLK_MS 168

/* A device's report at `now` (the monotonic clock): the mouse at (row, col), brought within its bounds, into `*atRow`
 * and `*atCol`; the event it makes (inkey.ch's K_MOUSEMOVE to K_RDBLCLK; a second press of a button in the same cell
 * within the double-click time is a double click), 0 for none. */
int32_t xb_mouse_report(int what, int button, int32_t row, int32_t col, int64_t now, int32_t *atRow, int32_t *atCol);
/* Whether a code is a mouse event's. */
int xb_mouse_is_event(int32_t code);
/* Inkey() or NextKey() returned a mouse event that happened at (row, col): MRow() and MCol() give it until the device
 * reports another position. */
void xb_mouse_at(int32_t row, int32_t col);

typedef struct xb_mouse_state {
  int32_t row, col;
  int32_t top, left, bottom, right; /* the bounds, within the screen */
  int visible, leftDown, rightDown;
} xb_mouse_state;

void xb_mouse_get(xb_mouse_state *s);
/* The position (MSetPos()), brought within the bounds. */
void xb_mouse_set_pos(int64_t row, int64_t col);
/* The bounds (MSetBounds()), each brought within the screen; with a top below the bottom or a left past the right,
 * nothing changes. The position is brought within them. */
void xb_mouse_set_bounds(int64_t top, int64_t left, int64_t bottom, int64_t right);
/* MRestState(): the position, the visibility and the bounds of a state MSaveState() saved. */
void xb_mouse_restore(const xb_mouse_state *s);
/* After the screen changed its size: the bounds the whole screen, the position within it. */
void xb_mouse_resized(void);

/* MSetCursor(), MShow(), MHide(): the visibility before the call; then `on` (1, 0; -1: unchanged). */
int xb_mouse_visible(int on);
/* MShow()'s shape (llibg.ch's LLM_CURSOR_*: -1 the arrow at the start) before the call; then `shape` unless it is 0. */
int32_t xb_mouse_shape(int32_t shape);
/* MDblClk(): the double-click time, after `ms` (negative: unchanged) set it. */
int32_t xb_mouse_dblclk(int64_t ms);

#endif

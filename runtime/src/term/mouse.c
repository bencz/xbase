/* The mouse's state (term/mouse.h, docs/terminal.md#the-mouse). */
#include "term/mouse.h"

#include "term/screen.h"

#include "core/sync.h"
#include "platform/platform.h"

#include "inkey.ch"

/* MShow()'s shape at the start: llibg.ch's LLM_CURSOR_ARROW. */
#define SHAPE_ARROW (-1)

static struct {
  uint32_t lock;
  xb_mouse_state s;
  int bounded; /* bounds were set: else they follow the screen */
  int32_t shape, dblclk;
  /* The last press of each button that may make a double click: when, where (none after a double click). */
  int64_t pressedAt[2];
  int32_t pressedRow[2], pressedCol[2];
  int pressed[2];
} mouse = {.shape = SHAPE_ARROW, .dblclk = XB_MOUSE_DBLCLK_MS};

static void lock(void) { xb_word_lock(&mouse.lock); }
static void unlock(void) { xb_word_unlock(&mouse.lock); }

static int32_t clamp(int64_t v, int32_t low, int32_t high) { return v < low ? low : v > high ? high : (int32_t)v; }

/* Under the lock: the bounds the whole screen unless the program set them, else brought within it. */
static void bounds_locked(void) {
  int32_t rows, cols;
  xb_screen_size(&rows, &cols);
  if (!mouse.bounded) {
    mouse.s.top = mouse.s.left = 0;
    mouse.s.bottom = rows - 1;
    mouse.s.right = cols - 1;
  }
  mouse.s.bottom = clamp(mouse.s.bottom, 0, rows - 1);
  mouse.s.right = clamp(mouse.s.right, 0, cols - 1);
  mouse.s.top = clamp(mouse.s.top, 0, mouse.s.bottom);
  mouse.s.left = clamp(mouse.s.left, 0, mouse.s.right);
}

static void put_locked(int64_t row, int64_t col) {
  bounds_locked();
  mouse.s.row = clamp(row, mouse.s.top, mouse.s.bottom);
  mouse.s.col = clamp(col, mouse.s.left, mouse.s.right);
}

int xb_mouse_is_event(int32_t code) { return code >= K_MOUSEMOVE && code <= K_RDBLCLK; }

int32_t xb_mouse_report(int what, int button, int32_t row, int32_t col, int64_t now, int32_t *atRow, int32_t *atCol) {
  static const int32_t kDown[2] = {K_LBUTTONDOWN, K_RBUTTONDOWN}, kUp[2] = {K_LBUTTONUP, K_RBUTTONUP},
                       kDouble[2] = {K_LDBLCLK, K_RDBLCLK};
  lock();
  put_locked(row, col);
  *atRow = mouse.s.row;
  *atCol = mouse.s.col;
  int32_t code = 0;
  int b = button == TERM_MOUSE_LEFT ? 0 : button == TERM_MOUSE_RIGHT ? 1 : -1;
  if (what == TERM_MOUSE_MOVE) {
    code = K_MOUSEMOVE;
  } else if (button == TERM_MOUSE_MIDDLE) { /* MMiddleDown() alone: Clipper's keys have no middle button's */
    mouse.s.middleDown = what == TERM_MOUSE_PRESS;
  } else if (b >= 0) {
    int *down = b ? &mouse.s.rightDown : &mouse.s.leftDown;
    *down = what == TERM_MOUSE_PRESS;
    if (what == TERM_MOUSE_RELEASE) {
      code = kUp[b];
    } else if (mouse.pressed[b] && mouse.pressedRow[b] == mouse.s.row && mouse.pressedCol[b] == mouse.s.col &&
               now - mouse.pressedAt[b] < (int64_t)mouse.dblclk * XB_NS_PER_MS) {
      code = kDouble[b];
      mouse.pressed[b] = 0; /* a third press is a press again */
    } else {
      code = kDown[b];
      mouse.pressed[b] = 1;
      mouse.pressedAt[b] = now;
      mouse.pressedRow[b] = mouse.s.row;
      mouse.pressedCol[b] = mouse.s.col;
    }
  }
  unlock();
  return code;
}

void xb_mouse_at(int32_t row, int32_t col) {
  lock();
  put_locked(row, col);
  unlock();
}

void xb_mouse_get(xb_mouse_state *s) {
  lock();
  bounds_locked();
  *s = mouse.s;
  unlock();
}

void xb_mouse_set_pos(int64_t row, int64_t col) {
  lock();
  put_locked(row, col);
  unlock();
}

void xb_mouse_set_bounds(int64_t top, int64_t left, int64_t bottom, int64_t right) {
  if (top > bottom || left > right) return;
  int32_t rows, cols;
  xb_screen_size(&rows, &cols);
  lock();
  mouse.bounded = 1;
  mouse.s.top = clamp(top, 0, rows - 1);
  mouse.s.left = clamp(left, 0, cols - 1);
  mouse.s.bottom = clamp(bottom, 0, rows - 1);
  mouse.s.right = clamp(right, 0, cols - 1);
  put_locked(mouse.s.row, mouse.s.col);
  unlock();
}

void xb_mouse_restore(const xb_mouse_state *s) {
  lock();
  mouse.bounded = 1;
  mouse.s.top = s->top;
  mouse.s.left = s->left;
  mouse.s.bottom = s->bottom;
  mouse.s.right = s->right;
  mouse.s.visible = s->visible;
  put_locked(s->row, s->col);
  unlock();
}

void xb_mouse_resized(void) {
  lock();
  mouse.bounded = 0;
  put_locked(mouse.s.row, mouse.s.col);
  unlock();
}

int xb_mouse_visible(int on) {
  lock();
  int was = mouse.s.visible;
  if (on >= 0) mouse.s.visible = on;
  unlock();
  return was;
}

int32_t xb_mouse_shape(int32_t shape) {
  lock();
  int32_t was = mouse.shape;
  if (shape) mouse.shape = shape;
  unlock();
  return was;
}

int32_t xb_mouse_dblclk(int64_t ms) {
  lock();
  if (ms >= 0) mouse.dblclk = clamp(ms, 0, INT32_MAX);
  int32_t now = mouse.dblclk;
  unlock();
  return now;
}

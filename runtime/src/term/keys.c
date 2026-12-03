/* The keyboard's queue (term/keys.h, docs/terminal.md#keys-and-events). One for the program, under a word lock of its
 * own, never held across I/O: one thread at a time reads the device (`reading`), for a slice of time at most, while
 * the others wait on `stamp`, which changes with every key put in the queue (a KEYBOARD's too, so a wait for keys
 * sees another thread's KEYBOARD at once). */
#include "term/keys.h"

#include "term/decode.h"
#include "term/mouse.h"
#include "term/screen.h"

#include "xbrt_int.h"

#include "core/codepage.h"
#include "core/error.h"
#include "core/sync.h"
#include "platform/atomic.h"
#include "rtl/flows.h"

#include "inkey.ch"

#include <stdlib.h>
#include <string.h>

/* SET TYPEAHEAD's sizes: the default and the least but 0, and the most. */
#define TYPEAHEAD_LEAST 50
#define TYPEAHEAD_MOST 4096
/* How long one read of the device waits at most: a reader looks at the clock, the queue and a QUIT this often. */
#define READ_SLICE_NS (50 * XB_NS_PER_MS)

/* A device's event: its code, where the mouse was for a mouse event, and where it came from (XB_KEY_*). */
typedef struct event {
  int32_t code, row, col, kind;
} event;

static struct {
  uint32_t lock, stamp;
  int32_t *text; /* KEYBOARD's keys, from `textAt` to `textLen` */
  size_t textLen, textAt, textCap;
  event *ring; /* the device's events, `ringLen` of them from `ringHead`, in `ringCap` slots (ring_size()) */
  uint32_t ringCap, ringHead, ringLen;
  int32_t typeahead, mask, last, lastKind;
  int reading, ended; /* a thread reads the device; its input has ended */
  xb_decoder decoder;
  /* SetCancel(): Alt+C from the device ends the program when the program comes to it in the queue, unless SetKey()
   * gave it a block (`cancelKey`). A window's close (`closed`: posted K_WINDOW_CLOSE) waits apart from the buffer, so
   * neither a full buffer nor CLEAR TYPEAHEAD loses it, after the KEYBOARD's keys and before the device's; it ends the
   * program as QUIT does, unless SetKey() gave it a block (`closeKey`): then it is a key. */
  int cancel, cancelKey, closed, closeKey;
} keys = {.typeahead = TYPEAHEAD_LEAST, .mask = INKEY_KEYBOARD, .cancel = 1};

static void lock(void) { xb_word_lock(&keys.lock); }
static void unlock(void) { xb_word_unlock(&keys.lock); }

/* After keys were put in, under the lock: the waiters see the stamp change once the lock is let go. */
static void stamp_locked(void) { xb_atomic_add32(&keys.stamp, 1, XB_RELEASE); }
static void wake(void) { xb_park_wake(&keys.stamp, 1 /* all */); }

static void *grown(void *p, size_t bytes) {
  void *q = realloc(p, bytes);
  if (!q) xb_gc_fatal("out of memory");
  return q;
}

/* The device's buffer: the typeahead, or with 0 (no keys typed ahead: a byte read only when the buffer is empty) room
 * for the events that byte can make. */
static uint32_t ring_size(void) { return keys.typeahead > 0 ? (uint32_t)keys.typeahead : XB_DECODE_MOST_EVENTS; }

/* The keys waiting dropped, and the bytes of a sequence or a character not yet whole. */
static void drop_text_locked(void) { keys.textLen = keys.textAt = 0; }

static void drop_locked(void) {
  drop_text_locked();
  keys.ringHead = keys.ringLen = 0;
  xb_decode_drop(&keys.decoder);
}

static event *ring_at(uint32_t k) { return &keys.ring[(keys.ringHead + k) % keys.ringCap]; }

/* The device's events up to the k-th taken from the queue. */
static void consume_locked(uint32_t k) {
  keys.ringHead = (keys.ringHead + k + 1) % keys.ringCap;
  keys.ringLen -= k + 1;
}

/* A device's event, unless the buffer is full (it is lost then, as a key typed past the typeahead). A move of the
 * mouse right after another replaces it. */
static void push_locked(int32_t code, int32_t row, int32_t col, int32_t kind) {
  if (keys.ringCap != ring_size()) {
    keys.ring = grown(keys.ring, ring_size() * sizeof *keys.ring);
    keys.ringCap = ring_size();
    keys.ringHead = keys.ringLen = 0;
  }
  if (code == K_MOUSEMOVE && keys.ringLen && ring_at(keys.ringLen - 1)->code == K_MOUSEMOVE) {
    *ring_at(keys.ringLen - 1) = (event){code, row, col, kind};
    return;
  }
  if (keys.ringLen == keys.ringCap) return;
  *ring_at(keys.ringLen) = (event){code, row, col, kind};
  ++keys.ringLen;
}

static void emit(void *sink, int32_t code, int32_t row, int32_t col, int kind) {
  (void)sink;
  push_locked(code, row, col, kind);
}

/* The events of each kind of an event mask: a mouse's by its button, the others with the keys. */
static int32_t kind_of(int32_t code) {
  switch (code) {
  case K_MOUSEMOVE: return INKEY_MOVE;
  case K_LBUTTONDOWN:
  case K_LDBLCLK: return INKEY_LDOWN;
  case K_LBUTTONUP: return INKEY_LUP;
  case K_RBUTTONDOWN:
  case K_RDBLCLK: return INKEY_RDOWN;
  case K_RBUTTONUP: return INKEY_RUP;
  default: return INKEY_KEYBOARD;
  }
}

/* The next event of the mask, into `*e` (1), or 0 for none: taken (`take`: the device's events of other kinds before
 * it dropped) or only looked at. A KEYBOARD's 0 is no key: a look that does not wait drops it and sees 0 (1, code 0),
 * one that waits passes over it. A snapshot taken sets `*snapshot` (0 returned: the caller writes the screen and looks
 * again); a look passes over it. The device's Alt+C, reached while SetCancel() is on and it has no block, is taken
 * with what comes before it and sets `*cancel` to ENDS_CANCEL (0 returned); the window's close with no block, taken
 * or looked at, likewise to ENDS_QUIT. */
enum { ENDS_NOT, ENDS_CANCEL, ENDS_QUIT };
static int next_locked(int32_t mask, int take, int waits, event *e, int *snapshot, int *cancel) {
  while (keys.textAt < keys.textLen) {
    int32_t c = keys.text[keys.textAt];
    if (!c) {
      ++keys.textAt;
      if (waits) continue;
    } else if (take) {
      ++keys.textAt;
    }
    *e = (event){c, 0, 0, TERM_KEY_TYPED}; /* KEYBOARD's codes are as typed */
    return 1;
  }
  if (keys.closed && !keys.closeKey) {
    keys.closed = 0;
    *cancel = ENDS_QUIT;
    return 0;
  }
  if (keys.closed && (kind_of(K_WINDOW_CLOSE) & mask)) {
    if (take) keys.closed = 0;
    *e = (event){K_WINDOW_CLOSE, 0, 0, TERM_KEY_NONE};
    return 1;
  }
  for (uint32_t k = 0; k < keys.ringLen; ++k) {
    event x = *ring_at(k);
    if (x.code == K_ALT_C && keys.cancel && !keys.cancelKey) {
      consume_locked(k);
      *cancel = ENDS_CANCEL;
      return 0;
    }
    if (x.code == XB_KEY_SNAPSHOT && take) {
      consume_locked(k);
      *snapshot = 1;
      return 0;
    }
    if (x.code == XB_KEY_SNAPSHOT || !(kind_of(x.code) & mask)) continue;
    if (take) consume_locked(k);
    *e = x;
    return 1;
  }
  if (take) keys.ringLen = 0;
  return 0;
}

/* Reads the device once, waiting up to `ns`, as the thread that reads it (`keys.reading` set): its events put in the
 * queue, as many bytes as its buffer has room for read (the rest wait in the system's), or with `all` (a look at the
 * mouse's buttons, which must see the device's latest report) all there are, the events past the buffer lost; whether
 * bytes came. The bytes of a sequence or a character not yet whole become keys of their own when the input ends, or
 * once their time is up (xb_decode_hold_left) and the device was read. */
static int read_device(xb_ctx *ctx, int64_t ns, int all) {
  const xb_codepage *cp = xb_codepage_of(ctx);
  unsigned char bytes[256];
  lock();
  size_t room = ring_size() - keys.ringLen, held = xb_decode_held_events(&keys.decoder);
  if (all) room = sizeof bytes;
  else if (!keys.typeahead) room = keys.ringLen ? 0 : 1; /* no keys typed ahead: a byte when one is needed */
  else room = room > held ? room - held : 0;
  unlock();
  if (room > sizeof bytes) room = sizeof bytes;
  int64_t got = room ? xb_term_input(ctx, bytes, room, ns) : 0;
  int64_t now = xb_platform_monotonic_ns();
  lock();
  keys.reading = 0;
  keys.decoder.keyboard = xb_term_keyboard();
  keys.decoder.erase = xb_term_erase();
  keys.decoder.snapshots = xb_term_snapshots();
  if (got < 0) keys.ended = 1;
  else xb_decode(&keys.decoder, cp, bytes, (size_t)got, now, emit, NULL);
  if (got < 0 || (room && xb_decode_hold_left(&keys.decoder, now) <= 0)) xb_decode_flush(&keys.decoder, cp, emit, NULL);
  stamp_locked();
  unlock();
  wake();
  return got > 0;
}

/* xb_keys_take (`take`) and xb_keys_peek: the queue, else the device read (by this thread, or another's read waited
 * for), until the deadline. A look that does not wait reads the device until it gives no bytes (bytes may make no key:
 * a line feed after a carriage return, the start of a character). A QUIT ends it between reads. */
static int32_t next(xb_ctx *ctx, int32_t mask, int take, int64_t deadline) {
  int readOnce = 0, nested = xb_term_nested();
  for (;;) {
    if (xb_wait_quits(ctx) || (xb_pending_get(ctx) & XB_PENDING_UNWIND)) return 0; /* also an error the driver raised */
    int64_t now = xb_platform_monotonic_ns();
    int over = nested || (deadline >= 0 && now >= deadline);
    lock();
    event e;
    int snapshot = 0, cancel = ENDS_NOT;
    if (next_locked(mask, take, !over, &e, &snapshot, &cancel)) {
      if (take && e.code) {
        keys.last = e.code;
        keys.lastKind = e.kind;
      }
      if (xb_mouse_is_event(e.code)) xb_mouse_at(e.row, e.col);
      unlock();
      return e.code;
    }
    if (snapshot) {
      unlock();
      xb_term_snapshot(ctx);
      continue;
    }
    if (cancel == ENDS_CANCEL) {
      unlock();
      xb_error_cancel(ctx);
      return 0;
    }
    if (cancel == ENDS_QUIT) { /* the window closed: the program ends as QUIT ends it */
      unlock();
      xb_ctx_raise(ctx, XB_PENDING_QUIT);
      return 0;
    }
    uint32_t stamp = xb_atomic_load32(&keys.stamp, XB_RELAXED);
    int ended = keys.ended;
    int read = !keys.reading && !ended && !(over && readOnce) && !nested;
    if (read) keys.reading = 1;
    int64_t holdLeft = xb_decode_hold_left(&keys.decoder, now);
    unlock();
    if (read) {
      int64_t left = deadline < 0 ? READ_SLICE_NS : deadline - now;
      if (left > READ_SLICE_NS) left = READ_SLICE_NS;
      if (left > holdLeft) left = holdLeft; /* the bytes held become keys when their time is up */
      if (!read_device(ctx, left < 0 ? 0 : left, 0)) readOnce = 1;
      continue;
    }
    if (over) return 0;
    /* another thread reads the device (its keys come within a slice) or the input has ended (only a KEYBOARD's can) */
    int64_t until = ended ? deadline : now + READ_SLICE_NS;
    if (deadline >= 0 && until > deadline) until = deadline;
    if (xb_wait_word(ctx, &keys.stamp, stamp, until) == XB_WAIT_QUIT) return 0;
  }
}

int32_t xb_keys_take(xb_ctx *ctx, int32_t mask, int64_t deadline) { return next(ctx, mask, 1, deadline); }

int32_t xb_keys_peek(xb_ctx *ctx, int32_t mask) { return next(ctx, mask, 0, 0); }

void xb_keys_poll(xb_ctx *ctx) {
  if (!xb_term_keyboard()) return;
  lock();
  int read = !keys.reading && !keys.ended;
  if (read) keys.reading = 1;
  unlock();
  if (read) read_device(ctx, 0, 1);
}

int xb_keys_event(int32_t code, int kind) {
  if (!code || code == XB_KEY_SNAPSHOT) return 0; /* no key, and the Dump driver's own */
  lock();
  if (code == K_WINDOW_CLOSE) keys.closed = 1;
  else push_locked(code, 0, 0, kind == TERM_KEY_TYPED ? TERM_KEY_TYPED : TERM_KEY_NAMED);
  stamp_locked();
  unlock();
  wake();
  return 1;
}

void xb_keys_mouse(int action, int button, int32_t row, int32_t col) {
  lock();
  int32_t atRow, atCol;
  int32_t code = xb_mouse_report(action, button, row, col, xb_platform_monotonic_ns(), &atRow, &atCol);
  if (code) {
    push_locked(code, atRow, atCol, TERM_KEY_NONE);
    stamp_locked();
  }
  unlock();
  if (code) wake();
}

int xb_keys_cancel(int on) {
  lock();
  int was = keys.cancel;
  if (on >= 0) keys.cancel = on;
  unlock();
  return was;
}

void xb_keys_close_key(int held) {
  lock();
  keys.closeKey = held;
  unlock();
}

void xb_keys_cancel_key(int held) {
  lock();
  keys.cancelKey = held;
  unlock();
}

int xb_keys_user_answers(void) {
  if (!xb_term_keyboard() || xb_term_nested()) return 0;
  lock();
  int ended = keys.ended;
  unlock();
  return !ended;
}

int xb_keys_kind(void) {
  lock();
  int kind = keys.lastKind;
  unlock();
  return kind;
}

int32_t xb_keys_last(void) {
  lock();
  int32_t last = keys.last;
  unlock();
  return last;
}

/* The reads of a terminal's keys typed ahead before they are dropped: keys that keep coming (one held down) cannot hold
 * the program longer. */
#define TYPED_READS 16

/* A terminal's keys typed ahead and not read yet, read without waiting, to be dropped with those read; nothing while
 * another thread reads the device. */
static void read_typed(xb_ctx *ctx) {
  if (!xb_term_keyboard()) return;
  for (int k = 0; k < TYPED_READS; ++k) {
    lock();
    int read = !keys.reading && !keys.ended;
    if (read) keys.reading = 1;
    unlock();
    if (!read || !read_device(ctx, 0, 1)) return;
  }
}

void xb_keys_stuff(xb_ctx *ctx, const int32_t *codes, size_t n) {
  read_typed(ctx);
  lock();
  drop_locked();
  if (n > keys.textCap) {
    keys.text = grown(keys.text, n * sizeof *keys.text);
    keys.textCap = n;
  }
  if (n) memcpy(keys.text, codes, n * sizeof *codes);
  keys.textLen = n;
  stamp_locked();
  unlock();
  wake();
}

void xb_keys_drop_typed(xb_ctx *ctx) {
  int keyboard = xb_term_keyboard();
  read_typed(ctx);
  lock();
  if (keyboard) {
    drop_locked();
  } else {
    drop_text_locked();
  }
  stamp_locked();
  unlock();
}

int32_t xb_keys_typeahead(int32_t size) {
  lock();
  int32_t was = keys.typeahead;
  if (size >= 0) {
    keys.typeahead = size == 0 ? 0 : size < TYPEAHEAD_LEAST ? TYPEAHEAD_LEAST : size > TYPEAHEAD_MOST ? TYPEAHEAD_MOST
                                                                                                         : size;
    drop_locked();
  }
  unlock();
  return was;
}

int32_t xb_keys_mask(int32_t mask) {
  lock();
  int32_t was = keys.mask;
  if (mask >= 0) keys.mask = mask;
  unlock();
  return was;
}

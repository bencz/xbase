/* The keyboard's queue (term/keys.h, docs/terminal.md#keys-and-events). One for the program, under a word lock of its
 * own, never held across I/O: one thread at a time reads the device (`reading`), for a slice of time at most, while
 * the others wait on `stamp`, which changes with every key put in the queue (a KEYBOARD's too, so a wait for keys
 * sees another thread's KEYBOARD at once). */
#include "term/keys.h"

#include "term/screen.h"

#include "xbrt_int.h"

#include "core/codepage.h"
#include "core/sync.h"
#include "platform/atomic.h"
#include "rtl/flows.h"

#include "inkey.ch"

#include <stdlib.h>
#include <string.h>

/* A form feed in the Dump driver's input: no key, but the screen written when the program comes to it (a test's
 * snapshot, xb_term_dump). */
#define SNAPSHOT INT32_MIN

/* SET TYPEAHEAD's sizes: the default and the least but 0, and the most. */
#define TYPEAHEAD_LEAST 50
#define TYPEAHEAD_MOST 4096
/* How long one read of the device waits at most: a reader looks at the clock, the queue and a QUIT this often. */
#define READ_SLICE_NS (50 * XB_NS_PER_MS)

static struct {
  uint32_t lock, stamp;
  int32_t *text; /* KEYBOARD's keys, from `textAt` to `textLen` */
  size_t textLen, textAt, textCap;
  int32_t *ring; /* the device's events, `ringLen` of them from `ringHead`, in `ringCap` slots (ring_size()) */
  uint32_t ringCap, ringHead, ringLen;
  int32_t typeahead, mask, last;
  int reading, ended; /* a thread reads the device; its input has ended */
  /* The decoding of the device's bytes: a carriage return was the last byte (a line feed after it adds nothing); the
   * start of a UTF-8 character read for a single-byte codepage. */
  int afterReturn;
  unsigned char partial[4];
  size_t partialLen;
} keys = {.typeahead = TYPEAHEAD_LEAST, .mask = INKEY_KEYBOARD};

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
 * for the keys that byte can make (those of an unfinished character before it, and itself). */
#define RING_LEAST 4
static uint32_t ring_size(void) { return keys.typeahead > 0 ? (uint32_t)keys.typeahead : RING_LEAST; }

/* The keys waiting dropped, and the bytes of a character not yet whole. */
static void drop_locked(void) {
  keys.textLen = keys.textAt = 0;
  keys.ringHead = keys.ringLen = 0;
  keys.partialLen = 0;
}

/* A device's event, unless the buffer is full (it is lost then, as a key typed past the typeahead). */
static void push_locked(int32_t code) {
  if (keys.ringCap != ring_size()) {
    keys.ring = grown(keys.ring, ring_size() * sizeof *keys.ring);
    keys.ringCap = ring_size();
    keys.ringHead = keys.ringLen = 0;
  }
  if (keys.ringLen == keys.ringCap) return;
  keys.ring[(keys.ringHead + keys.ringLen) % keys.ringCap] = code;
  ++keys.ringLen;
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

/* The next event of the mask, into `*code` (1), or 0 for none: taken (`take`: the device's events of other kinds before
 * it dropped) or only looked at. A KEYBOARD's 0 is no key: a look that does not wait drops it and sees 0 (1, code 0),
 * one that waits passes over it. A snapshot taken sets `*snapshot` (0 returned: the caller writes the screen and looks
 * again); a look passes over it. */
static int next_locked(int32_t mask, int take, int waits, int32_t *code, int *snapshot) {
  while (keys.textAt < keys.textLen) {
    int32_t c = keys.text[keys.textAt];
    if (!c) {
      ++keys.textAt;
      if (waits) continue;
    } else if (take) {
      ++keys.textAt;
    }
    *code = c;
    return 1;
  }
  for (uint32_t k = 0; k < keys.ringLen; ++k) {
    int32_t c = keys.ring[(keys.ringHead + k) % keys.ringCap];
    if (c == SNAPSHOT && take) {
      keys.ringHead = (keys.ringHead + k + 1) % keys.ringCap;
      keys.ringLen -= k + 1;
      *snapshot = 1;
      return 0;
    }
    if (c == SNAPSHOT || !(kind_of(c) & mask)) continue;
    if (take) {
      keys.ringHead = (keys.ringHead + k + 1) % keys.ringCap;
      keys.ringLen -= k + 1;
    }
    *code = c;
    return 1;
  }
  if (take) keys.ringLen = 0;
  return 0;
}

/* The bytes of an unfinished or invalid UTF-8 character, each a key of its own. */
static void flush_partial_locked(void) {
  for (size_t k = 0; k < keys.partialLen; ++k) push_locked(keys.partial[k]);
  keys.partialLen = 0;
}

/* The device's bytes as keys (`cp` the codepage of the program reading them): the end of a line (a carriage return, a
 * line feed, or both) is K_ENTER; in UTF-8 every byte is a key; in a single-byte codepage a UTF-8 character is its byte
 * there (no key when it has none), and a byte of no UTF-8 character is itself. A 0 byte is no key. Escape sequences
 * are planned with the VT driver. */
static void decode_locked(const xb_codepage *cp, const unsigned char *bytes, size_t n, int snapshots) {
  if (!cp->chars && keys.partialLen) flush_partial_locked(); /* held for a single-byte codepage before UTF-8's */
  for (size_t i = 0; i < n; ++i) {
    unsigned char b = bytes[i];
    if (keys.partialLen && (b & 0xC0u) != 0x80u) flush_partial_locked();
    if (b == '\n' && keys.afterReturn) {
      keys.afterReturn = 0;
      continue;
    }
    keys.afterReturn = b == '\r';
    if (b == '\f' && snapshots) {
      push_locked(SNAPSHOT);
    } else if (b == '\r' || b == '\n') {
      push_locked(K_ENTER);
    } else if (!b) {
      continue;
    } else if (cp->chars && (keys.partialLen || (b >= 0xC2u && b <= 0xF4u))) { /* a UTF-8 character's byte */
      keys.partial[keys.partialLen++] = b;
      size_t want = keys.partial[0] >= 0xF0u ? 4 : keys.partial[0] >= 0xE0u ? 3 : 2;
      if (keys.partialLen < want) continue;
      size_t used;
      uint32_t c = xb_cp_decode(xb_codepage_utf8(), (const char *)keys.partial, want, 0, &used);
      char out[4];
      if (c == 0xFFFDu || used != want) {
        flush_partial_locked();
      } else {
        keys.partialLen = 0;
        if (xb_cp_encode(cp, c, out) == 1) push_locked((unsigned char)out[0]);
      }
    } else {
      push_locked(b);
    }
  }
}

/* Reads the device once, waiting up to `ns`, as the thread that reads it (`keys.reading` set): its keys put in the
 * queue, as many bytes as its buffer has room for read (the rest wait in the system's); whether bytes came. The bytes
 * of a character not yet whole become keys of their own when the input ends, or when a whole slice brings no more. */
static int read_device(const xb_codepage *cp, int64_t ns) {
  unsigned char bytes[256];
  lock();
  size_t room = ring_size() - keys.ringLen, held = keys.partialLen;
  if (!keys.typeahead) room = keys.ringLen ? 0 : 1; /* no keys typed ahead: a byte when one is needed */
  else room = room > held ? room - held : 0;
  unlock();
  if (room > sizeof bytes) room = sizeof bytes;
  int64_t got = room ? xb_term_input(bytes, room, ns) : 0;
  int snapshots = xb_term_snapshots();
  lock();
  keys.reading = 0;
  if (got < 0) keys.ended = 1;
  else decode_locked(cp, bytes, (size_t)got, snapshots);
  if (got < 0 || (got == 0 && ns >= READ_SLICE_NS)) flush_partial_locked();
  stamp_locked();
  unlock();
  wake();
  return got > 0;
}

/* xb_keys_take (`take`) and xb_keys_peek: the queue, else the device read (by this thread, or another's read waited
 * for), until the deadline. A look that does not wait reads the device until it gives no bytes (bytes may make no key:
 * a line feed after a carriage return, the start of a character). A QUIT ends it between reads. */
static int32_t next(xb_ctx *ctx, int32_t mask, int take, int64_t deadline) {
  const xb_codepage *cp = xb_codepage_of(ctx);
  int readOnce = 0;
  for (;;) {
    if (xb_wait_quits(ctx)) return 0;
    int64_t now = xb_platform_monotonic_ns();
    int over = deadline >= 0 && now >= deadline;
    lock();
    int32_t code;
    int snapshot = 0;
    if (next_locked(mask, take, !over, &code, &snapshot)) {
      if (take && code) keys.last = code;
      unlock();
      return code;
    }
    if (snapshot) {
      unlock();
      xb_term_dump();
      continue;
    }
    uint32_t stamp = xb_atomic_load32(&keys.stamp, XB_RELAXED);
    int ended = keys.ended;
    int read = !keys.reading && !ended && !(over && readOnce);
    if (read) keys.reading = 1;
    unlock();
    if (read) {
      int64_t left = deadline < 0 ? READ_SLICE_NS : deadline - now;
      if (!read_device(cp, left < 0 ? 0 : left < READ_SLICE_NS ? left : READ_SLICE_NS)) readOnce = 1;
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

int32_t xb_keys_last(void) {
  lock();
  int32_t last = keys.last;
  unlock();
  return last;
}

void xb_keys_stuff(const int32_t *codes, size_t n) {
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

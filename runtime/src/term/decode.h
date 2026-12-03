/* The decoding of a device's bytes into the keyboard queue's events (docs/terminal.md#keys-and-events): characters,
 * the end of a line, the terminal's escape sequences (cursor and function keys with their modifiers, Alt with a key,
 * bracketed paste, the mouse's reports). One decoder for the program, used under the queue's lock (term/keys.c). */
#ifndef XB_TERM_DECODE_H
#define XB_TERM_DECODE_H

#include "terminal.ch"
#include "platform/platform.h"

#include <stddef.h>
#include <stdint.h>

struct xb_codepage;

/* A form feed in a test's input (the Dump driver's): no key, but the screen written when the program comes to it. */
#define XB_KEY_SNAPSHOT INT32_MIN

/* The longest escape sequence kept: a longer one is dropped whole. */
#define XB_DECODE_HELD 48

/* How long the start of a sequence or of a UTF-8 character waits for the rest (a lone Escape is K_ESC after it). The
 * end of a bracketed paste waits for its rest without a limit. */
#define XB_DECODE_HOLD_NS (50 * XB_NS_PER_MS)

/* The most events one byte can make: a byte that is not the next of a paste's end makes the bytes held before it (up
 * to five) and itself. */
#define XB_DECODE_MOST_EVENTS 6

/* An event decoded: its code (inkey.ch's), where the mouse was for a mouse event, and where it came from (terminal.ch's
 * TERM_KEY_*: a sequence names a key, a byte types it). */
typedef void (*xb_decode_emit)(void *sink, int32_t code, int32_t row, int32_t col, int kind);

typedef struct xb_decoder {
  /* The bytes are a terminal's keys (the VT driver's): Escape with a key is Alt and that key, Backspace's byte is
   * `erase` (the other of DEL and BS Ctrl+Backspace's), a carriage return is Enter and a line feed Ctrl+Enter. Else
   * a stream's (a pipe, a file): the end of a line (a carriage return, a line feed, or both) is Enter, Escape is
   * Escape. */
  int keyboard, erase;
  int snapshots; /* a form feed is a snapshot (XB_KEY_SNAPSHOT), not a key */
  int afterReturn, paste;
  unsigned char held[XB_DECODE_HELD]; /* a sequence or a UTF-8 character not yet whole */
  size_t heldLen;
  int64_t heldSince;
} xb_decoder;

/* The device's bytes read at `now` (the monotonic clock), in codepage `cp`: each event they make given to `emit`. */
void xb_decode(xb_decoder *d, const struct xb_codepage *cp, const unsigned char *bytes, size_t n, int64_t now,
               xb_decode_emit emit, void *sink);
/* The bytes held, as keys of their own (Escape as K_ESC), once no more come: when the input ends, or when their time
 * is up (xb_decode_hold_left). */
void xb_decode_flush(xb_decoder *d, const struct xb_codepage *cp, xb_decode_emit emit, void *sink);
/* The most events the bytes held can still make (each byte of a character not yet whole or of a paste's end, four
 * for a sequence). */
size_t xb_decode_held_events(const xb_decoder *d);
/* How long the bytes held may still wait for the rest at `now` (0 or less: their time is up), INT64_MAX when nothing
 * held waits on time. */
int64_t xb_decode_hold_left(const xb_decoder *d, int64_t now);
/* Drops the bytes held (KEYBOARD, CLEAR TYPEAHEAD). */
void xb_decode_drop(xb_decoder *d);

#endif

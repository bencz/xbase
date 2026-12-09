/* The decoding of a device's bytes (term/decode.h, docs/terminal.md#keys-and-events). The escape sequences are
 * ECMA-48's as xterm and the terminals that follow it send them: CSI (Escape and [) with parameters and a final byte,
 * SS3 (Escape and O) with one byte; a modifier parameter is 1 plus Shift 1, Alt 2, Ctrl 4, Meta 8. */
#include "term/decode.h"

#include "term/mouse.h"

#include "core/codepage.h"

#include "inkey.ch"

#define ESC 0x1Bu

/* The keys that have Clipper codes of their own with Shift, Ctrl and Alt. */
enum {
  KEY_UP, KEY_DOWN, KEY_RIGHT, KEY_LEFT, KEY_HOME, KEY_END, KEY_PGUP, KEY_PGDN, KEY_INS, KEY_DEL, KEY_TAB, KEY_ENTER,
  KEY_ESC, KEY_BS, KEY_F1, KEY_F2, KEY_F3, KEY_F4, KEY_F5, KEY_F6, KEY_F7, KEY_F8, KEY_F9, KEY_F10, KEY_F11, KEY_F12,
  KEYS
};

typedef struct key_codes {
  int32_t plain, shift, ctrl, alt;
} key_codes;

static const key_codes kKeys[KEYS] = {
    [KEY_UP] = {K_UP, K_UP, K_CTRL_UP, K_ALT_UP},
    [KEY_DOWN] = {K_DOWN, K_DOWN, K_CTRL_DOWN, K_ALT_DOWN},
    [KEY_RIGHT] = {K_RIGHT, K_RIGHT, K_CTRL_RIGHT, K_ALT_RIGHT},
    [KEY_LEFT] = {K_LEFT, K_LEFT, K_CTRL_LEFT, K_ALT_LEFT},
    [KEY_HOME] = {K_HOME, K_HOME, K_CTRL_HOME, K_ALT_HOME},
    [KEY_END] = {K_END, K_END, K_CTRL_END, K_ALT_END},
    [KEY_PGUP] = {K_PGUP, K_PGUP, K_CTRL_PGUP, K_ALT_PGUP},
    [KEY_PGDN] = {K_PGDN, K_PGDN, K_CTRL_PGDN, K_ALT_PGDN},
    [KEY_INS] = {K_INS, K_INS, K_CTRL_INS, K_ALT_INS},
    [KEY_DEL] = {K_DEL, K_DEL, K_CTRL_DEL, K_ALT_DEL},
    [KEY_TAB] = {K_TAB, K_SH_TAB, K_CTRL_TAB, K_ALT_TAB},
    [KEY_ENTER] = {K_ENTER, K_ENTER, K_CTRL_ENTER, K_ALT_ENTER},
    [KEY_ESC] = {K_ESC, K_ESC, K_ESC, K_ALT_ESC},
    [KEY_BS] = {K_BS, K_BS, K_CTRL_BS, K_ALT_BS},
    [KEY_F1] = {K_F1, K_SH_F1, K_CTRL_F1, K_ALT_F1},
    [KEY_F2] = {K_F2, K_SH_F2, K_CTRL_F2, K_ALT_F2},
    [KEY_F3] = {K_F3, K_SH_F3, K_CTRL_F3, K_ALT_F3},
    [KEY_F4] = {K_F4, K_SH_F4, K_CTRL_F4, K_ALT_F4},
    [KEY_F5] = {K_F5, K_SH_F5, K_CTRL_F5, K_ALT_F5},
    [KEY_F6] = {K_F6, K_SH_F6, K_CTRL_F6, K_ALT_F6},
    [KEY_F7] = {K_F7, K_SH_F7, K_CTRL_F7, K_ALT_F7},
    [KEY_F8] = {K_F8, K_SH_F8, K_CTRL_F8, K_ALT_F8},
    [KEY_F9] = {K_F9, K_SH_F9, K_CTRL_F9, K_ALT_F9},
    [KEY_F10] = {K_F10, K_SH_F10, K_CTRL_F10, K_ALT_F10},
    [KEY_F11] = {K_F11, K_SH_F11, K_CTRL_F11, K_ALT_F11},
    [KEY_F12] = {K_F12, K_SH_F12, K_CTRL_F12, K_ALT_F12},
};

/* The keys of a final byte, after CSI (with modifiers: CSI 1 ; m final) or SS3. */
static const struct {
  unsigned char final, key;
} kFinals[] = {{'A', KEY_UP},   {'B', KEY_DOWN}, {'C', KEY_RIGHT}, {'D', KEY_LEFT}, {'H', KEY_HOME},
               {'F', KEY_END},  {'P', KEY_F1},   {'Q', KEY_F2},    {'R', KEY_F3},   {'S', KEY_F4}};

/* The keys of CSI n ~ (VT220's numbers, rxvt's 7 and 8 for Home and End). */
static const struct {
  unsigned char number, key;
} kTildes[] = {{1, KEY_HOME},  {2, KEY_INS},   {3, KEY_DEL},   {4, KEY_END},   {5, KEY_PGUP},  {6, KEY_PGDN},
               {7, KEY_HOME},  {8, KEY_END},   {11, KEY_F1},   {12, KEY_F2},   {13, KEY_F3},   {14, KEY_F4},
               {15, KEY_F5},   {17, KEY_F6},   {18, KEY_F7},   {19, KEY_F8},   {20, KEY_F9},   {21, KEY_F10},
               {23, KEY_F11},  {24, KEY_F12}};

static const int32_t kAltLetters[26] = {K_ALT_A, K_ALT_B, K_ALT_C, K_ALT_D, K_ALT_E, K_ALT_F, K_ALT_G, K_ALT_H, K_ALT_I,
                                        K_ALT_J, K_ALT_K, K_ALT_L, K_ALT_M, K_ALT_N, K_ALT_O, K_ALT_P, K_ALT_Q, K_ALT_R,
                                        K_ALT_S, K_ALT_T, K_ALT_U, K_ALT_V, K_ALT_W, K_ALT_X, K_ALT_Y, K_ALT_Z};
static const int32_t kAltDigits[10] = {K_ALT_0, K_ALT_1, K_ALT_2, K_ALT_3, K_ALT_4,
                                       K_ALT_5, K_ALT_6, K_ALT_7, K_ALT_8, K_ALT_9};

/* The most events a sequence makes: a key named by the code of a character past ASCII, its UTF-8 bytes. */
#define SEQUENCE_EVENTS 4

/* Bracketed paste: what the terminal sends after the pasted text. */
static const unsigned char kPasteEnd[] = {ESC, '[', '2', '0', '1', '~'};

/* The modifier bits of a parameter (1 + bits); Meta counts as Alt. */
#define MOD_SHIFT 1
#define MOD_ALT 2
#define MOD_CTRL 4
#define MOD_META 8

typedef struct run {
  xb_decoder *d;
  const xb_codepage *cp;
  xb_decode_emit emit;
  void *sink;
  int64_t now;
} run;

static void put(const run *r, int32_t code) {
  if (code) r->emit(r->sink, code, 0, 0, TERM_KEY_TYPED);
}

/* A key a sequence names (a cursor, an editing or a function key). */
static void put_named(const run *r, int32_t code) {
  if (code) r->emit(r->sink, code, 0, 0, TERM_KEY_NAMED);
}

static int64_t mod_bits(int64_t param) { return param > 1 ? param - 1 : 0; }

static int32_t with_mods(int key, int64_t param) {
  int64_t m = mod_bits(param);
  const key_codes *k = &kKeys[key];
  return m & (MOD_ALT | MOD_META) ? k->alt : m & MOD_CTRL ? k->ctrl : m & MOD_SHIFT ? k->shift : k->plain;
}

static void hold(const run *r, unsigned char b) {
  r->d->held[0] = b;
  r->d->heldLen = 1;
  r->d->heldSince = r->now;
}

/* The bytes held of a UTF-8 character, each a key of its own (not whole, or not valid). */
static void flush_character(const run *r) {
  size_t n = r->d->heldLen;
  r->d->heldLen = 0;
  for (size_t k = 0; k < n; ++k) put(r, r->d->held[k]);
}

/* A byte that is no part of a sequence: a character's (in a single-byte codepage a UTF-8 character is its byte there,
 * no key when it has none; in UTF-8 each byte is a key), the end of a line, a control key. A 0 byte is no key. */
static void text_byte(const run *r, unsigned char b) {
  xb_decoder *d = r->d;
  int folds = !d->keyboard || d->paste; /* the end of a line as a stream has it */
  if (folds && b == '\n' && d->afterReturn) {
    d->afterReturn = 0;
    return;
  }
  d->afterReturn = b == '\r';
  int keys = d->keyboard && !d->paste;
  if (b == '\f' && d->snapshots && !d->keyboard) put(r, XB_KEY_SNAPSHOT);
  else if (folds && (b == '\r' || b == '\n')) put(r, K_ENTER);
  else if (keys && b == d->erase) put(r, K_BS);
  else if (keys && (b == 0x7Fu || b == 0x08u)) put(r, K_CTRL_BS);
  else if (r->cp->chars && b >= 0xC2u && b <= 0xF4u) hold(r, b);
  else put(r, b);
}

/* A byte that continues the UTF-8 character held (a single-byte codepage's). */
static void character_byte(const run *r, unsigned char b) {
  xb_decoder *d = r->d;
  d->held[d->heldLen++] = b;
  size_t want = d->held[0] >= 0xF0u ? 4 : d->held[0] >= 0xE0u ? 3 : 2;
  if (d->heldLen < want) return;
  size_t used;
  uint32_t c = xb_cp_decode(xb_codepage_utf8(), (const char *)d->held, want, 0, &used);
  char out[4];
  if (c == 0xFFFDu || used != want) {
    flush_character(r);
    return;
  }
  d->heldLen = 0;
  if (xb_cp_encode(r->cp, c, out) == 1) put(r, (unsigned char)out[0]);
}

/* A key named by its code (CSI-u's, xterm's modifyOtherKeys', a terminal's Alt with a byte) with modifiers. */
static void key_with_mods(const run *r, int64_t code, int64_t param) {
  int64_t m = mod_bits(param);
  int alt = (m & (MOD_ALT | MOD_META)) != 0, ctrl = (m & MOD_CTRL) != 0;
  switch (code) {
  case '\r': put(r, with_mods(KEY_ENTER, param)); return;
  case ESC: put(r, with_mods(KEY_ESC, param)); return;
  case '\t': put(r, with_mods(KEY_TAB, param)); return;
  case 0x08:
  case 0x7F: put(r, with_mods(KEY_BS, param)); return;
  default: break;
  }
  if (code >= 1 && code <= 26 && alt) code += 'a' - 1; /* Ctrl+Alt with a letter: the letter's control byte */
  int64_t lower = code >= 'A' && code <= 'Z' ? code + ('a' - 'A') : code;
  if (lower >= 'a' && lower <= 'z') {
    put(r, alt ? kAltLetters[lower - 'a'] : ctrl ? (int32_t)(lower - 'a' + 1) : (m & MOD_SHIFT) ? (int32_t)(lower - 32)
                                                                                             : (int32_t)code);
  } else if (code >= '0' && code <= '9') {
    put(r, alt ? kAltDigits[code - '0'] : (int32_t)code);
  } else if (code == '=' && alt) {
    put(r, K_ALT_EQUALS);
  } else if (code > 0 && code < 0x80) {
    put(r, (int32_t)code);
  } else if (code >= 0x80 && code <= 0x10FFFF) { /* a character: its bytes as typed text */
    char bytes[4];
    size_t n = xb_cp_encode(xb_codepage_utf8(), (uint32_t)code, bytes);
    for (size_t k = 0; k < n; ++k) {
      if (r->d->heldLen) character_byte(r, (unsigned char)bytes[k]);
      else text_byte(r, (unsigned char)bytes[k]);
    }
  }
}

/* A mouse report: `b` the button and its flags (xterm's: 0 left, 1 middle, 2 right, 3 a release of X10's; 32 a move,
 * 64 the wheel, 128 the buttons past the fifth), at the cell (row, col) from 0. */
static void mouse(const run *r, int64_t b, int64_t row, int64_t col, int release) {
  int what = (b & 32) ? TERM_MOUSE_MOVE : release ? TERM_MOUSE_RELEASE : TERM_MOUSE_PRESS;
  int button = (b & (64 | 128)) ? TERM_MOUSE_OTHER : (b & 3) == 0 ? TERM_MOUSE_LEFT : (b & 3) == 1 ? TERM_MOUSE_MIDDLE
                                                         : (b & 3) == 2 ? TERM_MOUSE_RIGHT : -1;
  if (button < 0 && what != TERM_MOUSE_MOVE) { /* X10's release names no button: the one down */
    xb_mouse_state s;
    xb_mouse_get(&s);
    what = TERM_MOUSE_RELEASE;
    button = s.leftDown     ? TERM_MOUSE_LEFT
             : s.rightDown  ? TERM_MOUSE_RIGHT
             : s.middleDown ? TERM_MOUSE_MIDDLE
                            : TERM_MOUSE_OTHER;
  }
  int32_t atRow, atCol;
  int32_t code = xb_mouse_report(what, button, row < 0 ? 0 : row > INT32_MAX ? INT32_MAX : (int32_t)row,
                                 col < 0 ? 0 : col > INT32_MAX ? INT32_MAX : (int32_t)col, r->now, &atRow, &atCol);
  if (code) r->emit(r->sink, code, atRow, atCol, TERM_KEY_NONE);
}

static int final_key(unsigned char final) {
  for (size_t k = 0; k < sizeof kFinals / sizeof kFinals[0]; ++k)
    if (kFinals[k].final == final) return kFinals[k].key;
  return -1;
}

static int tilde_key(int64_t number) {
  for (size_t k = 0; k < sizeof kTildes / sizeof kTildes[0]; ++k)
    if (kTildes[k].number == number) return kTildes[k].key;
  return -1;
}

/* A whole CSI sequence: `p` its bytes after CSI, the final one last. An unknown one makes no key. */
static void csi(const run *r, const unsigned char *p, size_t len) {
  unsigned char final = p[len - 1], prefix = 0;
  size_t i = 0;
  if (i + 1 < len && p[i] >= '<' && p[i] <= '?') prefix = p[i++];
  int64_t params[4] = {0, 0, 0, 0};
  int count = 0, sub = 0;
  for (; i + 1 < len; ++i) {
    unsigned char c = p[i];
    if (c >= '0' && c <= '9') {
      if (!count) count = 1;
      if (!sub && params[count - 1] < INT32_MAX) params[count - 1] = params[count - 1] * 10 + (c - '0');
    } else if (c == ';') {
      if (!count) count = 1;
      if (count == 4) return;
      ++count;
      sub = 0;
    } else if (c == ':') {
      sub = 1; /* a sub-parameter (kitty's alternate keys): not used */
    } else {
      return; /* an intermediate byte: no key sequence */
    }
  }
  if (prefix == '<' && (final == 'M' || final == 'm')) {
    mouse(r, params[0], params[2] - 1, params[1] - 1, final == 'm');
    return;
  }
  if (prefix) return;
  int key;
  if (final == '~') {
    if (params[0] == 200) r->d->paste = 1;
    else if (params[0] == 27) key_with_mods(r, params[2], params[1]);
    else if ((key = tilde_key(params[0])) >= 0) put_named(r, with_mods(key, params[1]));
  } else if (final == 'u') {
    key_with_mods(r, params[0], params[1]);
  } else if (final == 'Z') {
    put_named(r, K_SH_TAB);
  } else if ((key = final_key(final)) >= 0) {
    put_named(r, with_mods(key, params[1]));
  }
}

static void feed(const run *r, unsigned char b);

/* A byte of an escape sequence (the held bytes start with Escape). */
static void sequence_byte(const run *r, unsigned char b) {
  xb_decoder *d = r->d;
  size_t n = d->heldLen;
  if (n == 1) {
    if (b == '[' || b == 'O') {
      d->held[d->heldLen++] = b;
    } else if (d->keyboard && b == ESC) { /* two Escapes (Alt+Escape is sent alike): the first, the second held */
      put(r, K_ESC);
      d->heldSince = r->now;
    } else if (d->keyboard) {
      d->heldLen = 0;
      if (b >= 0x80u) text_byte(r, b); /* Alt with a character of no code of its own: the character */
      else key_with_mods(r, b, 1 + MOD_ALT);
    } else {
      d->heldLen = 0;
      put(r, K_ESC);
      feed(r, b);
    }
    return;
  }
  if (n >= 3 && d->held[2] == 'M') { /* X10's mouse report: three bytes, each 32 more than its value */
    d->held[d->heldLen++] = b;
    if (d->heldLen < 6) return;
    d->heldLen = 0;
    mouse(r, d->held[3] - 32, d->held[5] - 33, d->held[4] - 33, 0);
    return;
  }
  if (b < 0x20u || b >= 0x7Fu) { /* no sequence's byte: the sequence is dropped, the byte is a key (an Escape the
                                  * start of the next) */
    d->heldLen = 0;
    feed(r, b);
    return;
  }
  if (d->held[1] == 'O') { /* SS3: one byte */
    d->heldLen = 0;
    int key = final_key(b);
    if (key >= 0) put_named(r, kKeys[key].plain);
    else if (b == 'M') put(r, K_ENTER); /* the keypad's Enter */
    return;
  }
  if (n == 3 && d->held[2] == '[') { /* the Linux console's F1 to F5: CSI [ A to E */
    d->heldLen = 0;
    if (b >= 'A' && b <= 'E') put_named(r, kKeys[KEY_F1 + (b - 'A')].plain);
    return;
  }
  if (b >= 0x40u && !(n == 2 && (b == '[' || b == 'M'))) { /* the final byte */
    int whole = n < XB_DECODE_HELD;
    if (whole) d->held[n++] = b;
    d->heldLen = 0;
    if (whole) csi(r, d->held + 2, n - 2);
    return;
  }
  if (n < XB_DECODE_HELD) d->held[d->heldLen++] = b; /* a longer one is dropped at its final byte */
}

/* A byte of pasted text: text, up to the end of the paste (an Escape in it is dropped). */
static void paste_byte(const run *r, unsigned char b) {
  xb_decoder *d = r->d;
  if (d->heldLen || b == ESC) {
    if (b == kPasteEnd[d->heldLen]) {
      d->held[d->heldLen++] = b;
      if (d->heldLen == sizeof kPasteEnd) {
        d->heldLen = 0;
        d->paste = 0;
      }
      return;
    }
    size_t n = d->heldLen;
    d->heldLen = 0;
    for (size_t k = 1; k < n; ++k) text_byte(r, kPasteEnd[k]);
    if (b == ESC) hold(r, b);
    else text_byte(r, b);
    return;
  }
  text_byte(r, b);
}

static void feed(const run *r, unsigned char b) {
  xb_decoder *d = r->d;
  if (d->heldLen && d->held[0] != ESC) { /* a UTF-8 character's bytes */
    if ((b & 0xC0u) == 0x80u) {
      character_byte(r, b);
      return;
    }
    flush_character(r);
  }
  if (d->paste) paste_byte(r, b);
  else if (d->heldLen) sequence_byte(r, b);
  else if (b == ESC) hold(r, b);
  else text_byte(r, b);
}

void xb_decode(xb_decoder *d, const xb_codepage *cp, const unsigned char *bytes, size_t n, int64_t now,
               xb_decode_emit emit, void *sink) {
  run r = {d, cp, emit, sink, now};
  if (!cp->chars && d->heldLen && d->held[0] != ESC) flush_character(&r); /* held for a single-byte codepage before */
  for (size_t i = 0; i < n; ++i) feed(&r, bytes[i]);
}

void xb_decode_flush(xb_decoder *d, const xb_codepage *cp, xb_decode_emit emit, void *sink) {
  run r = {d, cp, emit, sink, 0};
  size_t n = d->heldLen;
  if (!n) return;
  if (d->held[0] != ESC) {
    flush_character(&r);
    return;
  }
  d->heldLen = 0;
  if (d->paste) { /* the start of the paste's end, which did not come: text */
    for (size_t k = 1; k < n; ++k) text_byte(&r, kPasteEnd[k]);
  } else if (n == 1) {
    put(&r, K_ESC);
  } else if (n == 2) { /* Escape and [ or O, no more: Alt with it from a terminal, else the two keys */
    unsigned char b = d->held[1];
    if (d->keyboard) {
      key_with_mods(&r, b, 1 + MOD_ALT);
    } else {
      put(&r, K_ESC);
      text_byte(&r, b);
    }
  } /* a longer sequence cut short makes no key */
}

size_t xb_decode_held_events(const xb_decoder *d) {
  return d->heldLen && d->held[0] == ESC && !d->paste && d->heldLen > SEQUENCE_EVENTS ? SEQUENCE_EVENTS : d->heldLen;
}

int64_t xb_decode_hold_left(const xb_decoder *d, int64_t now) {
  if (!d->heldLen || (d->paste && d->held[0] == ESC)) return INT64_MAX;
  return d->heldSince + XB_DECODE_HOLD_NS - now;
}

void xb_decode_drop(xb_decoder *d) {
  d->heldLen = 0;
  d->paste = 0;
}

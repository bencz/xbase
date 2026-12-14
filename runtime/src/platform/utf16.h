/* UTF-16's surrogates (no characters of their own), one rule for the runtime and its platform layers: one of either
 * kind, a high one, a low one, the code point of a high one followed by a low one, and the units of a code point. */
#ifndef XB_PLATFORM_UTF16_H
#define XB_PLATFORM_UTF16_H

#include <stdint.h>

static inline int xb_utf16_surrogate(uint32_t u) { return u >= 0xD800 && u < 0xE000; }
static inline int xb_utf16_high(uint32_t u) { return u >= 0xD800 && u < 0xDC00; }
static inline int xb_utf16_low(uint32_t u) { return u >= 0xDC00 && u < 0xE000; }
static inline uint32_t xb_utf16_pair(uint32_t high, uint32_t low) {
  return 0x10000u + ((high - 0xD800u) << 10) + (low - 0xDC00u);
}
/* Code point `c` (up to U+10FFFF) as UTF-16 into `out`: its units, 1 or 2 (a high surrogate, then a low one). */
static inline int xb_utf16_units(uint32_t c, uint16_t out[2]) {
  if (c < 0x10000) {
    out[0] = (uint16_t)c;
    return 1;
  }
  out[0] = (uint16_t)(0xD800u + ((c - 0x10000u) >> 10));
  out[1] = (uint16_t)(0xDC00u + ((c - 0x10000u) & 0x3FFu));
  return 2;
}

#endif

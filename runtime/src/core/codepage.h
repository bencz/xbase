/* Codepages (SET CODEPAGE): how the text functions read the bytes of a string, as UTF-8 (the default) or as one of
 * the single-byte codepages of DOS and Windows. Strings stay bytes: Len(), SubStr() and the rest count bytes; the
 * case functions, the character classes and the Char*() functions read characters. */
#ifndef XB_CODEPAGE_H
#define XB_CODEPAGE_H

#include "platform/utf16.h"
#include "xbrt.h"

#include <stddef.h>
#include <stdint.h>

/* The generated data (core/codepage_data.c and core/width_data.c, which describe it). */
typedef struct xb_cp_range {
  uint32_t first, last;
  uint8_t kind; /* XB_CP_UPPER, XB_CP_LOWER or XB_CP_LETTER; in xb_cp_widths, the width */
} xb_cp_range;
typedef struct xb_cp_case {
  uint32_t first, last;
  uint32_t stride;
  int32_t delta;
} xb_cp_case;
/* A codepage: UTF-8 (no tables) or a single-byte one, whose tables have an entry per byte. */
typedef struct xb_codepage {
  const char *name;
  const uint32_t *chars;
  const uint8_t *upper, *lower, *kind;
} xb_codepage;
extern const xb_cp_range xb_cp_letters[];
extern const size_t xb_cp_letters_count;
extern const xb_cp_case xb_cp_upper[], xb_cp_lower[];
extern const size_t xb_cp_upper_count, xb_cp_lower_count;
extern const xb_codepage xb_cp_singles[];
extern const size_t xb_cp_singles_count;
extern const xb_cp_range xb_cp_widths[];
extern const size_t xb_cp_widths_count;

/* What a character is. */
enum { XB_CP_NONE, XB_CP_UPPER, XB_CP_LOWER, XB_CP_LETTER };

/* The codepage of a name (any letter case; "UTF-8", "IBM850", "WINDOWS-1252", "LATIN1" ... are other names of
 * UTF8, CP850, CP1252, ISO8859-1 ...), NULL for an unknown one (xb_codepage_utf8, xb_cp_decode and xb_cp_encode:
 * xbrt.h, for drivers). */
const xb_codepage *xb_codepage_find(const char *name, size_t len);
/* CP437, DOS's codepage, in which the screen shows what is not UTF-8 (and keeps a saved screen's characters). */
const xb_codepage *xb_codepage_cp437(void);
/* The codepage `text` shows on the screen in: `cp`, but under UTF-8 CP437 for a text that is not UTF-8 (a byte in it
 * starts no character), as Clipper programs write the frames' characters in bytes (Chr( 196 )). */
const xb_codepage *xb_codepage_shown(const xb_codepage *cp, const char *text, size_t len);
/* The length of `s` up to the UTF-8 character it ends inside of (all of it when it ends with a whole one, or with a
 * byte that starts none). */
size_t xb_cp_utf8_whole(const char *s, size_t len);
/* The codepage of a context (SET CODEPAGE). */
#define xb_codepage_of(ctx) ((ctx)->env->settings->codepage ? (ctx)->env->settings->codepage : xb_codepage_utf8())

/* Code point `c` in the codepage, or "?" when the codepage has no such character (xb_cp_encode): its length. */
size_t xb_cp_put(const xb_codepage *cp, uint32_t c, char out[4]);

/* The cells code point `c` takes on a terminal: 0 (a mark on the character before it), 1, or 2 (a wide one). */
int xb_cp_width(uint32_t c);
/* What the character at the start of `s` is (XB_CP_NONE for an empty string). */
int xb_cp_kind(const xb_codepage *cp, const char *s, size_t len);
/* Changes the case of the characters with a byte above 0x7F in place: the string keeps its length. */
void xb_cp_change_case(const xb_codepage *cp, char *s, size_t len, int upper);
/* The characters of `s`; the byte offset after the first `chars` of them (`len` when it has fewer). */
size_t xb_cp_count(const xb_codepage *cp, const char *s, size_t len);
size_t xb_cp_offset(const xb_codepage *cp, const char *s, size_t len, size_t chars);

#endif

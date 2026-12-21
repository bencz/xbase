/* Byte-level text work of the runtime (the rules the compiler shares, such as letter case and blanks, are in
 * xbrt.h). */
#ifndef XB_TEXT_H
#define XB_TEXT_H

#include <stddef.h>
#include <string.h>

/* A growing run of bytes (core/text.c): `p` is the caller's storage of `cap` bytes until it grows onto the heap
 * (`heap`); {0} starts one empty. xb_buffer_free frees what it allocated. */
typedef struct xb_buffer {
  char *p;
  size_t len, cap;
  int heap;
} xb_buffer;

void xb_buffer_put(xb_buffer *b, const char *p, size_t n);
void xb_buffer_free(xb_buffer *b);
/* xb_buffer_put for a size the program chose: 0, the buffer as it was, when no memory holds the bytes (no end). */
int xb_buffer_try_put(xb_buffer *b, const char *p, size_t n);
/* xb_buffer_try_put, without the call while the bytes fit (a writer of many small pieces: JSON's). */
static inline int xb_buffer_add(xb_buffer *b, const char *p, size_t n) {
  if (b->cap - b->len < n) return xb_buffer_try_put(b, p, n);
  if (n) memcpy(b->p + b->len, p, n); /* none: no memory to copy from (p may be NULL) */
  b->len += n;
  return 1;
}

/* The hexadecimal digit of `v` (0 to 15): a letter in upper case (`upper`) or lower case. */
static inline char xb_hex_char(unsigned v, int upper) {
  return (char)(v < 10 ? '0' + v : (upper ? 'A' : 'a') + v - 10);
}

/* A hexadecimal digit's value (either letter case), -1 for another character. */
static inline int xb_hex_digit(char c) {
  if (c >= '0' && c <= '9') return c - '0';
  if (c >= 'A' && c <= 'F') return c - 'A' + 10;
  if (c >= 'a' && c <= 'f') return c - 'a' + 10;
  return -1;
}

/* What a buffer for a write of a few values (the console's, a device's) holds in place before it grows. */
#define XB_TEXT_IN_PLACE 256u

/* The `len` bytes at `a`, letters in any case, are the name `upper` (upper case, NUL-terminated). */
int xb_name_is(const char *a, size_t len, const char *upper);

/* The `len` bytes at `p`, as they are or with their letters in upper case, in memory of their own (malloc'ed, NUL
 * ended). */
char *xb_text_dup(const char *p, size_t len);
char *xb_upper_dup(const char *p, size_t len);

/* Whether the `len` bytes of `s` match `mask` (`maskLen` bytes: `*` any run of bytes, `?` one byte, another byte
 * itself): all of them, or with XB_WILD_PREFIX the bytes up to where the mask is used up (ordWildSeek()'s keys);
 * ASCII letters' case aside with XB_WILD_NOCASE (DOS names). */
#define XB_WILD_NOCASE 1
#define XB_WILD_PREFIX 2
int xb_wild_match(const char *s, size_t len, const char *mask, size_t maskLen, int how);

#endif

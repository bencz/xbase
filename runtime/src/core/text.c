#include "xbrt_int.h"

#include <stdlib.h>
#include <string.h>

int xb_buffer_try_put(xb_buffer *b, const char *p, size_t n) {
  if (b->cap - b->len < n) {
    if (n > SIZE_MAX - b->len) return 0;
    size_t need = b->len + n, cap = b->cap ? b->cap : 64;
    while (cap < need) cap = cap > SIZE_MAX / 2 ? need : cap * 2;
    char *grown = b->heap ? realloc(b->p, cap) : malloc(cap);
    if (!grown) return 0;
    if (!b->heap && b->len) memcpy(grown, b->p, b->len);
    b->p = grown;
    b->cap = cap;
    b->heap = 1;
  }
  if (n) memcpy(b->p + b->len, p, n);
  b->len += n;
  return 1;
}

void xb_buffer_put(xb_buffer *b, const char *p, size_t n) {
  if (!xb_buffer_try_put(b, p, n)) xb_gc_fatal("out of memory");
}

void xb_buffer_free(xb_buffer *b) {
  if (b->heap) free(b->p);
}

char *xb_text_dup(const char *p, size_t len) {
  char *copy = malloc(len + 1);
  if (!copy) xb_gc_fatal("out of memory");
  memcpy(copy, p, len);
  copy[len] = '\0';
  return copy;
}

char *xb_upper_dup(const char *p, size_t len) {
  char *upper = malloc(len + 1);
  if (!upper) xb_gc_fatal("out of memory");
  for (size_t i = 0; i < len; ++i) upper[i] = xb_ascii_upper(p[i]);
  upper[len] = '\0';
  return upper;
}

int xb_name_is(const char *a, size_t len, const char *upper) {
  for (size_t i = 0; i < len; ++i)
    if (xb_ascii_upper(a[i]) != upper[i] || !upper[i]) return 0;
  return upper[len] == '\0';
}

int xb_wild_match(const char *s, size_t len, const char *mask, size_t maskLen, int how) {
  size_t n = 0, m = 0, starAt = 0, afterStar = 0;
  int star = 0, nocase = how & XB_WILD_NOCASE;
  while (n < len) {
    if (m == maskLen && (how & XB_WILD_PREFIX)) return 1;
    char want = m < maskLen ? mask[m] : 0;
    if (m < maskLen && want == '*') {
      star = 1;
      starAt = ++m;
      afterStar = n;
    } else if (m < maskLen &&
               (want == '?' || s[n] == want || (nocase && xb_ascii_upper(s[n]) == xb_ascii_upper(want)))) {
      ++m;
      ++n;
    } else if (star) {
      m = starAt;
      n = ++afterStar;
    } else {
      return 0;
    }
  }
  while (m < maskLen && mask[m] == '*') ++m;
  return m == maskLen;
}

/* File helpers shared by the runtime's file users (core/file.h). */
#include "core/file.h"

#include "xbrt_int.h"

#include <stdlib.h>
#include <string.h>

int64_t xb_file_read_up_to(xb_file f, void *buf, size_t n, int32_t *err) {
  size_t got = 0;
  while (got < n) {
    int64_t r = xb_platform_file_read(f, (char *)buf + got, n - got, err);
    if (r < 0) return -1;
    if (r == 0) break;
    got += (size_t)r;
  }
  return (int64_t)got;
}

int64_t xb_file_read_up_to_at(xb_file f, int64_t pos, void *buf, size_t n, int32_t *err) {
  size_t got = 0;
  while (got < n) {
    int64_t r = xb_platform_file_read_at(f, pos + (int64_t)got, (char *)buf + got, n - got, err);
    if (r < 0) return -1;
    if (r == 0) break;
    got += (size_t)r;
  }
  return (int64_t)got;
}

int xb_file_read_at(xb_file f, int64_t pos, void *buf, size_t n, int32_t *err) {
  int64_t got = xb_file_read_up_to_at(f, pos, buf, n, err);
  if (got < 0) return 0;
  if ((size_t)got < n) {
    *err = XB_FERR_FAILURE;
    return 0;
  }
  return 1;
}

void xb_file_name_parts(const char *name, size_t len, size_t *start, size_t *ext) {
  *start = len;
  while (*start > 0 && !xb_platform_path_separator(name[*start - 1])) --*start;
  *ext = len;
  for (size_t i = len; i-- > *start;)
    if (name[i] == '.') {
      *ext = i;
      break;
    }
}

/* The case of the letters from `start` to `end` of `name`: 1 all upper case, 0 any lower case, -1 no letter. */
static int letter_case(const char *name, size_t start, size_t end) {
  int letters = 0;
  for (size_t i = start; i < end; ++i) {
    if (xb_ascii_upper(name[i]) != name[i]) return 0;
    letters |= xb_ascii_lower(name[i]) != name[i];
  }
  return letters ? 1 : -1;
}

/* `len` bytes of `name`, then `extLen` bytes of `ext`, upper-cased with `upper`: malloc'ed, NUL ended. */
static char *joined(const char *name, size_t len, const char *ext, size_t extLen, int upper) {
  char *path = malloc(len + extLen + 1);
  if (!path) xb_gc_fatal("out of memory");
  memcpy(path, name, len);
  for (size_t i = 0; i < extLen; ++i) path[len + i] = upper ? xb_ascii_upper(ext[i]) : ext[i];
  path[len + extLen] = '\0';
  return path;
}

char *xb_file_path_replace_ext(const char *path, const char *ext) {
  size_t start, stem;
  xb_file_name_parts(path, strlen(path), &start, &stem);
  int upper = letter_case(path, start, stem);
  if (upper < 0) upper = letter_case(path, stem, strlen(path));
  return joined(path, stem, ext, strlen(ext), upper > 0);
}

char *xb_file_path_with_ext(const char *name, size_t len, const char *ext) {
  size_t start, stem;
  xb_file_name_parts(name, len, &start, &stem);
  return joined(name, len, ext, stem < len ? 0 : strlen(ext), letter_case(name, start, len) > 0);
}

int xb_file_copy_within(xb_file f, int64_t from, int64_t to, int64_t len, int32_t *err) {
  enum { CHUNK = 65536 };
  unsigned char *buf = malloc(CHUNK);
  if (!buf) xb_gc_fatal("out of memory");
  int ok = 1;
  for (int64_t done = 0; ok && done < len;) {
    size_t n = (size_t)(len - done < CHUNK ? len - done : CHUNK);
    ok = xb_file_read_at(f, from + done, buf, n, err) && xb_platform_file_write_at(f, to + done, buf, n, err);
    done += (int64_t)n;
  }
  free(buf);
  return ok;
}

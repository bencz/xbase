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

void xb_file_stem(const char *path, char *out, size_t max) {
  size_t start, ext, n = 0;
  xb_file_name_parts(path, strlen(path), &start, &ext);
  for (; n < max && start + n < ext; ++n) out[n] = path[start + n];
  out[n] = '\0';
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

/* `*text` (`*len` bytes) without the blanks around it. */
static void unblank(const char **text, size_t *len) {
  while (*len && **text == ' ') {
    ++*text;
    --*len;
  }
  while (*len && (*text)[*len - 1] == ' ') --*len;
}

/* `dir` (`dirLen` bytes) and `name` joined: a separator between them unless `dir` is empty or ends with one;
 * malloc'ed, NUL ended. */
static char *join(const char *dir, size_t dirLen, const char *name, size_t len) {
  size_t sep = dirLen && !xb_platform_path_separator(dir[dirLen - 1]) ? 1u : 0u;
  char *path = malloc(dirLen + sep + len + 1);
  if (!path) xb_gc_fatal("out of memory");
  memcpy(path, dir, dirLen);
  if (sep) path[dirLen] = xb_platform_dir_separator();
  memcpy(path + dirLen + sep, name, len);
  path[dirLen + sep + len] = '\0';
  return path;
}

/* Directory `i` (from 0, the empty ones not counted) of SET PATH's list in `*dir` (`*len` bytes): whether there is
 * one. */
static int path_dir(const char *list, uint32_t i, const char **dir, size_t *len) {
  for (;;) {
    size_t n = strcspn(list, ",;");
    *dir = list;
    *len = n;
    unblank(dir, len);
    if (*len && i-- == 0) return 1;
    if (!list[n]) return 0;
    list += n + 1;
  }
}

static char name_case(char c, int how) {
  return how == XB_CASE_LOWER ? xb_ascii_lower(c) : how == XB_CASE_UPPER ? xb_ascii_upper(c) : c;
}

char *xb_file_name(xb_ctx *ctx, const char *name, size_t len) {
  const xb_file_settings *f = &ctx->env->settings->file;
  char *out = malloc(len + 1);
  if (!out) xb_gc_fatal("out of memory");
  memcpy(out, name, len);
  out[len] = '\0';
  char sep = xb_platform_dir_separator();
  if (f->dirSep && f->dirSep != sep)
    for (size_t i = 0; i < len; ++i)
      if (out[i] == f->dirSep) out[i] = sep;
  if (f->fileCase != XB_CASE_MIXED || f->dirCase != XB_CASE_MIXED) {
    size_t start, ext;
    xb_file_name_parts(out, len, &start, &ext);
    for (size_t i = 0; i < len; ++i) out[i] = name_case(out[i], i < start ? f->dirCase : f->fileCase);
  }
  return out;
}

char *xb_file_place(xb_ctx *ctx, const char *name, size_t len, const char *ext, uint32_t i) {
  char *given = xb_file_name(ctx, name, len); /* its separators: whether it has a directory of its own */
  char *file = xb_file_path_with_ext(given, len, ext ? ext : "");
  free(given);
  size_t fileLen = strlen(file), start, stem;
  xb_file_name_parts(file, fileLen, &start, &stem);
  if (start) { /* a directory of its own */
    if (i > 0) {
      free(file);
      return NULL;
    }
    char *named = xb_file_name(ctx, file, fileLen);
    free(file);
    return named;
  }
  const xb_settings *s = ctx->env->settings;
  const char *dir = xb_settings_text(s, XB_SET_TEXT_DEFAULT);
  size_t dirLen = strlen(dir);
  if (i == 0) {
    unblank(&dir, &dirLen);
  } else if (!path_dir(xb_settings_text(s, XB_SET_TEXT_PATH), i - 1, &dir, &dirLen)) {
    free(file);
    return NULL;
  }
  char *path = join(dir, dirLen, file, fileLen);
  free(file);
  char *named = xb_file_name(ctx, path, strlen(path));
  free(path);
  return named;
}

char *xb_file_new_path(xb_ctx *ctx, const char *name, size_t len, const char *ext) {
  return xb_file_place(ctx, name, len, ext, 0);
}

int xb_file_exists(const char *path) {
  size_t len = strlen(path), start, ext;
  xb_file_name_parts(path, len, &start, &ext);
  char *name = malloc(len - start + 1); /* the name's spelling found is written over it */
  if (!name) xb_gc_fatal("out of memory");
  memcpy(name, path + start, len - start + 1);
  xb_dir_entry e;
  int32_t err;
  int there = xb_platform_file_info(path, name, &e, &err) && !(e.attrs & XB_FA_DIRECTORY);
  free(name);
  return there;
}

char *xb_file_found_path(xb_ctx *ctx, const char *name, size_t len, const char *ext) {
  char *first = xb_file_place(ctx, name, len, ext, 0), *path;
  /* the first place is looked at only when there are others */
  for (uint32_t i = 1; (path = xb_file_place(ctx, name, len, ext, i)) != NULL; ++i) {
    if (i == 1 && xb_file_exists(first)) {
      free(path);
      return first;
    }
    if (xb_file_exists(path)) break;
    free(path);
  }
  if (!path) return first;
  free(first);
  return path;
}

int xb_file_is(xb_file f, const char *path) {
  xb_file_id open, named;
  int32_t err = 0;
  return xb_platform_file_id(f, &open, &err) && xb_platform_path_id(path, &named, &err) &&
         xb_file_id_same(&open, &named);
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

int xb_file_move_tail(xb_file f, uint32_t size, uint32_t first, uint32_t from, uint32_t *shift, int32_t *err) {
  *shift = 0;
  int64_t src = (int64_t)from * size, to = (int64_t)first * size, end = xb_platform_file_seek(f, 0, FS_END, err);
  if (end < 0) return 0;
  int64_t len = end > src ? end - src : 0;
  if (from <= first || len > src - to) return 1; /* nothing before them, or no room: they stay */
  if (!xb_file_copy_within(f, src, to, len, err)) return 0;
  *shift = from - first;
  return 1;
}

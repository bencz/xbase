/* The platform functions that may block the thread, the same on every platform: each one runs the operating
 * system's side (os.h) through xb_blocking_run, its arguments and result in a structure, so that a collection
 * never waits for it. */
#include "platform/os.h"

#include "xbrt.h" /* xb_ascii_upper */

#include <stdlib.h>
#include <string.h>

/* Paths name files as DOS names them (platform.h): where the file system tells letter cases apart, a part of a path
 * that is not there is looked for among its directory's names apart from the case of ASCII letters. */

static int same_letters(const char *a, const char *b, size_t len) {
  for (size_t i = 0; i < len; ++i)
    if (xb_ascii_upper(a[i]) != xb_ascii_upper(b[i])) return 0;
  return 1;
}

/* The name of directory `d` equal to `part` (`len` bytes) apart from letter case, copied over it: the byte-wise
 * smallest when several are, so that the same one wins every time. Whether one was; `d` is closed. */
static int find_name(xb_dir d, char *part, size_t len) {
  char *best = malloc(len);
  int found = 0;
  const char *name;
  while (best && (name = xb_os_dir_next_name(d)) != NULL) {
    if (strlen(name) != len || !strcmp(name, ".") || !strcmp(name, "..") || !same_letters(name, part, len)) continue;
    if (!found || memcmp(name, best, len) < 0) memcpy(best, name, len);
    found = 1;
  }
  xb_os_dir_close(d);
  if (found) memcpy(part, best, len);
  free(best); /* none, without memory to look: the part as given */
  return found;
}

/* The path with each part that is not there found apart from letter case (`whole`: its last part too, else only its
 * directories): malloc'ed, the parts found as they are spelled, from the first part found nowhere on as given; NULL
 * when nothing was found otherwise spelled. */
static char *found_path(const char *path, int whole) {
  size_t len = strlen(path), start = 0;
  char *out = xb_os_names_may_differ_by_case() && len ? malloc(len + 1) : NULL;
  if (!out) return NULL;
  memcpy(out, path, len + 1);
  int changed = 0;
  while (start < len && xb_platform_path_separator(out[start])) ++start;
  while (start < len) {
    size_t end = start;
    while (end < len && !xb_platform_path_separator(out[end])) ++end;
    if (end == len && !whole) break;
    char after = out[end];
    out[end] = '\0';
    xb_file_id id;
    int32_t err;
    int there = xb_os_path_id(out, &id, &err), found = 0;
    if (!there) {
      char first = out[start];
      out[start] = '\0'; /* the directory: what comes before the part, "" for the current one */
      xb_dir d;
      int scan = xb_os_names_case_sensitive(out) && xb_os_dir_open(out, &d, &err);
      out[start] = first;
      found = scan && find_name(d, out + start, end - start);
      changed |= found;
    }
    out[end] = after;
    if (!there && !found) break;
    start = end;
    while (start < len && xb_platform_path_separator(out[start])) ++start;
  }
  if (changed) return out;
  free(out);
  return NULL;
}

/* An operation on a file that must be there failed with `err`: the path found otherwise spelled to try again, or NULL
 * (not found: 2; path not found: 3). */
static char *found_after(const char *path, int32_t err) {
  return err == 2 || err == XB_FERR_PATH ? found_path(path, 1) : NULL;
}

/* A file about to be made: the one there otherwise spelled, which it is (malloc'ed), or NULL. */
static char *found_before(const char *path) {
  xb_file_id id;
  int32_t err;
  return xb_os_names_may_differ_by_case() && !xb_os_path_id(path, &id, &err) ? found_path(path, 1) : NULL;
}

typedef struct os_path_found {
  const char *path;
  char *r;
} os_path_found;

static void run_path_found(void *p) {
  os_path_found *a = p;
  a->r = found_before(a->path);
}

char *xb_platform_path_found(const char *path) {
  os_path_found a = {path, NULL};
  xb_blocking_run(run_path_found, &a);
  return a.r;
}

typedef struct os_file_open {
  const char *path;
  int32_t mode;
  xb_file *f;
  int32_t *err;
  int r;
} os_file_open;

static void run_file_open(void *p) {
  os_file_open *a = p;
  a->r = xb_os_file_open(a->path, a->mode, a->f, a->err);
  char *found = a->r ? NULL : found_after(a->path, *a->err);
  if (found) a->r = xb_os_file_open(found, a->mode, a->f, a->err);
  free(found);
}

int xb_platform_file_open(const char *path, int32_t mode, xb_file *f, int32_t *err) {
  os_file_open a = {path, mode, f, err, 0};
  xb_blocking_run(run_file_open, &a);
  return a.r;
}

typedef struct os_file_open_always {
  const char *path;
  int32_t mode;
  xb_file *f;
  int32_t *err;
  int r;
} os_file_open_always;

static void run_file_open_always(void *p) {
  os_file_open_always *a = p;
  char *found = found_before(a->path);
  a->r = xb_os_file_open_always(found ? found : a->path, a->mode, a->f, a->err);
  free(found);
}

int xb_platform_file_open_always(const char *path, int32_t mode, xb_file *f, int32_t *err) {
  os_file_open_always a = {path, mode, f, err, 0};
  xb_blocking_run(run_file_open_always, &a);
  return a.r;
}

typedef struct os_file_regular {
  const char *root;
  const char *rel;
  int linked;
  xb_file *f;
  xb_file_id *id;
  int32_t *err;
  int r;
} os_file_regular;

/* Whether `rel` is names between '/', none empty, "." or "..": a path that stays beneath its root. */
static int names_beneath(const char *rel) {
  for (const char *name = rel;; ++name) {
    size_t len = strcspn(name, "/");
    if (len == 0 || (len == 1 && name[0] == '.') || (len == 2 && name[0] == '.' && name[1] == '.')) return 0;
    name += len;
    if (!*name) return 1;
  }
}

/* A path beneath a root is taken as spelled: its names are the file's own, not ones found apart from letter case. */
static void run_file_regular(void *p) {
  os_file_regular *a = p;
  if (a->root && !names_beneath(a->rel)) {
    *a->err = XB_FERR_ACCESS;
    return;
  }
  a->r = xb_os_file_regular(a->root, a->rel, a->linked, a->f, a->id, a->err);
  char *found = a->r || a->root ? NULL : found_after(a->rel, *a->err);
  if (found) a->r = xb_os_file_regular(NULL, found, 1, a->f, a->id, a->err);
  free(found);
}

int xb_platform_file_open_regular(const char *root, const char *rel, int linked, xb_file *f, int32_t *err) {
  os_file_regular a = {root, rel, linked, f, NULL, err, 0};
  xb_blocking_run(run_file_regular, &a);
  return a.r;
}

int xb_platform_path_id_regular(const char *root, const char *rel, int linked, xb_file_id *id, int32_t *err) {
  os_file_regular a = {root, rel, linked, NULL, id, err, 0};
  xb_blocking_run(run_file_regular, &a);
  return a.r;
}

typedef struct os_file_create {
  const char *path;
  int32_t attr;
  xb_file *f;
  int32_t *err;
  int r;
} os_file_create;

static void run_file_create(void *p) {
  os_file_create *a = p;
  char *found = found_before(a->path);
  a->r = xb_os_file_create(found ? found : a->path, a->attr, a->f, a->err);
  free(found);
}

int xb_platform_file_create(const char *path, int32_t attr, xb_file *f, int32_t *err) {
  os_file_create a = {path, attr, f, err, 0};
  xb_blocking_run(run_file_create, &a);
  return a.r;
}

typedef struct os_file_read {
  xb_file f;
  void *buf;
  size_t n;
  int32_t *err;
  int64_t r;
} os_file_read;

static void run_file_read(void *p) {
  os_file_read *a = p;
  a->r = xb_os_file_read(a->f, a->buf, a->n, a->err);
}

int64_t xb_platform_file_read(xb_file f, void *buf, size_t n, int32_t *err) {
  os_file_read a = {f, buf, n, err, 0};
  xb_blocking_run(run_file_read, &a);
  return a.r;
}

typedef struct os_file_write {
  xb_file f;
  const void *buf;
  size_t n;
  int32_t *err;
  int r;
} os_file_write;

static void run_file_write(void *p) {
  os_file_write *a = p;
  a->r = xb_os_file_write(a->f, a->buf, a->n, a->err);
}

int xb_platform_file_write(xb_file f, const void *buf, size_t n, int32_t *err) {
  os_file_write a = {f, buf, n, err, 0};
  xb_blocking_run(run_file_write, &a);
  return a.r;
}

typedef struct os_file_read_at {
  xb_file f;
  int64_t pos;
  void *buf;
  size_t n;
  int32_t *err;
  int64_t r;
} os_file_read_at;

static void run_file_read_at(void *p) {
  os_file_read_at *a = p;
  a->r = xb_os_file_read_at(a->f, a->pos, a->buf, a->n, a->err);
}

int64_t xb_platform_file_read_at(xb_file f, int64_t pos, void *buf, size_t n, int32_t *err) {
  os_file_read_at a = {f, pos, buf, n, err, 0};
  xb_blocking_run(run_file_read_at, &a);
  return a.r;
}

typedef struct os_file_write_at {
  xb_file f;
  int64_t pos;
  const void *buf;
  size_t n;
  int32_t *err;
  int r;
} os_file_write_at;

static void run_file_write_at(void *p) {
  os_file_write_at *a = p;
  a->r = xb_os_file_write_at(a->f, a->pos, a->buf, a->n, a->err);
}

int xb_platform_file_write_at(xb_file f, int64_t pos, const void *buf, size_t n, int32_t *err) {
  os_file_write_at a = {f, pos, buf, n, err, 0};
  xb_blocking_run(run_file_write_at, &a);
  return a.r;
}

typedef struct os_file_seek {
  xb_file f;
  int64_t offset;
  int origin;
  int32_t *err;
  int64_t r;
} os_file_seek;

static void run_file_seek(void *p) {
  os_file_seek *a = p;
  a->r = xb_os_file_seek(a->f, a->offset, a->origin, a->err);
}

int64_t xb_platform_file_seek(xb_file f, int64_t offset, int origin, int32_t *err) {
  os_file_seek a = {f, offset, origin, err, 0};
  xb_blocking_run(run_file_seek, &a);
  return a.r;
}

typedef struct os_file_truncate {
  xb_file f;
  int64_t size;
  int32_t *err;
  int r;
} os_file_truncate;

static void run_file_truncate(void *p) {
  os_file_truncate *a = p;
  a->r = xb_os_file_truncate(a->f, a->size, a->err);
}

int xb_platform_file_truncate(xb_file f, int64_t size, int32_t *err) {
  os_file_truncate a = {f, size, err, 0};
  xb_blocking_run(run_file_truncate, &a);
  return a.r;
}

typedef struct os_file_handle { /* an operation on a file that takes nothing else: close, sync */
  xb_file f;
  int32_t *err;
  int r;
} os_file_handle;

static void run_file_close(void *p) {
  os_file_handle *a = p;
  a->r = xb_os_file_close(a->f, a->err);
}

int xb_platform_file_close(xb_file f, int32_t *err) {
  os_file_handle a = {f, err, 0};
  xb_blocking_run(run_file_close, &a);
  return a.r;
}

static void run_file_sync(void *p) {
  os_file_handle *a = p;
  a->r = xb_os_file_sync(a->f, a->err);
}

int xb_platform_file_sync(xb_file f, int32_t *err) {
  os_file_handle a = {f, err, 0};
  xb_blocking_run(run_file_sync, &a);
  return a.r;
}

typedef struct os_file_share {
  xb_file f;
  int kind;
  int32_t *err;
  int r;
} os_file_share;

static void run_file_share(void *p) {
  os_file_share *a = p;
  a->r = xb_os_file_share(a->f, a->kind, a->err);
}

int xb_platform_file_share(xb_file f, int kind, int32_t *err) {
  os_file_share a = {f, kind, err, 0};
  xb_blocking_run(run_file_share, &a);
  return a.r;
}

typedef struct os_file_lock {
  xb_file f;
  uint64_t pos;
  uint64_t len;
  int kind;
  int32_t *err;
  int r;
} os_file_lock;

static void run_file_lock(void *p) {
  os_file_lock *a = p;
  a->r = xb_os_file_lock(a->f, a->pos, a->len, a->kind, a->err);
}

int xb_platform_file_lock(xb_file f, uint64_t pos, uint64_t len, int kind, int32_t *err) {
  os_file_lock a = {f, pos, len, kind, err, 0};
  xb_blocking_run(run_file_lock, &a);
  return a.r;
}

typedef struct os_file_id {
  xb_file f;
  xb_file_id *id;
  int32_t *err;
  int r;
} os_file_id;

static void run_file_id(void *p) {
  os_file_id *a = p;
  a->r = xb_os_file_id(a->f, a->id, a->err);
}

int xb_platform_file_id(xb_file f, xb_file_id *id, int32_t *err) {
  os_file_id a = {f, id, err, 0};
  xb_blocking_run(run_file_id, &a);
  return a.r;
}

typedef struct os_path_id {
  const char *path;
  xb_file_id *id;
  int32_t *err;
  int r;
} os_path_id;

static void run_path_id(void *p) {
  os_path_id *a = p;
  a->r = xb_os_path_id(a->path, a->id, a->err);
  char *found = a->r ? NULL : found_after(a->path, *a->err);
  if (found) a->r = xb_os_path_id(found, a->id, a->err);
  free(found);
}

int xb_platform_path_id(const char *path, xb_file_id *id, int32_t *err) {
  os_path_id a = {path, id, err, 0};
  xb_blocking_run(run_path_id, &a);
  return a.r;
}

typedef struct os_file_erase {
  const char *path;
  int32_t *err;
  int r;
} os_file_erase;

static void run_file_erase(void *p) {
  os_file_erase *a = p;
  a->r = xb_os_file_erase(a->path, a->err);
  char *found = a->r ? NULL : found_after(a->path, *a->err);
  if (found) a->r = xb_os_file_erase(found, a->err);
  free(found);
}

int xb_platform_file_erase(const char *path, int32_t *err) {
  os_file_erase a = {path, err, 0};
  xb_blocking_run(run_file_erase, &a);
  return a.r;
}

typedef struct os_file_rename {
  const char *from;
  const char *to;
  int32_t *err;
  int r;
} os_file_rename;

static void run_file_rename(void *p) {
  os_file_rename *a = p;
  xb_file_id fromId, toId;
  int32_t err;
  int fromThere = xb_os_path_id(a->from, &fromId, &err);
  char *from = fromThere ? NULL : found_path(a->from, 1);
  if (from) fromThere = xb_os_path_id(from, &fromId, &err);
  /* A new name that is another file otherwise spelled is one that exists (5); the same file's: its case changes. */
  char *other = fromThere ? found_before(a->to) : NULL, *to = other ? found_path(a->to, 0) : NULL;
  if (other && xb_os_path_id(other, &toId, &err) && !xb_file_id_same(&toId, &fromId)) {
    *a->err = 5;
    a->r = 0;
  } else {
    a->r = xb_os_file_rename(from ? from : a->from, to ? to : a->to, a->err);
  }
  free(from);
  free(other);
  free(to);
}

int xb_platform_file_rename(const char *from, const char *to, int32_t *err) {
  os_file_rename a = {from, to, err, 0};
  xb_blocking_run(run_file_rename, &a);
  return a.r;
}

typedef struct os_file_info {
  const char *path;
  char *name;
  xb_dir_entry *e;
  int32_t *err;
  int r;
} os_file_info;

static void run_file_info(void *p) {
  os_file_info *a = p;
  a->r = xb_os_file_info(a->path, a->name, a->e, a->err);
  char *found = a->r ? NULL : found_after(a->path, *a->err);
  if (found) { /* the entry's name as it is spelled: the last part found, as long as the one given */
    size_t len = strlen(found);
    memcpy(a->name, found + len - strlen(a->name), strlen(a->name));
    a->r = xb_os_file_info(found, a->name, a->e, a->err);
  }
  free(found);
}

int xb_platform_file_info(const char *path, char *name, xb_dir_entry *e, int32_t *err) {
  os_file_info a = {path, name, e, err, 0};
  xb_blocking_run(run_file_info, &a);
  return a.r;
}

typedef struct os_dir_open {
  const char *path;
  xb_dir *d;
  int32_t *err;
  int r;
} os_dir_open;

static void run_dir_open(void *p) {
  os_dir_open *a = p;
  a->r = xb_os_dir_open(a->path, a->d, a->err);
  char *found = a->r ? NULL : found_after(a->path, *a->err);
  if (found) a->r = xb_os_dir_open(found, a->d, a->err);
  free(found);
}

int xb_platform_dir_open(const char *path, xb_dir *d, int32_t *err) {
  os_dir_open a = {path, d, err, 0};
  xb_blocking_run(run_dir_open, &a);
  return a.r;
}

typedef struct os_dir_next {
  xb_dir d;
  xb_dir_entry *e;
  int r;
} os_dir_next;

static void run_dir_next(void *p) {
  os_dir_next *a = p;
  a->r = xb_os_dir_next(a->d, a->e);
}

int xb_platform_dir_next(xb_dir d, xb_dir_entry *e) {
  os_dir_next a = {d, e, 0};
  xb_blocking_run(run_dir_next, &a);
  return a.r;
}

static void run_dir_close(void *d) { xb_os_dir_close(d); }

void xb_platform_dir_close(xb_dir d) { xb_blocking_run(run_dir_close, d); }

typedef struct os_cwd {
  int32_t *err;
  char *r;
} os_cwd;

static void run_cwd(void *p) {
  os_cwd *a = p;
  a->r = xb_os_cwd(a->err);
}

char *xb_platform_cwd(int32_t *err) {
  os_cwd a = {err, NULL};
  xb_blocking_run(run_cwd, &a);
  return a.r;
}

typedef struct os_chdir {
  const char *path;
  int32_t *err;
  int r;
} os_chdir;

static void run_chdir(void *p) {
  os_chdir *a = p;
  a->r = xb_os_chdir(a->path, a->err);
  char *found = a->r ? NULL : found_after(a->path, *a->err);
  if (found) a->r = xb_os_chdir(found, a->err);
  free(found);
}

int xb_platform_chdir(const char *path, int32_t *err) {
  os_chdir a = {path, err, 0};
  xb_blocking_run(run_chdir, &a);
  return a.r;
}

typedef struct os_dir_change {
  const char *path;
  int32_t *err;
  int r;
} os_dir_change;

static void run_dir_make(void *p) {
  os_dir_change *a = p;
  char *found = found_before(a->path);
  a->r = xb_os_dir_make(found ? found : a->path, a->err);
  free(found);
}

int xb_platform_dir_make(const char *path, int32_t *err) {
  os_dir_change a = {path, err, 0};
  xb_blocking_run(run_dir_make, &a);
  return a.r;
}

static void run_dir_remove(void *p) {
  os_dir_change *a = p;
  a->r = xb_os_dir_remove(a->path, a->err);
  char *found = a->r ? NULL : found_after(a->path, *a->err);
  if (found) a->r = xb_os_dir_remove(found, a->err);
  free(found);
}

int xb_platform_dir_remove(const char *path, int32_t *err) {
  os_dir_change a = {path, err, 0};
  xb_blocking_run(run_dir_remove, &a);
  return a.r;
}

typedef struct os_disk_free {
  int drive;
  int64_t *bytes;
  int32_t *err;
  int r;
} os_disk_free;

static void run_disk_free(void *p) {
  os_disk_free *a = p;
  a->r = xb_os_disk_free(a->drive, a->bytes, a->err);
}

int xb_platform_disk_free(int drive, int64_t *bytes, int32_t *err) {
  os_disk_free a = {drive, bytes, err, 0};
  xb_blocking_run(run_disk_free, &a);
  return a.r;
}

static void run_flush(void *stream) { fflush(stream); }

void xb_platform_flush(FILE *stream) { xb_blocking_run(run_flush, stream); }

typedef struct os_run {
  const char *command;
  int r;
} os_run;

static void run_command(void *p) {
  os_run *a = p;
  a->r = xb_os_run(a->command);
}

int xb_platform_run(const char *command) {
  xb_platform_flush(stdout); /* what the program wrote comes before what the command writes */
  os_run a = {command, -1};
  xb_sleeping_run(run_command, &a);
  return a.r;
}

typedef struct os_input_read {
  void *buf;
  size_t n;
  int64_t ns, r;
} os_input_read;

static void run_input_read(void *p) {
  os_input_read *a = p;
  a->r = xb_os_input_read(a->buf, a->n, a->ns);
}

int64_t xb_platform_input_read(void *buf, size_t n, int64_t ns) {
  os_input_read a = {buf, n, ns, -1};
  xb_sleeping_run(run_input_read, &a);
  return a.r;
}

typedef struct os_console_read {
  xb_console_event *events;
  size_t n;
  int64_t ns, r;
} os_console_read;

static void run_console_read(void *p) {
  os_console_read *a = p;
  a->r = xb_os_console_read(a->events, a->n, a->ns);
}

int64_t xb_platform_console_read(xb_console_event *events, size_t n, int64_t ns) {
  os_console_read a = {events, n, ns, -1};
  xb_sleeping_run(run_console_read, &a);
  return a.r;
}

typedef struct os_spool {
  xb_spool *out, s;
  const void *buf;
  size_t n;
  int32_t *err;
  int r;
} os_spool;

static void run_spool_open(void *p) {
  os_spool *a = p;
  a->r = xb_os_spool_open(a->out, a->err);
}

int xb_platform_spool_open(xb_spool *s, int32_t *err) {
  os_spool a = {s, NULL, NULL, 0, err, 0};
  xb_blocking_run(run_spool_open, &a);
  return a.r;
}

static void run_spool_write(void *p) {
  os_spool *a = p;
  a->r = xb_os_spool_write(a->s, a->buf, a->n, a->err);
}

int xb_platform_spool_write(xb_spool s, const void *buf, size_t n, int32_t *err) {
  os_spool a = {NULL, s, buf, n, err, 0};
  xb_blocking_run(run_spool_write, &a);
  return a.r;
}

static void run_spool_end(void *p) {
  os_spool *a = p;
  a->r = xb_os_spool_end(a->s);
}

int xb_platform_spool_end(xb_spool s) {
  os_spool a = {NULL, s, NULL, 0, NULL, 0};
  xb_blocking_run(run_spool_end, &a);
  return a.r;
}

static void run_spool_ready(void *p) {
  os_spool *a = p;
  a->r = xb_os_spool_ready();
}

int xb_platform_spool_ready(void) {
  os_spool a = {NULL, NULL, NULL, 0, NULL, 0};
  xb_blocking_run(run_spool_ready, &a);
  return a.r;
}

typedef struct os_socket_wait {
  xb_socket s;
  int write;
  int64_t ns;
  xb_sock_error *err;
  int r;
} os_socket_wait;

static void run_socket_wait(void *p) {
  os_socket_wait *a = p;
  a->r = xb_os_socket_wait(a->s, a->write, a->ns, a->err);
}

int xb_platform_socket_wait(xb_socket s, int write, int64_t ns, xb_sock_error *err) {
  os_socket_wait a = {s, write, ns, err, -1};
  xb_sleeping_run(run_socket_wait, &a);
  return a.r;
}

typedef struct os_resolve {
  const char *host;
  int family, kind;
  xb_sockaddr *out;
  uint32_t max, *count;
  xb_sock_error *err;
  int r;
} os_resolve;

static void run_resolve(void *p) {
  os_resolve *a = p;
  a->r = xb_os_resolve(a->host, a->family, a->kind, a->out, a->max, a->count, a->err);
}

int xb_platform_resolve(const char *host, int family, int kind, xb_sockaddr *out, uint32_t max, uint32_t *count,
                        xb_sock_error *err) {
  os_resolve a = {host, family, kind, out, max, count, err, 0};
  xb_sleeping_run(run_resolve, &a);
  return a.r;
}

static void run_socket_close(void *p) { xb_os_socket_close(*(xb_socket *)p); }

void xb_platform_socket_close(xb_socket s) {
  if (s != XB_SOCKET_NONE) xb_blocking_run(run_socket_close, &s);
}

typedef struct os_poller_wait {
  xb_poller p;
  xb_poll_event *events;
  int max;
  int64_t ns;
  int r;
} os_poller_wait;

static void run_poller_wait(void *p) {
  os_poller_wait *a = p;
  a->r = xb_os_poller_wait(a->p, a->events, a->max, a->ns);
}

int xb_platform_poller_wait(xb_poller p, xb_poll_event *events, int max, int64_t ns) {
  if (ns == 0) return xb_os_poller_wait(p, events, max, 0); /* a look: no wait to hand over */
  os_poller_wait a = {p, events, max, ns, 0};
  xb_sleeping_run(run_poller_wait, &a);
  return a.r;
}

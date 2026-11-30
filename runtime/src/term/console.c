/* The console's destinations (term/console.h, docs/terminal.md#the-consoles-destinations). */
#include "term/console.h"

#include "term/screen.h"

#include "xbrt_int.h"

#include "core/codepage.h"
#include "core/error.h"
#include "core/file.h"
#include "core/shared_file.h"
#include "platform/atomic.h"
#include "fileio.ch"

#include <stdlib.h>
#include <string.h>

/* The sharing violation (FError() 32) that making anew a file the console writes to is: it would empty it. */
#define FERR_SHARING 32

typedef struct console_file {
  xb_file f;
  char *path;       /* NULL: none open */
  const void *flow; /* a TO FILE file's: the environment of the flow it is for */
} console_file;

static struct {
  int screen, alternate; /* SET CONSOLE (on at the start), SET ALTERNATE */
  console_file alt;
  console_file *toFile; /* the TO FILE files, the newest last: a flow's output goes to its newest */
  size_t toFileLen, toFileCap;
  uint32_t toFileCount; /* toFileLen, read without the lock where none is the common case (xb_console_flow_end) */
} console = {1, 0, {0, NULL, NULL}, NULL, 0, 0, 0};

/* Writes what it can: a file that fails to take its text loses it, as the screen's output would. */
static void put(const console_file *file, const char *text, size_t len) {
  int32_t err = 0;
  if (len) xb_platform_file_write(file->f, text, len, &err);
}

static void put_line(const console_file *file, int newLine, const char *text, size_t len) {
  if (newLine) {
    const char *eol = xb_platform_eol();
    put(file, eol, strlen(eol));
  }
  put(file, text, len);
}

/* The flow's newest TO FILE file, NULL for none. */
static const console_file *flow_file(const void *flow) {
  for (size_t k = console.toFileLen; k-- > 0;)
    if (console.toFile[k].flow == flow) return &console.toFile[k];
  return NULL;
}

void xb_console_write_locked(const xb_codepage *cp, const void *flow, int newLine, const char *text, size_t len) {
  if (console.screen) {
    if (newLine) xb_term_screen_locked(cp, "\n", 1);
    xb_term_screen_locked(cp, text, len);
  }
  if (console.alternate && console.alt.path) put_line(&console.alt, newLine, text, len);
  const console_file *file = console.toFileLen ? flow_file(flow) : NULL;
  if (file) put_line(file, newLine, text, len);
}

static void close_file(console_file *file) {
  if (!file->path) return;
  int32_t err = 0;
  char end = XB_TEXT_EOF;
  xb_platform_file_write(file->f, &end, 1, &err);
  xb_shared_plain_close(file->f, &err);
  free(file->path);
  file->path = NULL;
}

/* An existing file opened to be appended to, its position at its end, before a Ctrl-Z that ends it; else made. */
static int open_additive(const char *path, xb_file *f, int32_t *err) {
  if (!xb_shared_plain_open(path, FO_READWRITE, f, err)) return *err == 2 && xb_shared_plain_create(path, 0, f, err);
  int64_t end = xb_platform_file_seek(*f, 0, FS_END, err);
  char last = 0;
  if (end > 0 && xb_platform_file_read_at(*f, end - 1, &last, 1, err) == 1 && last == XB_TEXT_EOF) --end;
  if (end >= 0 && xb_platform_file_seek(*f, end, FS_SET, err) == end) return 1;
  int32_t ignored;
  xb_shared_plain_close(*f, &ignored);
  return 0;
}

static int same_file(const console_file *file, const xb_file_id *id) {
  xb_file_id its;
  int32_t err;
  return file->path && xb_platform_file_id(file->f, &its, &err) && its.volume == id->volume && its.index == id->index;
}

/* Whether `path` names a file the console writes to (`except` aside). */
static int writes_to(const char *path, const console_file *except) {
  xb_file_id id;
  int32_t err;
  if (!xb_platform_path_id(path, &id, &err)) return 0;
  if (&console.alt != except && same_file(&console.alt, &id)) return 1;
  for (size_t k = 0; k < console.toFileLen; ++k)
    if (&console.toFile[k] != except && same_file(&console.toFile[k], &id)) return 1;
  return 0;
}

/* Opens `path` into `file` (which holds none): made anew, unless `additive`; a file the console writes to (`except`
 * aside) is not made anew. */
static int open_file(console_file *file, const char *path, int additive, const console_file *except, int32_t *err) {
  xb_file f;
  if (!additive && writes_to(path, except)) {
    *err = FERR_SHARING;
    return 0;
  }
  if (!(additive ? open_additive(path, &f, err) : xb_shared_plain_create(path, 0, &f, err))) return 0;
  size_t len = strlen(path);
  file->path = malloc(len + 1);
  if (!file->path) xb_gc_fatal("out of memory");
  memcpy(file->path, path, len + 1);
  file->f = f;
  return 1;
}

/* The flow's newest TO FILE file closed (`all`: every one of the flow's). */
static void close_flow_files(const void *flow, int all) {
  for (size_t k = console.toFileLen; k-- > 0;) {
    if (console.toFile[k].flow != flow) continue;
    close_file(&console.toFile[k]);
    memmove(&console.toFile[k], &console.toFile[k + 1], (console.toFileLen - k - 1) * sizeof *console.toFile);
    --console.toFileLen;
    if (!all) break;
  }
  xb_atomic_store32(&console.toFileCount, (uint32_t)console.toFileLen, XB_RELEASE);
}

static int push_flow_file(const void *flow, const char *path, int32_t *err) {
  console_file file = {0, NULL, flow};
  if (!open_file(&file, path, 0, NULL, err)) return 0;
  if (console.toFileLen == console.toFileCap) {
    size_t cap = console.toFileCap ? console.toFileCap * 2 : 4;
    console_file *grown = realloc(console.toFile, cap * sizeof *grown);
    if (!grown) xb_gc_fatal("out of memory");
    console.toFile = grown;
    console.toFileCap = cap;
  }
  console.toFile[console.toFileLen++] = file;
  xb_atomic_store32(&console.toFileCount, (uint32_t)console.toFileLen, XB_RELEASE);
  return 1;
}

/* The operations on the destinations, each under the output lock as a blocking operation. */
typedef enum {
  OP_SCREEN,
  OP_ALTERNATE,
  OP_ALT_OPEN,
  OP_TO_FILE_OPEN,
  OP_TO_FILE_CLOSE,
  OP_FLOW_END,
  OP_ALT_PATH,
  OP_WRITES_TO,
  OP_END
} op_kind;

typedef struct console_op {
  op_kind kind;
  int value; /* a flag to set (-1: none), or `additive` */
  const char *path;
  const void *flow;
  int32_t *err;
  int r;
  char *copy; /* OP_ALT_PATH's answer */
} console_op;

static void run_op(void *p) {
  console_op *op = p;
  xb_output_lock();
  switch (op->kind) {
  case OP_SCREEN:
    op->r = console.screen;
    if (op->value >= 0) console.screen = op->value;
    break;
  case OP_ALTERNATE:
    op->r = console.alternate;
    if (op->value >= 0) console.alternate = op->value;
    break;
  case OP_ALT_OPEN:
    close_file(&console.alt);
    op->r = !op->path || open_file(&console.alt, op->path, op->value, &console.alt, op->err);
    break;
  case OP_TO_FILE_OPEN: op->r = push_flow_file(op->flow, op->path, op->err); break;
  case OP_TO_FILE_CLOSE: close_flow_files(op->flow, 0); break;
  case OP_FLOW_END: close_flow_files(op->flow, 1); break;
  case OP_ALT_PATH:
    if (console.alt.path) {
      size_t len = strlen(console.alt.path);
      op->copy = malloc(len + 1);
      if (!op->copy) xb_gc_fatal("out of memory");
      memcpy(op->copy, console.alt.path, len + 1);
    }
    break;
  case OP_WRITES_TO: op->r = writes_to(op->path, NULL); break;
  case OP_END:
    close_file(&console.alt);
    for (size_t k = 0; k < console.toFileLen; ++k) close_file(&console.toFile[k]);
    console.toFileLen = 0;
    xb_atomic_store32(&console.toFileCount, 0, XB_RELEASE);
    break;
  }
  xb_output_unlock();
}

static int run(console_op op) {
  xb_blocking_run(run_op, &op);
  return op.r;
}

int xb_console_screen(int on) { return run((console_op){OP_SCREEN, on, NULL, NULL, NULL, 0, NULL}); }

int xb_console_alternate(int on) { return run((console_op){OP_ALTERNATE, on, NULL, NULL, NULL, 0, NULL}); }

/* An open of a console's file by name (`kind`: OP_ALT_OPEN, OP_TO_FILE_OPEN), with the error EG_CREATE 2013 for a file
 * that cannot be made, tried again while the error block says so. */
static int open_named(xb_ctx *ctx, const char *frame, op_kind kind, const char *name, size_t len, int additive) {
  int32_t err = 0;
  const char *nul = memchr(name, 0, len);
  if (nul) len = (size_t)(nul - name);
  if (!len) {
    if (kind == OP_ALT_OPEN) run((console_op){OP_ALT_OPEN, 0, NULL, NULL, &err, 0, NULL});
    return 0;
  }
  char *path = xb_file_path_with_ext(name, len, ".txt");
  int opened = 0;
  for (uint16_t tries = 1; !opened; ++tries) {
    opened = run((console_op){kind, additive, path, ctx->env, &err, 0, NULL});
    if (!opened && xb_error_file(ctx, frame, EG_CREATE, 2013, path, err, tries) != 2) break;
  }
  free(path);
  return opened;
}

int xb_console_alternate_open(xb_ctx *ctx, const char *frame, const char *name, size_t len, int additive) {
  return open_named(ctx, frame, OP_ALT_OPEN, name, len, additive);
}

char *xb_console_alternate_path(void) {
  console_op op = {OP_ALT_PATH, -1, NULL, NULL, NULL, 0, NULL};
  xb_blocking_run(run_op, &op);
  return op.copy;
}

int xb_console_to_file_open(xb_ctx *ctx, const char *frame, const char *name, size_t len) {
  return open_named(ctx, frame, OP_TO_FILE_OPEN, name, len, 0);
}

void xb_console_to_file_close(const void *flow) {
  run((console_op){OP_TO_FILE_CLOSE, -1, NULL, flow, NULL, 0, NULL});
}

void xb_console_flow_end(const void *flow) {
  if (xb_atomic_load32(&console.toFileCount, XB_ACQUIRE))
    run((console_op){OP_FLOW_END, -1, NULL, flow, NULL, 0, NULL});
}

int xb_console_writes_to(const char *path) { return run((console_op){OP_WRITES_TO, -1, path, NULL, NULL, 0, NULL}); }

void xb_console_end(void) { run((console_op){OP_END, -1, NULL, NULL, NULL, 0, NULL}); }

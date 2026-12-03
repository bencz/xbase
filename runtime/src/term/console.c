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
  int printer;      /* a TO PRINTER clause's: no file, the flow's output to the printer */
} console_file;

/* The printer, the program's: SET PRINTER (the console's output goes to it too), SET DEVICE TO PRINTER (@ SAY's goes
 * to it instead of the screen), the file of SET PRINTER TO (none: the default printer, whose job opens at its first
 * byte; `failed` when it could not, until SET PRINTER TO), and where its head is (PRow(), PCol()), SET MARGIN. */
typedef struct printer {
  int on, device, failed;
  console_file file;
  xb_spool spool;
  int32_t row, col, margin;
} printer;

static struct {
  int screen, alternate; /* SET CONSOLE (on at the start), SET ALTERNATE */
  console_file alt;
  console_file *toFile; /* the TO FILE files, the newest last: a flow's output goes to its newest */
  size_t toFileLen, toFileCap;
  uint32_t toFileCount; /* toFileLen, read without the lock where none is the common case (xb_console_flow_end) */
  printer prn;
} console = {1, 0, {0, NULL, NULL, 0}, NULL, 0, 0, 0, {0, 0, 0, {0, NULL, NULL, 0}, NULL, 0, 0, 0}};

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

/* The flow's newest TO FILE file, NULL for none; whether a TO PRINTER clause of the flow is open. */
static const console_file *flow_file(const void *flow) {
  for (size_t k = console.toFileLen; k-- > 0;)
    if (console.toFile[k].flow == flow && !console.toFile[k].printer) return &console.toFile[k];
  return NULL;
}

static int flow_prints(const void *flow) {
  for (size_t k = console.toFileLen; k-- > 0;)
    if (console.toFile[k].flow == flow && console.toFile[k].printer) return 1;
  return 0;
}

/* The farthest row, column and margin the printer's head goes to (Clipper's are 16-bit numbers): beyond them a move
 * would only flood the output. */
#define PRINTER_MAX 65535

static int32_t print_limit(int32_t n) { return n < 0 ? 0 : n > PRINTER_MAX ? PRINTER_MAX : n; }

/* The printer's bytes: to its file, else to the default printer's job (opened at the first byte); what it does not
 * take is lost, as on a printer that is not there. */
static void print_bytes(const char *p, size_t n) {
  printer *prn = &console.prn;
  int32_t err = 0;
  if (!n) return;
  if (prn->file.path) {
    xb_platform_file_write(prn->file.f, p, n, &err);
    return;
  }
  if (!prn->spool && !prn->failed) prn->failed = !xb_platform_spool_open(&prn->spool, &err);
  if (prn->spool) xb_platform_spool_write(prn->spool, p, n, &err);
}

static void print_blanks(int32_t n) {
  static const char blanks[] = "                                                                                "
                               "                                                                                ";
  for (; n > 0; n -= (int32_t)(sizeof blanks - 1))
    print_bytes(blanks, n < (int32_t)(sizeof blanks - 1) ? (size_t)n : sizeof blanks - 1);
}

/* A printer's new line is CR LF, whatever the system's (the printers' protocol, as in Clipper). */
static void print_new_line(void) {
  print_bytes("\r\n", 2);
  if (console.prn.row < INT32_MAX) ++console.prn.row;
  console.prn.col = 0;
}

static void print_text(const xb_codepage *cp, const char *text, size_t len) {
  print_bytes(text, len);
  size_t chars = xb_cp_count(cp, text, len);
  console.prn.col = chars > (size_t)(INT32_MAX - console.prn.col) ? INT32_MAX : console.prn.col + (int32_t)chars;
}

/* The console's output on the printer: a new line (and the margin's blanks), then the text. */
static void print_line(const xb_codepage *cp, int newLine, const char *text, size_t len) {
  if (newLine) {
    print_new_line();
    print_blanks(console.prn.margin);
    console.prn.col = console.prn.margin;
  }
  print_text(cp, text, len);
}

/* EJECT: a form feed and a carriage return; the head at row 0, column 0. */
static void print_eject(void) {
  print_bytes("\f\r", 2);
  console.prn.row = console.prn.col = 0;
}

/* @ SAY's move on the printer (Clipper's): a row before the head's is a new page; then new lines down to the row, and
 * to the column (the margin added) blanks, after a carriage return when the head is past it. A row or column below 0
 * is 0 (Clipper's wrap to 65535), and both stop at PRINTER_MAX. */
static void print_move(int32_t row, int32_t col) {
  printer *prn = &console.prn;
  row = print_limit(row);
  if (row < prn->row) print_eject();
  while (prn->row < row) print_new_line();
  int32_t target = print_limit(col) + prn->margin;
  if (target < prn->col) {
    print_bytes("\r", 1);
    prn->col = 0;
  }
  print_blanks(target - prn->col);
  prn->col = target;
}

void xb_console_write_locked(const xb_codepage *cp, const void *flow, int newLine, const char *text, size_t len) {
  if (console.screen) {
    if (newLine) xb_term_screen_locked(xb_screen_console_codepage(cp, "\n", 1), "\n", 1);
    xb_term_screen_locked(xb_screen_console_codepage(cp, text, len), text, len);
  }
  if (console.alternate && console.alt.path) put_line(&console.alt, newLine, text, len);
  if (console.prn.on) print_line(cp, newLine, text, len);
  if (!console.toFileLen) return;
  const console_file *file = flow_file(flow);
  if (file) put_line(file, newLine, text, len);
  if (!console.prn.on && flow_prints(flow)) print_line(cp, newLine, text, len);
}

/* The printer's file closed (as written: no end mark), or the default printer's job handed to the spooler. */
static void print_close(void) {
  printer *prn = &console.prn;
  int32_t err = 0;
  if (prn->file.path) {
    xb_shared_plain_close(prn->file.f, &err);
    free(prn->file.path);
    prn->file.path = NULL;
  }
  if (prn->spool) xb_platform_spool_end(prn->spool);
  prn->spool = NULL;
  prn->failed = 0;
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
  if (&console.prn.file != except && same_file(&console.prn.file, &id)) return 1;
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
  file->path = xb_text_dup(path, strlen(path));
  file->f = f;
  return 1;
}

/* The flow's newest TO FILE file closed (`all`: every one of the flow's). */
static void close_flow_files(const void *flow, int all) {
  for (size_t k = console.toFileLen; k-- > 0;) {
    if (console.toFile[k].flow != flow) continue;
    close_file(&console.toFile[k]); /* a TO PRINTER entry has none */
    memmove(&console.toFile[k], &console.toFile[k + 1], (console.toFileLen - k - 1) * sizeof *console.toFile);
    --console.toFileLen;
    if (!all) break;
  }
  xb_atomic_store32(&console.toFileCount, (uint32_t)console.toFileLen, XB_RELEASE);
}

/* A TO FILE file (`path`) or, with none, a TO PRINTER clause, the flow's newest. */
static int push_flow_file(const void *flow, const char *path, int32_t *err) {
  console_file file = {0, NULL, flow, path == NULL};
  if (path && !open_file(&file, path, 0, NULL, err)) return 0;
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
  OP_PRINTER,
  OP_DEVICE,
  OP_MARGIN,
  OP_PRN_OPEN,
  OP_PRN_PATH,
  OP_DEV_POS,
  OP_DEV_OUT,
  OP_EJECT,
  OP_PRN_HEAD,
  OP_END
} op_kind;

typedef struct console_op {
  op_kind kind;
  int value; /* a flag or number to set (-1: none), or `additive` */
  const char *path;
  const void *flow;
  int32_t *err;
  int r;
  char *copy;            /* OP_ALT_PATH's and OP_PRN_PATH's answer */
  int32_t row, col;      /* OP_DEV_POS's, OP_PRN_HEAD's (-1: unchanged; the head's before it in them after) */
  const xb_codepage *cp; /* OP_DEV_OUT's text */
  const char *text;
  size_t len;
} console_op;

static char *path_copy(const console_file *file) {
  return file->path ? xb_text_dup(file->path, strlen(file->path)) : NULL;
}

static void run_op(void *p) {
  console_op *op = p;
  printer *prn = &console.prn;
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
  case OP_ALT_PATH: op->copy = path_copy(&console.alt); break;
  case OP_WRITES_TO: op->r = writes_to(op->path, NULL); break;
  case OP_PRINTER:
    op->r = prn->on;
    if (op->value >= 0) prn->on = op->value;
    break;
  case OP_DEVICE:
    op->r = prn->device;
    if (op->value >= 0) prn->device = op->value;
    break;
  case OP_MARGIN:
    op->r = prn->margin;
    if (op->value >= 0) prn->margin = print_limit(op->value);
    break;
  case OP_PRN_OPEN: /* the file a SET PRINTER TO names, or none (the default printer) */
    print_close();
    op->r = !op->path || open_file(&prn->file, op->path, op->value, &prn->file, op->err);
    prn->failed = !op->r; /* never the default printer instead of a file named: what is printed is lost */
    break;
  case OP_PRN_PATH: op->copy = path_copy(&prn->file); break;
  case OP_DEV_POS:
    op->r = prn->device;
    if (prn->device) print_move(op->row, op->col);
    break;
  case OP_DEV_OUT:
    op->r = prn->device;
    if (prn->device) print_text(op->cp, op->text, op->len);
    break;
  case OP_EJECT: print_eject(); break;
  case OP_PRN_HEAD: {
    int32_t row = prn->row, col = prn->col;
    if (op->row >= 0) prn->row = print_limit(op->row);
    if (op->col >= 0) prn->col = print_limit(op->col);
    op->row = row;
    op->col = col;
    break;
  }
  case OP_END:
    close_file(&console.alt);
    for (size_t k = 0; k < console.toFileLen; ++k) close_file(&console.toFile[k]);
    console.toFileLen = 0;
    xb_atomic_store32(&console.toFileCount, 0, XB_RELEASE);
    print_close();
    prn->on = prn->device = 0;
    prn->failed = 1; /* nothing prints after the program's end */
    break;
  }
  xb_output_unlock();
}

static int run(console_op op) {
  xb_blocking_run(run_op, &op);
  return op.r;
}

static int set_flag(op_kind kind, int on) { return run((console_op){.kind = kind, .value = on}); }

int xb_console_screen(int on) { return set_flag(OP_SCREEN, on); }

int xb_console_alternate(int on) { return set_flag(OP_ALTERNATE, on); }

/* The device names that mean the default printer, as DOS has them. */
static int printer_device(const char *name, size_t len) {
  static const char *const devices[] = {"PRN", "LPT1", "LPT2", "LPT3", "LPT4", "LPT5", "LPT6", "LPT7", "LPT8", "LPT9"};
  for (size_t k = 0; k < sizeof devices / sizeof devices[0]; ++k)
    if (xb_name_is(name, len, devices[k])) return 1;
  return 0;
}

/* An open of a console's file by name (`kind`: OP_ALT_OPEN, OP_TO_FILE_OPEN, OP_PRN_OPEN; `ext` added to a name that
 * has none), with the error EG_CREATE for a file that cannot be made (2013; the printer's 2014, as Clipper's), tried
 * again while the error block says so.
 * An empty name (and for the printer a device name) opens none: the alternate file closes, the printer is the
 * default one. */
static int open_named(xb_ctx *ctx, const char *frame, op_kind kind, const char *name, size_t len, int additive,
                      const char *ext) {
  int32_t err = 0;
  const char *nul = memchr(name, 0, len);
  if (nul) len = (size_t)(nul - name);
  while (kind == OP_PRN_OPEN && len && name[len - 1] == ' ') --len;
  if (!len || (kind == OP_PRN_OPEN && printer_device(name, len))) {
    if (kind != OP_TO_FILE_OPEN) run((console_op){.kind = kind, .err = &err});
    return kind == OP_PRN_OPEN;
  }
  char *path = xb_file_path_with_ext(name, len, ext);
  int opened = 0;
  for (uint16_t tries = 1; !opened; ++tries) {
    opened = run((console_op){.kind = kind, .value = additive, .path = path, .flow = ctx->env, .err = &err});
    if (!opened && xb_error_file(ctx, frame, EG_CREATE, kind == OP_PRN_OPEN ? 2014 : 2013, path, err, tries) != 2)
      break;
  }
  free(path);
  return opened;
}

int xb_console_alternate_open(xb_ctx *ctx, const char *frame, const char *name, size_t len, int additive) {
  return open_named(ctx, frame, OP_ALT_OPEN, name, len, additive, ".txt");
}

static char *path_of(op_kind kind) {
  console_op op = {.kind = kind};
  xb_blocking_run(run_op, &op);
  return op.copy;
}

char *xb_console_alternate_path(void) { return path_of(OP_ALT_PATH); }

int xb_console_to_file_open(xb_ctx *ctx, const char *frame, const char *name, size_t len) {
  return open_named(ctx, frame, OP_TO_FILE_OPEN, name, len, 0, ".txt");
}

void xb_console_to_printer_open(const void *flow) {
  int32_t err = 0;
  run((console_op){.kind = OP_TO_FILE_OPEN, .flow = flow, .err = &err});
}

void xb_console_to_file_close(const void *flow) { run((console_op){.kind = OP_TO_FILE_CLOSE, .flow = flow}); }

void xb_console_flow_end(const void *flow) {
  if (xb_atomic_load32(&console.toFileCount, XB_ACQUIRE)) run((console_op){.kind = OP_FLOW_END, .flow = flow});
}

int xb_console_writes_to(const char *path) { return run((console_op){.kind = OP_WRITES_TO, .path = path}); }

int xb_console_printer(int on) { return set_flag(OP_PRINTER, on); }

int xb_console_device(int toPrinter) { return set_flag(OP_DEVICE, toPrinter); }

int32_t xb_console_margin(int32_t margin) { return run((console_op){.kind = OP_MARGIN, .value = margin}); }

int xb_console_printer_open(xb_ctx *ctx, const char *frame, const char *name, size_t len, int additive) {
  return open_named(ctx, frame, OP_PRN_OPEN, name, len, additive, ".prn");
}

char *xb_console_printer_path(void) { return path_of(OP_PRN_PATH); }

int xb_console_device_pos(int32_t row, int32_t col) {
  return run((console_op){.kind = OP_DEV_POS, .row = row, .col = col});
}

int xb_console_device_out(const xb_codepage *cp, const char *text, size_t len) {
  return run((console_op){.kind = OP_DEV_OUT, .cp = cp, .text = text, .len = len});
}

void xb_console_eject(void) { run((console_op){.kind = OP_EJECT}); }

void xb_console_printer_head(int32_t *row, int32_t *col) {
  console_op op = {.kind = OP_PRN_HEAD, .row = *row, .col = *col};
  xb_blocking_run(run_op, &op);
  *row = op.row;
  *col = op.col;
}

void xb_console_end(void) { run((console_op){.kind = OP_END}); }

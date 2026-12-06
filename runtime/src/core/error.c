#include "xbrt_int.h"

#include "core/codepage.h"
#include "core/text.h"
#include "term/screen.h"

#include <stdio.h>
#include <string.h>

/* The Error class: what describes a runtime error, in the order of an Error
 * object's items (ERR_* below). Hidden: where the tasks it failed raised it (the default handler's lines, a string;
 * NIL before any). */
static const xb_class_var error_vars[] = {
  {"ARGS", XB_VAR_ARRAY},           {"CANDEFAULT", XB_VAR_LOGICAL}, {"CANRETRY", XB_VAR_LOGICAL},
  {"CANSUBSTITUTE", XB_VAR_LOGICAL}, {"CARGO", XB_VAR_ANY},         {"DESCRIPTION", XB_VAR_STRING},
  {"FILENAME", XB_VAR_STRING},      {"GENCODE", XB_VAR_INT32},      {"OPERATION", XB_VAR_STRING},
  {"OSCODE", XB_VAR_INT32},         {"SEVERITY", XB_VAR_UINT16},    {"SUBCODE", XB_VAR_INT32},
  {"SUBSYSTEM", XB_VAR_STRING},     {"TRIES", XB_VAR_UINT16},       {"(CALLS)", XB_VAR_ANY},
};

enum {
  ERR_ARGS, ERR_CANDEFAULT, ERR_CANRETRY, ERR_CANSUBSTITUTE, ERR_CARGO, ERR_DESCRIPTION, ERR_FILENAME, ERR_GENCODE,
  ERR_OPERATION, ERR_OSCODE, ERR_SEVERITY, ERR_SUBCODE, ERR_SUBSYSTEM, ERR_TRIES, ERR_CALLS, ERR_COUNT_
};
_Static_assert(XB_TABLE_SIZE(error_vars) == ERR_COUNT_, "one ERR_ index per Error variable");

static const xb_class error_class = {"ERROR", ERR_COUNT_, error_vars, NULL, 0, NULL, NULL, NULL};

void xbf_ERRORNEW(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_set_object(ret, xb_object_new(&error_class));
}

/* A text of the error object: the empty string shared (xb_str_empty), else a new one. */
static void set_text(xb_item *it, const char *s) { xb_set_str(it, *s ? xb_str_new(s, strlen(s)) : xb_str_empty()); }

/* "BASE", the subsystem of the runtime's errors: one string never collected (the layout of xb_str, as xb_str1 has it),
 * not one per error. */
typedef struct static_text {
  uint32_t flags;
  uint32_t hash;
  size_t len;
  char bytes[5];
} static_text;
_Static_assert(offsetof(static_text, bytes) == offsetof(xb_str, bytes), "a static text has the layout of xb_str");
static const static_text base_subsystem = {XB_STR_STATIC, 0, 4, "BASE"};

typedef struct report {
  const xb_ctx *ctx;
  int code;
  const char *text;
} report;

static void put_text(xb_buffer *b, const char *text) { xb_buffer_put(b, text, strlen(text)); }

static void put_number(xb_buffer *b, long long n) {
  char digits[24];
  int len = snprintf(digits, sizeof digits, "%lld", n);
  xb_buffer_put(b, digits, len > 0 ? (size_t)len : 0);
}

/* A report's text, on the standard error (or the screen of a driver that has it: term/screen.h) after the standard
 * output's text, under the output lock. */
static void write_text(xb_buffer *text) {
  xb_output_lock();
  xb_term_stream_locked(xb_codepage_utf8(), 1, text->p, text->len); /* the runtime's text: names, paths in UTF-8 */
  fflush(stderr);
  xb_output_unlock();
  xb_buffer_free(text);
}

/* The report, as a blocking operation (a full pipe holds it): it reads the frames and their functions' names, no
 * object. */
static void write_report(void *p) {
  const report *r = p;
  xb_buffer text = {0};
  put_text(&text, "\nUnrecoverable error ");
  put_number(&text, r->code);
  put_text(&text, ": ");
  put_text(&text, r->text);
  uint32_t shown = 0;
  xb_activation a;
  for (xb_activation_first(&a, r->ctx->frames); a.frame; xb_activation_next(&a)) {
    if (!xb_proc_shown(a.proc)) continue;
    if (shown++ == XB_CALLS_SHOWN) {
      put_text(&text, "\n" XB_CALLS_NOT_SHOWN);
      break;
    }
    put_text(&text, "\nCalled from ");
    put_text(&text, a.proc->name);
    put_text(&text, "(");
    put_number(&text, a.line);
    put_text(&text, ")");
    if (a.proc->file) {
      put_text(&text, " in ");
      put_text(&text, a.proc->file);
    }
  }
  put_text(&text, "\n");
  write_text(&text);
}

/* An error the program cannot recover from: reported (with the innermost XB_CALLS_SHOWN calls), and the program ends
 * with exit code 1. */
static void unrecoverable(xb_ctx *ctx, int code, const char *text) {
  report r = {ctx, code, text};
  xb_blocking_run(write_report, &r);
  xb_term_output_done(ctx, 0); /* a driver written in xBase shows it even while updates are held */
  xb_exit_code_set(1);
  xb_pending_set(ctx, XB_PENDING_QUIT);
}

/* The error of an error block that returned from an error it may not return from (and ErrorInHandler()'s). */
static void recovery_failure(xb_ctx *ctx) { unrecoverable(ctx, 9001, "Error recovery failure"); }

/* The cancel's line, as Clipper's, after a blank one: the function running and its line. */
static void write_cancel(void *p) {
  const xb_ctx *ctx = p;
  xb_activation a;
  for (xb_activation_first(&a, ctx->frames); a.frame && !xb_proc_shown(a.proc); xb_activation_next(&a)) {
  }
  xb_buffer text = {0};
  put_text(&text, "\nCancelled at: ");
  put_text(&text, a.frame ? a.proc->name : "");
  put_text(&text, " (");
  put_number(&text, a.frame ? a.line : 0);
  put_text(&text, ")\n");
  write_text(&text);
}

void xb_error_cancel(xb_ctx *ctx) {
  xb_blocking_run(write_cancel, ctx);
  xb_term_output_done(ctx, 0);
  xb_exit_code_set(1);
  xb_pending_set(ctx, XB_PENDING_QUIT);
}

int xb_error(xb_ctx *ctx, xb_item *result, int32_t gencode, int32_t subcode, const char *operation, uint32_t flags,
             uint32_t argc, const xb_item *args) {
  return xb_error_in(ctx, NULL, result, gencode, subcode, operation, flags, argc, args);
}

/* An error to raise: what the Error object says, and what the block may do. */
typedef struct failure {
  const char *frame;        /* the runtime function the call stack shows while the block runs, or NULL */
  const char *subsystem;    /* NULL: BASE */
  const char *description;  /* NULL: the generic code's */
  int32_t gencode, subcode;
  const char *operation;
  const char *filename;     /* NULL: none */
  int32_t oscode;
  uint32_t flags;           /* XB_ERR_* */
  uint32_t argc;
  const xb_item *args;
  uint16_t tries;           /* the attempt, from 1, of an error that may be retried */
  const xb_item *error;     /* an Error object raised again (a task's failure), NULL: one made of the above */
} failure;

/* The Error object of failure `f`, in `*r` (rooted). Each allocation may collect: the object is rooted, and every store
 * into it is followed by the barrier. */
static void make_error(xb_ctx *ctx, const failure *f, xb_item *r) {
  uint32_t flags = f->flags, argc = f->argc;
  const xb_item *args = f->args;
  xb_object *e = xb_object_new(&error_class);
  xb_set_object(r, e);
  if (argc) { /* without arguments, `args` stays NIL, as in the reference */
    xb_array *a = xb_array_alloc(argc);
    for (uint32_t i = 0; i < argc; ++i) xb_array_items(a)[i] = args[i];
    xb_set_array(&e->vars[ERR_ARGS], a);
    xb_gc_write(e);
  }
  xb_str *description = f->description ? NULL : xb_language_error(ctx, f->gencode, f->subcode);
  if (description) xb_set_str(&e->vars[ERR_DESCRIPTION], description);
  else set_text(&e->vars[ERR_DESCRIPTION], f->description ? f->description : "");
  xb_gc_write(e);
  set_text(&e->vars[ERR_OPERATION], f->operation);
  xb_gc_write(e);
  if (f->subsystem) set_text(&e->vars[ERR_SUBSYSTEM], f->subsystem);
  else xb_set_str(&e->vars[ERR_SUBSYSTEM], (xb_str *)&base_subsystem);
  xb_gc_write(e);
  if (f->filename) {
    set_text(&e->vars[ERR_FILENAME], f->filename);
    xb_gc_write(e);
  }
  xb_set_int(&e->vars[ERR_GENCODE], f->gencode);
  xb_set_int(&e->vars[ERR_SUBCODE], f->subcode);
  xb_set_int(&e->vars[ERR_OSCODE], f->oscode);
  xb_set_int(&e->vars[ERR_SEVERITY], ES_ERROR);
  xb_set_logical(&e->vars[ERR_CANSUBSTITUTE], (flags & XB_ERR_SUBSTITUTE) != 0);
  xb_set_logical(&e->vars[ERR_CANRETRY], (flags & XB_ERR_RETRY) != 0);
  xb_set_logical(&e->vars[ERR_CANDEFAULT], (flags & XB_ERR_DEFAULT) != 0);
  xb_set_int(&e->vars[ERR_TRIES], f->tries);
}

/* In a task, fails it with the Error object `made` (else the one failure `f` raises): what the default handler does
 * with an error nobody handled (xb_error_fail_task), for an error no handler can take (no error block, handlers
 * recursing too deep, a handler that returned for an error that cannot go on): the task's waiter gets the error, where
 * the program would end. 0 outside a task. */
static int fail_task(xb_ctx *ctx, const failure *f, const xb_item *made) {
  if (!ctx->task_depth) return 0;
  xb_item error, calls;
  xb_set_nil(&error);
  xb_set_nil(&calls);
  xb_gc_root_push(ctx, &error);
  xb_gc_root_push(ctx, &calls);
  if (made) error = *made;
  else if (f->error) error = *f->error;
  else make_error(ctx, f, &error);
  xb_error_call_lines(ctx, &error, &calls);
  xb_error_fail_task(ctx, &error, &calls);
  xb_gc_root_pop(ctx, 2);
  return 1;
}

/* Raises the error (see xb_error_in). 0: fail; 1: substituted, or the
 * default action; 2: retry. */
static int raise(xb_ctx *ctx, const failure *f, xb_item *result) {
  ctx->async_fuse = NULL; /* an AWAIT's call that failed before its function ran: no request stays (xb_await_fuse) */
  ctx->async_fuse_send = 0;
  const char *frame = f->frame;
  uint32_t flags = f->flags, argc = f->argc;
  const xb_item *args = f->args;
  int32_t gencode = f->gencode, oscode = f->oscode;
  if (f->error) {
    xb_item g;
    xb_object_get(f->error->v.p, ERR_GENCODE, &g);
    gencode = xb_is_number(&g) ? (int32_t)xb_num_to_i64(&g) : 0;
    xb_object_get(f->error->v.p, ERR_OSCODE, &g);
    oscode = xb_is_number(&g) ? (int32_t)xb_num_to_i64(&g) : 0;
  }
  if (ctx->error_trap) { /* Type() evaluating: it ends here */
    ctx->error_trapped = gencode ? gencode : -1;
    xb_pending_set(ctx, XB_PENDING_TRAP);
    return 0;
  }
  ctx->env->dos_error = (uint16_t)oscode; /* DosError(): 16 bits, as Clipper keeps it */
  xb_proc proc = XB_RUNTIME_PROC(frame, 0);
  xb_frame inside;
  if (frame) xb_frame_push(ctx, &inside, &proc);
  if (ctx->env->error_block.type != XB_T_BLOCK || ctx->error_depth >= XB_ERROR_MAX_DEPTH) {
    if (!fail_task(ctx, f, NULL)) {
      if (ctx->env->error_block.type != XB_T_BLOCK) unrecoverable(ctx, 9002, "No ERRORBLOCK() for error");
      else unrecoverable(ctx, 9003, "Too many recursive error handler calls");
    }
    if (frame) xb_frame_pop(ctx, &inside);
    return 0;
  }
  /* The arguments may be the only references to their values (a substituted
   * result the caller holds in C): rooted until they are in the object. */
  for (uint32_t i = 0; i < argc; ++i) xb_gc_root_push(ctx, (xb_item *)&args[i]);
  /* The block runs from a rooted copy: it may replace the context's error
   * block (ErrorBlock()) while it runs. */
  xb_item call[3]; /* the Error object, the block's result, the block */
  for (int k = 0; k < 3; ++k) {
    xb_set_nil(&call[k]);
    xb_gc_root_push(ctx, &call[k]);
  }
  if (f->error) {
    call[0] = *f->error;
  } else {
    make_error(ctx, f, &call[0]);
  }
  call[2] = ctx->env->error_block;
  ++ctx->error_depth;
  xb_block_call(ctx, &call[1], &call[2], 1, &call[0]);
  --ctx->error_depth;
  if (frame) xb_frame_pop(ctx, &inside);
  int outcome = 0;
  if (!(xb_pending_get(ctx) & XB_PENDING_UNWIND)) {
    if ((flags & XB_ERR_RETRY) && call[1].type == XB_T_LOGICAL && call[1].v.l) {
      outcome = 2;
    } else if (flags & XB_ERR_SUBSTITUTE) {
      *result = call[1];
      outcome = 1;
    } else if (flags & XB_ERR_DEFAULT) {
      outcome = 1;
    } else if (!fail_task(ctx, f, &call[0])) {
      recovery_failure(ctx);
    }
  }
  xb_gc_root_pop(ctx, 3 + argc);
  return outcome;
}

int xb_error_in(xb_ctx *ctx, const char *frame, xb_item *result, int32_t gencode, int32_t subcode,
                const char *operation, uint32_t flags, uint32_t argc, const xb_item *args) {
  const failure f = {frame, NULL, NULL, gencode, subcode, operation, NULL, 0, flags, argc, args, 0, NULL};
  return raise(ctx, &f, result) == 1;
}

int xb_error_described(xb_ctx *ctx, xb_item *result, int32_t gencode, int32_t subcode, const char *description,
                       const char *operation, uint32_t flags, uint32_t argc, const xb_item *args) {
  return xb_error_in_described(ctx, NULL, result, gencode, subcode, description, operation, NULL, flags, argc, args);
}

int xb_error_in_described(xb_ctx *ctx, const char *frame, xb_item *result, int32_t gencode, int32_t subcode,
                          const char *description, const char *operation, const char *filename, uint32_t flags,
                          uint32_t argc, const xb_item *args) {
  const failure f = {frame, NULL, description, gencode, subcode, operation, filename, 0, flags, argc, args, 0, NULL};
  return raise(ctx, &f, result) == 1;
}

int xb_error_retry(xb_ctx *ctx, int32_t gencode, int32_t subcode, const char *operation, uint16_t tries) {
  const failure f = {NULL, NULL, NULL, gencode, subcode, operation, NULL, 0, XB_ERR_RETRY, 0, NULL, tries, NULL};
  return raise(ctx, &f, NULL) == 2;
}

int xb_error_file(xb_ctx *ctx, const char *frame, int32_t gencode, int32_t subcode, const char *filename,
                  int32_t oscode, uint16_t tries) {
  const failure f = {frame, NULL, NULL, gencode, subcode, "", filename, oscode, XB_ERR_RETRY | XB_ERR_DEFAULT, 0, NULL,
                     tries, NULL};
  return raise(ctx, &f, NULL);
}

int xb_error_of(xb_ctx *ctx, const char *subsystem, int32_t gencode, int32_t subcode, const char *operation,
                const char *filename, int32_t oscode, uint32_t flags, uint32_t argc, const xb_item *args,
                uint16_t tries, xb_item *result) {
  const failure f = {NULL, subsystem, NULL, gencode, subcode, operation, filename, oscode, flags, argc, args, tries,
                     NULL};
  return raise(ctx, &f, result);
}

void xb_error_object(xb_ctx *ctx, xb_item *r, int32_t gencode, int32_t subcode, const char *description,
                     const char *operation) {
  const failure f = {NULL, NULL, description, gencode, subcode, operation, NULL, 0, 0, 0, NULL, 0, NULL};
  make_error(ctx, &f, r);
}

int xb_error_is(const xb_item *it) {
  return it->type == XB_T_OBJECT && ((const xb_object *)it->v.p)->cls == &error_class;
}

/* The lines (each one starts with a line feed) of `s`, `n` bytes. */
static size_t lines_of(const char *s, size_t n) {
  size_t k = 0;
  for (size_t i = 0; i < n; ++i) k += s[i] == '\n';
  return k;
}

void xb_error_add_calls(xb_ctx *ctx, const xb_item *error, const xb_item *calls) {
  if (!xb_error_is(error) || calls->type != XB_T_STRING) return;
  static const char more[] = "\n" XB_CALLS_NOT_SHOWN;
  xb_item before, now;
  xb_set_nil(&before);
  xb_set_nil(&now);
  xb_gc_root_push(ctx, &before);
  xb_gc_root_push(ctx, &now);
  for (;;) { /* another task that fails with the same error may add its lines meanwhile: then again, after them */
    xb_object_get(error->v.p, ERR_CALLS, &before);
    size_t had = before.type == XB_T_STRING ? before.v.s->len : 0;
    size_t kept = had ? lines_of(xb_str_data(before.v.s), had) : 0;
    if (kept >= XB_CALLS_SHOWN) break; /* that many lines at most, the last one the note that more were left out */
    size_t take = 0, lines = 0; /* the first lines of `calls` that fit before the note */
    while (take < calls->v.s->len && kept + lines + 1 < XB_CALLS_SHOWN) {
      size_t end = take + 1;
      while (end < calls->v.s->len && xb_str_data(calls->v.s)[end] != '\n') ++end;
      take = end;
      ++lines;
    }
    int cut = take < calls->v.s->len;
    xb_str *s = xb_str_alloc(had + take + (cut ? sizeof more - 1 : 0)); /* a safepoint: the items rooted */
    if (had) memcpy(xb_str_buffer(s), xb_str_data(before.v.s), had);
    memcpy(xb_str_buffer(s) + had, xb_str_data(calls->v.s), take);
    if (cut) memcpy(xb_str_buffer(s) + had + take, more, sizeof more - 1);
    xb_set_str(&now, s);
    if (xb_object_replace(error->v.p, ERR_CALLS, &before, &now)) break;
  }
  xb_gc_root_pop(ctx, 2);
}

void xb_error_call_lines(xb_ctx *ctx, const xb_item *error, xb_item *out) {
  static const char further[] = "\n" XB_CALLS_NOT_SHOWN, called[] = "Called from ", waited[] = "Waited for in ";
  xb_item before;
  xb_set_nil(&before);
  if (xb_error_is(error)) xb_object_get(error->v.p, ERR_CALLS, &before);
  int fromTask = before.type == XB_T_STRING && before.v.s->len;
  char local[2048];
  xb_buffer b = {local, 0, sizeof local, 0};
  const xb_frame *end = xb_stack_end(ctx);
  uint32_t n = 0;
  xb_activation a;
  for (xb_activation_first(&a, ctx->frames); a.frame && a.frame != end; xb_activation_next(&a)) {
    if (!xb_proc_shown(a.proc)) continue;
    if (n++ == XB_CALLS_SHOWN) {
      xb_buffer_put(&b, further, sizeof further - 1);
      break;
    }
    char line[32];
    int len = snprintf(line, sizeof line, "(%u)  ", (unsigned)a.line);
    xb_buffer_put(&b, "\n", 1);
    if (n == 1 && fromTask) xb_buffer_put(&b, waited, sizeof waited - 1);
    else xb_buffer_put(&b, called, sizeof called - 1);
    xb_buffer_put(&b, a.proc->name, strlen(a.proc->name));
    xb_buffer_put(&b, line, (size_t)len);
  }
  xb_set_str(out, xb_str_new(b.p, b.len));
  xb_buffer_free(&b);
}

/* __CallLines( [oError] ): xb_error_call_lines, for the default error handler (rtl/errorsys.prg). */
void xbf___CALLLINES(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_item nil;
  xb_set_nil(&nil);
  xb_error_call_lines(ctx, argc ? &argv[0] : &nil, ret);
}

int xb_error_fail_task(xb_ctx *ctx, const xb_item *value, const xb_item *calls) {
  if (!ctx->task_depth) return 0;
  if (calls) xb_error_add_calls(ctx, value, calls);
  ctx->break_value = *value;
  xb_pending_set(ctx, XB_PENDING_FAIL);
  return 1;
}

/* __ErrorCalls( oError ): the lines of the calls where the tasks it failed raised it, "" for none. */
void xbf___ERRORCALLS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  xb_item calls;
  xb_set_nil(&calls);
  if (argc && xb_error_is(&argv[0])) xb_object_get(argv[0].v.p, ERR_CALLS, &calls);
  if (calls.type == XB_T_STRING) *ret = calls;
  else xb_set_str(ret, xb_str_new("", 0));
}

int xb_error_raise(xb_ctx *ctx, xb_item *result, const xb_item *error) {
  const failure f = {NULL, NULL, NULL, 0, 0, "", NULL, 0, XB_ERR_SUBSTITUTE, 0, NULL, 0, error};
  return raise(ctx, &f, result) == 1;
}

/* ErrorBlock( [bNew] ): the current error block; a codeblock argument
 * replaces it. */
void xbf_ERRORBLOCK(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  *ret = ctx->env->error_block;
  if (argc >= 1 && argv[0].type == XB_T_BLOCK) ctx->env->error_block = argv[0];
}

/* ErrorInHandler(): what an error handler that cannot go on calls (Clipper's): the program ends with the unrecoverable
 * error 9001 and exit code 1. */
void xbf_ERRORINHANDLER(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  recovery_failure(ctx);
}

/* Break( [xValue] ): unwinds to the innermost BEGIN SEQUENCE, whose RECOVER
 * USING variable receives xValue; with none active the program ends. */
static void request_break(xb_ctx *ctx, uint32_t argc, const xb_item *argv) {
  if (argc >= 1) ctx->break_value = argv[0];
  else xb_set_nil(&ctx->break_value);
  xb_pending_set(ctx, XB_PENDING_BREAK);
}

void xbf_BREAK(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  request_break(ctx, argc, argv);
}

/* Throw( [xValue] ): the same, under the name TRY ... CATCH reads best with. */
void xbf_THROW(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  request_break(ctx, argc, argv);
}

/* The BREAK [xValue] command (std.ch). */
void xbf___BREAK(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  request_break(ctx, argc, argv);
}

int32_t xb_seq_catch(xb_ctx *ctx) {
  xb_await_fused(ctx); /* an AWAIT's call that unwound to here asks nothing any more (xb_await_fuse) */
  xb_stack_give_back(); /* a recursion the stack error ended unwound to here */
  if ((xb_pending_get(ctx) & XB_PENDING_UNWIND) != XB_PENDING_BREAK) return 0;
  xb_pending_clear(ctx, XB_PENDING_BREAK);
  return 1;
}

void xb_seq_value(xb_ctx *ctx, xb_item *r) {
  *r = ctx->break_value;
  xb_set_nil(&ctx->break_value);
}

void xb_seq_with(xb_ctx *ctx, xb_item *r, const xb_item *handler) {
  *r = ctx->env->error_block;
  if (handler->type == XB_T_BLOCK) ctx->env->error_block = *handler;
}

void xb_seq_restore(xb_ctx *ctx, const xb_item *old) { ctx->env->error_block = *old; }

uint32_t xb_seq_suspend(xb_ctx *ctx) {
  uint32_t requests = xb_pending_get(ctx) & XB_PENDING_UNWIND;
  xb_pending_clear(ctx, requests);
  if (requests & XB_PENDING_QUIT) ++ctx->quitAside;
  return requests;
}

void xb_seq_resume(xb_ctx *ctx, uint32_t requests, const xb_item *value) {
  if (requests & XB_PENDING_QUIT) --ctx->quitAside;
  if (xb_pending_get(ctx) & XB_PENDING_UNWIND) { /* ALWAYS made its own: it replaces them, but a QUIT stays */
    xb_pending_set(ctx, requests & XB_PENDING_QUIT);
    return;
  }
  xb_pending_set(ctx, requests);
  ctx->break_value = *value;
}

void xb_error_memory(xb_ctx *ctx, xb_item *ret, const char *function, uint32_t argc, const xb_item *argv) {
  xb_error_in(ctx, function, ret, EG_MEM, XB_CODE_MEMORY, function, XB_ERR_SUBSTITUTE, argc, argv);
}

void xb_error_overflow(xb_ctx *ctx, xb_item *ret, const char *function, uint32_t argc, const xb_item *argv) {
  xb_error_in(ctx, function, ret, EG_STROVERFLOW, XB_CODE_STROVERFLOW, function, XB_ERR_SUBSTITUTE, argc, argv);
}

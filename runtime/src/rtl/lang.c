#include "xbrt_int.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

char xb_type_letter(const xb_item *it) {
  _Static_assert(sizeof XB_TYPE_LETTERS == XB_T_COUNT_ + 1, "a letter per type tag");
  if (it->type == XB_T_STRING && it->width == XB_STR_MEMO) return XB_MEMO_LETTER;
  return it->type < XB_T_COUNT_ ? XB_TYPE_LETTERS[it->type] : 'U';
}

void xbf_VALTYPE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  xb_item nil;
  xb_set_nil(&nil);
  unsigned char c = (unsigned char)xb_type_letter(argc ? &argv[0] : &nil);
  xb_set_str(ret, (xb_str *)&xb_str_bytes[c]); /* the shared one-byte string */
}

/* __TypeLetters( cName ): the ValType() letters of the values a type of that name holds (xb_type_name_at's names, in
 * any letter case: "N" for NUMERIC, INTEGER or UNSIGNED, "C" for CHARACTER or STRING, "O" for CLASS, ...), each once;
 * "" for ANY (any value), NIL for a name that is no type's (a class's). cName not a string is BASE/0. */
void xbf___TYPELETTERS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  if (!argc || argv[0].type != XB_T_STRING) {
    xb_fn_arg_error(ctx, ret, 0, "__TYPELETTERS", argc, argv);
    return;
  }
  char buf[32];
  char *name = xb_name_upper("", xb_str_data(argv[0].v.s), argv[0].v.s->len, buf, sizeof buf);
  const xb_type_name *t = NULL;
  for (size_t k = 0; (t = xb_type_name_at(k)) != NULL && strcmp(t->name, name) != 0; ++k) continue;
  xb_name_upper_free(name, buf);
  if (!t) {
    xb_set_nil(ret);
    return;
  }
  char letters[XB_T_COUNT_ + 1] = {0};
  size_t n = 0;
  for (uint32_t tag = 0; tag < XB_T_COUNT_; ++tag) {
    char letter = XB_TYPE_LETTERS[tag];
    if ((t->tags & (1u << tag)) && !memchr(letters, letter, n)) letters[n++] = letter;
  }
  xb_set_str(ret, xb_str_new(letters, n));
}

void xbf_LEN(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  if (argc && argv[0].type == XB_T_STRING) {
    xb_set_int(ret, (int64_t)argv[0].v.s->len);
    return;
  }
  if (argc && argv[0].type == XB_T_ARRAY) {
    xb_set_int(ret, (int64_t)xb_array_length(argv[0].v.p));
    return;
  }
  if (argc && argv[0].type == XB_T_HASH) {
    xb_set_int(ret, (int64_t)xb_hash_length(argv[0].v.p));
    return;
  }
  if (argc && xb_carray_len(ctx, ret, argc, argv)) return; /* a C array's (docs/ffi.md) */
  xb_fn_arg_error(ctx, ret, 1111, "LEN", argc, argv);
}

/* QUIT / CANCEL: unwinds every active function and ends the program. */
void xbf___QUIT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_ctx_raise(ctx, XB_PENDING_QUIT);
}

void xb_funcref_call(xb_ctx *ctx, xb_item *ret, const xb_funcref *f, uint32_t argc, xb_item *argv) {
  if (!xb_args_rest(ctx, argv, argv, argc, 0, xb_funcref_refs(f))) return;
  uint32_t mark = xb_mv_mark(ctx); /* the PRIVATEs a runtime function made for its caller end with the call */
  f->fn(ctx, ret, argc, argv);
  xb_mv_release(ctx, mark);
}

/* Eval( bBlock | sFunction [, xArgs...] ) */
void xbf_EVAL(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  if (argc < 1) {
    xb_error_in(ctx, "(b)EVAL", ret, EG_NOMETHOD, 1004, "EVAL", XB_ERR_SUBSTITUTE, 0, argv);
    return;
  }
  if (argv[0].type == XB_T_SYMBOL) xb_funcref_call(ctx, ret, argv[0].v.p, argc - 1, argv + 1);
  else xb_block_call(ctx, ret, &argv[0], argc - 1, argv + 1);
}

/* __GcCollect( [lYoung] ): a full collection (or a young one with .T.);
 * returns the live objects found by the last full collection. */
void xbf___GCCOLLECT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  if (argc > 0 && argv[0].type == XB_T_LOGICAL && argv[0].v.l) xb_gc_collect_young();
  else xb_gc_collect();
  xb_set_int(ret, (int64_t)xb_gc_live_objects());
  if (xb_pending_get(ctx)) xb_pending_gc(ctx); /* runs the destructors of what it found; the caller tests the rest */
}

/* __GcMemory(): { the live objects found by the last full collection, the bytes of memory the heap holds (blocks in
 * use, large objects' units and mappings: what a collection gave back is not counted), the process's resident bytes
 * (0 where the system does not tell), the heap's bytes without its free blocks, the bytes allocated since the program
 * started, the young budget, the bytes of the live objects }. */
void xbf___GCMEMORY(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_array *a = xb_array_alloc(7);
  xb_set_int(&xb_array_items(a)[0], (int64_t)xb_gc_live_objects());
  xb_set_int(&xb_array_items(a)[1], (int64_t)xb_gc_heap_bytes());
  xb_set_int(&xb_array_items(a)[2], (int64_t)xb_platform_resident_bytes());
  xb_set_int(&xb_array_items(a)[3], (int64_t)xb_gc_occupied_bytes());
  xb_set_int(&xb_array_items(a)[4], (int64_t)xb_gc_allocated_bytes());
  xb_set_int(&xb_array_items(a)[5], (int64_t)xb_gc_young_budget());
  xb_set_int(&xb_array_items(a)[6], (int64_t)xb_gc_live_bytes());
  xb_set_array(ret, a);
}

/* The call stack level `n` (0: the function calling, 1: its caller, ...)
 * from argument 0; a level below 0 is the asking function itself. */
static xb_activation stack_level(const xb_ctx *ctx, uint32_t argc, const xb_item *argv, int64_t *n) {
  *n = argc && xb_is_number(&argv[0]) ? xb_num_to_i64(&argv[0]) : 0;
  int64_t k = *n;
  const xb_frame *end = xb_stack_end(ctx);
  xb_activation a;
  for (xb_activation_first(&a, ctx->frames); a.frame && a.frame != end; xb_activation_next(&a))
    if (xb_proc_shown(a.proc) && k-- == 0) return a;
  a.frame = NULL;
  return a;
}

/* ProcName( [nLevel] ): the name of the function at that level of the call
 * stack ("(b)NAME" for a codeblock of NAME), "" past its end. */
void xbf_PROCNAME(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  int64_t n;
  xb_activation a = stack_level(ctx, argc, argv, &n);
  const char *name = n < 0 ? "PROCNAME" : a.frame ? a.proc->name : "";
  xb_set_str(ret, xb_str_new(name, strlen(name)));
}

/* ProcFile( [nLevel] ): the name of the source file (without directories) of
 * the function at that level, "" past the end of the stack, below level 0 or
 * for a runtime function. */
void xbf_PROCFILE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  int64_t n;
  xb_activation a = stack_level(ctx, argc, argv, &n);
  const char *file = n >= 0 && a.frame && a.proc->file ? a.proc->file : "";
  xb_set_str(ret, xb_str_new(file, strlen(file)));
}

/* ProcLine( [nLevel] ): the source line running at that level, 0 past the
 * end of the stack or in a runtime function. */
void xbf_PROCLINE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  int64_t n;
  xb_activation a = stack_level(ctx, argc, argv, &n);
  xb_set_int(ret, n >= 0 && a.frame ? a.line : 0);
}

/* The frame of the function calling: the innermost one the call stack shows
 * (a codeblock's own; Do's while Do runs; through a macro expression's, which
 * is no activation of its own); NULL when it keeps no arguments (only a
 * function that calls PCount() or PValue(), or runs a macro, does). */
static xb_frame *caller_frame(const xb_ctx *ctx) {
  xb_frame *f = ctx->frames;
  while (f && (!f->proc || (f->proc->flags & XB_PROC_TRANSPARENT))) f = f->prev;
  return f && (f->proc->flags & XB_PROC_ARGS) ? f : NULL;
}

/* 1 when the frame is a method's: its first argument, Self, is not counted. */
static uint32_t self_of(const xb_frame *f) { return (f->proc->flags & XB_PROC_METHOD) && f->argc ? 1u : 0u; }

/* PCount(): the number of arguments the calling function (or codeblock)
 * received, parameters or not. */
void xbf_PCOUNT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  const xb_frame *f = caller_frame(ctx);
  xb_set_int(ret, f ? f->argc - self_of(f) : 0);
}

/* PValue( nArg, [xNew] ): argument nArg (1-based, a fraction truncated) of the
 * calling function: a parameter's current value, or the argument as passed past
 * the parameters; NIL outside 1 .. PCount(). With xNew, that argument becomes
 * xNew (through the reference when one was passed) and xNew is returned. */
void xbf_PVALUE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_frame *f = caller_frame(ctx);
  int64_t n = argc && xb_is_number(&argv[0]) ? xb_num_to_i64(&argv[0]) : 0;
  if (!f || n < 1 || n > f->argc - self_of(f)) return;
  n += self_of(f);
  xb_item *arg = (uint64_t)n <= f->proc->nparams ? &f->slots[n - 1] : &f->argv[n - 1];
  if (arg->type != XB_T_CELL && arg->type != XB_T_REF) {
    if (argc > 1) *arg = argv[1];
    *ret = *arg;
    return;
  }
  xb_item r = *arg; /* the reference, a frame's: rooted there */
  if (argc > 1) {
    xb_ref_set(ctx, &r, &argv[1]);
    if (!(xb_pending_get(ctx) && xb_pending(ctx))) *ret = argv[1]; /* the value stored: one error at most */
    return;
  }
  xb_ref_get(ctx, &r, ret);
}

/* __ArgError( nSubCode, [lSubstitute] ): the argument error (EG_ARG,
 * nSubCode) of the runtime function written in xBase that calls it, as its C
 * counterparts raise one: the operation is its name and the arguments are
 * those it received. With lSubstitute .T. the handler may give a result,
 * which it returns; else it cannot be substituted, and returns NIL. */
void xbf___ARGERROR(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  const xb_frame *f = caller_frame(ctx);
  int32_t subcode = argc && xb_is_number(&argv[0]) ? xb_num_wrap_int32(&argv[0]) : 0;
  int substitute = argc > 1 && argv[1].type == XB_T_LOGICAL && argv[1].v.l;
  xb_error(ctx, substitute ? ret : NULL, EG_ARG, subcode, f ? f->proc->name : "", substitute ? XB_ERR_SUBSTITUTE : 0,
           f ? f->argc : 0, f ? f->argv : NULL);
}

/* ErrorLevel( [nNew] ): the program's exit code; an argument replaces it: a
 * number wrapped to 32 bits, anything else 0. */
void xbf_ERRORLEVEL(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  xb_set_int(ret, xb_exit_code());
  if (argc) xb_exit_code_set(xb_is_number(&argv[0]) ? xb_num_wrap_int32(&argv[0]) : 0);
}

/* Version(): xbase's name and version, as Clipper's gives its own ("Clipper (R) 5.3 Intl."). */
void xbf_VERSION(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  char text[32];
  snprintf(text, sizeof text, "xbase %d.%d.%d", XB_VERSION_MAJOR, XB_VERSION_MINOR, XB_VERSION_PATCH);
  xb_set_text(ret, text);
}

/* OS(): the operating system's name and version ("Linux 6.8.0"; Clipper's "DOS 5.00"). */
void xbf_OS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  char text[256];
  xb_platform_os_name(text, sizeof text);
  xb_set_text(ret, text);
}

/* Memory( [nExp] ): the memory free, in kilobytes: the physical memory free now, for every nExp (Clipper's tell its
 * pool: 0 the space for strings, 1 its largest block, 2 the space for RUN; xbase's strings and RUN take memory from
 * the same place). */
void xbf_MEMORY(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_set_int(ret, (int64_t)(xb_platform_memory_free() / 1024));
}

/* Do( cName | sFunction | bBlock, [xArgs...] ): the result of the function named cName or referenced (@Name())
 * (letter case aside; the name ends at a NUL) or of the block, called with the
 * arguments; references go on as passed where the function takes them, a
 * runtime function receives the value elsewhere. Do shows on the call stack
 * while it runs, with its own arguments (PCount() and PValue() called through
 * Do see them), and ends the PRIVATEs a runtime function created for its
 * caller (RESTORE), as a compiled caller does. */
static void do_frame_push(xb_ctx *ctx, xb_frame *frame, uint32_t argc, xb_item *argv) {
  static const xb_proc proc = XB_RUNTIME_PROC("DO", XB_PROC_ARGS);
  xb_frame_push(ctx, frame, &proc);
  frame->argc = argc;
  frame->argv = argv;
}

void xbf_DO(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_frame frame;
  if (argc && argv[0].type == XB_T_STRING) {
    const char *name = xb_item_cstr(&argv[0]); /* a NUL in it ends the name */
    const xb_symbol_entry *e = xb_symbol_find(name, strlen(name));
    if (!e) {
      xb_error_in(ctx, "DO", NULL, EG_NOFUNC, 1001, name, 0, argc, argv);
      return;
    }
    do_frame_push(ctx, &frame, argc, argv);
    xb_funcref_call(ctx, ret, &e->ref, argc - 1, argv + 1);
    xb_frame_pop(ctx, &frame);
  } else if (argc && argv[0].type == XB_T_SYMBOL) {
    do_frame_push(ctx, &frame, argc, argv);
    xb_funcref_call(ctx, ret, argv[0].v.p, argc - 1, argv + 1);
    xb_frame_pop(ctx, &frame);
  } else if (argc && argv[0].type == XB_T_BLOCK) {
    do_frame_push(ctx, &frame, argc, argv);
    xb_block_call(ctx, ret, &argv[0], argc - 1, argv + 1);
    xb_frame_pop(ctx, &frame);
  } else {
    xb_fn_arg_error(ctx, ret, 3012, "DO", argc, argv);
  }
}

xb_item *xb_args_with(xb_ctx *ctx, const xb_item *argv, uint32_t argc, const xb_array *list, uint32_t *count) {
  uint64_t n = argc + (list ? list->len : 0);
  if (n > UINT32_MAX) n = UINT32_MAX; /* more than any call takes: the call fails on its own */
  xb_item *all = malloc((size_t)(n ? n : 1) * sizeof *all);
  if (!all) xb_gc_fatal("out of memory");
  for (uint32_t k = 0; k < n; ++k) {
    all[k] = k < argc ? argv[k] : xb_array_items(list)[k - argc];
    xb_gc_root_push(ctx, &all[k]);
  }
  *count = (uint32_t)n;
  return all;
}

/* __CallWith( cName | sFunction | bBlock, [aArgs] ): Do() with the elements of aArgs as the arguments. */
void xbf___CALLWITH(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  const xb_array *list = argc > 1 && argv[1].type == XB_T_ARRAY ? argv[1].v.p : NULL;
  uint32_t n;
  xb_item *all = xb_args_with(ctx, argv, argc ? 1 : 0, list, &n);
  xbf_DO(ctx, ret, n, all);
  xb_gc_root_pop(ctx, n);
  free(all);
}

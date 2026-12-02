/* Callbacks (docs/ffi.md, Callbacks): C calling xBase. An EXTERN C CALLBACK's descriptor (xb_ctype of kind
 * XB_CTYPE_CALLBACK) brings its trampolines, C functions of its type the compiler made, each bound to one slot of the
 * class of its name: the slot's target (a codeblock or a function reference) is what a call of that trampoline runs.
 * An object of the class (NAME():New( bTarget )) holds a slot while it lives; a codeblock passed straight to a C
 * function holds one for that call alone. */
#include "xbrt_int.h"

#include "core/context.h"
#include "core/shared.h"
#include "core/sync.h"
#include "gc/gc.h"
#include "platform/platform.h"

#include <stdlib.h>

void xbf_EVAL(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv);

/* A callback's class: the runtime class its objects are of (first: the descriptors' `cls` points at it), the
 * descriptor whose trampolines it gives out (the first registered), and its slots: each one's target (roots of the
 * collector) and whether it is taken (by an object, or by a call), under `lock`. */
typedef struct callback_class {
  xb_class cls;
  const xb_ctype *type;
  uint32_t slots;
  xb_item *targets;
  uint8_t *taken;
  xb_rlock lock;
} callback_class;

/* A callback object: (SLOT) the slot it holds, -1 none (not bound yet, or released: RELEASED .T.), both read and
 * written under its class's lock only (here: no xBase code reaches them), so two threads never hold or give back one
 * slot twice. */
enum { C_SLOT, C_RELEASED, C_COUNT_ };
static const xb_class_var callback_vars[] = {{"(SLOT)", XB_VAR_ANY}, {"(RELEASED)", XB_VAR_ANY}};
_Static_assert(XB_TABLE_SIZE(callback_vars) == C_COUNT_, "one C_ index per callback variable");

static const char released_text[] = "Callback released";
static const char unbound_text[] = "Callback of no target: New() it";

static callback_class *class_of(const xb_item *o) { return (callback_class *)((const xb_object *)o->v.p)->cls; }
static xb_item *var_of(const xb_item *o, uint32_t k) { return &((xb_object *)o->v.p)->vars[k]; }

/* The slot object `o` holds (under the lock). */
static int64_t slot_of(const xb_item *o) {
  callback_class *cc = class_of(o);
  xb_rlock_lock(&cc->lock);
  int64_t slot = var_of(o, C_SLOT)->v.i;
  xb_rlock_unlock(&cc->lock);
  return slot;
}

/* Whether `v` is an object of `cc`'s class. */
static int is_callback(const xb_item *v, const callback_class *cc) {
  return v->type == XB_T_OBJECT && ((const xb_object *)v->v.p)->cls == &cc->cls;
}

/* A target C may call from any thread: shared once the program has more than one (until then the collector shares
 * it with every root, the slots' among them, when a second thread attaches). */
static void share_target(const xb_item *target) {
  if (xb_storage_is_shared()) xb_share(target);
}

/* A free slot of `cc` taken for `target`, under the lock: its number, or -1 when all are taken. */
static int64_t take_slot_locked(callback_class *cc, const xb_item *target, uint8_t by) {
  for (uint32_t k = 0; k < cc->slots; ++k)
    if (!cc->taken[k]) {
      cc->taken[k] = by;
      cc->targets[k] = *target;
      return k;
    }
  return -1;
}

static void give_slot_locked(callback_class *cc, int64_t slot) {
  cc->taken[slot] = 0;
  xb_set_nil(&cc->targets[slot]);
}

static void no_slot(xb_ctx *ctx, xb_item *ret, const callback_class *cc, const char *op, uint32_t argc,
                    xb_item *argv) {
  char text[256];
  snprintf(text, sizeof text, "No slot of CALLBACK %s left (%u: SLOTS n declares more)", cc->cls.name, cc->slots);
  xb_ffi_fail(ctx, ret, op, EG_ARG, XB_CODE_CALLBACK_SLOTS, text, NULL, argc, argv);
}

/* oCallback:New( bTarget ): the slot it holds runs `bTarget` (a codeblock or a function reference) from now on; the
 * object. */
static void callback_new(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv) {
  callback_class *cc = class_of(&argv[0]);
  if (argc < 2 || (argv[1].type != XB_T_BLOCK && argv[1].type != XB_T_SYMBOL)) {
    xb_ffi_fail(ctx, r, "NEW", EG_ARG, XB_CODE_FFI_ARGUMENT, NULL, NULL, argc, argv);
    return;
  }
  share_target(&argv[1]);
  xb_rlock_lock(&cc->lock);
  int64_t slot = var_of(&argv[0], C_SLOT)->v.i;
  if (slot >= 0) /* bound already: another target */
    cc->targets[slot] = argv[1];
  else if ((slot = take_slot_locked(cc, &argv[1], 1)) >= 0)
    xb_set_int(var_of(&argv[0], C_SLOT), slot);
  if (slot >= 0) xb_set_logical(var_of(&argv[0], C_RELEASED), 0);
  xb_rlock_unlock(&cc->lock);
  if (slot < 0) {
    no_slot(ctx, r, cc, "NEW", argc, argv);
    return;
  }
  *r = argv[0];
}

/* The slot given back, once: C must call it no more (a call of it then runs nothing and gives zeroes, until another
 * object or call takes the slot: then it runs that one's target). */
static void release(const xb_item *o) {
  callback_class *cc = class_of(o);
  xb_rlock_lock(&cc->lock);
  int64_t slot = var_of(o, C_SLOT)->v.i;
  if (slot >= 0) give_slot_locked(cc, slot);
  xb_set_int(var_of(o, C_SLOT), -1);
  xb_set_logical(var_of(o, C_RELEASED), 1);
  xb_rlock_unlock(&cc->lock);
}

static void callback_release(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(argc);
  release(&argv[0]);
  xb_set_nil(r);
}

/* oCallback:Address(): the C function C calls, a POINTER (NIL while it holds no slot). */
static void callback_address(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  int64_t slot = slot_of(&argv[0]);
  xb_ffi_give_pointer(ctx, r, slot < 0 ? NULL : class_of(&argv[0])->type->code[slot], NULL, NULL, NULL);
}

/* The class's destructor: an object the program no longer reaches gives its slot back. */
static void callback_destroy(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(r);
  XB_UNUSED(argc);
  release(&argv[0]);
}

static const xb_class_method callback_methods[] = {
  {"NEW", callback_new}, {"RELEASE", callback_release}, {"ADDRESS", callback_address}};

xb_class *xb_callback_class_new(const xb_ctype *t) {
  callback_class *cc = calloc(1, sizeof *cc);
  if (!cc) xb_gc_fatal("out of memory");
  cc->cls = (xb_class){t->name, C_COUNT_, callback_vars, NULL, XB_TABLE_SIZE(callback_methods), callback_methods,
                       callback_destroy, t};
  cc->type = t;
  cc->slots = (uint32_t)t->slots;
  cc->targets = calloc(cc->slots ? cc->slots : 1, sizeof *cc->targets);
  cc->taken = calloc(cc->slots ? cc->slots : 1, 1);
  if (!cc->targets || !cc->taken) xb_gc_fatal("out of memory");
  for (uint32_t k = 0; k < cc->slots; ++k) xb_set_nil(&cc->targets[k]);
  xb_gc_add_root(cc->targets, cc->slots);
  return &cc->cls; /* its lock zeroed: free (XB_RLOCK_INIT) */
}

void xb_callback_new(xb_ctx *ctx, xb_item *ret, const xb_class *cls) {
  XB_UNUSED(ctx);
  xb_object *o = xb_object_new(cls);
  xb_set_int(&o->vars[C_SLOT], -1);
  xb_set_logical(&o->vars[C_RELEASED], 0);
  xb_set_object(ret, o);
  xb_gc_finalizable(o);
}

int xb_callback_pointer(xb_ctx *ctx, const xb_ctype *cb, const xb_item *v, void **out, const char *op, uint32_t argc,
                        xb_item *argv) {
  callback_class *cc = (callback_class *)xb_ctype_class(ctx, NULL, cb, op, argc, argv);
  if (!cc) return -1;
  if (!is_callback(v, cc)) return 0;
  xb_rlock_lock(&cc->lock);
  int64_t slot = var_of(v, C_SLOT)->v.i;
  int released = var_of(v, C_RELEASED)->v.l;
  xb_rlock_unlock(&cc->lock);
  if (slot < 0) {
    xb_ffi_fail(ctx, NULL, op, EG_ARG, XB_CODE_FFI_RELEASED, released ? released_text : unbound_text, NULL, argc,
                argv);
    return -1;
  }
  *out = cc->type->code[slot];
  return 1;
}

/* A slot taken by a call, given back after it (xb_ffi_callback_done). */
typedef struct call_slot {
  callback_class *cc;
  int64_t slot;
} call_slot;

int xb_ffi_callback(xb_ctx *ctx, xb_item *ret, const char *fn, uint32_t argc, xb_item *argv, uint32_t k,
                    const xb_ctype *cb, void **out, void **token) {
  xb_item v;
  xb_ffi_arg(ctx, argc, argv, k, &v);
  *out = NULL;
  *token = NULL;
  callback_class *cc = (callback_class *)xb_ctype_class(ctx, ret, cb, fn, argc, argv);
  if (!cc) return 0;
  if (v.type == XB_T_NIL) return 1;
  if (v.type == XB_T_POINTER) { /* a C function's address */
    *out = v.v.p;
    return 1;
  }
  if (v.type == XB_T_BLOCK || v.type == XB_T_SYMBOL) {
    share_target(&v);
    xb_rlock_lock(&cc->lock);
    int64_t slot = take_slot_locked(cc, &v, 2);
    xb_rlock_unlock(&cc->lock);
    call_slot *taken = slot < 0 ? NULL : malloc(sizeof *taken);
    if (slot >= 0 && !taken) xb_gc_fatal("out of memory");
    if (!taken) {
      no_slot(ctx, ret, cc, fn, argc, argv);
      return 0;
    }
    *taken = (call_slot){cc, slot};
    *token = taken;
    *out = cc->type->code[slot];
    return 2;
  }
  int got = xb_callback_pointer(ctx, cb, &v, out, fn, argc, argv);
  if (got > 0) return 1;
  if (got == 0) xb_ffi_fail(ctx, ret, fn, EG_ARG, XB_CODE_FFI_ARGUMENT, NULL, NULL, argc, argv);
  return 0;
}

void xb_ffi_callback_done(void *token) {
  call_slot *taken = token;
  if (!taken) return;
  xb_rlock_lock(&taken->cc->lock);
  give_slot_locked(taken->cc, taken->slot);
  xb_rlock_unlock(&taken->cc->lock);
  free(taken);
}

/* The context callbacks on this thread run in: the one of the C call running on it (xb_ffi_enter), or the one made
 * for a thread no xBase code started (`foreign`, kept while the thread lives: `foreignValue` frees it at its end). */
static XB_THREAD_LOCAL xb_ctx *calling;
static XB_THREAD_LOCAL xb_ctx *foreign;
static xb_thread_value foreignValue;
static xb_once_flag foreignOnce = XB_ONCE_INIT;

void *xb_ffi_enter(xb_ctx *ctx) {
  xb_ctx *previous = calling;
  calling = ctx;
  return previous;
}

void xb_ffi_leave(void *previous) { calling = previous; }

/* A thread no xBase code started ends (on Windows also a fiber of it deleted, whose thread may call back again): the
 * context made for it goes, attached for that. */
static void foreign_done(void *p) {
  int base = 0; /* its address: the frame the thread's stack is scanned from */
  if (foreign == p) foreign = NULL;
  xb_gc_thread_attach(&base);
  xb_ctx_free(p);
  xb_gc_thread_detach();
}

static void foreign_once(void) {
  if (!xb_thread_value_new(&foreignValue, foreign_done)) xb_gc_fatal("no thread value left for callbacks");
}

/* The thread attached for the callback (its first frame `base`), its context made the first time, else bound to this
 * attachment (the last one's ended). */
static xb_ctx *foreign_enter(const void *base) {
  xb_gc_thread_attach(base);
  if (!foreign) {
    xb_once(&foreignOnce, foreign_once);
    foreign = xb_ctx_new();
    const char *low, *high;
    if (xb_platform_stack_bounds(&low, &high)) xb_ctx_set_stack(foreign, low, high);
    xb_thread_value_set(foreignValue, foreign);
  } else {
    xb_gc_rebind(foreign);
  }
  calling = foreign;
  return foreign;
}

/* After the callback: the destructors the collector gave the context run (it may not test anything for long); a QUIT
 * the callback made ends the program (the thread's code has no caller to give it to), the rest of its unwind ends with
 * it (one raised on every context, the program ending, stays: no callback runs then); the thread leaves the collector,
 * back to its C. */
static void foreign_leave(xb_ctx *ctx, uint32_t before) {
  xb_pending_gc(ctx);
  if (!before) {
    if (xb_pending_get(ctx) & XB_PENDING_QUIT) xb_quit_all(ctx);
    xb_pending_clear(ctx, XB_PENDING_UNWIND);
  }
  calling = NULL;
  xb_gc_thread_detach();
}

/* The call itself: the slot's target with the arguments, its result into `result`. */
static void call(xb_ctx *ctx, callback_class *cc, const xb_ctype *cb, uint32_t slot, char *args, void *result) {
  uint32_t n = (uint32_t)cb->count;
  xb_item *argv = malloc((n + 1) * sizeof *argv), r;
  if (!argv) xb_gc_fatal("out of memory");
  xb_rlock_lock(&cc->lock);
  int taken = cc->taken[slot] != 0;
  argv[0] = cc->targets[slot];
  xb_rlock_unlock(&cc->lock);
  if (!taken) { /* given back: C called it after (a released object's) */
    free(argv);
    return;
  }
  for (uint32_t k = 1; k <= n; ++k) xb_set_nil(&argv[k]);
  xb_set_nil(&r);
  for (uint32_t k = 0; k <= n; ++k) xb_gc_root_push(ctx, &argv[k]);
  xb_gc_root_push(ctx, &r);
  for (uint32_t k = 0; k < n; ++k) xb_cvalue_read(ctx, &argv[k + 1], cb->fields[k].type, args + cb->fields[k].offset);
  xbf_EVAL(ctx, &r, n + 1, argv);
  if (cb->element && !(xb_pending_get(ctx) & XB_PENDING_UNWIND))
    xb_cvalue_write(ctx, cb->element, result, &r, cb->name);
  xb_gc_root_pop(ctx, n + 2);
  free(argv);
}

void xb_callback_invoke(const xb_ctype *cb, uint32_t slot, void *args, void *result) {
  callback_class *cc = cb->cls;
  xb_ctx *ctx = calling;
  xb_gc_unblocked saved;
  int unblocked = 0, entered = 0, base = 0; /* `base`'s address: the frame a foreign thread's stack is scanned from */
  memset(result, 0, XB_CALLBACK_CELL);
  if (!cc || slot >= cc->slots) return;
  if (!ctx) { /* a thread no xBase code runs on (a callback within a callback finds the one it entered) */
    if (xb_gc_attached()) /* xBase's, out of every C call the FFI makes: C code of the program's own called C */
      xb_gc_fatal("a callback from C that xBase code called not through the FFI: wrap that call in xb_ffi_enter and "
                  "xb_ffi_leave");
    ctx = foreign_enter(&base);
    entered = 1;
  } else {
    unblocked = xb_gc_unblock(&saved); /* a BLOCKING call's: xBase runs again on this thread meanwhile */
  }
  uint32_t before = xb_pending_get(ctx) & XB_PENDING_UNWIND;
  if (!before) {
    /* A call that is not BLOCKING may have given C the addresses of collected memory (a string's bytes, a structure's
     * memory) that C keeps where no scan sees them: nothing moves while the callback runs. */
    if (!unblocked && !entered) xb_gc_hold();
    call(ctx, cc, cb, slot, args, result);
    if (!unblocked && !entered) xb_gc_release();
  }
  if (entered) foreign_leave(ctx, before);
  else if (unblocked) xb_gc_reblock(&saved);
}

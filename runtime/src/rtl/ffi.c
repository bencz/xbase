/* The FFI's side in the runtime (docs/ffi.md): what the thunk the compiler makes for each EXTERN C FUNCTION calls to
 * find the C function, to turn its arguments into C values, and to turn C values into xBase ones. */
#include "xbrt_int.h"

#include "core/codepage.h"
#include "platform/atomic.h"
#include "platform/platform.h"

#include <stdio.h>
#include <stdlib.h>

/* The value argument `k` designates: NIL when it was left out, what a reference designates when it is one. */
void xb_ffi_arg(xb_ctx *ctx, uint32_t argc, xb_item *argv, uint32_t k, xb_item *out) {
  if (k >= argc) xb_set_nil(out);
  else if (argv[k].type == XB_T_CELL || argv[k].type == XB_T_REF) xb_ref_get(ctx, &argv[k], out);
  else *out = argv[k];
}

/* An error of the call of the C function `fn`, or of a structure's operation (rtl/cstruct.c): the error block may give
 * the result instead, into `ret`; shown in the function's frame, with the arguments' values (an `@` argument's, not the
 * reference: the call is not made). */
void xb_ffi_fail(xb_ctx *ctx, xb_item *ret, const char *fn, int32_t gencode, int32_t subcode, const char *description,
                 const char *filename, uint32_t argc, xb_item *argv) {
  if (xb_pending(ctx)) return; /* an unwind a callback left, which the call's result follows: that one goes on */
  xb_args_values(ctx, 0, argc, argv);
  xb_error_in_described(ctx, fn, ret, gencode, subcode, description, fn, filename, XB_ERR_SUBSTITUTE, argc, argv);
}

/* An argument of a type its C parameter does not take: 0. */
static int argument_error(xb_ctx *ctx, xb_item *ret, const char *fn, uint32_t argc, xb_item *argv) {
  xb_ffi_fail(ctx, ret, fn, EG_ARG, XB_CODE_FFI_ARGUMENT, NULL, NULL, argc, argv);
  return 0;
}

void *xb_ffi_symbol(xb_ctx *ctx, xb_item *ret, void **slot, const char *file, const char *symbol, const char *fn,
                    uint32_t argc, xb_item *argv) {
  void *found = xb_atomic_loadptr(slot, XB_ACQUIRE);
  if (found) return found;
  char why[512], text[1024];
  void *library = NULL;
  const char *loaded = file; /* the files in turn until one loads */
  size_t told = 0;           /* the text so far: each file that did not load, and why */
  text[0] = '\0';
  while (*loaded) {
    why[0] = '\0';
    library = xb_platform_library_open(loaded, why, sizeof why);
    if (library) break;
    if (told < sizeof text) {
      int n = snprintf(text + told, sizeof text - told, "%s%s: %s", told ? "; " : "Cannot load ", loaded, why);
      told += n > 0 ? (size_t)n : 0;
    }
    loaded += strlen(loaded) + 1;
  }
  if (!library) {
    xb_ffi_fail(ctx, ret, fn, EG_OPEN, XB_CODE_FFI_LIBRARY, text, file, argc, argv);
    return NULL;
  }
  for (const char *name = symbol; !found && *name; name += strlen(name) + 1)
    found = xb_platform_library_symbol(library, name);
  if (!found) {
    snprintf(text, sizeof text, "No function %s in %s", symbol, loaded);
    xb_ffi_fail(ctx, ret, fn, EG_NOFUNC, XB_CODE_FFI_SYMBOL, text, loaded, argc, argv);
    return NULL;
  }
  xb_atomic_storeptr(slot, found, XB_RELEASE); /* two threads that both look find the same address */
  return found;
}

int xb_ffi_int(xb_ctx *ctx, xb_item *ret, const char *fn, uint32_t argc, xb_item *argv, uint32_t k,
               uint32_t is_unsigned, int64_t *out) {
  xb_item v;
  xb_ffi_arg(ctx, argc, argv, k, &v);
  *out = 0;
  if (v.type == XB_T_NIL) return 1;
  uint64_t bits; /* C keeps the low ones its type holds */
  if (xb_is_number(&v) && xb_num_to_c_bits(&v, is_unsigned != 0, &bits)) {
    memcpy(out, &bits, sizeof bits);
    return 1;
  }
  return argument_error(ctx, ret, fn, argc, argv);
}

int xb_ffi_double(xb_ctx *ctx, xb_item *ret, const char *fn, uint32_t argc, xb_item *argv, uint32_t k, double *out) {
  xb_item v;
  xb_ffi_arg(ctx, argc, argv, k, &v);
  *out = 0;
  if (v.type == XB_T_NIL) return 1;
  if (!xb_is_number(&v)) return argument_error(ctx, ret, fn, argc, argv);
  *out = xb_num_value(&v);
  return 1;
}

int xb_ffi_bool(xb_ctx *ctx, xb_item *ret, const char *fn, uint32_t argc, xb_item *argv, uint32_t k, int32_t *out) {
  xb_item v;
  xb_ffi_arg(ctx, argc, argv, k, &v);
  *out = 0;
  if (v.type == XB_T_NIL) return 1;
  if (v.type != XB_T_LOGICAL) return argument_error(ctx, ret, fn, argc, argv);
  *out = v.v.l != 0;
  return 1;
}

/* The owned pointers: objects of the runtime class OwnedPointer, whose variables no message reaches. ADDRESS holds the
 * address in its v.p (NULL once released, the one POINTER item that may hold it), exchanged atomically: the owner
 * runs once, whichever thread releases it. RELEASE holds the compiled function that calls the owner (xb_ffi_release),
 * OWNER the owner's address (NULL: memory xBase made), both in v.p. SIZE: the bytes of memory xBase made (0: C's, of
 * a size not known). HOLDS: for the memory of a structure (xBase's, or C's a typed pointer gave), a hash of what keeps
 * alive the memory each pointer stored in it points at, by the pointer's offset (xb_ffi_owned_hold); else NIL. */
enum { O_ADDRESS, O_RELEASE, O_OWNER, O_SIZE, O_HOLDS, O_COUNT_ };
static const xb_class_var owned_vars[] = {{"(ADDRESS)", XB_VAR_ANY}, {"(RELEASE)", XB_VAR_ANY}, {"(OWNER)", XB_VAR_ANY},
                                          {"(SIZE)", XB_VAR_ANY},    {"(HOLDS)", XB_VAR_ANY}};
_Static_assert(XB_TABLE_SIZE(owned_vars) == O_COUNT_, "one O_ index per OwnedPointer variable");
_Static_assert(sizeof(xb_ffi_release) == sizeof(void *), "a function's address fits an item's v.p");

static void **owned_address(const xb_item *o) { return &((xb_object *)o->v.p)->vars[O_ADDRESS].v.p; }

/* Gives the address up, once: the owner runs on it (outside the collector's pause: it is C, may take long), a C call
 * of `ctx`'s, whose callbacks run in it. */
static void owned_release(xb_ctx *ctx, const xb_item *o) {
  void *address = xb_atomic_xchgptr(owned_address(o), NULL, XB_ACQ_REL);
  if (!address) return;
  xb_ffi_release release;
  memcpy(&release, &((xb_object *)o->v.p)->vars[O_RELEASE].v.p, sizeof release);
  void *previous = xb_ffi_enter(ctx);
  release(address);
  xb_ffi_leave(previous);
}

/* oPointer:Release(): calls the owner now (once: later calls, and the collector, do nothing). */
static void owned_release_method(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  xb_set_nil(r);
  owned_release(ctx, &argv[0]);
}

/* The class's destructor: an owned pointer the program no longer reaches. */
static void owned_destroy(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv) {
  XB_UNUSED(r);
  XB_UNUSED(argc);
  owned_release(ctx, &argv[0]);
}

static const xb_class_method owned_methods[] = {{"RELEASE", owned_release_method}};
static const xb_class owned_class = {"OWNEDPOINTER", O_COUNT_,       owned_vars, NULL, XB_TABLE_SIZE(owned_methods),
                                     owned_methods,  owned_destroy, NULL};

static int is_owned(const xb_item *v) {
  return v->type == XB_T_OBJECT && ((const xb_object *)v->v.p)->cls == &owned_class;
}

int xb_ffi_owned_address(const xb_item *v, const void *callee, const void *expect, void **out) {
  if (!is_owned(v)) return 0;
  void *at = xb_atomic_loadptr((void *const *)owned_address(v), XB_ACQUIRE);
  /* the owner itself, called by the program, on the whole address: the collector frees nothing then */
  if (at && callee && ((const xb_object *)v->v.p)->vars[O_OWNER].v.p == callee && (!expect || expect == at))
    at = xb_atomic_xchgptr(owned_address(v), NULL, XB_ACQ_REL);
  *out = at;
  return 1;
}

int xb_ffi_owned_alive(const xb_item *v) {
  return !is_owned(v) || xb_atomic_loadptr((void *const *)owned_address(v), XB_ACQUIRE) != NULL;
}

int xb_ffi_owned_extent(const xb_item *keep, char **base, uint64_t *size) {
  if (!is_owned(keep)) return 0;
  *base = xb_atomic_loadptr((void *const *)owned_address(keep), XB_ACQUIRE);
  *size = (uint64_t)((const xb_object *)keep->v.p)->vars[O_SIZE].v.i;
  return *base != NULL;
}

/* The hash of what `keep` holds, or NULL (it keeps no structure's memory). */
static xb_hash *holds_of(const xb_item *keep) {
  if (!is_owned(keep)) return NULL;
  const xb_item *h = &((const xb_object *)keep->v.p)->vars[O_HOLDS];
  return h->type == XB_T_HASH ? h->v.p : NULL;
}

int xb_ffi_owned_holds(const xb_item *keep) { return holds_of(keep) != NULL; }

int xb_ffi_owned_fits(const xb_item *keep, const void *at, uint64_t n, uint64_t size) {
  char *base;
  uint64_t extent;
  if (!xb_ffi_owned_extent(keep, &base, &extent) || !extent) return 1;
  if ((const char *)at < base || (uint64_t)((const char *)at - base) > extent) return 0;
  uint64_t room = extent - (uint64_t)((const char *)at - base);
  return !size || n <= room / size;
}

/* Whether `p` is in the memory owned pointer `keep` has: from its address on within its size, or its address alone
 * (C's memory, of a size not known). */
static int contains(const xb_item *keep, const void *p) {
  char *base;
  uint64_t size;
  if (!xb_ffi_owned_extent(keep, &base, &size)) return 0;
  return (const char *)p == base || (size && (const char *)p > base && (uint64_t)((const char *)p - base) < size);
}

int xb_ffi_owned_held(const xb_item *keep, const void *at, const void *p, xb_item *held) {
  xb_hash *h = holds_of(keep);
  char *base;
  uint64_t size;
  if (!h || !xb_ffi_owned_extent(keep, &base, &size)) return 0;
  xb_item key;
  xb_set_int(&key, (int64_t)((const char *)at - base));
  return xb_hash_get(h, &key, held) && contains(held, p);
}

int xb_ffi_owned_find(xb_ctx *ctx, const xb_item *keep, const void *p, xb_item *found) {
  if (contains(keep, p)) {
    *found = *keep;
    return 1;
  }
  xb_hash *h = holds_of(keep);
  if (!h || !xb_hash_length(h)) return 0;
  xb_item copy, key, held;
  xb_set_nil(&copy);
  xb_gc_root_push(ctx, &copy);
  xb_hash_snapshot(&copy, h); /* a local copy: the source may change meanwhile, in another thread */
  int got = 0;
  for (int64_t pos = 1; !got && xb_hash_entry(copy.v.p, pos, &key, &held); ++pos)
    if (contains(&held, p)) {
      *found = held;
      got = 1;
    }
  xb_gc_root_pop(ctx, 1);
  return got;
}

int xb_ffi_owned_hold(xb_ctx *ctx, const xb_item *keep, const void *at, const xb_item *held) {
  xb_hash *h = holds_of(keep);
  if (!h) return held->type == XB_T_NIL;
  char *base;
  uint64_t size;
  if (!xb_ffi_owned_extent(keep, &base, &size)) return 1; /* released: nothing to hold */
  xb_item key;
  xb_set_int(&key, (int64_t)((const char *)at - base));
  if (held->type == XB_T_NIL) xb_hash_remove(h, &key);
  else xb_hash_put(ctx, h, &key, held); /* `keep` and `held` are reachable from the caller's roots */
  return 1;
}

int xb_ffi_owned_hold_copy(xb_ctx *ctx, const xb_item *dst, const void *to, const xb_item *src, const void *from,
                           uint64_t n) {
  xb_hash *h = holds_of(src);
  char *base;
  uint64_t size;
  if (!h || !xb_hash_length(h) || !xb_ffi_owned_extent(src, &base, &size)) return 1;
  int64_t first = (const char *)from - base;
  xb_item copy, key, held;
  xb_set_nil(&copy);
  xb_gc_root_push(ctx, &copy);
  xb_hash_snapshot(&copy, h); /* a local copy: the source may change meanwhile, in another thread */
  int ok = 1;
  for (int64_t pos = 1; ok && xb_hash_entry(copy.v.p, pos, &key, &held); ++pos) {
    int64_t at = key.v.i - first;
    if (at < 0 || (uint64_t)at >= n) continue;
    if (!to) { /* only whether `dst` can hold it */
      ok = xb_ffi_owned_holds(dst);
      continue;
    }
    xb_gc_root_push(ctx, &held);
    ok = xb_ffi_owned_hold(ctx, dst, (const char *)to + at, &held);
    xb_gc_root_pop(ctx, 1);
  }
  xb_gc_root_pop(ctx, 1);
  return ok;
}

int xb_ffi_pointer(xb_ctx *ctx, xb_item *ret, const char *fn, uint32_t argc, xb_item *argv, uint32_t k,
                   const xb_ctype *pointee, const void *callee, void **out) {
  xb_item v;
  xb_ffi_arg(ctx, argc, argv, k, &v);
  int got = xb_cstruct_pointer(ctx, ret, &v, pointee, callee, out, fn, argc, argv);
  if (got > 0) return 1;
  return got < 0 ? 0 : argument_error(ctx, ret, fn, argc, argv);
}

/* Memory for `count` values of `size` bytes and one more (a terminator), which the thunk frees after the call
 * (xb_ffi_free) or a conversion back frees itself. */
static void *scratch(size_t count, size_t size) {
  void *p = count < SIZE_MAX / size - 1 ? malloc((count + 1) * size) : NULL;
  if (!p) xb_gc_fatal("out of memory");
  return p;
}

/* A copy of a string's bytes, NUL-terminated (scratch). */
static char *copy_of(const xb_str *str) {
  size_t len = str->len;
  char *copy = scratch(len, 1);
  memcpy(copy, xb_str_data(str), len);
  copy[len] = '\0';
  return copy;
}

int xb_ffi_cstring(xb_ctx *ctx, xb_item *ret, const char *fn, uint32_t argc, xb_item *argv, uint32_t k, uint32_t copy,
                   const char **out) {
  *out = NULL;
  xb_item v;
  xb_ffi_arg(ctx, argc, argv, k, &v);
  if (v.type == XB_T_NIL) return 1;
  if (v.type == XB_T_POINTER) {
    *out = v.v.p;
    return 1;
  }
  if (v.type != XB_T_STRING) return argument_error(ctx, ret, fn, argc, argv);
  if (copy || (v.v.s->flags & XB_STR_VIEW)) { /* a view's bytes have no NUL after them */
    *out = copy_of(v.v.s);
    return 2;
  }
  *out = xb_str_data(v.v.s);
  return 1;
}

int xb_ffi_buffer(xb_ctx *ctx, xb_item *ret, const char *fn, uint32_t argc, xb_item *argv, uint32_t k, char **out) {
  *out = NULL;
  xb_item v;
  xb_ffi_arg(ctx, argc, argv, k, &v);
  if (v.type == XB_T_NIL) return 1;
  if (v.type == XB_T_POINTER) {
    *out = v.v.p;
    return 1;
  }
  if (v.type != XB_T_STRING) return argument_error(ctx, ret, fn, argc, argv);
  *out = copy_of(v.v.s);
  return 2;
}

int xb_ffi_wstring(xb_ctx *ctx, xb_item *ret, const char *fn, uint32_t argc, xb_item *argv, uint32_t k,
                   uint16_t **out) {
  *out = NULL;
  xb_item v;
  xb_ffi_arg(ctx, argc, argv, k, &v);
  if (v.type == XB_T_NIL) return 1;
  if (v.type == XB_T_POINTER) {
    *out = v.v.p;
    return 1;
  }
  if (v.type != XB_T_STRING) return argument_error(ctx, ret, fn, argc, argv);
  const struct xb_codepage *cp = xb_codepage_of(ctx);
  const char *s = xb_str_data(v.v.s);
  size_t len = v.v.s->len, units = 0;
  uint16_t *w = scratch(len, 2 * sizeof *w); /* a character is a byte at least, and two units at most */
  for (size_t at = 0, n = 0; at < len; at += n) {
    uint32_t c = xb_cp_decode(cp, s, len, at, &n);
    units += (size_t)xb_utf16_units(c, w + units);
  }
  w[units] = 0;
  *out = w;
  return 2;
}

void xb_ffi_free(void *p) { free(p); }

void xb_ffi_blocking(void (*fn)(void *), void *frame) { xb_blocking_run(fn, frame); }

void xb_ffi_give_int(xb_item *to, int64_t v, uint32_t is_unsigned) {
  if (is_unsigned) xb_set_uint(to, (uint64_t)v);
  else xb_set_int(to, v);
}

void xb_ffi_give_double(xb_ctx *ctx, xb_item *to, double v) { xb_set_double(to, v, xb_decimals(ctx)); }

void xb_ffi_give_bool(xb_item *to, int32_t v) { xb_set_logical(to, v != 0); }

/* An owned pointer of `p` (`size` bytes, 0: not known), into `to` (a root); `holds`: it keeps a structure's memory. */
static void owned_new(xb_item *to, void *p, xb_ffi_release release, const void *owner, uint64_t size, int holds) {
  xb_object *o = xb_object_new(&owned_class);
  xb_set_ptr(&o->vars[O_ADDRESS], XB_T_POINTER, p);
  xb_set_ptr(&o->vars[O_RELEASE], XB_T_POINTER, NULL);
  memcpy(&o->vars[O_RELEASE].v.p, &release, sizeof release);
  xb_set_ptr(&o->vars[O_OWNER], XB_T_POINTER, (void *)(uintptr_t)owner);
  xb_set_int(&o->vars[O_SIZE], (int64_t)size);
  xb_set_object(to, o);
  xb_gc_finalizable(o);
  if (!holds) return;
  xb_hash *h = xb_hash_alloc(); /* `to` keeps the object meanwhile */
  o = to->v.p;
  xb_set_hash(&o->vars[O_HOLDS], h);
  xb_gc_write(o);
}

void xb_ffi_owned_memory(xb_item *to, void *p, uint64_t size) { owned_new(to, p, free, NULL, size, 1); }

void xb_ffi_give_pointer(xb_ctx *ctx, xb_item *to, void *p, const xb_ctype *pointee, xb_ffi_release release,
                         const void *owner) {
  if (!p) {
    xb_set_nil(to);
    return;
  }
  if (!pointee) {
    if (release) owned_new(to, p, release, owner, 0, 0);
    else xb_set_ptr(to, XB_T_POINTER, p);
    return;
  }
  xb_item keep; /* what keeps the memory a typed pointer's object points at: its owned pointer, else nothing */
  xb_set_nil(&keep);
  xb_gc_root_push(ctx, &keep);
  if (release) owned_new(&keep, p, release, owner, 0, 1);
  xb_cstruct_view(ctx, to, p, pointee, &keep);
  xb_gc_root_pop(ctx, 1);
}

void xb_ffi_give_cstring(xb_item *to, const char *s) {
  if (s) xb_set_str(to, xb_str_new(s, strlen(s)));
  else xb_set_nil(to);
}

void xb_ffi_give_wstring(xb_ctx *ctx, xb_item *to, const uint16_t *w) {
  if (!w) {
    xb_set_nil(to);
    return;
  }
  const struct xb_codepage *cp = xb_codepage_of(ctx);
  size_t units = 0;
  while (w[units]) ++units;
  char *bytes = scratch(units, 4); /* a unit, or a pair of them, is 4 bytes at most */
  size_t len = 0;
  for (size_t k = 0; k < units; ++k) {
    uint32_t c = w[k];
    if (xb_utf16_high(c) && k + 1 < units && xb_utf16_low(w[k + 1]))
      c = xb_utf16_pair(c, w[++k]);
    else if (xb_utf16_surrogate(c))
      c = 0xFFFD; /* a surrogate alone */
    len += xb_cp_put(cp, c, bytes + len);
  }
  xb_set_str(to, xb_str_new(bytes, len));
  free(bytes);
}

/* `v` into the variable a reference designates, rooted meanwhile (a new string, an owned pointer: what the thunk's
 * own item holds no collection sees). */
static void store(xb_ctx *ctx, const xb_item *ref, xb_item *v) {
  xb_gc_root_push(ctx, v);
  xb_ref_set(ctx, ref, v);
  xb_gc_root_pop(ctx, 1);
}

void xb_ffi_out(xb_ctx *ctx, uint32_t argc, xb_item *argv, uint32_t k, const xb_item *v) {
  xb_item value = *v;
  if (k < argc && (argv[k].type == XB_T_CELL || argv[k].type == XB_T_REF)) store(ctx, &argv[k], &value);
}

void xb_ffi_out_pointer(xb_ctx *ctx, uint32_t argc, xb_item *argv, uint32_t k, void *p, const xb_ctype *pointee,
                        xb_ffi_release release, const void *owner) {
  if (k >= argc || (argv[k].type != XB_T_CELL && argv[k].type != XB_T_REF)) return;
  xb_item v;
  xb_ref_get(ctx, &argv[k], &v);
  if (p && xb_cstruct_at(&v, p, pointee)) return; /* C left the address of the object it was given: it stays */
  const xb_item *kept = xb_cstruct_keep(&v); /* a structure's or array's object: what keeps its memory */
  xb_item keep = kept ? *kept : v, found;
  xb_gc_root_push(ctx, &keep);
  int in = p && xb_ffi_owned_find(ctx, &keep, p, &found);
  xb_gc_root_pop(ctx, 1);
  if (in) {
    /* an address in memory an owned pointer has already (C gave it back, a part of it, or what a pointer stored in it
     * points at: the next node of a list): a value kept by that one, never a second owner of it; a POINTER when a
     * structure there would reach past that memory */
    char *base;
    uint64_t size;
    int whole = xb_ffi_owned_extent(&found, &base, &size) && (char *)p == base; /* the owned pointer's own address */
    xb_gc_root_push(ctx, &found);
    if (pointee && xb_ffi_owned_fits(&found, p, 1, pointee->size)) xb_cstruct_view(ctx, &v, p, pointee, &found);
    else if (whole && !pointee) v = found;
    else xb_set_ptr(&v, XB_T_POINTER, p);
    xb_gc_root_pop(ctx, 1);
  } else {
    xb_ffi_give_pointer(ctx, &v, p, pointee, release, owner);
  }
  store(ctx, &argv[k], &v);
}

void xb_ffi_out_buffer(xb_ctx *ctx, uint32_t argc, xb_item *argv, uint32_t k, const char *bytes) {
  if (!bytes || k >= argc || (argv[k].type != XB_T_CELL && argv[k].type != XB_T_REF)) return;
  xb_item v;
  xb_ref_get(ctx, &argv[k], &v);
  if (v.type != XB_T_STRING) return; /* a POINTER: C wrote where it points */
  xb_set_str(&v, xb_str_new(bytes, v.v.s->len));
  store(ctx, &argv[k], &v);
}

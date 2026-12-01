/* The FFI's side in the runtime (docs/ffi.md): what the thunk the compiler makes for each EXTERN C FUNCTION calls to
 * find the C function, to turn its arguments into C values, and to turn C values into xBase ones. */
#include "xbrt_int.h"

#include "core/codepage.h"
#include "platform/atomic.h"
#include "platform/platform.h"

#include <math.h>
#include <stdio.h>
#include <stdlib.h>

/* The value argument `k` designates: NIL when it was left out, what a reference designates when it is one. */
static void value_of(xb_ctx *ctx, uint32_t argc, xb_item *argv, uint32_t k, xb_item *out) {
  if (k >= argc) xb_set_nil(out);
  else if (argv[k].type == XB_T_CELL || argv[k].type == XB_T_REF) xb_ref_get(ctx, &argv[k], out);
  else *out = argv[k];
}

/* An error of the call of the C function `fn` (the error block may give the call's result instead, into `ret`), shown
 * in its frame, with the arguments' values (an `@` argument's, not the reference: the call is not made). */
static void fail(xb_ctx *ctx, xb_item *ret, const char *fn, int32_t gencode, int32_t subcode, const char *description,
                 const char *filename, uint32_t argc, xb_item *argv) {
  xb_args_values(ctx, 0, argc, argv);
  xb_error_in_described(ctx, fn, ret, gencode, subcode, description, fn, filename, XB_ERR_SUBSTITUTE, argc, argv);
}

/* An argument of a type its C parameter does not take: 0. */
static int argument_error(xb_ctx *ctx, xb_item *ret, const char *fn, uint32_t argc, xb_item *argv) {
  fail(ctx, ret, fn, EG_ARG, XB_CODE_FFI_ARGUMENT, NULL, NULL, argc, argv);
  return 0;
}

void *xb_ffi_symbol(xb_ctx *ctx, xb_item *ret, void **slot, const char *file, const char *symbol, const char *fn,
                    uint32_t argc, xb_item *argv) {
  void *found = xb_atomic_loadptr(slot, XB_ACQUIRE);
  if (found) return found;
  char why[512], text[1024];
  why[0] = '\0';
  void *library = xb_platform_library_open(file, why, sizeof why);
  if (!library) {
    snprintf(text, sizeof text, "Cannot load %s: %s", file, why);
    fail(ctx, ret, fn, EG_OPEN, XB_CODE_FFI_LIBRARY, text, file, argc, argv);
    return NULL;
  }
  for (const char *name = symbol; !found && *name; name += strlen(name) + 1)
    found = xb_platform_library_symbol(library, name);
  if (!found) {
    snprintf(text, sizeof text, "No function %s in %s", symbol, file);
    fail(ctx, ret, fn, EG_NOFUNC, XB_CODE_FFI_SYMBOL, text, file, argc, argv);
    return NULL;
  }
  xb_atomic_storeptr(slot, found, XB_RELEASE); /* two threads that both look find the same address */
  return found;
}

int xb_ffi_int(xb_ctx *ctx, xb_item *ret, const char *fn, uint32_t argc, xb_item *argv, uint32_t k,
               uint32_t is_unsigned, int64_t *out) {
  xb_item v;
  value_of(ctx, argc, argv, k, &v);
  *out = 0;
  if (v.type == XB_T_NIL) return 1;
  if (v.type == XB_T_INT) {
    *out = v.v.i;
    return 1;
  }
  if (v.type == XB_T_DOUBLE) { /* toward zero, as C converts; past what the type's 64 bits hold, no value */
    double d = trunc(xb_num_value(&v));
    if (d >= -9223372036854775808.0 && d < 9223372036854775808.0) {
      *out = (int64_t)d;
      return 1;
    }
    if (is_unsigned && d >= 0 && d < 18446744073709551616.0) {
      *out = (int64_t)(uint64_t)d;
      return 1;
    }
  }
  return argument_error(ctx, ret, fn, argc, argv);
}

int xb_ffi_double(xb_ctx *ctx, xb_item *ret, const char *fn, uint32_t argc, xb_item *argv, uint32_t k, double *out) {
  xb_item v;
  value_of(ctx, argc, argv, k, &v);
  *out = 0;
  if (v.type == XB_T_NIL) return 1;
  if (!xb_is_number(&v)) return argument_error(ctx, ret, fn, argc, argv);
  *out = xb_num_value(&v);
  return 1;
}

int xb_ffi_bool(xb_ctx *ctx, xb_item *ret, const char *fn, uint32_t argc, xb_item *argv, uint32_t k, int32_t *out) {
  xb_item v;
  value_of(ctx, argc, argv, k, &v);
  *out = 0;
  if (v.type == XB_T_NIL) return 1;
  if (v.type != XB_T_LOGICAL) return argument_error(ctx, ret, fn, argc, argv);
  *out = v.v.l != 0;
  return 1;
}

/* The owned pointers: objects of the runtime class OwnedPointer, whose variables no message reaches. ADDRESS holds the
 * address in its v.p (NULL once released, the one POINTER item that may hold it), exchanged atomically: the owner
 * runs once, whichever thread releases it. RELEASE holds the compiled function that calls the owner (xb_ffi_release),
 * OWNER the owner's address, both in v.p. */
enum { O_ADDRESS, O_RELEASE, O_OWNER, O_COUNT_ };
static const xb_class_var owned_vars[] = {
  {"(ADDRESS)", XB_VAR_ANY}, {"(RELEASE)", XB_VAR_ANY}, {"(OWNER)", XB_VAR_ANY}};
_Static_assert(XB_TABLE_SIZE(owned_vars) == O_COUNT_, "one O_ index per OwnedPointer variable");
_Static_assert(sizeof(xb_ffi_release) == sizeof(void *), "a function's address fits an item's v.p");

static void **owned_address(const xb_item *o) { return &((xb_object *)o->v.p)->vars[O_ADDRESS].v.p; }

/* Gives the address up, once: the owner runs on it (outside the collector's pause: it is C, may take long). */
static void owned_release(const xb_item *o) {
  void *address = xb_atomic_xchgptr(owned_address(o), NULL, XB_ACQ_REL);
  if (!address) return;
  xb_ffi_release release;
  memcpy(&release, &((xb_object *)o->v.p)->vars[O_RELEASE].v.p, sizeof release);
  release(address);
}

/* oPointer:Release(): calls the owner now (once: later calls, and the collector, do nothing). */
static void owned_release_method(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(argc);
  xb_set_nil(r);
  owned_release(&argv[0]);
}

/* The class's destructor: an owned pointer the program no longer reaches. */
static void owned_destroy(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(r);
  XB_UNUSED(argc);
  owned_release(&argv[0]);
}

static const xb_class_method owned_methods[] = {{"RELEASE", owned_release_method}};
static const xb_class owned_class = {"OWNEDPOINTER", O_COUNT_,       owned_vars, NULL, XB_TABLE_SIZE(owned_methods),
                                     owned_methods,  owned_destroy};

int xb_ffi_pointer(xb_ctx *ctx, xb_item *ret, const char *fn, uint32_t argc, xb_item *argv, uint32_t k,
                   const void *callee, void **out) {
  xb_item v;
  value_of(ctx, argc, argv, k, &v);
  *out = NULL;
  if (v.type == XB_T_NIL) return 1;
  if (v.type == XB_T_POINTER) {
    *out = v.v.p;
    return 1;
  }
  if (v.type == XB_T_OBJECT && ((const xb_object *)v.v.p)->cls == &owned_class) {
    const xb_object *o = v.v.p;
    if (o->vars[O_OWNER].v.p == callee) { /* the owner itself, called by the program: the collector will not */
      *out = xb_atomic_xchgptr(owned_address(&v), NULL, XB_ACQ_REL);
    } else {
      *out = xb_atomic_loadptr((void *const *)owned_address(&v), XB_ACQUIRE);
    }
    if (*out) return 1;
    fail(ctx, ret, fn, EG_ARG, XB_CODE_FFI_RELEASED, "Owned pointer released", NULL, argc, argv);
    return 0;
  }
  return argument_error(ctx, ret, fn, argc, argv);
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
  value_of(ctx, argc, argv, k, &v);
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
  value_of(ctx, argc, argv, k, &v);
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
  value_of(ctx, argc, argv, k, &v);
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
    if (c >= 0x10000) {
      w[units++] = (uint16_t)(0xD800u + ((c - 0x10000u) >> 10));
      w[units++] = (uint16_t)(0xDC00u + ((c - 0x10000u) & 0x3FFu));
    } else {
      w[units++] = (uint16_t)c;
    }
  }
  w[units] = 0;
  *out = w;
  return 2;
}

void xb_ffi_free(void *p) { free(p); }

void xb_ffi_blocking(void (*fn)(void *), void *frame) { xb_blocking_run(fn, frame); }

void xb_ffi_give_int(xb_item *to, int64_t v, uint32_t is_unsigned) {
  if (is_unsigned && v < 0) xb_set_double(to, (double)(uint64_t)v, 0); /* past INT64_MAX */
  else xb_set_int(to, v);
}

void xb_ffi_give_double(xb_ctx *ctx, xb_item *to, double v) { xb_set_double(to, v, xb_decimals(ctx)); }

void xb_ffi_give_bool(xb_item *to, int32_t v) { xb_set_logical(to, v != 0); }

void xb_ffi_give_pointer(xb_item *to, void *p, xb_ffi_release release, const void *owner) {
  if (!p) {
    xb_set_nil(to);
    return;
  }
  if (!release) {
    xb_set_ptr(to, XB_T_POINTER, p);
    return;
  }
  xb_object *o = xb_object_new(&owned_class);
  xb_set_ptr(&o->vars[O_ADDRESS], XB_T_POINTER, p);
  xb_set_ptr(&o->vars[O_RELEASE], XB_T_POINTER, NULL);
  memcpy(&o->vars[O_RELEASE].v.p, &release, sizeof release);
  xb_set_ptr(&o->vars[O_OWNER], XB_T_POINTER, (void *)(uintptr_t)owner);
  xb_set_object(to, o);
  xb_gc_finalizable(o);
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
    if (c >= 0xD800 && c < 0xDC00 && k + 1 < units && w[k + 1] >= 0xDC00 && w[k + 1] < 0xE000)
      c = 0x10000u + ((c - 0xD800u) << 10) + ((uint32_t)w[++k] - 0xDC00u);
    else if (c >= 0xD800 && c < 0xE000)
      c = 0xFFFD; /* a surrogate alone */
    size_t n = xb_cp_encode(cp, c, bytes + len);
    if (!n) n = xb_cp_encode(cp, '?', bytes + len); /* a character the codepage has not */
    len += n;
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

void xb_ffi_out_owned(xb_ctx *ctx, uint32_t argc, xb_item *argv, uint32_t k, void *p, xb_ffi_release release,
                      const void *owner) {
  if (k >= argc || (argv[k].type != XB_T_CELL && argv[k].type != XB_T_REF)) return;
  xb_item v;
  xb_ref_get(ctx, &argv[k], &v);
  if (p && v.type == XB_T_OBJECT && ((const xb_object *)v.v.p)->cls == &owned_class &&
      ((const xb_object *)v.v.p)->vars[O_OWNER].v.p == owner &&
      xb_atomic_loadptr((void *const *)owned_address(&v), XB_ACQUIRE) == p)
    return; /* C left the address it was given: the variable keeps the owned pointer that has it */
  xb_ffi_give_pointer(&v, p, release, owner);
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

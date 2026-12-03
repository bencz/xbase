/* C structures, unions and arrays as xBase values (docs/ffi.md, Structures). The compiler describes each C type
 * (xb_ctype, laid out for the target) and registers the records a module lays out (xb_cstruct_register); the runtime
 * makes one class per STRUCTURE or UNION name, whose objects answer the fields as messages (xb_runtime_member:
 * XB_RT_FIELD), and one class for every C array (an array field, or the elements a typed pointer points at). Their
 * values live in C memory, which the collector never moves: an object holds its address and what keeps that memory
 * alive, both set when it is made and never changed. */
#include "xbrt_int.h"

#include "core/names.h"

#include <stdlib.h>

/* A record's object: (ADDRESS) the address of its memory in v.p; (KEEP) what keeps that memory: the owned pointer that
 * frees it (memory NAME() made, a C function's OWNED BY result), NIL for memory C keeps. A part of another value (a
 * field, an element) keeps what that one keeps. */
enum { R_ADDRESS, R_KEEP, R_COUNT_ };
static const xb_class_var record_vars[] = {{"(ADDRESS)", XB_VAR_ANY}, {"(KEEP)", XB_VAR_ANY}};
_Static_assert(XB_TABLE_SIZE(record_vars) == R_COUNT_, "one R_ index per record variable");

/* An array's object: (COUNT) elements of the type (TYPE) holds (its xb_ctype in v.p) at (ADDRESS), kept by (KEEP);
 * a count of -1: a pointer's elements, how many not known (AsArray( n ) tells). */
enum { A_ADDRESS, A_KEEP, A_COUNT, A_TYPE, A_COUNT_ };
static const xb_class_var array_vars[] = {
  {"(ADDRESS)", XB_VAR_ANY}, {"(KEEP)", XB_VAR_ANY}, {"(COUNT)", XB_VAR_ANY}, {"(TYPE)", XB_VAR_ANY}};
_Static_assert(XB_TABLE_SIZE(array_vars) == A_COUNT_, "one A_ index per array variable");

/* An array's enumerator (FOR EACH): the array, and the position of the current element (from 1; 0 before the first). */
enum { E_ARRAY, E_POS, E_COUNT_ };
static const xb_class_var enumerator_vars[] = {{"(ARRAY)", XB_VAR_ANY}, {"(POS)", XB_VAR_ANY}};
_Static_assert(XB_TABLE_SIZE(enumerator_vars) == E_COUNT_, "one E_ index per enumerator variable");

static const char released_text[] = "Owned pointer released";
static const char uncounted_text[] = "Pointer of no count: AsArray( n ) first";
static const char unheld_text[] = "Memory C keeps keeps no object alive: store oValue:Address()";

static const xb_class array_class, enumerator_class;

static void *address_of(const xb_item *o, uint32_t k) { return ((const xb_object *)o->v.p)->vars[k].v.p; }
static const xb_ctype *type_of_array(const xb_item *a) { return address_of(a, A_TYPE); }
static const xb_ctype *type_of_record(const xb_item *o) { return ((const xb_object *)o->v.p)->cls->ctype; }
static int64_t count_of(const xb_item *a) { return ((const xb_object *)a->v.p)->vars[A_COUNT].v.i; }

/* A record's object: its class is one of a STRUCTURE or UNION (a CALLBACK's objects are no memory: rtl/callback.c). */
static int is_record(const xb_item *v) {
  const xb_ctype *t = v->type == XB_T_OBJECT ? ((const xb_object *)v->v.p)->cls->ctype : NULL;
  return t && t->kind == XB_CTYPE_RECORD;
}
static int is_array(const xb_item *v) {
  return v->type == XB_T_OBJECT && ((const xb_object *)v->v.p)->cls == &array_class;
}

/* What keeps a record's or array's memory, for a part of it: an owned pointer, or for memory of C's NIL. */
static const xb_item *keeper(const xb_item *o, uint32_t k) { return &((const xb_object *)o->v.p)->vars[k]; }

static int same_type(const xb_ctype *a, const xb_ctype *b) {
  if (a == b) return 1;
  if (!a || !b || a->kind != b->kind) return 0;
  switch (a->kind) {
  case XB_CTYPE_RECORD: { /* by name through a pointer: types that point at each other end there */
    if (strcmp(a->name, b->name) != 0) return 0;
    if ((a->flags | b->flags) & XB_CTYPE_OPAQUE) return 1;
    if (a->flags != b->flags || a->size != b->size || a->count != b->count) return 0;
    for (uint64_t k = 0; k < a->count; ++k) {
      const xb_cfield *x = &a->fields[k], *y = &b->fields[k];
      if (strcmp(x->name, y->name) != 0 || x->offset != y->offset || !same_type(x->type, y->type)) return 0;
    }
    return 1;
  }
  case XB_CTYPE_ARRAY: return a->count == b->count && same_type(a->element, b->element);
  case XB_CTYPE_CALLBACK: { /* its parameters' names are no part of it */
    if (strcmp(a->name, b->name) != 0 || a->flags != b->flags || a->slots != b->slots || a->count != b->count ||
        !same_type(a->element, b->element))
      return 0;
    for (uint64_t k = 0; k < a->count; ++k)
      if (!same_type(a->fields[k].type, b->fields[k].type)) return 0;
    return 1;
  }
  case XB_CTYPE_TYPED:
    if (!a->element || !b->element) return a->element == b->element;
    if (a->element->kind == XB_CTYPE_RECORD && b->element->kind == XB_CTYPE_RECORD)
      return strcmp(a->element->name, b->element->name) == 0;
    return same_type(a->element, b->element);
  default: return 1;
  }
}

const xb_class *xb_ctype_class(xb_ctx *ctx, xb_item *ret, const xb_ctype *t, const char *op, uint32_t argc,
                               xb_item *argv) {
  if (t->cls) return t->cls;
  const char *kind = t->kind == XB_CTYPE_CALLBACK ? "CALLBACK" : t->flags & XB_CTYPE_UNION ? "UNION" : "STRUCTURE";
  char text[256];
  snprintf(text, sizeof text, "%s %s declared otherwise elsewhere", kind, t->name);
  xb_ffi_fail(ctx, ret, op ? op : t->name, EG_ARG, XB_CODE_CSTRUCT_CLASH, text, NULL, argc, argv);
  return NULL;
}

static const xb_class *record_class(xb_ctx *ctx, const xb_ctype *t) {
  return xb_ctype_class(ctx, NULL, t, NULL, 0, NULL);
}

/* A new object of record `t` at `at`, kept by `keep` (a root), into `r`. */
static void new_record(xb_ctx *ctx, xb_item *r, const xb_ctype *t, void *at, const xb_item *keep) {
  const xb_class *cls = record_class(ctx, t);
  if (!cls) return;
  xb_object *o = xb_object_new(cls);
  xb_set_ptr(&o->vars[R_ADDRESS], XB_T_POINTER, at);
  o->vars[R_KEEP] = *keep;
  xb_gc_write(o);
  xb_set_object(r, o);
}

/* A new array object: `count` elements of `t` at `at` (-1: not known), kept by `keep` (a root), into `r`. */
static void new_array(xb_item *r, const xb_ctype *t, void *at, int64_t count, const xb_item *keep) {
  xb_object *o = xb_object_new(&array_class);
  xb_set_ptr(&o->vars[A_ADDRESS], XB_T_POINTER, at);
  o->vars[A_KEEP] = *keep;
  xb_set_int(&o->vars[A_COUNT], count);
  xb_set_ptr(&o->vars[A_TYPE], XB_T_POINTER, (void *)(uintptr_t)t);
  xb_gc_write(o);
  xb_set_object(r, o);
}

void xb_cstruct_new(xb_ctx *ctx, xb_item *ret, const xb_ctype *record) {
  const xb_class *cls = record_class(ctx, record);
  if (!cls) return;
  if (record->kind == XB_CTYPE_CALLBACK) {
    xb_callback_new(ctx, ret, cls);
    return;
  }
  void *at = calloc(1, (size_t)record->size); /* the compiler keeps a type within the target's objects */
  if (!at) xb_gc_fatal("out of memory");
  xb_item keep;
  xb_set_nil(&keep);
  xb_gc_root_push(ctx, &keep);
  xb_ffi_owned_memory(&keep, at, record->size); /* the owned pointer that frees it */
  new_record(ctx, ret, record, at, &keep);
  xb_gc_root_pop(ctx, 1);
}

void xb_cstruct_copy(xb_ctx *ctx, xb_item *ret, const xb_ctype *record, const void *bytes) {
  xb_cstruct_new(ctx, ret, record);
  if (xb_pending_get(ctx) && xb_pending(ctx)) return;
  memcpy(address_of(ret, R_ADDRESS), bytes, (size_t)record->size);
}

/* The address of a record's or array's memory (`k` its ADDRESS, `k + 1` its KEEP), or NULL with the error raised (its
 * result in `ret`) when the owned pointer that kept it released it. */
static char *memory_of(xb_ctx *ctx, xb_item *ret, const xb_item *self, uint32_t k, const char *op, uint32_t argc,
                       xb_item *argv) {
  if (xb_ffi_owned_alive(keeper(self, k + 1))) return address_of(self, k);
  xb_ffi_fail(ctx, ret, op, EG_ARG, XB_CODE_FFI_RELEASED, released_text, NULL, argc, argv);
  return NULL;
}
_Static_assert(R_KEEP == R_ADDRESS + 1 && A_KEEP == A_ADDRESS + 1, "a KEEP after its ADDRESS");

/* The value of type `t` at `at`, into `r`: a scalar's, or an object of a record or array that is part of the value
 * `keep` keeps (a root), or of what a typed pointer points at, kept by what the pointer stored there holds
 * (xb_ffi_owned_held; else memory of C's, kept by nothing). */
static void read_value(xb_ctx *ctx, xb_item *r, const xb_ctype *t, const void *at, const xb_item *keep) {
  switch (t->kind) {
  case XB_CTYPE_INT8: { int8_t v; memcpy(&v, at, sizeof v); xb_set_int(r, v); return; }
  case XB_CTYPE_UINT8: { uint8_t v; memcpy(&v, at, sizeof v); xb_set_int(r, v); return; }
  case XB_CTYPE_INT16: { int16_t v; memcpy(&v, at, sizeof v); xb_set_int(r, v); return; }
  case XB_CTYPE_UINT16: { uint16_t v; memcpy(&v, at, sizeof v); xb_set_int(r, v); return; }
  case XB_CTYPE_INT32: { int32_t v; memcpy(&v, at, sizeof v); xb_set_int(r, v); return; }
  case XB_CTYPE_UINT32: { uint32_t v; memcpy(&v, at, sizeof v); xb_set_int(r, v); return; }
  case XB_CTYPE_INT64: { int64_t v; memcpy(&v, at, sizeof v); xb_set_int(r, v); return; }
  case XB_CTYPE_UINT64: { uint64_t v; memcpy(&v, at, sizeof v); xb_set_uint(r, v); return; }
  case XB_CTYPE_SHORT: { short v; memcpy(&v, at, sizeof v); xb_set_int(r, v); return; }
  case XB_CTYPE_USHORT: { unsigned short v; memcpy(&v, at, sizeof v); xb_set_int(r, v); return; }
  case XB_CTYPE_INT: case XB_CTYPE_BOOL: {
    int v;
    memcpy(&v, at, sizeof v);
    if (t->kind == XB_CTYPE_BOOL) xb_set_logical(r, v != 0);
    else xb_set_int(r, v);
    return;
  }
  case XB_CTYPE_UINT: { unsigned v; memcpy(&v, at, sizeof v); xb_set_int(r, v); return; }
  case XB_CTYPE_LONG: { long v; memcpy(&v, at, sizeof v); xb_set_int(r, v); return; }
  case XB_CTYPE_ULONG: { unsigned long v; memcpy(&v, at, sizeof v); xb_set_uint(r, v); return; }
  case XB_CTYPE_LONGLONG: { long long v; memcpy(&v, at, sizeof v); xb_set_int(r, v); return; }
  case XB_CTYPE_ULONGLONG: { unsigned long long v; memcpy(&v, at, sizeof v); xb_set_uint(r, v); return; }
  case XB_CTYPE_SIZE_T: { size_t v; memcpy(&v, at, sizeof v); xb_set_uint(r, v); return; }
  case XB_CTYPE_SSIZE_T: { ptrdiff_t v; memcpy(&v, at, sizeof v); xb_set_int(r, v); return; }
  case XB_CTYPE_INTPTR: { intptr_t v; memcpy(&v, at, sizeof v); xb_set_int(r, v); return; }
  case XB_CTYPE_UINTPTR: { uintptr_t v; memcpy(&v, at, sizeof v); xb_set_uint(r, v); return; }
  case XB_CTYPE_FLOAT: { float v; memcpy(&v, at, sizeof v); xb_ffi_give_double(ctx, r, v); return; }
  case XB_CTYPE_DOUBLE: { double v; memcpy(&v, at, sizeof v); xb_ffi_give_double(ctx, r, v); return; }
  case XB_CTYPE_BOOLEAN: { uint8_t v; memcpy(&v, at, sizeof v); xb_set_logical(r, v != 0); return; } /* any byte */
  case XB_CTYPE_CSTRING: case XB_CTYPE_BUFFER: case XB_CTYPE_WSTRING: case XB_CTYPE_POINTER: case XB_CTYPE_TYPED:
  case XB_CTYPE_CALLBACK: { /* a C function's address is a POINTER */
    void *p;
    memcpy(&p, at, sizeof p);
    xb_item held;
    xb_set_nil(&held);
    if (t->kind == XB_CTYPE_CSTRING || t->kind == XB_CTYPE_BUFFER) {
      xb_ffi_give_cstring(r, p);
    } else if (t->kind == XB_CTYPE_WSTRING) {
      xb_ffi_give_wstring(ctx, r, p);
    } else if (t->kind == XB_CTYPE_TYPED && p && xb_ffi_owned_held(keep, at, p, &held)) {
      xb_gc_root_push(ctx, &held);
      xb_cstruct_view(ctx, r, p, t->element, &held);
      xb_gc_root_pop(ctx, 1);
    } else {
      xb_ffi_give_pointer(ctx, r, p, t->kind == XB_CTYPE_TYPED ? t->element : NULL, NULL, NULL);
    }
    return;
  }
  case XB_CTYPE_RECORD: new_record(ctx, r, t, (void *)(uintptr_t)at, keep); return;
  case XB_CTYPE_ARRAY: new_array(r, t->element, (void *)(uintptr_t)at, (int64_t)t->count, keep); return;
  default: xb_set_nil(r); return;
  }
}

/* The address a value gives a pointer of `pointee` (NULL: any): NIL is NULL, a POINTER its address, an owned pointer
 * its, a record of the pointee's name or an array of its elements (C's pointer to the first) their memory: 1; 0 for a
 * value of another type (no error raised); -1 with the error raised, its result in `ret` (memory released). The owner
 * itself, `callee`, takes an owned pointer, or the whole memory one keeps (xb_ffi_owned_address): the collector frees
 * nothing then. Nothing here allocates collected memory. */
static int address_for(xb_ctx *ctx, xb_item *ret, const xb_item *v, const xb_ctype *pointee, const void *callee,
                       void **out, const char *op, uint32_t argc, xb_item *argv) {
  *out = NULL;
  if (v->type == XB_T_NIL) return 1;
  if (v->type == XB_T_POINTER) {
    *out = v->v.p;
    return 1;
  }
  int record = is_record(v);
  if (record || is_array(v)) {
    if (pointee && (record ? pointee->kind != XB_CTYPE_RECORD || strcmp(pointee->name, type_of_record(v)->name) != 0
                           : !same_type(pointee, type_of_array(v))))
      return 0;
    uint32_t k = record ? R_ADDRESS : A_ADDRESS;
    char *at = memory_of(ctx, ret, v, k, op, argc, argv);
    if (!at) return -1;
    void *whole;
    xb_ffi_owned_address(keeper(v, k + 1), callee, at, &whole);
    *out = at;
    return 1;
  }
  char *base;
  uint64_t size;
  if (pointee && xb_ffi_owned_extent(v, &base, &size) && !xb_ffi_owned_fits(v, base, 1, pointee->size))
    return 0; /* memory of a known size, smaller than what the pointer points at */
  void *owned;
  if (!xb_ffi_owned_address(v, callee, NULL, &owned)) return 0;
  if (!owned) {
    xb_ffi_fail(ctx, ret, op, EG_ARG, XB_CODE_FFI_RELEASED, released_text, NULL, argc, argv);
    return -1;
  }
  *out = owned;
  return 1;
}

/* What keeps alive the memory a value stored as a pointer points at: a record's or array's KEEP, an owned pointer
 * itself; NIL for a POINTER (C's memory) or NIL. */
static void held_by(const xb_item *v, xb_item *held) {
  const xb_item *keep = xb_cstruct_keep(v);
  if (keep) *held = *keep;
  else if (v->type == XB_T_OBJECT) *held = *v; /* an owned pointer (address_for took no other object) */
  else xb_set_nil(held);
}

/* Value `v` into the memory of type `t` at `at`, part of what `keep` keeps (a root); `at` NULL: only whether it would
 * go there, which every caller asks first (nothing is written of a value that fails). 1, or 0 with the error raised (a
 * value of a type it takes not: the argument error, `op` and the arguments shown). A number goes to an integer as C
 * converts (xb_num_to_c_bits), a string to no pointer (its bytes would not outlive it: a POINTER C made does), an
 * object to a pointer when `keep` keeps what it points at alive (memory C keeps keeps nothing alive), a record to a
 * record of its name by its bytes, an array (or an xBase one, element by element) to an array of as many elements. */
static int write_value(xb_ctx *ctx, const xb_ctype *t, char *at, const xb_item *v, const xb_item *keep, const char *op,
                       uint32_t argc, xb_item *argv) {
  int nil = v->type == XB_T_NIL;
  if (xb_ctype_is_integer(t->kind)) {
    uint64_t bits = 0;
    if (!nil && !(xb_is_number(v) && xb_num_to_c_bits(v, xb_ctype_is_unsigned(t->kind), &bits))) goto wrong;
    if (!at) return 1;
    switch (t->size) {
    case 1: { uint8_t b = (uint8_t)bits; memcpy(at, &b, 1); return 1; }
    case 2: { uint16_t b = (uint16_t)bits; memcpy(at, &b, 2); return 1; }
    case 4: { uint32_t b = (uint32_t)bits; memcpy(at, &b, 4); return 1; }
    default: memcpy(at, &bits, 8); return 1;
    }
  }
  switch (t->kind) {
  case XB_CTYPE_FLOAT: case XB_CTYPE_DOUBLE: {
    if (!nil && !xb_is_number(v)) goto wrong;
    if (!at) return 1;
    double d = nil ? 0.0 : xb_num_value(v);
    if (t->kind == XB_CTYPE_FLOAT) {
      float f = (float)d;
      memcpy(at, &f, sizeof f);
    } else {
      memcpy(at, &d, sizeof d);
    }
    return 1;
  }
  case XB_CTYPE_BOOL: case XB_CTYPE_BOOLEAN: {
    if (!nil && v->type != XB_T_LOGICAL) goto wrong;
    if (!at) return 1;
    int b = !nil && v->v.l;
    if (t->kind == XB_CTYPE_BOOL) {
      memcpy(at, &b, sizeof b);
    } else {
      uint8_t c = (uint8_t)b;
      memcpy(at, &c, sizeof c);
    }
    return 1;
  }
  case XB_CTYPE_CSTRING: case XB_CTYPE_WSTRING: case XB_CTYPE_BUFFER: case XB_CTYPE_POINTER: case XB_CTYPE_TYPED: {
    void *p;
    int got = address_for(ctx, NULL, v, t->kind == XB_CTYPE_TYPED ? t->element : NULL, NULL, &p, op, argc, argv);
    if (got < 0) return 0;
    if (!got) goto wrong;
    xb_item held;
    held_by(v, &held);
    if (held.type != XB_T_NIL && !xb_ffi_owned_holds(keep)) {
      xb_ffi_fail(ctx, NULL, op, EG_ARG, XB_CODE_FFI_ARGUMENT, unheld_text, NULL, argc, argv);
      return 0;
    }
    if (!at) return 1;
    memcpy(at, &p, sizeof p);
    xb_gc_root_push(ctx, &held);
    xb_ffi_owned_hold(ctx, keep, at, &held);
    xb_gc_root_pop(ctx, 1);
    return 1;
  }
  case XB_CTYPE_CALLBACK: { /* a callback object (kept alive while the memory is), a C function's POINTER, or NIL */
    void *p = nil || v->type != XB_T_POINTER ? NULL : v->v.p;
    xb_item none;
    xb_set_nil(&none);
    int got = nil || v->type == XB_T_POINTER ? 1 : xb_callback_pointer(ctx, t, v, &p, op, argc, argv);
    if (got < 0) return 0;
    if (!got) goto wrong;
    if (v->type == XB_T_OBJECT && !xb_ffi_owned_holds(keep)) {
      xb_ffi_fail(ctx, NULL, op, EG_ARG, XB_CODE_FFI_ARGUMENT, unheld_text, NULL, argc, argv);
      return 0;
    }
    if (!at) return 1;
    memcpy(at, &p, sizeof p);
    xb_ffi_owned_hold(ctx, keep, at, v->type == XB_T_OBJECT ? v : &none);
    return 1;
  }
  case XB_CTYPE_RECORD: case XB_CTYPE_ARRAY: {
    int record = t->kind == XB_CTYPE_RECORD;
    if (record ? is_record(v) && strcmp(type_of_record(v)->name, t->name) == 0
               : is_array(v) && same_type(type_of_array(v), t->element) && count_of(v) == (int64_t)t->count) {
      uint32_t k = record ? R_ADDRESS : A_ADDRESS;
      char *from = memory_of(ctx, NULL, v, k, op, argc, argv);
      if (!from) return 0;
      xb_item source = *keeper(v, k + 1); /* what its pointers keep alive comes along (a root: the copy allocates) */
      xb_gc_root_push(ctx, &source);
      if (at) memmove(at, from, (size_t)t->size);
      int ok = xb_ffi_owned_hold_copy(ctx, keep, at, &source, from, t->size);
      xb_gc_root_pop(ctx, 1);
      if (!ok) xb_ffi_fail(ctx, NULL, op, EG_ARG, XB_CODE_FFI_ARGUMENT, unheld_text, NULL, argc, argv);
      return ok;
    }
    if (record || v->type != XB_T_ARRAY || xb_array_length(v->v.p) != t->count) goto wrong;
    uint64_t step = t->size / t->count;
    for (uint64_t k = 0; k < t->count; ++k) {
      xb_item e; /* read again (an element's write may allocate), checked (another flow may change a shared one) */
      if (!xb_array_get(v->v.p, (size_t)k, &e)) goto wrong;
      xb_gc_root_push(ctx, &e);
      int ok = write_value(ctx, t->element, at ? at + k * step : NULL, &e, keep, op, argc, argv);
      xb_gc_root_pop(ctx, 1);
      if (!ok) return 0;
    }
    return 1;
  }
  default: break;
  }
wrong:
  xb_ffi_fail(ctx, NULL, op, EG_ARG, XB_CODE_FFI_ARGUMENT, NULL, NULL, argc, argv);
  return 0;
}

/* A record's class, with the name each field's operation shows (RECORD:FIELD, for its errors), made with it. */
typedef struct record_cls {
  xb_class base;
  char **fieldOps; /* one per field of base.ctype */
} record_cls;

/* The name a field's operation shows: RECORD:FIELD. */
static void field_op(char *out, size_t n, const xb_ctype *t, const char *field) {
  snprintf(out, n, "%s:%s", t->name, field);
}

/* A field's message: NAME reads it, _NAME assigns it. C names fields with a leading `_` too (`_sifields`): a message
 * _X assigns field X when there is one, else reads field _X (which __X assigns). */
int xb_cstruct_member(const xb_class *cls, const char *message, size_t *member) {
  const xb_ctype *t = cls->ctype;
  if (t->kind != XB_CTYPE_RECORD) // a CALLBACK's parameters are no messages
    return 0;
  for (int assign = message[0] == '_'; assign >= 0; --assign)
    for (uint64_t k = 0; k < t->count; ++k)
      if (strcmp(t->fields[k].name, message + assign) == 0) {
        *member = (size_t)(2 * k + (uint64_t)assign) << 2 | XB_RT_FIELD;
        return 1;
      }
  return 0;
}

void xb_cstruct_field(xb_ctx *ctx, xb_item *r, size_t field, uint32_t argc, xb_item *argv) {
  const xb_ctype *t = type_of_record(&argv[0]);
  const xb_cfield *f = &t->fields[field / 2];
  const char *op = ((const record_cls *)((const xb_object *)argv[0].v.p)->cls)->fieldOps[field / 2];
  char *at = memory_of(ctx, r, &argv[0], R_ADDRESS, op, argc, argv);
  if (!at) return;
  xb_item keep = *keeper(&argv[0], R_KEEP);
  xb_gc_root_push(ctx, &keep);
  if (field % 2 == 0) { /* read */
    read_value(ctx, r, f->type, at + f->offset, &keep);
  } else {
    xb_item nil;
    xb_set_nil(&nil);
    const xb_item *v = argc > 1 ? &argv[1] : &nil;
    if (write_value(ctx, f->type, NULL, v, &keep, op, argc, argv) &&
        write_value(ctx, f->type, at + f->offset, v, &keep, op, argc, argv))
      *r = *v;
  }
  xb_gc_root_pop(ctx, 1);
}

/* oRecord:New( ... ): each field given set in order (every value checked before any is written): the object. */
static void record_new(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv) {
  const xb_ctype *t = type_of_record(&argv[0]);
  char op[256];
  field_op(op, sizeof op, t, "NEW");
  char *at = memory_of(ctx, r, &argv[0], R_ADDRESS, op, argc, argv);
  if (!at) return;
  if (argc - 1 > t->count) {
    xb_ffi_fail(ctx, r, op, EG_ARG, XB_CODE_FFI_ARGUMENT, "More values than fields", NULL, argc, argv);
    return;
  }
  xb_item keep = *keeper(&argv[0], R_KEEP);
  xb_gc_root_push(ctx, &keep);
  int ok = 1;
  for (int pass = 0; pass < 2 && ok; ++pass)
    for (uint32_t k = 1; k < argc && ok; ++k)
      ok = write_value(ctx, t->fields[k - 1].type, pass ? at + t->fields[k - 1].offset : NULL, &argv[k], &keep, op,
                       argc, argv);
  xb_gc_root_pop(ctx, 1);
  if (ok) *r = argv[0];
}

/* oRecord:Address(): its memory's address, a POINTER. */
static void record_address(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv) {
  char *at = memory_of(ctx, r, &argv[0], R_ADDRESS, "ADDRESS", argc, argv);
  if (at) xb_ffi_give_pointer(ctx, r, at, NULL, NULL, NULL);
}

/* oRecord:SizeOf(): C's sizeof. */
static void record_sizeof(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(argc);
  xb_set_int(r, (int64_t)type_of_record(&argv[0])->size);
}

/* oRecord:Copy(): a new record of its type, its memory a copy of this one's (what its pointers keep alive too). */
static void record_copy(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv) {
  const xb_ctype *t = type_of_record(&argv[0]);
  char *from = memory_of(ctx, r, &argv[0], R_ADDRESS, "COPY", argc, argv);
  if (!from) return;
  xb_cstruct_copy(ctx, r, t, from);
  if (xb_pending_get(ctx) && xb_pending(ctx)) return;
  xb_item to = *keeper(r, R_KEEP), source = *keeper(&argv[0], R_KEEP); /* roots: the copy of the holds allocates */
  xb_gc_root_push(ctx, &to);
  xb_gc_root_push(ctx, &source);
  xb_ffi_owned_hold_copy(ctx, &to, address_of(r, R_ADDRESS), &source, from, t->size); /* memory NAME() made holds */
  xb_gc_root_pop(ctx, 2);
}

/* oRecord:OffsetOf( cField ): C's offsetof of a field, a nested one's by its path (`_SIFIELDS._KILL.SI_PID`, any
 * case); a name it has not is the argument error. */
static void record_offset_of(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv) {
  const xb_ctype *t = type_of_record(&argv[0]);
  if (argc < 2 || argv[1].type != XB_T_STRING) {
    xb_ffi_fail(ctx, r, "OFFSETOF", EG_ARG, XB_CODE_FFI_ARGUMENT, NULL, NULL, argc, argv);
    return;
  }
  const char *path = xb_str_data(argv[1].v.s);
  size_t len = argv[1].v.s->len, at = 0;
  uint64_t offset = 0;
  while (t && t->kind == XB_CTYPE_RECORD && at <= len) {
    size_t end = at;
    while (end < len && path[end] != '.') ++end;
    const xb_cfield *found = NULL;
    for (uint64_t k = 0; k < t->count && !found; ++k) {
      const char *name = t->fields[k].name;
      size_t n = strlen(name), i = 0;
      while (i < n && at + i < end && xb_ascii_upper(path[at + i]) == name[i]) ++i;
      if (i == n && at + n == end) found = &t->fields[k];
    }
    if (!found) break;
    offset += found->offset;
    if (end == len) {
      xb_set_int(r, (int64_t)offset);
      return;
    }
    t = found->type;
    at = end + 1;
  }
  xb_ffi_fail(ctx, r, "OFFSETOF", EG_ARG, XB_CODE_FFI_ARGUMENT, "No such field", NULL, argc, argv);
}

/* :AsArray( n ) of a record (`k` R_ADDRESS) or an array (A_ADDRESS): the n values of `t` from its address on (C's
 * array of them), within the memory NAME() made when it did. */
static void as_array(xb_ctx *ctx, xb_item *r, const xb_ctype *t, uint32_t k, uint32_t argc, xb_item *argv) {
  char *at = memory_of(ctx, r, &argv[0], k, "ASARRAY", argc, argv);
  if (!at) return;
  if (argc < 2 || !xb_is_number(&argv[1]) || xb_num_to_i64(&argv[1]) < 0 ||
      !xb_ffi_owned_fits(keeper(&argv[0], k + 1), at, (uint64_t)xb_num_to_i64(&argv[1]), t->size)) {
    xb_ffi_fail(ctx, r, "ASARRAY", EG_ARG, XB_CODE_FFI_ARGUMENT, NULL, NULL, argc, argv);
    return;
  }
  xb_item keep = *keeper(&argv[0], k + 1);
  xb_gc_root_push(ctx, &keep);
  new_array(r, t, at, xb_num_to_i64(&argv[1]), &keep);
  xb_gc_root_pop(ctx, 1);
}

static void record_as_array(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv) {
  as_array(ctx, r, type_of_record(&argv[0]), R_ADDRESS, argc, argv);
}

static const xb_class_method record_methods[] = {
  {"NEW", record_new}, {"ADDRESS", record_address}, {"SIZEOF", record_sizeof}, {"COPY", record_copy},
  {"ASARRAY", record_as_array}, {"OFFSETOF", record_offset_of}};

/* The names of `t`'s fields' operations (field_op), made once, not at each access (a field's read or write shows its
 * name only for an error). */
static char **field_ops(const xb_ctype *t) {
  if (!t->count) return NULL;
  char **ops = malloc((size_t)t->count * sizeof *ops);
  if (!ops) xb_gc_fatal("out of memory");
  for (uint64_t k = 0; k < t->count; ++k) {
    char op[256];
    field_op(op, sizeof op, t, t->fields[k].name);
    ops[k] = malloc(strlen(op) + 1);
    if (!ops[k]) xb_gc_fatal("out of memory");
    strcpy(ops[k], op);
  }
  return ops;
}

/* The records' classes, one per name (numbered by `class_names`), made as the modules register (their constructors,
 * before the program runs: one thread); every declaration of a name must describe the same type (same_type), an
 * OPAQUE one any. */
static xb_names class_names;
static xb_class **classes;
static size_t capclasses;

void xb_cstruct_register(xb_ctype **records, uint32_t n) {
  for (uint32_t k = 0; k < n; ++k) {
    xb_ctype *t = records[k];
    uint32_t before = class_names.count, id = xb_names_add(&class_names, t->name, strlen(t->name));
    xb_class *c = id < before ? classes[id] : NULL;
    if (!c) {
      if (id >= capclasses) {
        capclasses = capclasses ? 2 * capclasses : 16;
        xb_class **grown = realloc(classes, capclasses * sizeof *classes);
        if (!grown) xb_gc_fatal("out of memory");
        classes = grown;
      }
      if (t->kind == XB_CTYPE_CALLBACK) {
        c = xb_callback_class_new(t);
      } else {
        record_cls *rc = malloc(sizeof *rc);
        if (!rc) xb_gc_fatal("out of memory");
        rc->base = (xb_class){t->name, R_COUNT_, record_vars, NULL, XB_TABLE_SIZE(record_methods), record_methods,
                              NULL, t};
        rc->fieldOps = field_ops(t);
        c = &rc->base;
      }
      classes[id] = c;
    } else if (!same_type(c->ctype, t)) {
      t->cls = NULL; /* a clash: a use of it is the error (record_class) */
      continue;
    } else if ((c->ctype->flags & XB_CTYPE_OPAQUE) && !(t->flags & XB_CTYPE_OPAQUE)) {
      c->ctype = t; /* the full declaration's fields */
      if (t->kind == XB_CTYPE_RECORD) ((record_cls *)c)->fieldOps = field_ops(t); /* an OPAQUE one had none */
    }
    t->cls = c;
  }
}

/* An array element's position: `n` from `base` (1 for []: xBase's, 0 for AtC and PutC: C's) within its count (any
 * past 0 for a pointer's, when C's); its address, or NULL with the error raised. */
static char *element_at(xb_ctx *ctx, const xb_item *self, const xb_item *n, int64_t base, int assign, const char *op,
                        uint32_t argc, xb_item *argv) {
  int64_t count = count_of(self);
  const xb_ctype *e = type_of_array(self);
  if (!xb_is_number(n)) {
    xb_ffi_fail(ctx, NULL, op, EG_ARG, XB_CODE_FFI_ARGUMENT, NULL, NULL, argc, argv);
    return NULL;
  }
  if (count < 0 && base == 1) {
    xb_ffi_fail(ctx, NULL, op, EG_ARG, XB_CODE_CSTRUCT_UNCOUNTED, uncounted_text, NULL, argc, argv);
    return NULL;
  }
  int64_t i = xb_num_to_i64(n);
  char *at = memory_of(ctx, NULL, self, A_ADDRESS, op, argc, argv);
  if (!at) return NULL;
  /* within its count, and within the memory NAME() made when it did (a pointer's elements C's way otherwise) */
  if (i < base || (count >= 0 && i - base >= count) || (e->size && (uint64_t)(i - base) > UINT64_MAX / e->size) ||
      !xb_ffi_owned_fits(keeper(self, A_KEEP), at, (uint64_t)(i - base) + 1, e->size)) {
    xb_item args[2] = {*self, *n};
    xb_error(ctx, NULL, EG_BOUND, assign ? 1133 : 1132, assign ? "array assign" : "array access", 0, 2, args);
    return NULL;
  }
  return at + (uint64_t)(i - base) * e->size;
}

/* An element read (`value` NULL) or written, at `n` from `base`; the value into `r`. */
static void element(xb_ctx *ctx, xb_item *r, const xb_item *n, const xb_item *value, int64_t base, const char *op,
                    uint32_t argc, xb_item *argv) {
  char *at = element_at(ctx, &argv[0], n, base, value != NULL, op, argc, argv);
  if (!at) return;
  const xb_ctype *e = type_of_array(&argv[0]);
  xb_item keep = *keeper(&argv[0], A_KEEP);
  xb_gc_root_push(ctx, &keep);
  if (!value) read_value(ctx, r, e, at, &keep);
  else if (write_value(ctx, e, NULL, value, &keep, op, argc, argv) && write_value(ctx, e, at, value, &keep, op, argc,
                                                                                  argv))
    *r = *value;
  xb_gc_root_pop(ctx, 1);
}

/* aArray[ n ] and aArray[ n ] := x: the element n, from 1. */
static void array_index(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv) {
  xb_item nil;
  xb_set_nil(&nil);
  element(ctx, r, argc > 1 ? &argv[1] : &nil, argc > 2 ? &argv[2] : NULL, 1, "[]", argc, argv);
}

/* aArray:AtC( n ) and aArray:PutC( n, x ): the element n from 0, as C indexes it. */
static void array_atc(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv) {
  xb_item nil;
  xb_set_nil(&nil);
  element(ctx, r, argc > 1 ? &argv[1] : &nil, NULL, 0, "ATC", argc, argv);
}
static void array_putc(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv) {
  xb_item nil;
  xb_set_nil(&nil);
  element(ctx, r, argc > 1 ? &argv[1] : &nil, argc > 2 ? &argv[2] : &nil, 0, "PUTC", argc, argv);
}

/* The count of array `argv[0]`, or -1 with the error raised (a pointer's of no count), its result in `r`. */
static int64_t counted(xb_ctx *ctx, xb_item *r, const char *op, uint32_t argc, xb_item *argv) {
  int64_t n = count_of(&argv[0]);
  if (n < 0) xb_ffi_fail(ctx, r, op, EG_ARG, XB_CODE_CSTRUCT_UNCOUNTED, uncounted_text, NULL, argc, argv);
  return n;
}

int xb_carray_len(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  if (!argc || !is_array(&argv[0])) return 0;
  int64_t n = counted(ctx, ret, "LEN", argc, argv);
  if (n >= 0) xb_set_int(ret, n);
  return 1;
}

/* aArray:Len(): its count (Len( aArray ) too); a pointer's of no count is the error. */
static void array_len(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv) { xb_carray_len(ctx, r, argc, argv); }

/* aArray:ToArray(): an xBase array of its elements' values. */
static void array_to_array(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv) {
  int64_t n = counted(ctx, r, "TOARRAY", argc, argv);
  if (n < 0) return;
  xb_array *a = xb_array_try_alloc((uint64_t)n, XB_ELEMS_ITEMS);
  if (!a) {
    xb_ffi_fail(ctx, r, "TOARRAY", EG_ARG, XB_CODE_FFI_ARGUMENT, "More elements than an array holds", NULL, argc,
                argv);
    return;
  }
  xb_set_array(r, a); /* `r` is a root: the elements' objects allocate */
  xb_item e, pos;
  xb_set_nil(&e);
  xb_gc_root_push(ctx, &e);
  for (int64_t k = 0; k < n && !(xb_pending_get(ctx) && xb_pending(ctx)); ++k) {
    xb_set_int(&pos, k);
    element(ctx, &e, &pos, NULL, 0, "TOARRAY", argc, argv);
    xb_array_items(r->v.p)[k] = e;
    xb_gc_write_items(r->v.p, (size_t)k, 1);
  }
  xb_gc_root_pop(ctx, 1);
}

/* aArray:ToString(): the bytes of an array of 8-bit integers up to the first 0 (all of them without one). */
static void array_to_string(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv) {
  const xb_ctype *e = type_of_array(&argv[0]);
  if (e->kind != XB_CTYPE_INT8 && e->kind != XB_CTYPE_UINT8) {
    xb_ffi_fail(ctx, r, "TOSTRING", EG_ARG, XB_CODE_FFI_ARGUMENT, NULL, NULL, argc, argv);
    return;
  }
  int64_t n = counted(ctx, r, "TOSTRING", argc, argv);
  const char *at = n < 0 ? NULL : memory_of(ctx, r, &argv[0], A_ADDRESS, "TOSTRING", argc, argv);
  if (!at) return;
  const char *end = memchr(at, 0, (size_t)n);
  xb_set_str(r, xb_str_new(at, end ? (size_t)(end - at) : (size_t)n));
}

/* aArray:AsArray( n ): the n elements from its address on (a pointer's count told). */
static void array_as_array(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv) {
  as_array(ctx, r, type_of_array(&argv[0]), A_ADDRESS, argc, argv);
}

/* aArray:Address(): the first element's address, a POINTER. */
static void array_address(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv) {
  char *at = memory_of(ctx, r, &argv[0], A_ADDRESS, "ADDRESS", argc, argv);
  if (at) xb_ffi_give_pointer(ctx, r, at, NULL, NULL, NULL);
}

/* aArray:GetEnumerator(): FOR EACH's enumerator of its elements (a pointer's of no count is the error). */
static void array_enumerator(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv) {
  if (counted(ctx, r, "GETENUMERATOR", argc, argv) < 0) return;
  xb_object *o = xb_object_new(&enumerator_class);
  o->vars[E_ARRAY] = argv[0];
  xb_set_int(&o->vars[E_POS], 0);
  xb_gc_write(o);
  xb_set_object(r, o);
}

static void enumerator_move_next(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(argc);
  xb_object *o = argv[0].v.p;
  int64_t pos = o->vars[E_POS].v.i;
  int more = pos < count_of(&o->vars[E_ARRAY]);
  if (more) xb_set_int(&o->vars[E_POS], pos + 1);
  xb_set_logical(r, more);
}

static void enumerator_current(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  xb_item args[2] = {((xb_object *)argv[0].v.p)->vars[E_ARRAY], ((xb_object *)argv[0].v.p)->vars[E_POS]};
  xb_gc_root_push(ctx, &args[0]);
  element(ctx, r, &args[1], NULL, 1, "CURRENT", 2, args);
  xb_gc_root_pop(ctx, 1);
}

static void enumerator_reset(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(argc);
  xb_set_int(&((xb_object *)argv[0].v.p)->vars[E_POS], 0);
  xb_set_nil(r);
}

static const xb_class_method array_methods[] = {
  {XB_OPERATOR_INDEX, array_index}, {"ATC", array_atc},           {"PUTC", array_putc},
  {"LEN", array_len},               {"TOARRAY", array_to_array},  {"TOSTRING", array_to_string},
  {"ASARRAY", array_as_array},      {"ADDRESS", array_address},   {"GETENUMERATOR", array_enumerator}};
static const xb_class array_class = {"CARRAY", A_COUNT_, array_vars, NULL, XB_TABLE_SIZE(array_methods),
                                     array_methods, NULL, NULL};

static const xb_class_method enumerator_methods[] = {
  {"MOVENEXT", enumerator_move_next}, {"CURRENT", enumerator_current}, {"RESET", enumerator_reset}};
static const xb_class enumerator_class = {"CARRAYENUMERATOR", E_COUNT_, enumerator_vars, NULL,
                                          XB_TABLE_SIZE(enumerator_methods), enumerator_methods, NULL, NULL};

int xb_cstruct_pointer(xb_ctx *ctx, xb_item *ret, const xb_item *v, const xb_ctype *pointee, const void *callee,
                       void **out, const char *fn, uint32_t argc, xb_item *argv) {
  return address_for(ctx, ret, v, pointee, callee, out, fn, argc, argv);
}

void xb_cstruct_view(xb_ctx *ctx, xb_item *to, void *p, const xb_ctype *pointee, const xb_item *keep) {
  if (pointee->kind == XB_CTYPE_RECORD) new_record(ctx, to, pointee, p, keep);
  else new_array(to, pointee, p, -1, keep);
}

const xb_item *xb_cstruct_keep(const xb_item *v) {
  if (is_record(v)) return keeper(v, R_KEEP);
  return is_array(v) ? keeper(v, A_KEEP) : NULL;
}

int xb_cstruct_at(const xb_item *v, const void *p, const xb_ctype *pointee) {
  if (is_record(v))
    return address_of(v, R_ADDRESS) == p &&
           (!pointee || (pointee->kind == XB_CTYPE_RECORD && strcmp(pointee->name, type_of_record(v)->name) == 0));
  return is_array(v) && address_of(v, A_ADDRESS) == p && (!pointee || same_type(pointee, type_of_array(v)));
}

void xb_cvalue_read(xb_ctx *ctx, xb_item *r, const xb_ctype *t, const void *at) {
  xb_item nil;
  xb_set_nil(&nil);
  read_value(ctx, r, t, at, &nil);
}

int xb_cvalue_write(xb_ctx *ctx, const xb_ctype *t, void *at, const xb_item *v, const char *op) {
  xb_item nil;
  xb_set_nil(&nil);
  return write_value(ctx, t, NULL, v, &nil, op, 0, NULL) && write_value(ctx, t, at, v, &nil, op, 0, NULL);
}

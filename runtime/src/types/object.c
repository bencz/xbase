#include "xbrt_int.h"

#include "core/shared.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

xb_object *xb_object_new(const xb_class *cls) {
  xb_object *o = xb_gc_alloc(XB_GC_OBJECT, offsetof(xb_object, vars) + cls->nvars * sizeof(xb_item));
  o->cls = cls;
  o->nvars = cls->nvars;
  for (uint32_t i = 0; i < cls->nvars; ++i) {
    switch (cls->vars[i].rule) {
      case XB_VAR_ANY:
      case XB_VAR_READ:
      case XB_VAR_ARRAY: xb_set_nil(&o->vars[i]); break;
      case XB_VAR_LOGICAL: xb_set_logical(&o->vars[i], 0); break;
      case XB_VAR_STRING: xb_set_str(&o->vars[i], xb_str_empty()); break;
      case XB_VAR_INT32:
      case XB_VAR_UINT16: xb_set_int(&o->vars[i], 0); break;
    }
  }
  return o;
}

void xb_set_object(xb_item *it, xb_object *o) { xb_set_ptr(it, XB_T_OBJECT, o); }

/* What ClassName() returns for a value that is not an object. */
const char *xb_message_text(char buf[XB_MESSAGE_TEXT_SIZE], const char *cls, const char *message) {
  size_t n = 0;
  for (const char *s = cls; *s && n + 1 < XB_MESSAGE_TEXT_SIZE; ++s) buf[n++] = *s;
  if (n + 1 < XB_MESSAGE_TEXT_SIZE) buf[n++] = ':';
  for (const char *s = message; *s && n + 1 < XB_MESSAGE_TEXT_SIZE; ++s) buf[n++] = *s;
  buf[n] = '\0';
  return buf;
}

/* What the call stack shows of a message while its error block runs:
 * "CLASS:MESSAGE" for an object (MESSAGE as sent: "_NAME" to assign), else
 * the message. */
static const char *message_frame(char buf[XB_MESSAGE_TEXT_SIZE], const xb_item *self, const char *message) {
  if (self->type != XB_T_OBJECT) return message;
  return xb_message_text(buf, ((const xb_object *)self->v.p)->cls->name, message);
}

/* Assigns variable `k` of `o`. The result (the value of the assignment
 * expression) is the value kept, with these exceptions: a string variable
 * returns its argument even when it ignores it, an ignored array or logical
 * gives NIL, and a 16-bit variable returns the number wrapped to 32 bits only. */
static void assign_var(xb_ctx *ctx, xb_item *r, const xb_item *self, uint32_t k, const xb_item *value) {
  xb_object *o = self->v.p;
  const xb_class_var *var = &o->cls->vars[k];
  xb_item kept = *value;
  switch (var->rule) {
    case XB_VAR_ANY:
    case XB_VAR_READ: break; /* not reached: xb_op_send assigns no such variable */
    case XB_VAR_ARRAY: if (value->type != XB_T_ARRAY) return; break;
    case XB_VAR_LOGICAL: if (value->type != XB_T_LOGICAL) return; break;
    case XB_VAR_STRING:
      *r = *value;
      if (value->type != XB_T_STRING) return;
      break;
    case XB_VAR_INT32:
    case XB_VAR_UINT16: {
      if (!xb_is_number(value)) {
        char frame[XB_MESSAGE_TEXT_SIZE], message[XB_MESSAGE_TEXT_SIZE];
        snprintf(message, sizeof message, "_%s", var->name);
        xb_error_in(ctx, message_frame(frame, self, message), r, EG_ARG, 0, var->name, XB_ERR_SUBSTITUTE, 1, value);
        return;
      }
      int64_t i = xb_num_wrap_int32(value);
      xb_set_int(r, i);
      xb_set_int(&kept, var->rule == XB_VAR_UINT16 ? (uint16_t)i : i);
      xb_object_put(o, k, &kept);
      return;
    }
  }
  xb_object_put(o, k, &kept);
  *r = kept;
}

void xb_object_get_shared(const xb_object *o, uint32_t k, xb_item *dst) {
  xb_seq_get(o, dst, &o->vars[k]); /* retried until whole: `dst` ends consistent */
}

void xb_object_put_shared(xb_object *o, uint32_t k, const xb_item *v) {
  xb_share(v); /* before another thread can reach it */
  xb_seq_lock(o);
  xb_seq_store(&o->vars[k], v);
  xb_gc_write(o);
  xb_seq_unlock(o);
}

int xb_object_replace(xb_object *o, uint32_t k, const xb_item *expected, const xb_item *v) {
  if (!xb_is_shared(o)) {
    if (memcmp(&o->vars[k], expected, sizeof *expected) != 0) return 0;
    o->vars[k] = *v;
    xb_gc_write(o);
    return 1;
  }
  xb_share(v); /* before another thread can reach it */
  xb_seq_lock(o);
  int same = memcmp(&o->vars[k], expected, sizeof *expected) == 0; /* no writer meanwhile: read whole */
  if (same) {
    xb_seq_store(&o->vars[k], v);
    xb_gc_write(o);
  }
  xb_seq_unlock(o);
  return same;
}

const xb_class_method *xb_class_method_of(const xb_class *cls, const char *name) {
  for (uint32_t k = 0; k < cls->nmethods; ++k)
    if (strcmp(cls->methods[k].name, name) == 0) return &cls->methods[k];
  return NULL;
}

void xb_args_values(xb_ctx *ctx, uint32_t first, uint32_t argc, xb_item *argv) {
  for (uint32_t k = first; k < argc; ++k)
    if (argv[k].type == XB_T_CELL || argv[k].type == XB_T_REF) {
      xb_item value;
      xb_ref_get(ctx, &argv[k], &value);
      argv[k] = value; /* the reference's own slot: a temporary of the send */
    }
}

int xb_runtime_member(const xb_class *cls, const char *message, size_t *member) {
  if (cls->ctype && xb_cstruct_member(cls, message, member)) return 1; /* a C structure's field first */
  int assign = message[0] == '_';
  const char *name = message + assign;
  for (uint32_t k = 0; k < cls->nvars; ++k)
    if (xb_var_answers(&cls->vars[k], name) && !(assign && cls->vars[k].rule == XB_VAR_READ)) {
      *member = (size_t)k << 2 | (assign ? XB_RT_SET : XB_RT_GET);
      return 1;
    }
  const xb_class_method *m = xb_class_method_of(cls, message); /* an assignment's is named _NAME */
  if (!m) return 0;
  *member = (size_t)(m - cls->methods) << 2 | XB_RT_METHOD;
  return 1;
}

void xb_runtime_perform(xb_ctx *ctx, xb_item *r, size_t member, uint32_t argc, xb_item *argv) {
  const xb_class *cls = ((const xb_object *)argv[0].v.p)->cls;
  uint32_t k = (uint32_t)(member >> 2);
  xb_args_values(ctx, 1, argc, argv); /* the values: a runtime class's own members take no reference */
  switch (member & 3) {
    case XB_RT_GET: xb_object_get(argv[0].v.p, k, r); return; /* arguments are ignored */
    case XB_RT_SET: {
      xb_item nil;
      xb_set_nil(&nil);
      assign_var(ctx, r, &argv[0], k, argc > 1 ? &argv[1] : &nil);
      return;
    }
    case XB_RT_FIELD: xb_cstruct_field(ctx, r, k, argc, argv); return;
    default: {
      int outer = ctx->async_fuse_method; /* a method up the stack that has not taken its own yet */
      ctx->async_fuse_method = xb_fuse_target(ctx, NULL);
      cls->methods[k].fn(ctx, r, argc, argv);
      ctx->async_fuse_method = outer;
      return;
    }
  }
}

void xb_object_send(xb_ctx *ctx, xb_item *r, const xb_item *receiver, const char *message, uint32_t argc,
                    const xb_item *args) {
  xb_item inPlace[XB_SEND_ARGS + 1];
  uint32_t n = argc + 1;
  xb_item *argv = n <= XB_SEND_ARGS + 1 ? inPlace : malloc(n * sizeof *argv);
  if (!argv) xb_gc_fatal("out of memory");
  argv[0] = *receiver;
  for (uint32_t k = 0; k < argc; ++k) argv[k + 1] = args[k];
  for (uint32_t k = 0; k < n; ++k) xb_gc_root_push(ctx, &argv[k]);
  xb_set_nil(r);
  xb_op_send(ctx, r, message, n, argv);
  xb_gc_root_pop(ctx, n);
  if (argv != inPlace) free(argv);
}

void xb_op_send(xb_ctx *ctx, xb_item *r, const char *message, uint32_t argc, xb_item *argv) {
  if (argv[0].type == XB_T_OBJECT) {
    xb_object *o = argv[0].v.p;
    const xb_class *cls = o->cls;
    if (cls->compiled) {
      xb_class_send(ctx, r, message, NULL, 0, argc, argv);
      return;
    }
    size_t member; /* a class of the runtime's own */
    if (xb_runtime_member(cls, message, &member)) {
      xb_runtime_perform(ctx, r, member, argc, argv);
      return;
    }
    xb_args_values(ctx, 1, argc, argv);
    if (xb_is_generator(&argv[0]) && xb_gen_message(ctx, r, message, argc, argv)) return; /* after its variables */
  }
  if (!xb_class_scalar_send(ctx, r, message, NULL, 0, argc, argv)) xb_object_message(ctx, r, message, argc, argv);
}

void xb_object_message(xb_ctx *ctx, xb_item *r, const char *message, uint32_t argc, xb_item *argv) {
  xb_fuse_target(ctx, NULL); /* what runs here (a block, a function reference) is not the message's method */
  int assign = message[0] == '_';
  const char *name = message + assign;
  if (!assign && argv[0].type == XB_T_SYMBOL) { /* a function reference: :Name, :Exec( args ) */
    const xb_funcref *f = argv[0].v.p;
    if (strcmp(message, "NAME") == 0) {
      xb_set_str(r, xb_str_new(f->name, strlen(f->name)));
      return;
    }
    if (strcmp(message, "EXEC") == 0) {
      xb_funcref_call(ctx, r, f, argc - 1, argv + 1);
      return;
    }
  }
  xb_args_values(ctx, 1, argc, argv); /* past :Exec, which passes them on: nothing else takes a reference */
  if (!assign && strcmp(message, "CLASSNAME") == 0) {
    const char *cn = argv[0].type == XB_T_OBJECT ? ((const xb_object *)argv[0].v.p)->cls->name
                                                 : xb_type_class_name(argv[0].type);
    if (!cn) cn = "NIL";
    xb_set_str(r, xb_str_new(cn, strlen(cn)));
    return;
  }
  char frame[XB_MESSAGE_TEXT_SIZE];
  const char *shown = message_frame(frame, &argv[0], message);
  if (assign) xb_error_in(ctx, shown, r, EG_NOVARMETHOD, 1005, name, XB_ERR_SUBSTITUTE, argc, argv);
  else xb_error_in(ctx, shown, r, EG_NOMETHOD, 1004, name, XB_ERR_SUBSTITUTE, argc, argv);
}

void xb_op_object_get(xb_item *r, const xb_item *obj, uint32_t slot) { xb_object_get(obj->v.p, slot, r); }

void xb_op_object_set(xb_item *r, const xb_item *obj, uint32_t slot, const xb_item *v) {
  xb_item value = *v; /* `r` may be the value's own item */
  xb_object_put(obj->v.p, slot, &value);
  *r = value;
}

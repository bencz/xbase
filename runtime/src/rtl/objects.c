/* Reflection on objects, with xbase names: ObjIsKindOf, ObjHasVar,
 * ObjHasMethod, ObjVars, ObjMethods and ObjSend; and ClassAssociate (scalar
 * classes). Names are compared in any
 * letter case. They see objects of compiled classes (types/class.c) and of
 * the runtime's own classes (their variables; they have no methods). */
#include "xbrt_int.h"

#include <stdlib.h>
#include <string.h>

/* A name argument upper-cased in `buf`, or in memory xb_name_upper_free
 * releases when it is longer; NULL when the argument is not a string. */
#define NAME_SIZE 128
static char *upper_name(const xb_item *it, char buf[NAME_SIZE]) {
  return it->type == XB_T_STRING ? xb_name_upper("", xb_str_data(it->v.s), it->v.s->len, buf, NAME_SIZE) : NULL;
}

static const xb_object *object_arg(uint32_t argc, const xb_item *argv) {
  return argc && argv[0].type == XB_T_OBJECT ? argv[0].v.p : NULL;
}

/* ObjIsKindOf( oObject, cClass ): whether the object's class is cClass or
 * inherits from it. */
void xbf_OBJISKINDOF(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  const xb_object *o = object_arg(argc, argv);
  char buf[NAME_SIZE];
  char *name = argc > 1 ? upper_name(&argv[1], buf) : NULL;
  int yes = 0;
  if (o && name) yes = o->cls->compiled ? xb_class_kind_of(o, name) : strcmp(o->cls->name, name) == 0;
  if (name) xb_name_upper_free(name, buf);
  xb_set_logical(ret, yes);
}

/* ObjImplements( oObject, cInterface ): whether a class of the object's line implements cInterface (IMPLEMENTS), or an
 * interface that inherits it. */
void xbf_OBJIMPLEMENTS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  const xb_object *o = object_arg(argc, argv);
  char buf[NAME_SIZE];
  char *name = argc > 1 ? upper_name(&argv[1], buf) : NULL;
  int yes = o && name && o->cls->compiled && xb_class_implements(o, name);
  if (name) xb_name_upper_free(name, buf);
  xb_set_logical(ret, yes);
}

/* __AbstractMethod( cMember ): the body of an ABSTRACT method ("CLASS:MESSAGE"), reached through Super: its error. */
void xbf___ABSTRACTMETHOD(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  const char *member = argc && argv[0].type == XB_T_STRING ? xb_str_data(argv[0].v.s) : "";
  xb_error_described(ctx, ret, EG_NOMETHOD, 0, "ABSTRACT method called", member, 0, 0, NULL);
}

static void has(xb_item *ret, uint32_t argc, xb_item *argv, int method) {
  const xb_object *o = object_arg(argc, argv);
  char buf[NAME_SIZE];
  char *name = argc > 1 ? upper_name(&argv[1], buf) : NULL;
  int yes = 0;
  if (o && name) {
    if (o->cls->compiled) {
      yes = xb_class_has(o, name, method);
    } else if (!method) {
      for (uint32_t k = 0; k < o->cls->nvars && !yes; ++k) yes = xb_var_answers(&o->cls->vars[k], name);
    } else {
      yes = xb_class_method_of(o->cls, name) != NULL;
    }
  }
  if (name) xb_name_upper_free(name, buf);
  xb_set_logical(ret, yes);
}

/* ObjHasVar( oObject, cName ), ObjHasMethod( oObject, cName ): whether the
 * object has a variable (or a method, ACCESS and ASSIGN included) answering
 * cName, whatever its scope. */
void xbf_OBJHASVAR(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  has(ret, argc, argv, 0);
}
void xbf_OBJHASMETHOD(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  has(ret, argc, argv, 1);
}

static void names(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv, int methods, const char *fn) {
  const xb_object *o = object_arg(argc, argv);
  if (!o) {
    xb_fn_arg_error(ctx, ret, 0, fn, argc, argv);
    return;
  }
  uint32_t n = o->cls->compiled ? xb_class_names(o, methods, NULL) : methods ? o->cls->nmethods : o->cls->nvars;
  const char **list = malloc((n ? n : 1) * sizeof *list);
  if (!list) xb_gc_fatal("out of memory");
  if (o->cls->compiled) {
    xb_class_names(o, methods, list);
  } else if (methods) { /* an assignment's method is the access's */
    uint32_t kept = 0;
    for (uint32_t k = 0; k < n; ++k)
      if (o->cls->methods[k].name[0] != '_') list[kept++] = o->cls->methods[k].name;
    n = kept;
  } else { /* a runtime class's own variables have names no message spells: they are left out */
    uint32_t kept = 0;
    for (uint32_t k = 0; k < n; ++k)
      if (o->cls->vars[k].name[0] >= 'A' && o->cls->vars[k].name[0] <= 'Z') list[kept++] = o->cls->vars[k].name;
    n = kept;
  }
  xb_array *a = xb_array_alloc(n);
  xb_set_array(ret, a); /* rooted there while the names are made */
  for (uint32_t k = 0; k < n; ++k) {
    xb_set_str(&xb_array_items(a)[k], xb_str_new(list[k], strlen(list[k])));
    xb_gc_write(a);
  }
  free(list);
}

/* ObjVars( oObject ), ObjMethods( oObject ): the names of the EXPORTED
 * variables (or methods, ACCESS included) the object answers, upper-cased, in
 * the order its class tables them; anything but an object is BASE/0. */
void xbf_OBJVARS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  names(ctx, ret, argc, argv, 0, "OBJVARS");
}
void xbf_OBJMETHODS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  names(ctx, ret, argc, argv, 1, "OBJMETHODS");
}

/* ClassAssociate( oObject, cType ): values of the type cType names (as
 * ClassName() does: "CHARACTER", "NUMERIC", "ARRAY" ...) answer the messages
 * of the object's class, as Self (a scalar class); .F. for an unknown type. A
 * class with instance variables is BASE/3005. ASSOCIATE CLASS calls it. */
void xbf_CLASSASSOCIATE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  const xb_object *o = object_arg(argc, argv);
  char buf[NAME_SIZE];
  char *type = argc > 1 ? upper_name(&argv[1], buf) : NULL;
  if (!o || !o->cls->compiled || !type) {
    if (type) xb_name_upper_free(type, buf);
    xb_fn_arg_error(ctx, ret, 0, "CLASSASSOCIATE", argc, argv);
    return;
  }
  int done = xb_class_associate(o, type);
  xb_name_upper_free(type, buf);
  if (done < 0) {
    xb_class_scalar_vars_error(ctx, ret, "CLASSASSOCIATE", argc, argv);
    return;
  }
  xb_set_logical(ret, done);
}

/* ObjSend( xValue, cMessage, [xArgs...] ): the message cMessage ("_NAME"
 * assigns) sent to xValue with the arguments, as xValue:cMessage( xArgs )
 * from outside its class; a cMessage that is not a string is BASE/0. */
void xbf_OBJSEND(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  char buf[NAME_SIZE];
  char *message = argc > 1 ? upper_name(&argv[1], buf) : NULL;
  if (!message) {
    xb_fn_arg_error(ctx, ret, 0, "OBJSEND", argc, argv);
    return;
  }
  argv[1] = argv[0]; /* the receiver, then the arguments */
  xb_op_send(ctx, ret, message, argc - 1, argv + 1);
  xb_name_upper_free(message, buf);
}

/* __SendWith( xValue, cMessage, [aArgs] ): ObjSend() with the elements of aArgs as the arguments. */
void xbf___SENDWITH(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  const xb_array *list = argc > 2 && argv[2].type == XB_T_ARRAY ? argv[2].v.p : NULL;
  uint32_t n;
  xb_item *all = xb_args_with(ctx, argv, argc < 2 ? argc : 2, list, &n);
  xbf_OBJSEND(ctx, ret, n, all);
  xb_gc_root_pop(ctx, n);
  free(all);
}

/* Reflection on objects, with xbase names: ObjIsKindOf, ObjHasVar,
 * ObjHasMethod, ObjVars, ObjMethods, ObjAttributes, ObjSend and ClassInstance; and ClassAssociate (scalar
 * classes). Names are compared in any
 * letter case. They see objects of compiled classes (types/class.c) and of
 * the runtime's own classes (their variables; they have no methods). */
#include "xbrt_int.h"

#include "reflect.ch"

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
  if (o && name) yes = xb_class_kind_of(o, name);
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

_Static_assert(MEMBER_EXPORTED == XB_SCOPE_EXPORTED && MEMBER_PROTECTED == XB_SCOPE_PROTECTED &&
                   MEMBER_HIDDEN == XB_SCOPE_HIDDEN,
               "reflect.ch's scopes are xbrt.h's");

/* Element `k` (from 0) of the rooted array `a` set to `v`. */
static void put_element(xb_array *a, size_t k, const xb_item *v) {
  xb_array_items(a)[k] = *v;
  xb_gc_write(a);
}

/* A text, or NIL for none. */
static void set_text(xb_item *it, const char *s) {
  if (s) xb_set_str(it, xb_str_new(s, strlen(s)));
  else xb_set_nil(it);
}

/* The attributes of list `list` of class `def` (1 + its position among the lists its `attributes` function returns, 0
 * for none, NULL def: a runtime class's member) appended to the rooted array `out`, each { cName, aArgs }. */
static void attributes_into(xb_ctx *ctx, const xb_class_def *def, uint32_t list, xb_item *out) {
  if (!def || !list || !def->attributes) return;
  xb_item lists, entries;
  xb_set_nil(&lists);
  xb_set_nil(&entries);
  xb_gc_root_push(ctx, &lists);
  xb_gc_root_push(ctx, &entries);
  def->attributes(ctx, &lists, 0, NULL);
  if (lists.type == XB_T_ARRAY && xb_array_get(lists.v.p, list - 1, &entries) && entries.type == XB_T_ARRAY) {
    const xb_array *a = entries.v.p;
    for (size_t k = 0; k < a->len; ++k) xb_array_append(ctx, out->v.p, &xb_array_items(a)[k]);
  }
  xb_gc_root_pop(ctx, 2);
}

/* A member's details (reflect.ch's MEMBER_*) into `r`, rooted by the caller. */
static void member_details(xb_ctx *ctx, xb_item *r, const xb_object *o, const xb_member_info *m) {
  xb_array *a = xb_array_alloc(MEMBER_LEN);
  xb_set_array(r, a);
  xb_item v;
  xb_set_nil(&v);
  xb_gc_root_push(ctx, &v);
  set_text(&v, m->message);
  put_element(a, MEMBER_NAME - 1, &v);
  set_text(&v, m->spelled);
  put_element(a, MEMBER_DECLARED - 1, &v);
  set_text(&v, m->type && *m->type ? m->type : NULL);
  put_element(a, MEMBER_TYPE - 1, &v);
  xb_set_array(&v, xb_array_alloc(0));
  attributes_into(ctx, m->owner, m->attributes, &v);
  put_element(a, MEMBER_ATTRIBUTES - 1, &v);
  xb_set_int(&v, m->flags & XB_SCOPE_MASK);
  put_element(a, MEMBER_SCOPE - 1, &v);
  xb_set_logical(&v, (m->flags & XB_MEMBER_READONLY) != 0);
  put_element(a, MEMBER_READONLY - 1, &v);
  set_text(&v, m->owner ? m->owner->name : o->cls->name);
  put_element(a, MEMBER_CLASS - 1, &v);
  xb_set_int(&v, m->method || m->classVar ? 0 : (int64_t)m->slot + 1);
  put_element(a, MEMBER_SLOT - 1, &v);
  uint32_t nparams = m->method ? m->method->nparamDefs : 0;
  xb_array *params = xb_array_alloc(nparams);
  xb_set_array(&v, params);
  put_element(a, MEMBER_PARAMS - 1, &v);
  for (uint32_t k = 0; k < nparams; ++k) {
    const xb_class_param_def *p = &m->method->params[k];
    xb_array *param = xb_array_alloc(PARAM_LEN);
    xb_set_array(&v, param);
    put_element(params, k, &v);
    set_text(&v, p->spelled);
    put_element(param, PARAM_NAME - 1, &v);
    set_text(&v, p->type && *p->type ? p->type : NULL);
    put_element(param, PARAM_TYPE - 1, &v);
  }
  xb_gc_root_pop(ctx, 1);
}

/* ObjVars() and ObjMethods(): ( oObject, [lDetails], [lAll] ). */
static void names(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv, int methods, const char *fn) {
  const xb_object *o = object_arg(argc, argv);
  int details = argc > 1 && argv[1].type == XB_T_LOGICAL && argv[1].v.l;
  int all = argc > 2 && argv[2].type == XB_T_LOGICAL && argv[2].v.l;
  if (!o || (argc > 1 && argv[1].type != XB_T_LOGICAL && argv[1].type != XB_T_NIL) ||
      (argc > 2 && argv[2].type != XB_T_LOGICAL && argv[2].type != XB_T_NIL)) {
    xb_fn_arg_error(ctx, ret, 0, fn, argc, argv);
    return;
  }
  uint32_t n = xb_class_members(o, methods, all, NULL);
  xb_member_info *list = malloc((n ? n : 1) * sizeof *list);
  if (!list) xb_gc_fatal("out of memory");
  xb_class_members(o, methods, all, list);
  xb_array *a = xb_array_alloc(n);
  xb_set_array(ret, a); /* rooted there while the elements are made */
  xb_item v;
  xb_set_nil(&v);
  xb_gc_root_push(ctx, &v);
  for (uint32_t k = 0; k < n; ++k) {
    if (details) member_details(ctx, &v, o, &list[k]);
    else set_text(&v, list[k].message);
    put_element(a, k, &v);
  }
  xb_gc_root_pop(ctx, 1);
  free(list);
}

/* ObjVars( oObject, [lDetails], [lAll] ), ObjMethods( oObject, [lDetails], [lAll] ): the names of the EXPORTED
 * variables (or methods, ACCESS included) the object answers, upper-cased, in the order its class tables them (with
 * lAll, those of every scope); with lDetails each member's details instead (reflect.ch). Anything but an object, or a
 * flag neither logical nor NIL, is BASE/0. */
void xbf_OBJVARS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  names(ctx, ret, argc, argv, 0, "OBJVARS");
}
void xbf_OBJMETHODS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  names(ctx, ret, argc, argv, 1, "OBJMETHODS");
}

/* ObjAttributes( oObject, [cMember], [lInherited] ): the attributes ({ cName, aArgs } each, reflect.ch) of the
 * object's class (with lInherited, then those of each class of its line in order), or of the member answering
 * cMember (a variable's name, a method's message: "_NAME" an assignment's, in any letter case, any scope), in the order
 * written; {} when it has none, or for a member the object does not answer. Anything but an object, a cMember neither
 * a string nor NIL, or an lInherited neither logical nor NIL, is BASE/0. */
void xbf_OBJATTRIBUTES(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  const xb_object *o = object_arg(argc, argv);
  if (!o || (argc > 1 && argv[1].type != XB_T_STRING && argv[1].type != XB_T_NIL) ||
      (argc > 2 && argv[2].type != XB_T_LOGICAL && argv[2].type != XB_T_NIL)) {
    xb_fn_arg_error(ctx, ret, 0, "OBJATTRIBUTES", argc, argv);
    return;
  }
  xb_set_array(ret, xb_array_alloc(0));
  if (argc > 1 && argv[1].type == XB_T_STRING) {
    char buf[NAME_SIZE];
    char *name = upper_name(&argv[1], buf);
    xb_member_info m;
    int found = xb_class_member(o, name, &m);
    xb_name_upper_free(name, buf);
    if (found) attributes_into(ctx, m.owner, m.attributes, ret);
    return;
  }
  const xb_class_def *const *line;
  uint32_t n = xb_class_line(o, &line);
  if (n && !(argc > 2 && argv[2].type == XB_T_LOGICAL && argv[2].v.l)) n = 1;
  for (uint32_t k = 0; k < n; ++k) attributes_into(ctx, line[k], line[k]->classAttributes, ret);
}

/* ClassInstance( cClass ): a new object of the class registered as cClass (in any letter case), as its class function
 * makes it (New is not sent); NIL when no such class makes objects (none, an interface, a SCALAR CLASS, a STATIC
 * CLASS, which only its module knows). cClass not a string is BASE/0; an ABSTRACT class is its class function's
 * error. */
void xbf_CLASSINSTANCE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  char buf[NAME_SIZE];
  char *name = argc ? upper_name(&argv[0], buf) : NULL;
  if (!name) {
    xb_fn_arg_error(ctx, ret, 0, "CLASSINSTANCE", argc, argv);
    return;
  }
  xb_class_def *def = xb_class_registered(name);
  xb_name_upper_free(name, buf);
  if (def) xb_class_instance(ctx, ret, def);
  else xb_set_nil(ret);
}

/* The object and slot of __ObjGetSlot( oObject, nSlot ) and __ObjSetSlot( oObject, nSlot, xValue ) (a MEMBER_SLOT:
 * from 1), the slot from 0; NULL when they are no such pair (a C structure's object has no item variables). */
static xb_object *slot_args(uint32_t argc, xb_item *argv, uint32_t *slot) {
  xb_object *o = argc > 1 && argv[0].type == XB_T_OBJECT ? argv[0].v.p : NULL;
  if (!o || o->cls->ctype || argv[1].type != XB_T_INT || argv[1].v.i < 1 || (uint64_t)argv[1].v.i > o->nvars)
    return NULL;
  *slot = (uint32_t)(argv[1].v.i - 1);
  return o;
}

/* __ObjGetSlot( oObject, nSlot ), __ObjSetSlot( oObject, nSlot, xValue ): an instance variable by its slot, whatever
 * its scope and READONLY (what JsonInclude reaches, rtl/jsonserializer.prg); the set returns xValue. Others are
 * BASE/0. */
void xbf___OBJGETSLOT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  uint32_t slot;
  xb_object *o = slot_args(argc, argv, &slot);
  if (!o) xb_fn_arg_error(ctx, ret, 0, "__OBJGETSLOT", argc, argv);
  else xb_object_get(o, slot, ret);
}
void xbf___OBJSETSLOT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  uint32_t slot;
  xb_object *o = argc > 2 ? slot_args(argc, argv, &slot) : NULL;
  if (!o) {
    xb_fn_arg_error(ctx, ret, 0, "__OBJSETSLOT", argc, argv);
    return;
  }
  xb_object_put(o, slot, &argv[2]);
  *ret = argv[2];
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

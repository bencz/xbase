/* Reflection on objects, with xbase names: ObjIsKindOf, ObjHasVar, ObjHasMethod, ObjVars, ObjMethods, ObjAttributes,
 * ObjClassNumber, ObjSend and ObjFromClass; and ClassAssociate (scalar classes). Names are compared in any letter
 * case. They see objects of compiled classes (types/class.c) and of the runtime's own classes (the variables and
 * methods a message names; no types nor attributes). */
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

/* The ATTRIBUTE lists of class `def` (what its `attributes` function returns: an array of lists) into `lists`, rooted
 * by the caller: {} for none (NULL def: a runtime class). */
static void lists_of(xb_ctx *ctx, const xb_class_def *def, xb_item *lists) {
  xb_set_nil(lists);
  if (def && def->attributes) def->attributes(ctx, lists, 0, NULL);
  if (lists->type != XB_T_ARRAY) xb_set_array(lists, xb_array_alloc(0));
}

/* The attributes of list `list` (1 + its position among `lists`, lists_of's; 0 for none) appended to the rooted array
 * `out`, each { cName, aArgs }. */
static void attributes_into(xb_ctx *ctx, const xb_item *lists, uint32_t list, xb_item *out) {
  if (!list) return;
  xb_item entries;
  xb_set_nil(&entries);
  xb_gc_root_push(ctx, &entries);
  if (xb_array_get(lists->v.p, list - 1, &entries) && entries.type == XB_T_ARRAY) {
    const xb_array *a = entries.v.p;
    for (size_t k = 0; k < a->len; ++k) xb_array_append(ctx, out->v.p, &xb_array_items(a)[k]);
  }
  xb_gc_root_pop(ctx, 1);
}

/* The ATTRIBUTE lists of the classes of an object's line, each class's made the first time one of its members needs
 * them: `lists` (rooted by the caller) an array of one element per class of `line`, NIL until made. */
typedef struct line_lists {
  const xb_class_def *const *line;
  uint32_t n;
  xb_item *lists;
} line_lists;

/* The attributes of member `m` appended to the rooted array `out`. */
static void member_attributes(xb_ctx *ctx, line_lists *cache, const xb_member_info *m, xb_item *out) {
  uint32_t at = 0;
  while (at < cache->n && cache->line[at] != m->owner) ++at;
  if (!m->attributes || at == cache->n) return;
  xb_item lists;
  xb_set_nil(&lists);
  xb_gc_root_push(ctx, &lists);
  xb_array_get(cache->lists->v.p, at, &lists);
  if (lists.type == XB_T_NIL) {
    lists_of(ctx, m->owner, &lists);
    put_element(cache->lists->v.p, at, &lists);
  }
  attributes_into(ctx, &lists, m->attributes, out);
  xb_gc_root_pop(ctx, 1);
}

/* A member's details (reflect.ch's MEMBER_*) into `r`, rooted by the caller. */
static void member_details(xb_ctx *ctx, xb_item *r, const xb_object *o, const xb_member_info *m, line_lists *cache) {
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
  member_attributes(ctx, cache, m, &v);
  put_element(a, MEMBER_ATTRIBUTES - 1, &v);
  xb_set_int(&v, m->flags & XB_SCOPE_MASK);
  put_element(a, MEMBER_SCOPE - 1, &v);
  xb_set_logical(&v, (m->flags & XB_MEMBER_READONLY) != 0);
  put_element(a, MEMBER_READONLY - 1, &v);
  set_text(&v, m->owner ? m->owner->name : o->cls->name);
  put_element(a, MEMBER_CLASS - 1, &v);
  xb_set_int(&v, m->kind == MEMBER_VARIABLE ? (int64_t)m->slot + 1 : 0);
  put_element(a, MEMBER_SLOT - 1, &v);
  xb_set_int(&v, m->kind);
  put_element(a, MEMBER_KIND - 1, &v);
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
  xb_item v, lists;
  xb_set_nil(&v);
  xb_set_nil(&lists);
  xb_gc_root_push(ctx, &v);
  xb_gc_root_push(ctx, &lists);
  line_lists cache = {NULL, 0, &lists};
  if (details) {
    cache.n = xb_class_line(o, &cache.line);
    xb_set_array(&lists, xb_array_alloc(cache.n));
  }
  for (uint32_t k = 0; k < n; ++k) {
    if (details) member_details(ctx, &v, o, &list[k], &cache);
    else set_text(&v, list[k].message);
    put_element(a, k, &v);
  }
  xb_gc_root_pop(ctx, 2);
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
  xb_item lists;
  xb_set_nil(&lists);
  xb_gc_root_push(ctx, &lists);
  if (argc > 1 && argv[1].type == XB_T_STRING) {
    char buf[NAME_SIZE];
    char *name = upper_name(&argv[1], buf);
    xb_member_info m;
    int found = xb_class_member(o, name, &m);
    xb_name_upper_free(name, buf);
    if (found && m.attributes) {
      lists_of(ctx, m.owner, &lists);
      attributes_into(ctx, &lists, m.attributes, ret);
    }
  } else {
    const xb_class_def *const *line;
    uint32_t n = xb_class_line(o, &line);
    if (n && !(argc > 2 && argv[2].type == XB_T_LOGICAL && argv[2].v.l)) n = 1;
    for (uint32_t k = 0; k < n; ++k) {
      if (!line[k]->classAttributes) continue;
      lists_of(ctx, line[k], &lists);
      attributes_into(ctx, &lists, line[k]->classAttributes, ret);
    }
  }
  xb_gc_root_pop(ctx, 1);
}

/* ObjClassNumber( oObject ): the identity of the object's class, a number from 1 that no other class has during the
 * run (two classes of one name, STATIC CLASSes of two modules or a program's class named like a runtime's, differ);
 * 0 for an object of the runtime's own classes. Anything but an object is BASE/0. */
void xbf_OBJCLASSNUMBER(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  const xb_object *o = object_arg(argc, argv);
  if (!o) xb_fn_arg_error(ctx, ret, 0, "OBJCLASSNUMBER", argc, argv);
  else xb_set_int(ret, (int64_t)xb_class_number(o));
}

/* ObjFromClass( cClass, [oObject, xMember] ): a new object of class cClass (in any letter case), as its class function
 * makes it (New is not sent): the class registered under the name; with oObject and xMember, the class the AS type of
 * the object's member names so, as its declaring module knows it (its own class of the name, a STATIC CLASS too), else
 * the registered one. xMember is a member's name (a variable's or a method's, any scope: the one the object answers)
 * or an instance variable's MEMBER_SLOT (the variable declared there, which a subclass's of its name does not hide).
 * NIL when no such class makes objects (none, an interface, a SCALAR CLASS, a STATIC CLASS reached by name alone).
 * cClass not a string, an oObject that is no object, or an xMember neither a string nor a slot of the object, is
 * BASE/0; an ABSTRACT class is its class function's error. */
void xbf_OBJFROMCLASS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  char buf[NAME_SIZE], memberBuf[NAME_SIZE];
  char *name = argc ? upper_name(&argv[0], buf) : NULL;
  int scoped = argc > 1 && argv[1].type != XB_T_NIL;
  const xb_object *o = scoped && argv[1].type == XB_T_OBJECT ? argv[1].v.p : NULL;
  char *member = o && argc > 2 ? upper_name(&argv[2], memberBuf) : NULL;
  int bySlot = o && argc > 2 && argv[2].type == XB_T_INT && argv[2].v.i >= 1 && (uint64_t)argv[2].v.i <= o->nvars &&
               o->cls->compiled;
  if (!name || (scoped && !member && !bySlot)) {
    if (name) xb_name_upper_free(name, buf);
    if (member) xb_name_upper_free(member, memberBuf);
    xb_fn_arg_error(ctx, ret, 0, "OBJFROMCLASS", argc, argv);
    return;
  }
  xb_class_def *def = NULL;
  if (member) def = xb_class_member_type(o, member, 0, name);
  else if (bySlot) def = xb_class_member_type(o, NULL, (uint32_t)(argv[2].v.i - 1), name);
  if (!def) def = xb_class_registered(name);
  xb_name_upper_free(name, buf);
  if (member) xb_name_upper_free(member, memberBuf);
  if (def) xb_class_instance(ctx, ret, def);
  else xb_set_nil(ret);
}

/* What the slot functions reach of a variable: SLOT_READ one EXPORTED or marked JsonInclude, SLOT_WRITE one marked
 * JsonInclude or EXPORTED and not READONLY; what the serializer reads and assigns by slot (rtl/jsonserializer.prg). A
 * HIDDEN or PROTECTED variable without it is its class's own: it may hold what the class's C code trusts (a library's
 * handle), and so may a READONLY one. */
#define SLOT_READ 1u
#define SLOT_WRITE 2u
#define JSON_INCLUDE "JSONINCLUDE"

/* Whether the rooted attribute array `attributes` ({ cName, aArgs } each) holds JsonInclude, in any letter case. */
static int includes(const xb_item *attributes) {
  const xb_array *a = attributes->v.p;
  for (size_t k = 0; k < a->len; ++k) {
    const xb_item *entry = &xb_array_items(a)[k];
    xb_item name;
    if (entry->type != XB_T_ARRAY || !xb_array_get(entry->v.p, ATTRIBUTE_NAME - 1, &name) ||
        name.type != XB_T_STRING || name.v.s->len != strlen(JSON_INCLUDE))
      continue;
    char buf[NAME_SIZE];
    char *upper = upper_name(&name, buf);
    int yes = strcmp(upper, JSON_INCLUDE) == 0;
    xb_name_upper_free(upper, buf);
    if (yes) return 1;
  }
  return 0;
}

/* The slot rules of an object's compiled class (xb_class_slot_rules), made the first time they are needed. */
static const uint8_t *slot_rules(xb_ctx *ctx, const xb_object *o) {
  const uint8_t *published = xb_class_slot_rules(o);
  if (published) return published;
  uint8_t *rules = calloc(o->nvars ? o->nvars : 1, 1);
  if (!rules) xb_gc_fatal("out of memory");
  xb_item lists, attributes;
  xb_set_nil(&lists);
  xb_set_nil(&attributes);
  xb_gc_root_push(ctx, &lists);
  xb_gc_root_push(ctx, &attributes);
  line_lists cache = {NULL, 0, &lists};
  cache.n = xb_class_line(o, &cache.line);
  xb_set_array(&lists, xb_array_alloc(cache.n));
  for (uint32_t slot = 0; slot < o->nvars; ++slot) {
    xb_member_info m = {0};
    const xb_class_var_def *var = xb_class_slot_var(o, slot, &m.owner);
    if (!var) continue;
    m.attributes = var->attributes;
    xb_set_array(&attributes, xb_array_alloc(0));
    member_attributes(ctx, &cache, &m, &attributes);
    int exported = (var->flags & XB_SCOPE_MASK) == XB_SCOPE_EXPORTED;
    if (includes(&attributes)) rules[slot] = SLOT_READ | SLOT_WRITE;
    else if (exported) rules[slot] = (uint8_t)(SLOT_READ | (var->flags & XB_MEMBER_READONLY ? 0 : SLOT_WRITE));
  }
  xb_gc_root_pop(ctx, 2);
  return xb_class_slot_rules_publish(o, rules);
}

/* The object and slot of __ObjGetSlot( oObject, nSlot ) and __ObjSetSlot( oObject, nSlot, xValue ) (a MEMBER_SLOT:
 * from 1), the slot from 0, when the slot rules give it `rule`; NULL when they are no such pair. Only an object of a
 * class compiled from xBase qualifies: a runtime class's slots (a generator's resume point, an FFI object's address,
 * a thread's handle, the Error class's typed fields) hold what only the runtime may read or write, and a C
 * structure's object has no item variables. */
static xb_object *slot_args(xb_ctx *ctx, uint32_t argc, xb_item *argv, uint32_t *slot, uint8_t rule) {
  xb_object *o = argc > 1 && argv[0].type == XB_T_OBJECT ? argv[0].v.p : NULL;
  if (!o || !o->cls->compiled || argv[1].type != XB_T_INT || argv[1].v.i < 1 || (uint64_t)argv[1].v.i > o->nvars)
    return NULL;
  *slot = (uint32_t)(argv[1].v.i - 1);
  return slot_rules(ctx, o)[*slot] & rule ? o : NULL;
}

/* __ObjGetSlot( oObject, nSlot ), __ObjSetSlot( oObject, nSlot, xValue ): an instance variable of an object of a
 * compiled class by its slot (what JsonInclude reaches, rtl/jsonserializer.prg): read, an EXPORTED one or one marked
 * JsonInclude; set, one marked JsonInclude (whatever its scope and READONLY) or an EXPORTED one not READONLY. The set
 * returns xValue. Any other variable or object (the runtime's own classes), or a slot out of range, is BASE/0. */
void xbf___OBJGETSLOT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  uint32_t slot;
  xb_object *o = slot_args(ctx, argc, argv, &slot, SLOT_READ);
  if (!o) xb_fn_arg_error(ctx, ret, 0, "__OBJGETSLOT", argc, argv);
  else xb_object_get(o, slot, ret);
}
void xbf___OBJSETSLOT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  uint32_t slot;
  xb_object *o = argc > 2 ? slot_args(ctx, argc, argv, &slot, SLOT_WRITE) : NULL;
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

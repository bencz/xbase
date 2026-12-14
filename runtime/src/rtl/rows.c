/* The C side of queries (docs/data.md#queries): rows, and the markers of a query without SELECT. Rows are objects whose
 * variables are named columns (r:NAME reads one, r:NAME := x assigns it, through the messages of any object), of a
 * runtime class ROW per list of column names, made at the first row of the list and kept for the run. __RowTemplate(
 * aNames ) gives a row of that list with NIL in its columns, and __RowNew( oTemplate, aValues ) a row of the template's
 * columns; a row also answers Fields(), Values(), ToHash() and [] (a column by its position or its name, any letter
 * case). A column named as one of those methods hides it. */
#include "rtl/rows.h"

#include <stdlib.h>
#include <string.h>

typedef struct row_class {
  xb_class cls;
  char *key; /* the names, each ended by a NUL */
  size_t keyLen;
} row_class;

static row_class **classes;
static size_t nclasses, capclasses;
static xb_mutex classesLock;
static xb_once_flag classesLockMade = XB_ONCE_INIT;

static void make_classes_lock(void) {
  if (!xb_mutex_init(&classesLock)) xb_gc_fatal("cannot create the rows' lock");
}

static void row_fields(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv);
static void row_values(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv);
static void row_to_hash(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv);
static void row_element(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv);
static const xb_class_method row_methods[] = {
  {"FIELDS", row_fields}, {"VALUES", row_values}, {"TOHASH", row_to_hash}, {XB_OPERATOR_INDEX, row_element}};

/* Whether `n` bytes of `name` (upper case) are `p`'s in any letter case. */
static int same_name(const char *name, const char *p, size_t n) {
  for (size_t i = 0; i < n; ++i)
    if (!name[i] || name[i] != xb_ascii_upper(p[i])) return 0;
  return name[n] == 0;
}

int xb_row_is(const xb_item *v) {
  return v->type == XB_T_OBJECT && ((const xb_object *)v->v.p)->cls->methods == row_methods;
}

/* The class of the names `key` (`n` of them, upper-cased, unique), made the first time. */
static const xb_class *class_of(const char *key, size_t keyLen, uint32_t n) {
  xb_once(&classesLockMade, make_classes_lock);
  xb_mutex_lock(&classesLock);
  for (size_t k = 0; k < nclasses; ++k)
    if (classes[k]->keyLen == keyLen && !memcmp(classes[k]->key, key, keyLen)) {
      xb_mutex_unlock(&classesLock);
      return &classes[k]->cls;
    }
  if (nclasses == capclasses) {
    size_t cap = capclasses ? 2 * capclasses : 16;
    row_class **grown = realloc(classes, cap * sizeof *grown);
    if (!grown) xb_gc_fatal("out of memory");
    classes = grown;
    capclasses = cap;
  }
  row_class *rc = calloc(1, sizeof *rc);
  xb_class_var *vars = calloc(n ? n : 1, sizeof *vars);
  char *copy = malloc(keyLen ? keyLen : 1);
  if (!rc || !vars || !copy) xb_gc_fatal("out of memory");
  memcpy(copy, key, keyLen);
  const char *name = copy;
  for (uint32_t k = 0; k < n; ++k) {
    vars[k] = (xb_class_var){name, XB_VAR_ANY};
    name += strlen(name) + 1;
  }
  rc->cls = (xb_class){"ROW", n, vars, NULL, XB_TABLE_SIZE(row_methods), row_methods, NULL, NULL};
  rc->key = copy;
  rc->keyLen = keyLen;
  classes[nclasses++] = rc;
  xb_mutex_unlock(&classesLock);
  return &rc->cls;
}

/* __RowTemplate( aNames ): a row of the columns aNames (strings, not empty, each named once in any letter case), NIL in
 * each. */
void xbf___ROWTEMPLATE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  const xb_array *names = argc > 0 && argv[0].type == XB_T_ARRAY ? argv[0].v.p : NULL;
  size_t keyLen = 0;
  int ok = names != NULL && names->len <= UINT32_MAX;
  for (size_t k = 0; ok && k < names->len; ++k) {
    const xb_item *it = &xb_array_items(names)[k];
    ok = it->type == XB_T_STRING && it->v.s->len > 0 && !memchr(xb_str_data(it->v.s), 0, it->v.s->len);
    if (ok) keyLen += it->v.s->len + 1;
  }
  char *key = ok ? malloc(keyLen ? keyLen : 1) : NULL;
  if (ok && !key) xb_gc_fatal("out of memory");
  size_t at = 0;
  for (size_t k = 0; ok && k < names->len; ++k) {
    const xb_str *s = xb_array_items(names)[k].v.s;
    for (size_t i = 0; i < s->len; ++i) key[at + i] = xb_ascii_upper(xb_str_data(s)[i]);
    key[at + s->len] = 0;
    for (size_t before = 0; ok && before < at;) { /* named once */
      ok = strcmp(key + before, key + at) != 0;
      before += strlen(key + before) + 1;
    }
    at += s->len + 1;
  }
  if (!ok) {
    free(key);
    xb_fn_arg_error(ctx, ret, 0, "__ROWTEMPLATE", argc, argv);
    return;
  }
  const xb_class *cls = class_of(key, keyLen, (uint32_t)names->len);
  free(key);
  xb_set_ptr(ret, XB_T_OBJECT, xb_object_new(cls));
}

xb_object *xb_row_like(const xb_item *like) {
  return xb_row_is(like) ? xb_object_new(((const xb_object *)like->v.p)->cls) : NULL;
}

/* __RowIs( xValue ): whether xValue is a row. */
void xbf___ROWIS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  xb_set_logical(ret, argc > 0 && xb_row_is(&argv[0]));
}

/* __RowNew( oTemplate, aValues ): a row of oTemplate's columns holding the values (NIL past aValues). */
void xbf___ROWNEW(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  if (argc < 2 || !xb_row_is(&argv[0]) || argv[1].type != XB_T_ARRAY) {
    xb_fn_arg_error(ctx, ret, 0, "__ROWNEW", argc, argv);
    return;
  }
  xb_object *o = xb_row_like(&argv[0]);
  xb_set_ptr(ret, XB_T_OBJECT, o); /* rooted there before the values are copied in */
  const xb_array *values = argv[1].v.p;
  for (uint32_t k = 0; k < o->nvars && k < values->len; ++k) xb_object_put_shared(o, k, &xb_array_items(values)[k]);
}

/* r:Fields(): the names of its columns, in order. */
static void row_fields(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(argc);
  const xb_class *cls = ((const xb_object *)argv[0].v.p)->cls;
  xb_array *a = xb_array_alloc(cls->nvars);
  xb_set_array(r, a);
  for (uint32_t k = 0; k < cls->nvars; ++k) {
    xb_set_str(&xb_array_items(a)[k], xb_str_new(cls->vars[k].name, strlen(cls->vars[k].name)));
    xb_gc_write_item(a, k);
  }
}

/* r:Values(): the values of its columns, in order, in a new array. */
static void row_values(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(argc);
  const xb_object *o = argv[0].v.p;
  xb_array *a = xb_array_alloc(o->nvars);
  xb_set_array(r, a);
  for (uint32_t k = 0; k < o->nvars; ++k) {
    xb_object_get_shared(o, k, &xb_array_items(a)[k]);
    xb_gc_write_item(a, k);
  }
}

/* r:ToHash(): a hash of each column's name to its value, in order. */
static void row_to_hash(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  const xb_object *o = argv[0].v.p;
  xb_item pairs;
  xb_set_array(&pairs, xb_array_alloc(2 * (uint64_t)o->nvars));
  xb_gc_root_push(ctx, &pairs);
  xb_array *a = pairs.v.p;
  for (uint32_t k = 0; k < o->nvars; ++k) {
    xb_set_str(&xb_array_items(a)[2 * k], xb_str_new(o->cls->vars[k].name, strlen(o->cls->vars[k].name)));
    xb_gc_write_item(a, 2 * k);
    xb_object_get_shared(o, k, &xb_array_items(a)[2 * k + 1]);
    xb_gc_write_item(a, 2 * k + 1);
  }
  xb_hash_new(ctx, r, o->nvars, xb_array_items(a));
  xb_gc_root_pop(ctx, 1);
}

/* r[ nPosition ] (from 1) or r[ cName ] (any letter case): a column's value; another position or name is the bound
 * error. */
static void row_element(xb_ctx *ctx, xb_item *r, uint32_t argc, xb_item *argv) {
  const xb_object *o = argv[0].v.p;
  int64_t k = -1;
  if (argc > 1 && xb_is_number(&argv[1])) {
    int64_t n = xb_num_to_i64(&argv[1]);
    if (n >= 1 && (uint64_t)n <= o->nvars) k = n - 1;
  } else if (argc > 1 && argv[1].type == XB_T_STRING) {
    const xb_str *s = argv[1].v.s;
    for (uint32_t i = 0; k < 0 && i < o->nvars; ++i) {
      if (same_name(o->cls->vars[i].name, xb_str_data(s), s->len)) k = i;
    }
  }
  if (k < 0) {
    xb_item nil;
    xb_set_nil(&nil);
    xb_array_bound_error(ctx, &argv[0], argc > 1 ? &argv[1] : &nil);
    return;
  }
  xb_object_get_shared(o, (uint32_t)k, r);
}

/* What a query of std.ch's syntax without SELECT reads as (the compiler refuses its arguments: only a macro reaches
 * these): an argument error naming what is missing. */
static void without_select(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_error(ctx, ret, EG_ARG, 0, "query without SELECT", 0, argc, argv);
}

void xbf___QUERYWITHOUTSELECT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  without_select(ctx, ret, argc, argv);
}

void xbf___ORDEREDQUERYWITHOUTSELECT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  without_select(ctx, ret, argc, argv);
}

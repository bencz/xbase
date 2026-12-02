/* Codeblocks' expression trees (docs/data.md): the bytes the compiler writes for each codeblock literal of one
 * expression (XB_TREE_* in xbrt.h), registered by each module's constructor, and __BlockTree(), which reads a block's
 * as nested arrays for the Expression classes (rtl/expressions.prg). The values of the variables the block captures
 * and of the module's STATICs are read then; names (memory variables, fields) are left to be read when used. A node
 * is made in an item that is a root until its parent holds it (a collection may run inside any allocation). */
#include "xbrt_int.h"

#include "core/sync.h"
#include "macro/macro.h"

#include <stdlib.h>
#include <string.h>

/* The trees of every module, sorted by block function at the first lookup (modules register before the program
 * runs). */
typedef struct tree_entry {
  uintptr_t fn;
  const unsigned char *bytes;
  uint32_t size;
  xb_item *statics;
  uint32_t nstatics;
} tree_entry;

static tree_entry *entries;
static size_t nentries, capentries;
static xb_once_flag sortedOnce = XB_ONCE_INIT;

void xb_block_trees_register(const xb_block_tree *trees, uint32_t n, xb_item *statics, uint32_t nstatics) {
  if (nentries + n > capentries) {
    size_t cap = capentries ? capentries : 64;
    while (cap < nentries + n) cap *= 2;
    tree_entry *grown = realloc(entries, cap * sizeof *grown);
    if (!grown) xb_gc_fatal("out of memory");
    entries = grown;
    capentries = cap;
  }
  for (uint32_t k = 0; k < n; ++k)
    entries[nentries++] = (tree_entry){(uintptr_t)trees[k].fn, trees[k].bytes, trees[k].size, statics, nstatics};
}

static int by_fn(const void *a, const void *b) {
  uintptr_t x = ((const tree_entry *)a)->fn, y = ((const tree_entry *)b)->fn;
  return x < y ? -1 : x > y;
}

static void sort_entries(void) {
  if (nentries) qsort(entries, nentries, sizeof *entries, by_fn);
}

static const tree_entry *entry_of(xb_block_fn fn) {
  xb_once(&sortedOnce, sort_entries);
  tree_entry key = {(uintptr_t)fn, NULL, 0, NULL, 0};
  return nentries ? bsearch(&key, entries, nentries, sizeof *entries, by_fn) : NULL;
}

/* A reading of a tree's bytes. A malformed tree (bytes no compiler wrote) ends the reading: `bad`. */
typedef struct reader {
  xb_ctx *ctx;
  const unsigned char *p, *end;
  const xb_block *block;
  xb_item *statics;
  uint32_t nstatics;
  uint64_t nparams;
  int bad;
} reader;

static uint64_t read_u(reader *r) {
  uint64_t v = 0;
  for (unsigned shift = 0; shift < 64; shift += 7) {
    if (r->p >= r->end) break;
    unsigned char c = *r->p++;
    v |= (uint64_t)(c & 0x7F) << shift;
    if (!(c & 0x80)) return v;
  }
  r->bad = 1;
  return 0;
}

static int64_t read_s(reader *r) {
  uint64_t z = read_u(r);
  return (int64_t)(z >> 1) ^ -(int64_t)(z & 1);
}

static double read_d(reader *r) {
  if (r->end - r->p < 8) {
    r->bad = 1;
    return 0;
  }
  uint64_t bits = 0;
  for (unsigned k = 0; k < 8; ++k) bits |= (uint64_t)r->p[k] << (8 * k);
  r->p += 8;
  double d;
  memcpy(&d, &bits, 8);
  return d;
}

static xb_str *read_str(reader *r) {
  uint64_t n = read_u(r);
  if (r->bad || n > (uint64_t)(r->end - r->p)) {
    r->bad = 1;
    return xb_str_new("", 0);
  }
  xb_str *s = xb_str_new((const char *)r->p, (size_t)n);
  r->p += n;
  return s;
}

/* A new array of `n` items, the first the node's kind, into `out`. */
static xb_array *node_new(xb_item *out, const char *kind, uint32_t n) {
  xb_array *a = xb_array_alloc(n);
  xb_set_array(out, a);
  xb_set_str(&xb_array_items(a)[0], xb_str_new(kind, strlen(kind)));
  xb_gc_write_item(a, 0);
  return a;
}

static void put_str(xb_array *a, uint32_t k, xb_str *s) {
  xb_set_str(&xb_array_items(a)[k], s);
  xb_gc_write_item(a, k);
}

static void put_item(xb_array *a, uint32_t k, const xb_item *v) {
  xb_array_items(a)[k] = *v;
  xb_gc_write_item(a, k);
}

static void read_node(reader *r, xb_item *out);

/* `count` nodes into a new array at element `k` of `a`. */
static void read_list(reader *r, xb_array *a, uint32_t k, uint64_t count) {
  if (count > (uint64_t)(r->end - r->p)) { /* every node takes a byte at least */
    r->bad = 1;
    return;
  }
  xb_array *list = xb_array_alloc(count);
  xb_set_array(&xb_array_items(a)[k], list);
  xb_gc_write_item(a, k);
  for (uint64_t i = 0; i < count && !r->bad; ++i) {
    xb_item v;
    xb_set_nil(&v);
    xb_gc_root_push(r->ctx, &v);
    read_node(r, &v);
    put_item(list, (uint32_t)i, &v);
    xb_gc_root_pop(r->ctx, 1);
  }
}

static void read_children(reader *r, xb_array *a, uint32_t from, uint32_t n) {
  for (uint32_t k = from; k < from + n && !r->bad; ++k) {
    xb_item v;
    xb_set_nil(&v);
    xb_gc_root_push(r->ctx, &v);
    read_node(r, &v);
    put_item(a, k, &v);
    xb_gc_root_pop(r->ctx, 1);
  }
}

/* The value of a variable's item, through the cell or reference it holds. */
static void read_var(xb_ctx *ctx, const xb_item *var, xb_item *v) {
  if (var->type != XB_T_CELL && var->type != XB_T_REF) {
    *v = *var;
    return;
  }
  xb_item ref = *var;
  xb_ref_get(ctx, &ref, v);
}

/* A variable's node: { "VARIABLE", cName, cScope, xValue } (the value read now for a captured variable or a STATIC,
 * NIL for the others, read by name when used; a root meanwhile). */
static void variable(reader *r, xb_item *out, const char *scope, xb_item *value) {
  if (value) xb_gc_root_push(r->ctx, value);
  xb_array *a = node_new(out, "VARIABLE", 4);
  put_str(a, 1, read_str(r));
  put_str(a, 2, xb_str_new(scope, strlen(scope)));
  if (value) {
    put_item(a, 3, value);
    xb_gc_root_pop(r->ctx, 1);
  }
}

static void read_node(reader *r, xb_item *out) {
  xb_set_nil(out);
  if (r->bad || r->p >= r->end) {
    r->bad = 1;
    return;
  }
  unsigned kind = *r->p++;
  xb_array *a;
  xb_item v;
  switch (kind) {
  case XB_TREE_PARAM: {
    uint64_t param = read_u(r);
    if (param >= r->nparams) {
      r->bad = 1;
      return;
    }
    a = node_new(out, "PARAMETER", 2);
    xb_set_int(&xb_array_items(a)[1], (int64_t)param + 1);
    return;
  }
  case XB_TREE_NIL:
  case XB_TREE_TRUE:
  case XB_TREE_FALSE:
    a = node_new(out, "CONSTANT", 2);
    if (kind != XB_TREE_NIL) xb_set_logical(&xb_array_items(a)[1], kind == XB_TREE_TRUE);
    return;
  case XB_TREE_INT: {
    int64_t n = read_s(r);
    uint64_t width = read_u(r);
    a = node_new(out, "CONSTANT", 2);
    xb_put(&xb_array_items(a)[1], xb_header_word(XB_T_INT, (uint16_t)width, 0), (uint64_t)n);
    return;
  }
  case XB_TREE_UINT: /* { "CONSTANT", nValue, .T. }: written unsigned */
    a = node_new(out, "CONSTANT", 3);
    xb_set_uint(&xb_array_items(a)[1], read_u(r));
    xb_set_logical(&xb_array_items(a)[2], 1);
    return;
  case XB_TREE_DOUBLE: {
    double d = read_d(r);
    uint64_t width = read_u(r), dec = read_u(r);
    a = node_new(out, "CONSTANT", 2);
    if (dec == XB_DEC_AT_RUN) { /* SET DECIMALS's, as the literal's own code gives them */
      xb_num_default_dec(r->ctx, &xb_array_items(a)[1], d);
      return;
    }
    uint64_t bits;
    memcpy(&bits, &d, 8);
    xb_put(&xb_array_items(a)[1], xb_header_word(XB_T_DOUBLE, (uint16_t)width, (uint16_t)dec), bits);
    return;
  }
  case XB_TREE_STRING:
    a = node_new(out, "CONSTANT", 2);
    put_str(a, 1, read_str(r));
    return;
  case XB_TREE_CAPTURE: {
    uint64_t cell = read_u(r);
    xb_set_nil(&v);
    if (r->block && cell < r->block->ncells) {
      xb_item ref;
      xb_set_ptr(&ref, XB_T_CELL, r->block->cells[cell]);
      read_var(r->ctx, &ref, &v);
    } else {
      r->bad = 1;
    }
    variable(r, out, "LOCAL", &v);
    return;
  }
  case XB_TREE_STATIC: {
    uint64_t slot = read_u(r);
    if (r->statics && slot < r->nstatics) {
      read_var(r->ctx, &r->statics[slot], &v);
    } else {
      r->bad = 1;
      xb_set_nil(&v);
    }
    variable(r, out, "STATIC", &v);
    return;
  }
  case XB_TREE_MEMVAR: variable(r, out, "MEMVAR", NULL); return;
  case XB_TREE_NAME: variable(r, out, "NAME", NULL); return;
  case XB_TREE_FIELD:
    a = node_new(out, "FIELD", 3);
    put_str(a, 1, read_str(r));
    put_str(a, 2, read_str(r));
    return;
  case XB_TREE_UNARY:
    a = node_new(out, "UNARY", 3);
    put_str(a, 1, read_str(r));
    read_children(r, a, 2, 1);
    return;
  case XB_TREE_BINARY:
    a = node_new(out, "BINARY", 4);
    put_str(a, 1, read_str(r));
    read_children(r, a, 2, 2);
    return;
  case XB_TREE_IIF:
    a = node_new(out, "IIF", 4);
    read_children(r, a, 1, 3);
    return;
  case XB_TREE_CALL: {
    a = node_new(out, "CALL", 4);
    put_str(a, 1, read_str(r));
    xb_set_logical(&xb_array_items(a)[2], (read_u(r) & XB_TREE_CALL_BOUND) != 0);
    read_list(r, a, 3, read_u(r));
    return;
  }
  case XB_TREE_SEND: {
    a = node_new(out, "SEND", 4);
    put_str(a, 1, read_str(r));
    uint64_t n = read_u(r);
    read_children(r, a, 2, 1);
    read_list(r, a, 3, n);
    return;
  }
  case XB_TREE_MEMBER:
    a = node_new(out, "MEMBER", 3);
    put_str(a, 1, read_str(r));
    read_children(r, a, 2, 1);
    return;
  case XB_TREE_INDEX:
    a = node_new(out, "INDEX", 3);
    read_children(r, a, 1, 2);
    return;
  case XB_TREE_ARRAY:
    a = node_new(out, "ARRAY", 2);
    read_list(r, a, 1, read_u(r));
    return;
  case XB_TREE_HASH: {
    uint64_t n = read_u(r);
    a = node_new(out, "HASH", 2);
    read_list(r, a, 1, n > UINT64_MAX / 2 ? UINT64_MAX : 2 * n);
    return;
  }
  case XB_TREE_OTHER: node_new(out, "OTHER", 1); return;
  default: r->bad = 1; return;
  }
}

/* __BlockTree( bBlock ): the block's tree as { "LAMBDA", aParamNames, aBody }, aBody a node, each node an array whose
 * first element is its kind (rtl/expressions.prg reads them); NIL for a block without one. */
void xbf___BLOCKTREE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_nil(ret);
  if (argc < 1 || argv[0].type != XB_T_BLOCK) return;
  const xb_block *b = argv[0].v.p;
  reader r = {ctx, NULL, NULL, b, NULL, 0, 0, 0};
  size_t size;
  unsigned char *copy = NULL; /* a macro's tree is a string, which an allocation may move */
  if (xb_macro_block_tree(b, &r.p, &size)) {
    copy = malloc(size ? size : 1);
    if (!copy) xb_gc_fatal("out of memory");
    memcpy(copy, r.p, size);
    r.p = copy;
    r.end = copy + size;
  } else {
    const tree_entry *e = entry_of(b->fn);
    if (!e) return;
    r.p = e->bytes;
    r.end = e->bytes + e->size;
    r.statics = e->statics;
    r.nstatics = e->nstatics;
  }
  uint64_t nparams = r.nparams = read_u(&r);
  if (r.bad || nparams > (uint64_t)(r.end - r.p)) {
    free(copy);
    return;
  }
  xb_array *lambda = node_new(ret, "LAMBDA", 3);
  xb_array *names = xb_array_alloc(nparams);
  xb_set_array(&xb_array_items(lambda)[1], names);
  xb_gc_write_item(lambda, 1);
  for (uint64_t k = 0; k < nparams; ++k) put_str(names, (uint32_t)k, read_str(&r));
  xb_item body;
  xb_set_nil(&body);
  xb_gc_root_push(ctx, &body);
  read_node(&r, &body);
  put_item(lambda, 2, &body);
  xb_gc_root_pop(ctx, 1);
  if (r.bad || r.p != r.end) xb_set_nil(ret);
  free(copy);
}

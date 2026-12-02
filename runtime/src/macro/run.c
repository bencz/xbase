/* The macro operator: compiled code's entry points (xb_macro_* in xbrt.h),
 * the stack machine that runs what macro/compile.c makes, and Type(). */
#include "macro/macro.h"

#include "rdd/rdd.h"

#include <stdlib.h>
#include <string.h>

static uint32_t word(const unsigned char **pc) {
  uint32_t w;
  memcpy(&w, *pc, 4);
  *pc += 4;
  return w;
}

/* `x op y` of two integers into *r, as the operator makes it (the folding's rules at run time), when it is an integer
 * sum, difference or product, or a comparison: 0 for any other case, which the operator's function takes. */
static int int_binary(uint32_t op, const xb_item *x, const xb_item *y, xb_item *r) {
  static const int arith[] = {[MB_ADD] = XB_FOLD_ADD + 1, [MB_SUB] = XB_FOLD_SUB + 1, [MB_MUL] = XB_FOLD_MUL + 1};
  static const int cmp[] = {[MB_EQ] = XB_FOLD_EQ + 1, [MB_EXACTEQ] = XB_FOLD_EQ + 1, [MB_NE] = XB_FOLD_NE + 1,
                            [MB_LT] = XB_FOLD_LT + 1, [MB_LE] = XB_FOLD_LE + 1,     [MB_GT] = XB_FOLD_GT + 1,
                            [MB_GE] = XB_FOLD_GE + 1};
  if (op < sizeof arith / sizeof arith[0] && arith[op]) {
    xb_folded a = xb_folded_int(x->v.i, 1), b = xb_folded_int(y->v.i, 1), v;
    if (!xb_fold_numbers((xb_fold_op)(arith[op] - 1), &a, &b, 1, &v) || !v.is_int) return 0;
    xb_set_int(r, v.i);
    return 1;
  }
  if (op < sizeof cmp / sizeof cmp[0] && cmp[op]) {
    xb_set_logical(r, xb_fold_compare((xb_fold_cmp)(cmp[op] - 1), (x->v.i > y->v.i) - (x->v.i < y->v.i)));
    return 1;
  }
  return 0;
}

/* The memory variable numbered `id` (held, or permanent), as compiled code names one. */
static xb_memvar memvar_of(uint32_t id) {
  size_t len;
  xb_memvar m = {xb_memvar_name(id, &len), id};
  return m;
}

/* The memory variable of an MO_MV_* operand: a permanent name's number, or (XB_MACRO_NAMED) constant k, the text of a
 * name, whose number the context holds while the operation runs (xb_memvar_use; memvar_done ends it): new for an
 * assignment, which creates a variable; else, when the name has none, no variable has it: error 1003, which the error
 * block may retry (0 when it does not, `*m` unset). */
static int memvar_at(xb_ctx *ctx, const xb_array *fa, uint32_t w, int assign, xb_memvar *m, uint32_t *slot) {
  *slot = UINT32_MAX;
  if (!(w & XB_MACRO_NAMED)) {
    *m = memvar_of(w);
    return 1;
  }
  const xb_str *name = xb_array_items(fa)[w & ~XB_MACRO_NAMED].v.s; /* NUL-terminated, upper case */
  for (uint16_t tries = 1;; ++tries) {
    uint32_t id = xb_memvar_use(ctx, xb_str_data(name), name->len, assign, slot);
    if (id != UINT32_MAX) {
      *m = memvar_of(id);
      return 1;
    }
    char upper[64]; /* the error's operation: the name (no collection may move the constant while it is copied) */
    size_t n = name->len < sizeof upper - 1 ? name->len : sizeof upper - 1;
    memcpy(upper, xb_str_data(name), n);
    upper[n] = 0;
    if (!xb_error_retry(ctx, EG_NOVAR, 1003, upper, tries)) return 0;
    name = xb_array_items(fa)[w & ~XB_MACRO_NAMED].v.s; /* the block ran: the constant may have moved */
  }
}

static void memvar_done(xb_ctx *ctx, uint32_t w, const xb_memvar *m, uint32_t slot) {
  if (w & XB_MACRO_NAMED) xb_memvar_done(ctx, m->id, slot);
}

static int is_ref(const xb_item *v) { return v->type == XB_T_CELL || v->type == XB_T_REF; }

/* Reads a variable's item into `*r`: through it when it holds a cell or a
 * reference. */
static void read_var(xb_ctx *ctx, xb_item *r, xb_item *var) {
  if (!is_ref(var)) {
    *r = *var;
    return;
  }
  xb_item ref = *var; /* a frame slot's: rooted there */
  xb_ref_get(ctx, &ref, r);
}

static void write_var(xb_ctx *ctx, xb_item *var, const xb_item *v) {
  if (!is_ref(var)) {
    *var = *v;
    return;
  }
  xb_item ref = *var; /* a frame slot's: rooted there */
  xb_ref_set(ctx, &ref, v);
}

static void block_fn(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv, xb_block *self);

/* An expression's evaluation is no activation of its own; a codeblock's is. */
static const xb_proc expression_proc = XB_RUNTIME_PROC("&", XB_PROC_HIDDEN | XB_PROC_TRANSPARENT);
static const xb_proc block_proc = XB_RUNTIME_PROC("&", XB_PROC_HIDDEN | XB_PROC_ARGS); /* PCount() reads them */

/* The items of a frame kept in run's own stack frame; a larger one is allocated. */
#define LOCAL_SLOTS 32u

/* Runs a compiled function. Its frame (the stack machine's items, and in slot
 * 0 the function itself) is linked into the context's chain, so the
 * collector sees every item. */
static void run(xb_ctx *ctx, xb_item *ret, const xb_item *code, uint32_t argc, xb_item *argv, xb_block *self) {
  const xb_array *fa = code->v.p;
  const unsigned char *pc = (const unsigned char *)xb_str_data(xb_array_items(fa)[0].v.s);
  uint32_t nparams = word(&pc), nslots = word(&pc);
  const unsigned char *ops = pc;
  union {
    xb_frame frame;
    unsigned char room[sizeof(xb_frame) + LOCAL_SLOTS * sizeof(xb_item)];
  } local;
  xb_frame *frame = &local.frame;
  if (1 + (size_t)nslots > LOCAL_SLOTS) {
    frame = malloc(sizeof(xb_frame) + (1 + (size_t)nslots) * sizeof(xb_item));
    if (!frame) xb_gc_fatal("out of memory");
  }
  xb_item *s = frame->slots;
  s[0] = *code;
  for (uint32_t k = 0; k < nslots; ++k) {
    if (k < nparams && k < argc) s[1 + k] = argv[k];
    else xb_set_nil(&s[1 + k]);
  }
  xb_frame_push(ctx, frame, self ? &block_proc : &expression_proc);
  frame->nslots = 1 + nslots;
  if (self) { /* a codeblock's arguments as received, its caller's (rooted there) */
    frame->argc = argc;
    frame->argv = argv;
  }
  uint32_t mark = self ? xb_mv_mark(ctx) : 0; /* a codeblock ends the PRIVATEs it creates */
  size_t sp = nparams; /* the top item; the stack starts above the parameters */
  uint32_t areas = 0, areaBefore = 0; /* alias->( expr ) entered, and the work area current before the first */
  /* as compiled code tests its frame: a macro block recursing */
  if ((const char *)&local < ctx->stack_limit && !xb_stack_deep(ctx, (uintptr_t)&local)) {
    xb_stack_overflow(ctx);
    goto out;
  }
/* Every value of the machine is in its frame (a precise root): the test may serve a collection (a safepoint) and the
 * destructors, as compiled code's polls do, so a long evaluation (a key per record of an index) never holds a
 * collection up. */
#define FAILED() (xb_pending_get(ctx) && xb_pending_gc(ctx))
  for (;;) {
    mop op = (mop)*pc++;
    xb_item *r = &s[sp + 1]; /* the scratch item above the top: results land there, rooted */
    switch (op) {
    case MO_NIL: xb_set_nil(&s[++sp]); break;
    case MO_TRUE: xb_set_logical(&s[++sp], 1); break;
    case MO_FALSE: xb_set_logical(&s[++sp], 0); break;
    case MO_CONST: s[++sp] = xb_array_items(fa)[word(&pc)]; break;
    case MO_MV_GET:
    case MO_MV_REF: {
      uint32_t w = word(&pc), slot;
      xb_memvar m;
      xb_set_nil(r);
      if (memvar_at(ctx, fa, w, 0, &m, &slot)) {
        if (op == MO_MV_GET) xb_mv_get(ctx, r, &m);
        else xb_mv_ref(ctx, r, &m);
        memvar_done(ctx, w, &m, slot);
      }
      ++sp;
      if (FAILED()) goto out;
      break;
    }
    case MO_MV_SET: {
      uint32_t w = word(&pc), slot;
      xb_memvar m;
      memvar_at(ctx, fa, w, 1, &m, &slot); /* an assignment numbers the name */
      xb_mv_set(ctx, &m, &s[sp]);
      memvar_done(ctx, w, &m, slot);
      --sp;
      if (FAILED()) goto out;
      break;
    }
    case MO_MV_FIELD: { /* a field of the name first: a name only fields have is never held */
      uint32_t w = word(&pc), slot;
      xb_field_cache cache = {0};
      xb_set_nil(r);
      const char *field =
          w & XB_MACRO_NAMED ? xb_str_data(xb_array_items(fa)[w & ~XB_MACRO_NAMED].v.s) : memvar_of(w).name;
      if (!xb_field_try(ctx, r, field, &cache)) {
        uint32_t aliased = xb_memvar_exists_named(ctx, field, strlen(field)) ? 0 : xb_area_aliased(ctx, field,
                                                                                                    strlen(field));
        xb_memvar m;
        if (aliased) { /* an open area's alias: its object */
          xb_area_object(ctx, aliased, r);
        } else if (memvar_at(ctx, fa, w, 0, &m, &slot)) {
          xb_mv_get(ctx, r, &m);
          memvar_done(ctx, w, &m, slot);
        }
      }
      ++sp;
      if (FAILED()) goto out;
      break;
    }
    case MO_FIELD:
    case MO_FIELD_SET: {
      uint32_t alias = word(&pc);
      const char *name = xb_str_data(xb_array_items(fa)[word(&pc)].v.s);
      xb_field_cache cache = {0};
      int onStack = alias == XB_MACRO_STACK_ALIAS;
      const char *aliasName = alias >= XB_MACRO_STACK_ALIAS ? NULL : xb_str_data(xb_array_items(fa)[alias].v.s);
      if (op == MO_FIELD) {
        xb_set_nil(r);
        xb_field_get(ctx, r, onStack ? &s[sp] : NULL, aliasName, name, &cache);
        if (onStack) s[sp] = *r;
        else ++sp;
      } else {
        xb_field_set(ctx, onStack ? &s[sp - 1] : NULL, aliasName, name, &cache, &s[sp]);
        sp -= onStack ? 2 : 1;
      }
      if (FAILED()) goto out;
      break;
    }
    case MO_LOCAL_GET:
      xb_set_nil(r);
      read_var(ctx, r, &s[1 + word(&pc)]);
      ++sp;
      if (FAILED()) goto out;
      break;
    case MO_LOCAL_SET:
      write_var(ctx, &s[1 + word(&pc)], &s[sp]);
      --sp;
      if (FAILED()) goto out;
      break;
    case MO_LOCAL_REF:
      xb_ref_of(ctx, r, &s[1 + word(&pc)], 0);
      ++sp;
      break;
    case MO_CAPTURE_GET:
    case MO_CAPTURE_SET:
    case MO_CAPTURE_REF: { /* the variable's cell: cells[0] holds the function */
      xb_item cell;
      xb_set_ptr(&cell, XB_T_CELL, self->cells[1 + word(&pc)]);
      if (op == MO_CAPTURE_REF) {
        *r = cell;
        ++sp;
        break;
      }
      if (op == MO_CAPTURE_GET) {
        xb_set_nil(r);
        read_var(ctx, r, &cell);
        ++sp;
      } else {
        write_var(ctx, &cell, &s[sp]);
        --sp;
      }
      if (FAILED()) goto out;
      break;
    }
    case MO_UNARY: {
      uint32_t u = word(&pc);
      if (u == MU_DEC_AT_RUN) { /* a folded double: SET DECIMALS decimals, as the compiled code's */
        xb_set_double(&s[sp], s[sp].v.d, xb_decimals(ctx));
        break;
      }
      xb_set_nil(r);
      if (u == MU_NEG) xb_op_neg(ctx, r, &s[sp]);
      else if (u == MU_NOT) xb_op_not(ctx, r, &s[sp]);
      else xb_op_bitnot(ctx, r, &s[sp]);
      s[sp] = *r;
      if (FAILED()) goto out;
      break;
    }
    case MO_BINARY: {
      static void (*const binary[])(xb_ctx *, xb_item *, const xb_item *, const xb_item *) = {
        [MB_ADD] = xb_op_add,       [MB_SUB] = xb_op_sub,       [MB_MUL] = xb_op_mul,       [MB_DIV] = xb_op_div,
        [MB_MOD] = xb_op_mod,       [MB_POW] = xb_op_pow,       [MB_EQ] = xb_op_eq,         [MB_NE] = xb_op_ne,
        [MB_EXACTEQ] = xb_op_exacteq,                           [MB_LT] = xb_op_lt,         [MB_LE] = xb_op_le,
        [MB_GT] = xb_op_gt,         [MB_GE] = xb_op_ge,         [MB_IN] = xb_op_in,         [MB_BITAND] = xb_op_bitand,
        [MB_BITOR] = xb_op_bitor,   [MB_BITXOR] = xb_op_bitxor, [MB_SHL] = xb_op_shl,       [MB_SHR] = xb_op_shr,
      };
      uint32_t b = word(&pc);
      if (s[sp - 1].type == XB_T_INT && s[sp].type == XB_T_INT && int_binary(b, &s[sp - 1], &s[sp], &s[sp - 1])) {
        --sp;
        break;
      }
      xb_set_nil(r);
      binary[b](ctx, r, &s[sp - 1], &s[sp]);
      s[--sp] = *r;
      if (FAILED()) goto out;
      break;
    }
    case MO_STEP:
      xb_set_nil(r);
      if (word(&pc)) xb_op_inc(ctx, r, &s[sp]);
      else xb_op_dec(ctx, r, &s[sp]);
      s[sp] = *r;
      if (FAILED()) goto out;
      break;
    case MO_JUMP: pc = ops + word(&pc); break;
    case MO_OPERATOR_JUMP: {
      const char *message = xb_str_data(xb_array_items(fa)[word(&pc)].v.s);
      uint32_t to = word(&pc);
      if (xb_class_has_operator(&s[sp], message)) pc = ops + to;
      break;
    }
    case MO_JUMP_FALSE:
    case MO_JUMP_TRUE: {
      uint32_t to = word(&pc);
      if (s[sp].type != XB_T_LOGICAL) {
        xb_cond_error(ctx, &s[sp]);
        goto out;
      }
      if ((s[sp--].v.l != 0) == (op == MO_JUMP_TRUE)) pc = ops + to;
      break;
    }
    case MO_POP: --sp; break;
    case MO_PICK: {
      uint32_t n = word(&pc);
      s[sp + 1] = s[sp - n];
      ++sp;
      break;
    }
    case MO_INSERT: {
      uint32_t n = word(&pc);
      xb_item top = s[sp];
      memmove(&s[sp - n + 1], &s[sp - n], n * sizeof(xb_item));
      s[sp - n] = top;
      break;
    }
    case MO_ARRAY:
    case MO_HASH: {
      uint32_t n = word(&pc);
      size_t base = sp + 1 - (op == MO_HASH ? 2 * (size_t)n : n);
      xb_set_nil(r);
      if (op == MO_ARRAY) xb_array_new(ctx, r, n, &s[base]);
      else xb_hash_new(ctx, r, n, &s[base]);
      s[base] = *r;
      sp = base;
      if (FAILED()) goto out;
      break;
    }
    case MO_INDEX:
    case MO_REF_INDEX:
      xb_set_nil(r);
      if (op == MO_INDEX) xb_op_index(ctx, r, &s[sp - 1], &s[sp]);
      else xb_ref_elem(ctx, r, &s[sp - 1], &s[sp]);
      s[--sp] = *r;
      if (FAILED()) goto out;
      break;
    case MO_INDEX_SET:
      xb_op_index_set(ctx, &s[sp - 2], &s[sp - 1], &s[sp]);
      sp -= 3;
      if (FAILED()) goto out;
      break;
    case MO_CALL: {
      const xb_symbol_entry *e;
      memcpy(&e, pc, sizeof e);
      pc += sizeof e;
      uint32_t argn = word(&pc);
      size_t base = sp + 1 - argn;
      /* a runtime function receives references only where it takes them */
      if (!xb_args_rest(ctx, &s[base], &s[base], argn, 0, xb_symbol_refs(e))) goto out;
      xb_set_nil(r);
      e->ref.fn(ctx, r, argn, &s[base]);
      s[base] = *r;
      sp = base;
      if (FAILED()) goto out;
      break;
    }
    case MO_NO_FUNC: {
      const char *name = xb_str_data(xb_array_items(fa)[word(&pc)].v.s);
      size_t base = sp + 1 - word(&pc);
      xb_set_nil(r);
      if (!xb_error(ctx, r, EG_NOFUNC, 1001, name, XB_ERR_SUBSTITUTE, 0, NULL)) goto out;
      s[base] = *r;
      sp = base;
      break;
    }
    case MO_SEND: {
      const char *message = xb_str_data(xb_array_items(fa)[word(&pc)].v.s);
      size_t base = sp + 1 - word(&pc);
      xb_set_nil(r);
      xb_op_send(ctx, r, message, (uint32_t)(sp + 1 - base), &s[base]);
      s[base] = *r;
      sp = base;
      if (FAILED()) goto out;
      break;
    }
    case MO_BLOCK: { /* its function in cell 0, then the cells of the variables it captures */
      const xb_item *child = &xb_array_items(fa)[word(&pc)];
      uint32_t ncap = word(&pc);
      xb_block_new(ctx, r, block_fn, NULL, 0, 1 + ncap);
      ++sp; /* the block, rooted, while its cells are made (read again after each: a collection may move it) */
      xb_cell *c = xb_gc_alloc(XB_GC_CELL, sizeof(xb_cell));
      c->value = *child;
      xb_block *b = s[sp].v.p;
      b->cells[0] = c;
      xb_gc_write(b);
      for (uint32_t k = 0; k < ncap; ++k) {
        uint32_t from = word(&pc);
        c = from & XB_MACRO_FROM_CAPTURE ? self->cells[1 + (from & ~XB_MACRO_FROM_CAPTURE)]
                                         : xb_cell_of(ctx, &s[1 + from], 0); /* the parameter's slot holds the cell */
        b = s[sp].v.p;
        b->cells[1 + k] = c;
        xb_gc_write(b);
      }
      break;
    }
    case MO_MACRO:
      if (word(&pc)) {
        xb_macro_set(ctx, &s[sp - 1], &s[sp]);
        sp -= 2;
      } else {
        xb_set_nil(r);
        xb_macro_get(ctx, r, &s[sp]);
        s[sp] = *r;
      }
      if (FAILED()) goto out;
      break;
    case MO_AREA: {
      uint32_t skip = word(&pc), before;
      if (!xb_area_enter(ctx, &s[sp], &before)) {
        if (FAILED()) goto out;
        xb_set_nil(&s[sp]);
        pc = ops + skip;
        break;
      }
      if (areas++ == 0) areaBefore = before;
      xb_set_int(&s[sp], before);
      break;
    }
    case MO_AREA_END:
      ctx->env->areaCurrent = (uint32_t)xb_num_to_i64(&s[sp - 1]);
      --areas;
      s[sp - 1] = s[sp];
      --sp;
      break;
    case MO_RETURN:
      *ret = s[sp];
      goto out;
    }
  }
#undef FAILED
out:
  if (areas) ctx->env->areaCurrent = areaBefore; /* an error or a BREAK left alias->( expr ) */
  if (self) xb_mv_release(ctx, mark);
  xb_frame_pop(ctx, frame);
  if (frame != &local.frame) free(frame);
}

static void block_fn(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv, xb_block *self) {
  run(ctx, ret, &self->cells[0]->value, argc, argv, self);
}

int xb_macro_block_tree(const xb_block *b, const unsigned char **bytes, size_t *size) {
  if (b->fn != block_fn || b->ncells < 1 || b->cells[0]->value.type != XB_T_ARRAY) return 0;
  const xb_array *fa = b->cells[0]->value.v.p;
  const xb_item *tree = fa->len > XB_MACRO_TREE_ITEM ? &xb_array_items(fa)[XB_MACRO_TREE_ITEM] : NULL;
  if (!tree || tree->type != XB_T_STRING) return 0;
  *bytes = (const unsigned char *)xb_str_data(tree->v.s);
  *size = tree->v.s->len;
  return 1;
}

/* A text that keeps inserting itself (c := "&c") stops being expanded after
 * this many insertions in a row with nothing written out, or when the text
 * grows past about this size; what is left is copied as written. */
#define MAX_IDLE_INSERTIONS 4096
#define MAX_TEXT_BYTES ((size_t)1 << 24)

static int name_start(char c) { return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_'; }
static int name_char(char c) { return name_start(c) || (c >= '0' && c <= '9'); }

/* Puts `n` bytes in front of what is left to scan, kept reversed. */
static void put_reversed(xb_buffer *rest, const char *p, size_t n) {
  for (size_t i = n; i-- > 0;) xb_buffer_put(rest, &p[i], 1);
}

/* Clipper's text substitution: each `&name` or `&name.` in `s` whose name is a
 * memory variable holding a string becomes that string, and scanning goes on
 * at the start of what was inserted, so a name may run on past its end;
 * anything else stays as written. Returns `s` itself when nothing changes.
 * What is left to scan is kept reversed (its last byte is the next one), so
 * an insertion is an append. */
static xb_str *substitute(xb_ctx *ctx, xb_str *s) {
  if (!memchr(xb_str_data(s), '&', s->len)) return s;
  xb_buffer out = {0}, rest = {0}, name = {0};
  put_reversed(&rest, xb_str_data(s), s->len);
  unsigned idle = 0;
  int changed = 0;
  while (rest.len > 0) {
    const char *next = rest.p + rest.len; /* next[-1] is the next byte, next[-2] the one after it */
    if (next[-1] != '&' || rest.len < 2 || !name_start(next[-2])) {
      xb_buffer_put(&out, &next[-1], 1);
      --rest.len;
      idle = 0;
      continue;
    }
    size_t k = 1; /* the name's length */
    while (k + 1 < rest.len && name_char(next[-2 - (ptrdiff_t)k])) ++k;
    name.len = 0;
    for (size_t i = 0; i < k; ++i) xb_buffer_put(&name, &next[-2 - (ptrdiff_t)i], 1);
    xb_item value; /* its bytes are copied before anything allocates */
    const xb_item *v = NULL;
    if (idle < MAX_IDLE_INSERTIONS && (k > 1 || name.p[0] != '_') && xb_memvar_peek(ctx, name.p, k, &value))
      v = &value; /* `&_` names nothing */
    if (v && (v->type != XB_T_STRING || out.len + rest.len + v->v.s->len > MAX_TEXT_BYTES)) v = NULL;
    if (!v) { /* `&name` as written */
      xb_buffer_put(&out, &next[-1], 1);
      xb_buffer_put(&out, name.p, k);
      rest.len -= 1 + k;
      continue;
    }
    rest.len -= 1 + k;
    if (rest.len > 0 && rest.p[rest.len - 1] == '.') --rest.len; /* the dot ends the name */
    put_reversed(&rest, xb_str_data(v->v.s), v->v.s->len);
    ++idle;
    changed = 1;
  }
  xb_str *result = changed ? xb_str_new(out.p ? out.p : "", out.len) : s;
  xb_buffer_free(&out);
  xb_buffer_free(&rest);
  xb_buffer_free(&name);
  return result;
}

void xb_macro_text(xb_ctx *ctx, xb_item *r, const xb_item *text) {
  *r = *text;
  if (text->type == XB_T_STRING) xb_set_str(r, substitute(ctx, text->v.s));
}

/* The text of `&x`, or error 1065 on a value that is not a string (`result`,
 * when not NULL, takes what the error block returns). */
static const xb_str *text_of(xb_ctx *ctx, xb_item *result, const xb_item *text) {
  if (text->type == XB_T_STRING) return text->v.s;
  xb_item ignored;
  xb_set_nil(&ignored);
  xb_gc_root_push(ctx, &ignored);
  xb_error(ctx, result ? result : &ignored, EG_ARG, 1065, "&", XB_ERR_SUBSTITUTE, 1, text);
  xb_gc_root_pop(ctx, 1);
  return NULL;
}

static void syntax_error(xb_ctx *ctx, xb_item *result, const xb_item *text) {
  xb_item ignored;
  xb_set_nil(&ignored);
  xb_gc_root_push(ctx, &ignored);
  xb_error(ctx, result ? result : &ignored, EG_SYNTAX, 1449, "&", XB_ERR_SUBSTITUTE, 1, text);
  xb_gc_root_pop(ctx, 1);
}

/* Compiles the text of `&x` (the error when it is not an expression of that
 * goal): 1 with the function in `*code`, rooted by the caller. What a text
 * compiles to depends on the text alone (functions are found in the symbol
 * table, complete before the program runs; names keep their numbers), so the
 * function is kept for the next time, in the context's cache. */
static int compile(xb_ctx *ctx, xb_item *code, xb_item *result, const xb_item *text, mgoal goal) {
  if (!text_of(ctx, result, text)) return 0;
  xb_item substituted; /* first, as in Clipper */
  xb_macro_text(ctx, &substituted, text);
  xb_gc_root_push(ctx, &substituted);
  xb_str *s = substituted.v.s;
  uint32_t set = (xb_str_hash(s) + (uint32_t)goal) % (XB_MACRO_CACHE / 2);
  int ok = 1;
  for (uint32_t way = 0; way < 2; ++way) {
    uint32_t slot = 2 * set + way;
    const xb_item *key = &ctx->macro_cache[2 * slot];
    if (key->type == XB_T_STRING && ctx->macro_cache_goal[slot] == goal &&
        (key->v.s == s || (key->v.s->len == s->len && memcmp(xb_str_data(key->v.s), xb_str_data(s), s->len) == 0))) {
      *code = key[1];
      ctx->macro_cache_next[set] = (uint8_t)(way ^ 1); /* the other one is the older */
      xb_gc_root_pop(ctx, 1);
      return 1;
    }
  }
  if (xb_macro_compile(ctx, code, xb_str_data(s), s->len, goal) & XB_MACRO_SYNTAX) {
    syntax_error(ctx, result, text);
    ok = 0;
  } else { /* into the set's entry used longer ago, which the newer becomes */
    uint32_t slot = 2 * set + ctx->macro_cache_next[set];
    ctx->macro_cache[2 * slot] = substituted;
    ctx->macro_cache[2 * slot + 1] = *code;
    ctx->macro_cache_goal[slot] = (uint8_t)goal;
    ctx->macro_cache_next[set] ^= 1;
  }
  xb_gc_root_pop(ctx, 1);
  return ok;
}

void xb_macro_get(xb_ctx *ctx, xb_item *r, const xb_item *text) {
  xb_item code;
  xb_set_nil(&code);
  xb_gc_root_push(ctx, &code);
  if (compile(ctx, &code, r, text, MG_VALUE)) run(ctx, r, &code, 0, NULL, NULL);
  xb_gc_root_pop(ctx, 1);
}

void xb_macro_ref(xb_ctx *ctx, xb_item *r, const xb_item *text) {
  xb_item code;
  xb_set_nil(&code);
  xb_gc_root_push(ctx, &code);
  if (compile(ctx, &code, r, text, MG_REF)) run(ctx, r, &code, 0, NULL, NULL);
  xb_gc_root_pop(ctx, 1);
}

void xb_macro_set(xb_ctx *ctx, const xb_item *text, const xb_item *value) {
  xb_item frame[3]; /* the function, the value as its argument, its result */
  for (int k = 0; k < 3; ++k) {
    xb_set_nil(&frame[k]);
    xb_gc_root_push(ctx, &frame[k]);
  }
  frame[1] = *value;
  if (compile(ctx, &frame[0], NULL, text, MG_ASSIGN)) run(ctx, &frame[2], &frame[0], 1, &frame[1], NULL);
  xb_gc_root_pop(ctx, 3);
}

/* The name `&x` gives (blanks around it dropped), or the error when the text
 * is not a name. */
static int name_of(xb_ctx *ctx, xb_item *result, const xb_item *text, const char **name, size_t *len) {
  const xb_str *s = text_of(ctx, result, text);
  if (!s) return 0;
  const char *p = xb_str_data(s), *end = xb_str_data(s) + s->len;
  while (p < end && (*p == ' ' || *p == '\t')) ++p;
  while (end > p && (end[-1] == ' ' || end[-1] == '\t')) --end;
  int ok = p < end && (xb_ascii_upper(*p) >= 'A' && xb_ascii_upper(*p) <= 'Z' ? 1 : *p == '_');
  for (const char *q = p; ok && q < end; ++q) {
    char c = xb_ascii_upper(*q);
    ok = (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_';
  }
  if (!ok) {
    syntax_error(ctx, result, text);
    return 0;
  }
  *name = p;
  *len = (size_t)(end - p);
  return 1;
}

void xb_macro_call(xb_ctx *ctx, xb_item *r, const xb_item *text, uint32_t argc, xb_item *argv) {
  const char *name;
  size_t len;
  if (!name_of(ctx, r, text, &name, &len)) return;
  const xb_symbol_entry *e = xb_symbol_find(name, len);
  if (!e) {
    char buf[64];
    char *upper = xb_name_upper("", name, len, buf, sizeof buf);
    xb_error(ctx, r, EG_NOFUNC, 1001, upper, XB_ERR_SUBSTITUTE, 0, NULL);
    xb_name_upper_free(upper, buf);
    return;
  }
  if (!xb_args_rest(ctx, argv, argv, argc, 0, xb_symbol_refs(e))) return;
  e->ref.fn(ctx, r, argc, argv);
}

void xb_macro_send(xb_ctx *ctx, xb_item *r, xb_class_def *from, uint32_t super, uint32_t assign, uint32_t argc,
                   xb_item *argv) {
  const char *name;
  size_t len;
  if (!name_of(ctx, r, &argv[0], &name, &len)) return;
  char buf[64];
  char *message = xb_name_upper(assign ? "_" : "", name, len, buf, sizeof buf);
  xb_op_send_from(ctx, r, message, from, super, NULL, argc - 1, argv + 1);
  xb_name_upper_free(message, buf);
}

void xb_macro_private(xb_ctx *ctx, const xb_item *text, uint32_t mark) {
  const char *name;
  size_t len;
  if (!name_of(ctx, NULL, text, &name, &len)) return;
  uint32_t slot;
  xb_memvar m = memvar_of(xb_memvar_use(ctx, name, len, 1, &slot));
  xb_mv_private(ctx, &m, mark);
  xb_memvar_done(ctx, m.id, slot);
}

void xb_macro_public(xb_ctx *ctx, const xb_item *text) {
  const char *name;
  size_t len;
  if (!name_of(ctx, NULL, text, &name, &len)) return;
  uint32_t slot;
  xb_memvar m = memvar_of(xb_memvar_use(ctx, name, len, 1, &slot));
  xb_mv_public(ctx, &m);
  xb_memvar_done(ctx, m.id, slot);
}

/* Type( cExpr ): the type of the expression's value, as ValType() gives it,
 * without running the error block: "UE" when it is not an expression or its
 * evaluation fails, "U" when it names a variable that is not visible (also
 * when the evaluation finds it: a variable, field or alias that does not
 * exist) or a function the program does not have, "UI" when it calls a function that is
 * not one of Clipper's predefined ones (it is not evaluated), "B" for a
 * codeblock (not evaluated). */
void xbf_TYPE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  if (argc < 1 || argv[0].type != XB_T_STRING) {
    xb_fn_arg_error(ctx, ret, 1121, "TYPE", argc, argv);
    return;
  }
  xb_item work[3]; /* the text substituted, the function, its value */
  for (int k = 0; k < 3; ++k) {
    xb_set_nil(&work[k]);
    xb_gc_root_push(ctx, &work[k]);
  }
  xb_macro_text(ctx, &work[0], &argv[0]);
  const char *type;
  char letter[2] = {0, 0};
  uint32_t flags = xb_macro_compile(ctx, &work[1], xb_str_data(work[0].v.s), work[0].v.s->len, MG_VALUE);
  if (flags & XB_MACRO_SYNTAX) {
    type = "UE";
  } else if (flags & XB_MACRO_BLOCK) {
    type = "B";
  } else if (flags & XB_MACRO_NO_FUNC) {
    type = "U";
  } else if (flags & XB_MACRO_UDF) {
    type = "UI";
  } else if (flags & XB_MACRO_NO_VAR) {
    type = "U";
  } else {
    int32_t trapped = ctx->error_trapped;
    ctx->error_trapped = 0;
    ++ctx->error_trap;
    run(ctx, &work[2], &work[1], 0, NULL, NULL);
    --ctx->error_trap;
    if (ctx->error_trapped) {
      xb_pending_clear(ctx, XB_PENDING_TRAP);
      type = ctx->error_trapped == EG_NOVAR || ctx->error_trapped == EG_NOALIAS ? "U" : "UE";
    } else {
      letter[0] = xb_type_letter(&work[2]);
      type = letter;
    }
    ctx->error_trapped = trapped;
  }
  xb_gc_root_pop(ctx, 3);
  xb_set_str(ret, xb_str_new(type, strlen(type)));
}

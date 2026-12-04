/* Operators on dynamic values. Compiled code does the number cases of +, -, *,
 * /, %, the comparisons and xb_for_test inline (compiler/src/codegen/
 * FastPaths.cpp) and calls these for every other case; both must give the same
 * results. The compiler's type inference (compiler/src/xir/Types.cpp,
 * binaryResult) mirrors the types these operators produce: a change here that
 * lets an operator produce a new type must change it too. */
#include "xbrt_int.h"

#include "core/shared.h"

#include <math.h>
#include <string.h>

static uint16_t num_dec(const xb_item *a) { return a->type == XB_T_DOUBLE ? a->dec : 0; }
static uint16_t max16(uint16_t a, uint16_t b) { return a > b ? a : b; }

/* The argument error of a binary operator; its handler may substitute the
 * result. */
static void arg_error2(xb_ctx *ctx, xb_item *r, int32_t code, const char *op, const xb_item *a, const xb_item *b) {
  xb_item args[2] = {*a, *b};
  xb_arg_error(ctx, r, code, op, 2, args);
}

static void zero_divisor(xb_ctx *ctx, xb_item *r, int32_t code, const char *op, const xb_item *a, const xb_item *b) {
  xb_item args[2] = {*a, *b};
  xb_error(ctx, r, EG_ZERODIV, code, op, XB_ERR_SUBSTITUTE, 2, args);
}

/* Whether + - * / % take `a` and `b` as unsigned integers (docs/runtime.md, Unsigned integers): an unsigned one with an
 * unsigned one or an integer, in either order (with a double they are doubles). An integer is then its bits (v.u), as C
 * converts it: -1 is 2^64 - 1, and the operation wraps mod 2^64. */
static int unsigned_pair(const xb_item *a, const xb_item *b) {
  return (a->type == XB_T_UINT && (b->type == XB_T_UINT || b->type == XB_T_INT)) ||
         (b->type == XB_T_UINT && a->type == XB_T_INT);
}

/* a + b; `grows`: the result goes back where `a` came from (xb_op_add_grow), so a string result is made to grow. */
static void add(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b, int grows) {
  if (a->type == XB_T_OBJECT && xb_class_operator(ctx, r, XB_OPERATOR_ADD, a, b, NULL)) return;
  if (a->type == XB_T_INT && b->type == XB_T_INT) {
    int64_t v;
    if (!xb_add_overflow(a->v.i, b->v.i, &v)) { xb_set_int(r, v); return; }
    xb_set_double(r, (double)a->v.i + (double)b->v.i, 0);
  } else if (unsigned_pair(a, b)) {
    xb_set_uint(r, a->v.u + b->v.u);
  } else if (xb_is_number(a) && xb_is_number(b)) {
    xb_set_double(r, xb_num_value(a) + xb_num_value(b), max16(num_dec(a), num_dec(b)));
  } else if (a->type == XB_T_STRING && b->type == XB_T_STRING) {
    xb_set_str(r, grows ? xb_str_add(ctx, a->v.s, b->v.s) : xb_str_concat(a->v.s, b->v.s));
  } else if (a->type == XB_T_DATE && xb_is_number(b)) { /* the number is truncated to whole days */
    xb_set_date(r, xb_add_days(a->v.i, xb_num_to_i64(b)));
  } else if (xb_is_number(a) && b->type == XB_T_DATE) {
    xb_set_date(r, xb_add_days(b->v.i, xb_num_to_i64(a)));
  } else if (a->type == XB_T_DATE && b->type == XB_T_DATE) { /* Clipper adds the day numbers */
    xb_set_date(r, xb_add_days(a->v.i, b->v.i));
  } else {
    arg_error2(ctx, r, 1081, "+", a, b);
  }
}

void xb_op_add(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b) { add(ctx, r, a, b, 0); }

void xb_op_add_grow(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b) { add(ctx, r, a, b, 1); }

/* The mark's whole header word, as compiled code tests it. */
static int join_pending(const xb_item *it) {
  return it->type == XB_T_NIL && it->width == XB_JOIN_PENDING && it->dec == 0;
}

/* The first `n` pieces, strings, as one new string. The allocation may move them: their items are read after it
 * (their homes: frame slots and variables, which the collector updates, or constants). */
static xb_str *join_strings(uint32_t n, const xb_item *const *pieces) {
  uint64_t len = 0;
  for (uint32_t k = 0; k < n; ++k) len += pieces[k]->v.s->len;
  if (len <= 1) {
    for (uint32_t k = 0; k < n; ++k)
      if (pieces[k]->v.s->len) return xb_str_new(xb_str_data(pieces[k]->v.s), 1);
    return xb_str_new("", 0);
  }
  xb_str *s = xb_str_alloc(len); /* past the longest string: out of memory, as a `+` of two of them */
  char *to = xb_str_buffer(s);
  for (uint32_t k = 0; k < n; ++k) {
    const xb_str *p = pieces[k]->v.s;
    xb_copy(to, xb_str_data(p), p->len);
    to += p->len;
  }
  return s;
}

void xb_op_join(xb_ctx *ctx, xb_item *r, const xb_item *prev, uint32_t n, const xb_item *const *pieces,
                uint32_t last) {
  const xb_item *x = pieces[n - 1];
  int pending = prev ? join_pending(prev) : pieces[0]->type == XB_T_STRING;
  if (pending && x->type == XB_T_STRING) {
    if (last) xb_set_str(r, join_strings(n, pieces));
    else xb_put(r, xb_header_word(XB_T_NIL, XB_JOIN_PENDING, 0), 0);
    return;
  }
  if (!pending || n == 2) { /* the sum so far is a value (an operand, or what a `+` gave) */
    xb_op_add(ctx, r, pending || !prev ? pieces[0] : prev, x);
    return;
  }
  xb_item sum;
  xb_set_str(&sum, join_strings(n - 1, pieces));
  xb_gc_root_push(ctx, &sum);
  xb_op_add(ctx, r, &sum, x);
  xb_gc_root_pop(ctx, 1);
}

void xb_op_append(xb_ctx *ctx, xb_item *var, const xb_item *b) {
  if (var->type != XB_T_STRING || b->type != XB_T_STRING) {
    if (var->type == XB_T_STRING) xb_str_share(var->v.s); /* the error's arguments see it */
    xb_item sum; /* the variable changes only if the + gives a value: an error that unwinds leaves it */
    xb_set_nil(&sum);
    xb_gc_root_push(ctx, &sum);
    xb_op_add(ctx, &sum, var, b);
    if (!(xb_pending_get(ctx) && xb_pending(ctx))) *var = sum;
    xb_gc_root_pop(ctx, 1);
    return;
  }
  xb_str *s = var->v.s;
  const xb_str *t = b->v.s;
  if ((s->flags & XB_STR_APPEND) && t->len <= s->hash - s->len) { /* also done in place by compiled code */
    memcpy(xb_str_buffer(s) + s->len, xb_str_data(t), t->len);
    s->len += t->len;
    xb_str_buffer(s)[s->len] = '\0';
    return;
  }
  uint64_t len = (uint64_t)s->len + t->len;
  if (len <= 1) { /* a shared string */
    xb_set_str(var, xb_str_concat(s, t));
    return;
  }
  xb_str *r = xb_str_growing(len, len < 16 ? 32 : 2 * len); /* doubling: appends cost O(1) amortized */
  memcpy(xb_str_buffer(r), xb_str_data(s), s->len);
  memcpy(xb_str_buffer(r) + s->len, xb_str_data(t), t->len);
  xb_set_str(var, r);
}

void xb_op_sub(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b) {
  if (a->type == XB_T_OBJECT && xb_class_operator(ctx, r, XB_OPERATOR_SUB, a, b, NULL)) return;
  if (a->type == XB_T_INT && b->type == XB_T_INT) {
    int64_t v;
    if (!xb_sub_overflow(a->v.i, b->v.i, &v)) { xb_set_int(r, v); return; }
    xb_set_double(r, (double)a->v.i - (double)b->v.i, 0);
  } else if (unsigned_pair(a, b)) {
    xb_set_uint(r, a->v.u - b->v.u);
  } else if (xb_is_number(a) && xb_is_number(b)) {
    xb_set_double(r, xb_num_value(a) - xb_num_value(b), max16(num_dec(a), num_dec(b)));
  } else if (a->type == XB_T_STRING && b->type == XB_T_STRING) {
    const xb_str *sa = a->v.s, *sb = b->v.s;
    xb_str *s = xb_str_alloc(sa->len + sb->len);
    xb_str_minus(xb_str_buffer(s), xb_str_data(sa), sa->len, xb_str_data(sb), sb->len);
    xb_set_str(r, s);
  } else if (a->type == XB_T_DATE && b->type == XB_T_DATE) {
    int64_t v;
    if (xb_sub_overflow(a->v.i, b->v.i, &v)) xb_set_double(r, (double)a->v.i - (double)b->v.i, 0);
    else xb_set_int(r, v);
  } else if (a->type == XB_T_DATE && xb_is_number(b)) {
    xb_set_date(r, xb_add_days(a->v.i, (int64_t)(0 - (uint64_t)xb_num_to_i64(b))));
  } else {
    arg_error2(ctx, r, 1082, "-", a, b);
  }
}

/* ++ and --: + and - with 1 where they apply, else their own error. */
static void step_by_one(xb_ctx *ctx, xb_item *r, const xb_item *a, int up) {
  const char *op = up ? XB_OPERATOR_INC : XB_OPERATOR_DEC;
  if (a->type == XB_T_OBJECT && xb_class_operator(ctx, r, op, a, NULL, NULL)) return;
  if (!xb_is_number(a) && a->type != XB_T_DATE) {
    xb_item args[1] = {*a};
    xb_arg_error(ctx, r, up ? 1086 : 1087, up ? "++" : "--", 1, args);
    return;
  }
  xb_item one;
  xb_set_int(&one, 1);
  if (up) xb_op_add(ctx, r, a, &one);
  else xb_op_sub(ctx, r, a, &one);
}

void xb_op_inc(xb_ctx *ctx, xb_item *r, const xb_item *a) { step_by_one(ctx, r, a, 1); }
void xb_op_dec(xb_ctx *ctx, xb_item *r, const xb_item *a) { step_by_one(ctx, r, a, 0); }

void xb_op_mul(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b) {
  if (a->type == XB_T_OBJECT && xb_class_operator(ctx, r, XB_OPERATOR_MUL, a, b, NULL)) return;
  if (a->type == XB_T_INT && b->type == XB_T_INT) {
    int64_t v;
    if (!xb_mul_overflow(a->v.i, b->v.i, &v)) { xb_set_int(r, v); return; }
    xb_set_double(r, (double)a->v.i * (double)b->v.i, xb_decimals(ctx)); /* unlike + and - */
  } else if (unsigned_pair(a, b)) {
    xb_set_uint(r, a->v.u * b->v.u);
  } else if (xb_is_number(a) && xb_is_number(b)) {
    xb_set_double(r, xb_num_value(a) * xb_num_value(b), (uint16_t)(num_dec(a) + num_dec(b)));
  } else {
    arg_error2(ctx, r, 1083, "*", a, b);
  }
}

/* `/` produces a double with SET DECIMALS decimals (an integer for exact division only comes from compile-time
 * folding), and `%` too but of two integers: their remainder as C# gives it, an integer (the dividend's sign; 0 for a
 * divisor of -1, the least integer's too, which C# raises an error for), where Clipper shows a double (1.00). Of
 * unsigned integers they are C's: the quotient truncated, the remainder. */
void xb_op_div(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b) {
  if (a->type == XB_T_OBJECT && xb_class_operator(ctx, r, XB_OPERATOR_DIV, a, b, NULL)) return;
  if (!xb_is_number(a) || !xb_is_number(b)) { arg_error2(ctx, r, 1084, "/", a, b); return; }
  if (xb_num_value(b) == 0.0) { zero_divisor(ctx, r, 1340, "/", a, b); return; }
  if (unsigned_pair(a, b)) {
    xb_set_uint(r, a->v.u / b->v.u);
    return;
  }
  xb_set_double(r, xb_num_value(a) / xb_num_value(b), xb_decimals(ctx));
}

void xb_op_mod(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b) {
  if (a->type == XB_T_OBJECT && xb_class_operator(ctx, r, XB_OPERATOR_MOD, a, b, NULL)) return;
  if (!xb_is_number(a) || !xb_is_number(b)) { arg_error2(ctx, r, 1085, "%", a, b); return; }
  if (xb_num_value(b) == 0.0) { zero_divisor(ctx, r, 1341, "%", a, b); return; }
  if (unsigned_pair(a, b)) {
    xb_set_uint(r, a->v.u % b->v.u);
    return;
  }
  if (a->type == XB_T_INT && b->type == XB_T_INT) {
    xb_set_int(r, b->v.i == -1 ? 0 : a->v.i % b->v.i);
    return;
  }
  xb_set_double(r, fmod(xb_num_value(a), xb_num_value(b)), xb_decimals(ctx));
}

void xb_num_default_dec(xb_ctx *ctx, xb_item *r, double value) {
  xb_set_double(r, value, xb_decimals(ctx));
}

void xb_op_pow(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b) {
  if (a->type == XB_T_OBJECT && xb_class_operator(ctx, r, XB_OPERATOR_POW, a, b, NULL)) return;
  if (!xb_is_number(a) || !xb_is_number(b)) { arg_error2(ctx, r, 1088, "^", a, b); return; }
  xb_set_double(r, xb_math_pow(xb_num_value(a), xb_num_value(b)), xb_decimals(ctx));
}

void xb_op_neg(xb_ctx *ctx, xb_item *r, const xb_item *a) {
  if (a->type == XB_T_OBJECT && xb_class_operator(ctx, r, XB_OPERATOR_NEG, a, NULL, NULL)) return;
  if (a->type == XB_T_INT && a->v.i != INT64_MIN) {
    xb_set_int(r, -a->v.i);
  } else if (a->type == XB_T_UINT) {
    xb_set_uint(r, 0 - a->v.u); /* mod 2^64, as C */
  } else if (xb_is_number(a)) {
    xb_set_double(r, -xb_num_value(a), num_dec(a));
  } else {
    xb_arg_error(ctx, r, 1080, "-", 1, a);
  }
}

void xb_op_not(xb_ctx *ctx, xb_item *r, const xb_item *a) {
  if (a->type == XB_T_OBJECT && xb_class_operator(ctx, r, XB_OPERATOR_NOT, a, NULL, NULL)) return;
  if (a->type == XB_T_LOGICAL) xb_set_logical(r, !a->v.l);
  else xb_arg_error(ctx, r, 1077, ".NOT.", 1, a);
}

/* The bit operators (xb_bit_apply and xb_bit_function in xbrt.h): numbers
 * are taken as integers, truncated and saturated to 64 bits (NaN is 0), as
 * the bit functions take them, an unsigned one as its bits; anything else is the argument error of the
 * operator, with the code of its operation. `b` is NULL for ~. With an unsigned operand the result is unsigned and >>
 * a logical shift (xb_bit_apply_items). */
static void bit_op(xb_ctx *ctx, xb_item *r, xb_bit_op op, const xb_item *a, const xb_item *b) {
  const xb_bit_function *f = xb_bit_function_of(op);
  if (a->type == XB_T_OBJECT && xb_class_operator(ctx, r, f->symbol, a, b, NULL)) return; /* its message */
  if (!xb_is_number(a) || (b && !xb_is_number(b))) {
    if (b) arg_error2(ctx, r, f->code, f->symbol, a, b);
    else xb_arg_error(ctx, r, f->code, f->symbol, 1, a);
    return;
  }
  xb_bit_apply_items(r, op, a, b);
}

void xb_op_bitand(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b) { bit_op(ctx, r, XB_BIT_AND, a, b); }
void xb_op_bitor(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b) { bit_op(ctx, r, XB_BIT_OR, a, b); }
void xb_op_bitxor(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b) { bit_op(ctx, r, XB_BIT_XOR, a, b); }
void xb_op_shl(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b) { bit_op(ctx, r, XB_BIT_SHL, a, b); }
void xb_op_shr(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b) { bit_op(ctx, r, XB_BIT_SAR, a, b); }
void xb_op_bitnot(xb_ctx *ctx, xb_item *r, const xb_item *a) { bit_op(ctx, r, XB_BIT_NOT, a, NULL); }

/* String comparison. Non-exact (SET EXACT OFF, operator =): when the right
 * operand is shorter, only its length is compared ("abc" = "ab" is .T.). */
static int str_cmp(const xb_str *a, const xb_str *b, int exact) {
  size_t la = a->len, lb = b->len;
  if (la && lb && xb_str_data(a)[0] != xb_str_data(b)[0]) /* the first bytes differ: the order is theirs (no call) */
    return (unsigned char)xb_str_data(a)[0] < (unsigned char)xb_str_data(b)[0] ? -1 : 1;
  if (!exact && lb <= la) {
    int c = memcmp(xb_str_data(a), xb_str_data(b), lb);
    return c < 0 ? -1 : c > 0;
  }
  size_t n = la < lb ? la : lb;
  int c = memcmp(xb_str_data(a), xb_str_data(b), n);
  if (c) return c < 0 ? -1 : 1;
  if (la == lb) return 0;
  if (exact) { /* SET EXACT ON ignores trailing blanks */
    const xb_str *lng = la > lb ? a : b;
    size_t i = n;
    while (i < lng->len && xb_str_data(lng)[i] == ' ') ++i;
    if (i == lng->len) return 0;
  }
  return la < lb ? -1 : 1;
}

/* The order of an unsigned integer `u` and a number `b`, exactly (no double holds every unsigned value). */
static int unsigned_order(uint64_t u, const xb_item *b) {
  if (b->type == XB_T_UINT) return (u > b->v.u) - (u < b->v.u);
  if (b->type == XB_T_INT) return b->v.i < 0 ? 1 : (u > (uint64_t)b->v.i) - (u < (uint64_t)b->v.i);
  double d = b->v.d;
  if (d != d) return XB_ORDER_UNORDERED;
  if (d < 0) return 1;
  if (!xb_dbl_fits_u64(d)) return -1;
  double whole = trunc(d);
  uint64_t w = (uint64_t)whole;
  if (u != w) return u > w ? 1 : -1;
  return d > whole ? -1 : 0;
}

int xb_num_compare(const xb_item *a, const xb_item *b) {
  if (a->type == XB_T_INT && b->type == XB_T_INT) return (a->v.i > b->v.i) - (a->v.i < b->v.i);
  if (a->type == XB_T_UINT) return unsigned_order(a->v.u, b);
  if (b->type == XB_T_UINT) {
    int c = unsigned_order(b->v.u, a);
    return c == XB_ORDER_UNORDERED ? c : -c;
  }
  return xb_order_double(xb_num_value(a), xb_num_value(b));
}

int xb_compare(const xb_ctx *ctx, const xb_item *a, const xb_item *b) {
  if (xb_is_number(a) && xb_is_number(b)) return xb_num_compare(a, b);
  if (a->type == XB_T_STRING && b->type == XB_T_STRING)
    return str_cmp(a->v.s, b->v.s, ctx->env->settings->set_exact);
  if (a->type == XB_T_LOGICAL && b->type == XB_T_LOGICAL)
    return (a->v.l != 0) - (b->v.l != 0);
  if (a->type == XB_T_DATE && b->type == XB_T_DATE)
    return (a->v.i > b->v.i) - (a->v.i < b->v.i);
  if (a->type == XB_T_POINTER && b->type == XB_T_POINTER) /* by address, as C orders them */
    return ((uintptr_t)a->v.p > (uintptr_t)b->v.p) - ((uintptr_t)a->v.p < (uintptr_t)b->v.p);
  return 2;
}

/* =, == or != with a NIL operand (xb_fold_nil). */
static void nil_test(xb_item *r, xb_fold_cmp op, const xb_item *a, const xb_item *b) {
  int result = 0;
  xb_fold_nil(op, a->type == XB_T_NIL, b->type == XB_T_NIL, &result);
  xb_set_logical(r, result);
}

void xb_op_eq(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b) {
  if (a->type == XB_T_OBJECT && xb_class_operator(ctx, r, XB_OPERATOR_EQ, a, b, NULL)) return;
  if (a->type == XB_T_NIL || b->type == XB_T_NIL) { nil_test(r, XB_FOLD_EQ, a, b); return; }
  int c = xb_compare(ctx, a, b);
  if (c == 2) arg_error2(ctx, r, 1071, "=", a, b);
  else xb_set_logical(r, xb_order_is(c, 0, 1, 0));
}

void xb_op_ne(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b) {
  if (a->type == XB_T_OBJECT && xb_class_operator(ctx, r, XB_OPERATOR_NE, a, b, NULL)) return;
  if (a->type == XB_T_NIL || b->type == XB_T_NIL) { nil_test(r, XB_FOLD_NE, a, b); return; }
  int c = xb_compare(ctx, a, b);
  if (c == 2) arg_error2(ctx, r, 1072, "<>", a, b);
  else xb_set_logical(r, !xb_order_is(c, 0, 1, 0));
}

/* Two function references to one function, whichever reference designates it. */
static int same_function(const xb_item *a, const xb_item *b) {
  return ((const xb_funcref *)a->v.p)->fn == ((const xb_funcref *)b->v.p)->fn;
}

/* An array and an object are one kind for ==, as in Clipper, where objects are arrays: never the same one. */
static int array_like(const xb_item *it) { return it->type == XB_T_ARRAY || it->type == XB_T_OBJECT; }

void xb_op_exacteq(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b) {
  if (a->type == XB_T_OBJECT && xb_class_operator(ctx, r, XB_OPERATOR_EXACT_EQ, a, b, NULL)) return;
  int identity = a->type == XB_T_ARRAY || a->type == XB_T_BLOCK || a->type == XB_T_OBJECT || a->type == XB_T_HASH;
  if (identity && (a->type == b->type || (array_like(a) && array_like(b)))) {
    xb_set_logical(r, a->type == b->type && a->v.p == b->v.p);
    return;
  }
  if (a->type == XB_T_SYMBOL && b->type == XB_T_SYMBOL) {
    xb_set_logical(r, same_function(a, b));
    return;
  }
  if (a->type == XB_T_STRING && b->type == XB_T_STRING) {
    const xb_str *x = a->v.s, *y = b->v.s;
    xb_set_logical(r, x->len == y->len && memcmp(xb_str_data(x), xb_str_data(y), x->len) == 0);
    return;
  }
  if (a->type == XB_T_NIL || b->type == XB_T_NIL) { nil_test(r, XB_FOLD_EQ, a, b); return; }
  int c = xb_compare(ctx, a, b);
  if (c == 2) arg_error2(ctx, r, 1070, "==", a, b);
  else xb_set_logical(r, xb_order_is(c, 0, 1, 0));
}

/* `sym` is the operator's XB_OPERATOR_ message as well as its symbol. */
#define XB_REL_OP(name, code, sym, less, equal, greater)                          \
  void name(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b) {       \
    if (a->type == XB_T_OBJECT && xb_class_operator(ctx, r, sym, a, b, NULL))    \
      return;                                                                    \
    int c = xb_compare(ctx, a, b);                                               \
    if (c == 2) arg_error2(ctx, r, code, sym, a, b);                             \
    else xb_set_logical(r, xb_order_is(c, less, equal, greater));                \
  }

XB_REL_OP(xb_op_lt, 1073, XB_OPERATOR_LT, 1, 0, 0)
XB_REL_OP(xb_op_le, 1074, XB_OPERATOR_LE, 1, 1, 0)
XB_REL_OP(xb_op_gt, 1075, XB_OPERATOR_GT, 0, 0, 1)
XB_REL_OP(xb_op_ge, 1076, XB_OPERATOR_GE, 0, 1, 1)

/* Two values that are the same for `$` of a pair: of one type (numbers of either kind) and equal, strings byte for
 * byte, arrays, codeblocks, hashes and objects the same one, function references to the same function. */
static int same_value(const xb_ctx *ctx, const xb_item *x, const xb_item *y) {
  if (x->type == XB_T_STRING && y->type == XB_T_STRING) {
    const xb_str *p = x->v.s, *q = y->v.s;
    return p->len == q->len && memcmp(xb_str_data(p), xb_str_data(q), p->len) == 0;
  }
  if (xb_type_is_heap(x->type) || xb_type_is_heap(y->type)) return x->type == y->type && x->v.p == y->v.p;
  if (x->type == XB_T_NIL || y->type == XB_T_NIL) return x->type == y->type;
  if (x->type == XB_T_SYMBOL || y->type == XB_T_SYMBOL) return x->type == y->type && same_function(x, y);
  return xb_compare(ctx, x, y) == 0;
}

/* `$`: a substring of a string, a key of a hash, or a pair of a hash (a hash of one entry whose key the other has,
 * with the same value). */
void xb_op_in(xb_ctx *ctx, xb_item *r, const xb_item *a, const xb_item *b) {
  if (a->type == XB_T_OBJECT && xb_class_operator(ctx, r, XB_OPERATOR_IN, a, b, NULL)) return;
  if (b->type == XB_T_HASH && xb_hash_key_ok(a)) {
    xb_hash *h = b->v.p; /* a local one searched at once; a shared one under its sequence counter */
    xb_set_logical(r, xb_is_shared(h) ? xb_hash_get(h, a, NULL) : xb_hash_find(h, a) >= 0);
    return;
  }
  if (b->type == XB_T_HASH && a->type == XB_T_HASH && xb_hash_length(a->v.p) == 1) {
    xb_item pair[3]; /* the key, its value, the other hash's value: rooted while the other hash's lock is waited for */
    for (int k = 0; k < 3; ++k) {
      xb_set_nil(&pair[k]);
      xb_gc_root_push(ctx, &pair[k]);
    }
    int in = xb_hash_entry(a->v.p, 1, &pair[0], &pair[1]) && xb_hash_get(b->v.p, &pair[0], &pair[2]) &&
             same_value(ctx, &pair[2], &pair[1]);
    xb_gc_root_pop(ctx, 3);
    xb_set_logical(r, in);
    return;
  }
  if (a->type != XB_T_STRING || b->type != XB_T_STRING) { arg_error2(ctx, r, 1109, "$", a, b); return; }
  /* Clipper: "" $ "abc" is .F. */
  xb_set_logical(r, xb_bytes_find(xb_str_data(a->v.s), a->v.s->len, xb_str_data(b->v.s), b->v.s->len, 0) != 0);
}

int32_t xb_cond_error(xb_ctx *ctx, const xb_item *a) {
  xb_error(ctx, NULL, EG_ARG, 1066, "conditional", 0, 1, a);
  return 0;
}

/* The comparison a substituted result stands for: a logical, else the error
 * of a condition. */
static int32_t substituted_truth(xb_ctx *ctx, const xb_item *v) {
  if (v->type == XB_T_LOGICAL) return v->v.l != 0;
  return xb_cond_error(ctx, v);
}

int32_t xb_cond_not(xb_ctx *ctx, const xb_item *a) {
  xb_item r;
  xb_set_nil(&r);
  xb_gc_root_push(ctx, &r);
  int32_t answer = XB_COND_NOT_FAILED;
  if (a->type == XB_T_OBJECT && xb_class_operator(ctx, &r, XB_OPERATOR_NOT, a, NULL, NULL) &&
      !(xb_pending_get(ctx) & XB_PENDING_UNWIND)) {
    if (r.type == XB_T_LOGICAL) answer = r.v.l == 0;
    else xb_cond_error(ctx, &r);
  } else if (!(xb_pending_get(ctx) & XB_PENDING_UNWIND)) {
    xb_cond_error(ctx, a);
  }
  xb_gc_root_pop(ctx, 1);
  return answer;
}

/* FOR test: a non-negative step loops while counter <= limit, that is until
 * counter > limit (whose error is the '>' one), a negative step until counter
 * < limit (the '<' error); a substituted result is that comparison's. A
 * non-numeric step is the '<' error between the step and 0, whose substituted
 * result tells whether the step goes back. */
int32_t xb_for_test(xb_ctx *ctx, const xb_item *counter, const xb_item *limit, const xb_item *step) {
  int back;
  xb_item r;
  if (xb_is_number(step)) {
    back = xb_num_value(step) < 0;
  } else {
    xb_item zero;
    xb_set_int(&zero, 0);
    arg_error2(ctx, &r, 1073, "<", step, &zero);
    if (xb_pending_get(ctx) & XB_PENDING_UNWIND) return 0;
    back = substituted_truth(ctx, &r);
    if (xb_pending_get(ctx) & XB_PENDING_UNWIND) return 0;
  }
  int c = xb_compare(ctx, counter, limit);
  if (c != 2) return back ? xb_order_is(c, 0, 1, 1) : xb_order_is(c, 1, 1, 0); /* a NaN ends the loop */
  arg_error2(ctx, &r, back ? 1073 : 1075, back ? "<" : ">", counter, limit);
  if (xb_pending_get(ctx) & XB_PENDING_UNWIND) return 0;
  int32_t past = substituted_truth(ctx, &r);
  return !past && !(xb_pending_get(ctx) & XB_PENDING_UNWIND);
}

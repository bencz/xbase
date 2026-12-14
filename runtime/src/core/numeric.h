/* Number helpers shared by the operators and the number functions. */
#ifndef XB_NUMERIC_H
#define XB_NUMERIC_H

#include "xbrt.h"

#include <math.h>

/* Text of a number in a field of `width` integer columns and `dec` decimals
 * (`width + 1 + dec` characters when dec > 0), Clipper style. */
xb_str *xb_num_to_str(const xb_item *it, int width, int dec);
/* That text, its xb_num_text_len( width, dec ) bytes written to `out` (no NUL): nothing allocated. */
size_t xb_num_text_len(int width, int dec);
void xb_num_text(const xb_item *it, int width, int dec, char *out);
/* Str( n, nWidth, nDec ): the number in `width` characters in all, `dec` of them decimals (stars when it does not
 * fit, or when dec >= width), written to `out` (`width` bytes; no NUL), nothing allocated for a number of up to 60
 * digits; a database's numeric field holds this text. */
void xb_num_to_field_buf(const xb_item *it, int width, int dec, char *out);
/* v rounded to d decimals, half away from zero (a negative d rounds to tens, hundreds, ...): Round()'s rule. */
double xb_num_round(double v, int64_t d);
/* The CA-Tools functions of core/trig.c, correctly rounded: sine, cosine, tangent, cotangent (a NaN for an infinity;
 * cot( 0 ) an infinity), arc tangent and C's atan2, arc sine and arc cosine (a NaN outside [-1, 1]), the hyperbolic
 * functions, the base-10 logarithm (0 gives minus infinity, a negative number a NaN), and degrees to radians and
 * back. */
double xb_sin(double x);
double xb_cos(double x);
double xb_tan(double x);
double xb_cot(double x);
double xb_atan(double x);
double xb_atan2(double y, double x);
double xb_asin(double x);
double xb_acos(double x);
double xb_sinh(double x);
double xb_cosh(double x);
double xb_tanh(double x);
double xb_log10(double x);
double xb_dtor(double x);
double xb_rtod(double x);
/* n! of n truncated, correctly rounded, from 0 to 170; -1 for any other n and a NaN (as CA-Tools: no factorial). */
double xb_fact(double n);
/* x ^ y, correctly rounded (xbmath.h): what `^` computes of two doubles. */
double xb_pow(double x, double y);
/* The math entries of core/trig.c, of one argument and of two (xb_exp and xb_log are in xbrt.h). Where the runtime
 * holds them in two forms (XB_MATH_DISPATCH: x86 with GCC or Clang, runtime/CMakeLists.txt), each is name_plain,
 * compiled for the target's baseline, and name_fma, compiled with the fused multiply-add (the exact products of
 * double-double arithmetic in two instructions, not Dekker's seventeen: the same doubles), and name itself takes the
 * FMA form where the processor and the system run it (xb_math_fma). */
#define XB_MATH_UNARY(X)                                                                                           \
  X(xb_sin) X(xb_cos) X(xb_tan) X(xb_cot) X(xb_atan) X(xb_asin) X(xb_acos) X(xb_sinh) X(xb_cosh) X(xb_tanh)        \
  X(xb_log10) X(xb_dtor) X(xb_rtod) X(xb_fact) X(xb_exp) X(xb_log)
#define XB_MATH_BINARY(X) X(xb_atan2) X(xb_pow)
#if XB_MATH_DISPATCH
#define XB_MATH_FORMS1(f) double f##_plain(double x); double f##_fma(double x);
#define XB_MATH_FORMS2(f) double f##_plain(double x, double y); double f##_fma(double x, double y);
XB_MATH_UNARY(XB_MATH_FORMS1)
XB_MATH_BINARY(XB_MATH_FORMS2)
#undef XB_MATH_FORMS1
#undef XB_MATH_FORMS2
/* Whether the processor runs the FMA form: it has AVX and the fused multiply-add, as the C compiler's run-time library
 * reports them. */
int xb_math_fma(void);
#endif
/* The double nearest pi. */
#define XB_PI 3.141592653589793
/* Val( c ) of the `len` bytes at `s`: the number, with the width and decimals its text gives. */
void xb_num_parse(const char *s, size_t len, xb_item *r);
/* The significant digits of a decimal number that a double holds exactly: below 10^15 < 2^53. */
#define XB_NUM_EXACT_DIGITS 15
/* The double nearest a decimal number: its `digits` significant digits (`mantissa` holds them when there are at most
 * XB_NUM_EXACT_DIGITS) times 10^exp10, which `text` (`len` bytes, no NUL) spells in strtod's syntax. With at most that
 * many digits and a power of ten below 10^23, both are exact doubles and one product or quotient, correctly rounded,
 * gives it; else strtod. */
double xb_num_decimal(uint64_t mantissa, size_t digits, int64_t exp10, const char *text, size_t len);
/* The shortest decimal digits that read back to `v` (finite, above 0), the nearest to it among them: their count
 * (XB_NUM_SHORTEST_DIGITS at most), `v` being 0.digits times 10^*point. */
#define XB_NUM_SHORTEST_DIGITS 17
int xb_num_shortest(double v, char digits[XB_NUM_SHORTEST_DIGITS], int *point);
/* A number's text that reads back to the same value and type: an integer's (or an unsigned one's) digits; a double's
 * shortest digits (xb_num_shortest) with a point or an exponent always, "2.0" for an integral one, plain from 1e-6 up
 * to below 1e21, as "1.5e-7" or "1e21" past them, a minus sign on -0.0 too. Its length; 0 for a NaN or an infinity.
 * No NUL is written. */
#define XB_NUM_ROUND_TRIP_SIZE 32
size_t xb_num_round_trip_text(const xb_item *it, char out[XB_NUM_ROUND_TRIP_SIZE]);

static inline int xb_is_number(const xb_item *it) {
  return it->type == XB_T_INT || it->type == XB_T_DOUBLE || it->type == XB_T_UINT;
}
/* An integer or an unsigned one: a number of no decimals by its type. */
static inline int xb_is_integral(const xb_item *it) { return it->type == XB_T_INT || it->type == XB_T_UINT; }

/* Whether a double is finite, and whether it is an infinity, by arithmetic:
 * the classification macros of some C libraries narrow their argument to
 * float on the way (a conversion warning). */
static inline int xb_dbl_finite(double d) { return d - d == 0.0; }
static inline int xb_dbl_infinite(double d) { return d == d && !xb_dbl_finite(d); }

/* A number's own field: its integer columns (its width, or the default for
 * its value) and its decimals. */
static inline void xb_num_field(const xb_item *it, int *width, int *dec) {
  if (it->type == XB_T_INT) {
    *width = it->width ? it->width : xb_num_int_width(it->v.i);
    *dec = 0;
  } else if (it->type == XB_T_UINT) {
    *width = it->width ? it->width : xb_num_uint_width(it->v.u);
    *dec = 0;
  } else {
    *width = it->width ? it->width : xb_num_dbl_width(it->v.d);
    *dec = it->dec;
  }
}

/* The field a number shows in (display, QOut(), Transform() without a template, padding): its own, with SET FIXED
 * ON SET DECIMALS decimals, unless its width is 1 (as Clipper, which then keeps the number's). */
static inline void xb_num_shown_field(const xb_ctx *ctx, const xb_item *it, int *width, int *dec) {
  xb_num_field(it, width, dec);
  if (ctx->env->settings->set_fixed && *width > 1) *dec = xb_decimals(ctx);
}

/* With SET FIXED ON, an integer that Transform() shows by its own field is that many columns wider, with no
 * decimals: two, and two per SET DECIMALS decimal (Clipper's field). */
static inline int xb_num_fixed_int_extra(const xb_ctx *ctx) { return 2 + 2 * (int)xb_decimals(ctx); }

/* A number item's value as a double (an unsigned one past 2^53 the nearest). */
static inline double xb_num_value(const xb_item *it) {
  return it->type == XB_T_INT ? (double)it->v.i : it->type == XB_T_UINT ? (double)it->v.u : it->v.d;
}

/* Integer value of a number item (a count, a position, a code: what Chr(), SubStr(), Space() ... take); doubles are
 * truncated, saturating at the int64 range (NaN gives 0) instead of invoking undefined behavior, and an unsigned one
 * past INT64_MAX saturates too. */
static inline int64_t xb_num_to_i64(const xb_item *it) {
  if (it->type == XB_T_UINT) return it->v.u > (uint64_t)INT64_MAX ? INT64_MAX : (int64_t)it->v.u;
  return it->type == XB_T_INT ? it->v.i : xb_dbl_to_i64(it->v.d);
}

/* A number as the 64 bits of a C integer, as C converts it (UInt64(), the FFI's integer parameters): an integer's or an
 * unsigned one's bits, a double toward zero within int64, or with `unsigned_range` up to 2^64 - 1 too; 0 for a double
 * past them, or a NaN. */
static inline int xb_num_to_c_bits(const xb_item *it, int unsigned_range, uint64_t *out) {
  if (it->type != XB_T_DOUBLE) {
    *out = it->v.u;
    return 1;
  }
  double d = trunc(it->v.d);
  if (xb_dbl_fits_i64(d)) *out = (uint64_t)(int64_t)d;
  else if (unsigned_range && xb_dbl_fits_u64(d)) *out = (uint64_t)d;
  else return 0;
  return 1;
}

/* A number's 64 bits for the bit operations: an integer's, an unsigned one's, a double's truncated and saturated. */
static inline int64_t xb_num_bits(const xb_item *it) { return it->type == XB_T_UINT ? it->v.i : xb_num_to_i64(it); }

/* xb_bit_apply of number items (`b` NULL for one operand) into `r`: an unsigned result when an operand is unsigned
 * (for a shift, the one shifted), and then >> a logical shift; else an integer. */
static inline void xb_bit_apply_items(xb_item *r, xb_bit_op op, const xb_item *a, const xb_item *b) {
  int shift = op == XB_BIT_SHL || op == XB_BIT_SHR || op == XB_BIT_SAR;
  int uns = a->type == XB_T_UINT || (!shift && b && b->type == XB_T_UINT);
  if (uns && op == XB_BIT_SAR) op = XB_BIT_SHR;
  int64_t v = xb_bit_apply(op, xb_num_bits(a), b ? xb_num_bits(b) : 0);
  if (uns) xb_set_uint(r, (uint64_t)v);
  else xb_set_int(r, v);
}

/* a * b for sizes, saturated: a product past UINT64_MAX is UINT64_MAX, which
 * every size limit rejects. */
static inline uint64_t xb_mul_sat_u64(uint64_t a, uint64_t b) { return a && b > UINT64_MAX / a ? UINT64_MAX : a * b; }

/* An integer held within 32 bits signed: the nearest one. */
static inline int32_t xb_clamp_i32(int64_t n) {
  return n < INT32_MIN ? INT32_MIN : n > INT32_MAX ? INT32_MAX : (int32_t)n;
}

/* Argument k of a function as an integer (xb_num_to_i64) when it is a number, else `dflt`. */
static inline int64_t xb_num_arg(uint32_t argc, const xb_item *argv, uint32_t k, int64_t dflt) {
  return k < argc && xb_is_number(&argv[k]) ? xb_num_to_i64(&argv[k]) : dflt;
}

/* A number truncated toward zero and wrapped to 32 bits signed (0 for a
 * double beyond 64 bits), as the C integers of the reference keep numbers. */
static inline int32_t xb_num_wrap_int32(const xb_item *n) {
  int64_t i = n->type == XB_T_INT    ? n->v.i
              : n->type == XB_T_UINT ? (int64_t)(uint32_t)n->v.u
              : xb_dbl_fits_i64(n->v.d) ? (int64_t)n->v.d
                                        : 0;
  uint32_t low = (uint32_t)i;
  return low < UINT32_C(0x80000000) ? (int32_t)low : (int32_t)((int64_t)low - (INT64_C(1) << 32));
}

#endif

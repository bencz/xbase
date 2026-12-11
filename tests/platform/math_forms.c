/* The math entries' two forms (core/numeric.h, XB_MATH_DISPATCH): the FMA one gives the plain one's double, bit for
 * bit, for every argument: random values at every scale of the doubles, subnormals, zeros of either sign, the
 * infinities, a NaN, the largest double, the edges where Exp(), Sinh() and Cosh() overflow and underflow, tiny and huge
 * ratios of Atn2(), `^` past the doubles both ways and its exact cases, and the factorials. It exits with 77 (skipped)
 * where the runtime has one form or the processor has no FMA. */
#include "check.h"
#include "xbrt_int.h"

#include <float.h>
#include <math.h>
#include <stdint.h>
#include <string.h>

#if XB_MATH_DISPATCH
static uint64_t state = 88172645463325252u;

static uint64_t next(void) {
  state ^= state << 13;
  state ^= state >> 7;
  state ^= state << 17;
  return state;
}

/* A double of magnitude 2^lo to 2^hi (below 2^-1022: a subnormal), either sign when `sign`. */
static double scaled(int lo, int hi, int sign) {
  double m = 1.0 + (double)(next() >> 11) / 9007199254740992.0; /* [1, 2) */
  double v = ldexp(m, lo + (int)(next() % (uint64_t)(hi - lo + 1)));
  return sign && (next() & 1) ? -v : v;
}

/* A double within [lo, hi]. */
static double within(double lo, double hi) { return lo + (hi - lo) * ((double)(next() >> 11) / 9007199254740992.0); }

static long compared;

static void same(const char *f, double x, double y, double plain, double fma) {
  ++compared;
  if (memcmp(&plain, &fma, sizeof plain) == 0) return;
  fprintf(stderr, "%s( %.17g, %.17g ): %.17g, FMA %.17g\n", f, x, y, plain, fma);
  CHECK(0);
}

#define ONE(f, arg)                                                                                                    \
  do {                                                                                                                 \
    double x_ = (arg);                                                                                                 \
    same(#f, x_, 0.0, f##_plain(x_), f##_fma(x_));                                                                     \
  } while (0)
#define TWO(f, a, b)                                                                                                   \
  do {                                                                                                                 \
    double x_ = (a), y_ = (b);                                                                                         \
    same(#f, x_, y_, f##_plain(x_, y_), f##_fma(x_, y_));                                                              \
  } while (0)
#define EACH_ONE(f) ONE(f, v);
#define EACH_TWO(f) TWO(f, v, w);
#endif

int main(void) {
#if XB_MATH_DISPATCH
  if (!xb_math_fma()) return 77;
  const double special[] = {0.0, -0.0, 4.9406564584124654e-324, -4.9406564584124654e-324, DBL_MIN, -DBL_MIN,
                            DBL_MAX, -DBL_MAX, HUGE_VAL, -HUGE_VAL, NAN, 1.0, -1.0, 0.5, 2.0, 709.78, 709.79,
                            -745.13, -745.14, 710.5, -710.5, 170.0, 171.0};
  size_t n = sizeof special / sizeof special[0];
  for (size_t i = 0; i < n; ++i) { /* every entry on the special values, and every pair of them */
    double v = special[i], w = special[(i * 7 + 3) % n];
    XB_MATH_UNARY(EACH_ONE)
    for (size_t j = 0; j < n; ++j) {
      w = special[j];
      XB_MATH_BINARY(EACH_TWO)
    }
  }
  for (int k = 0; k < 40000; ++k) {
    double v = scaled(-1074, 1023, 1), w = scaled(-1074, 1023, 1);
    XB_MATH_UNARY(EACH_ONE) /* every entry over the whole range */
    XB_MATH_BINARY(EACH_TWO)
    ONE(xb_sin, scaled(-30, 60, 1));
    ONE(xb_cos, scaled(-30, 60, 1));
    ONE(xb_tan, scaled(-30, 30, 1));
    ONE(xb_cot, scaled(-30, 30, 1));
    ONE(xb_asin, within(-1.0, 1.0));
    ONE(xb_acos, within(-1.0, 1.0));
    ONE(xb_sinh, within(-711.0, 711.0));
    ONE(xb_cosh, within(-711.0, 711.0));
    ONE(xb_tanh, scaled(-30, 5, 1));
    ONE(xb_log, within(0.99, 1.01));
    ONE(xb_exp, within(-746.0, 710.0));
    ONE(xb_exp, scaled(-60, 0, 1));
    TWO(xb_atan2, scaled(-1074, 1023, 1), scaled(-600, 1023, 0)); /* tiny ratios */
    TWO(xb_atan2, scaled(-40, 60, 1), scaled(-40, 60, 1));
    TWO(xb_pow, scaled(-20, 20, 0), within(-40.0, 40.0));
    TWO(xb_pow, scaled(-1074, 1023, 0), within(-3.0, 3.0)); /* past the doubles both ways */
    TWO(xb_pow, -scaled(-4, 4, 0), (double)(int64_t)within(-30.0, 30.0));
  }
  for (int b = 2; b < 40; ++b) /* exact powers and roots: integer exponents, and n / 2^k of perfect squares */
    for (int e = -20; e <= 20; ++e) {
      TWO(xb_pow, (double)b, (double)e);
      TWO(xb_pow, (double)(b * b), e / 2.0);
    }
  TWO(xb_pow, 7.0, 19.0);
  TWO(xb_pow, 1046529.0, 1.5);
  for (int k = -2; k <= 172; ++k) ONE(xb_fact, (double)k);
  CHECK(compared > 1000000);
  return 0;
#else
  return 77;
#endif
}

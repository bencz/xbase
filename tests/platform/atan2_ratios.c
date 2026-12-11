/* Atn2() of operands far apart (core/trig.c, atan2_settled): its doubles are the correctly rounded ones, given by an
 * arbitrary-precision library: a ratio below 2^-300 with x above 0 is the ratio rounded once, toward 0 at a tie (the
 * division rounds a tie to even), subnormal results and the sign of a zero too; other ratios scaled so that no exact
 * product reaches the subnormals; x below 0 gives pi. */
#include "check.h"
#include "xbrt_int.h"

#include <math.h>

int main(void) {
  double t = ldexp(1.0, -1074); /* the least subnormal */
  CHECK(xb_atan2(3 * t, 2.0) == t);       /* 1.5 t: a tie, toward 0 (3 t / 2 is 2 t) */
  CHECK(3 * t / 2.0 == 2 * t);
  CHECK(xb_atan2(7 * t, 2.0) == 3 * t);   /* 3.5 t (7 t / 2 is 4 t) */
  CHECK(xb_atan2(-3 * t, 2.0) == -t);
  CHECK(xb_atan2(3 * t, 4.0) == t);       /* 0.75 t: no tie */
  CHECK(xb_atan2(t, 2.0) == 0.0);         /* 0.5 t: a tie with 0 */
  double z = xb_atan2(-ldexp(1.0, -700), ldexp(1.0, 500));
  CHECK(z == 0.0 && copysign(1.0, z) < 0); /* below the least subnormal: a zero of y's sign */
  CHECK(xb_atan2(ldexp(1.0, -1022), 1.0 - ldexp(1.0, -53)) == ldexp(4503599627370497.0, -1074));
  CHECK(xb_atan2(4.651449333373503e-299, 430788233.63578963) == ldexp(5463611542229043.0, -1072));
  CHECK(xb_atan2(9.9999999999999694e-311, 1e-5) == ldexp(7906338019816796.0, -1066));
  CHECK(xb_atan2(3.3376107877608021e-308, 1.5707963267948966) == ldexp(8601241708833988.0, -1075));
  CHECK(xb_atan2(3 * t, -2.0) == ldexp(7074237752028440.0, -51)); /* pi */
  return 0;
}

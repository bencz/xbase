// % in #if: the remainder of two integers, with the dividend's sign, 0 for a divisor of -1 (the least integer's too,
// whose quotient by -1 overflows), as the operator gives it at run time.
#if 10 % 3 == 1 .AND. -10 % 3 == -1 .AND. 10 % -3 == 1 .AND. -10 % -3 == -1
signs := 1
#else
signs := 0
#endif
#if 7 % -1 == 0 .AND. ( -9223372036854775807 - 1 ) % -1 == 0 .AND. 9223372036854775807 % 10 == 7
extremes := 1
#else
extremes := 0
#endif

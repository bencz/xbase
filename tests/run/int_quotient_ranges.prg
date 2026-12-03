// Int( i / k ) of an integer whose range the loop bounds: within ±2^52 and a quotient within the 10-column width, an
// integer division with no test (TypeInfo::exactQuotient); next to those bounds and past them, the general path. The
// values and their widths (Str()) are the same as -O0's: negative dividends and divisors, truncation toward zero.
PROCEDURE Main()
   LOCAL i, n := 0, c := ""
   FOR i := -20 TO 20
      n += Int( i / 3 ) + Int( i / -4 ) * 2
      c += Str( Int( i / 7 ) )
   NEXT
   OutStd( n, Len( c ), Right( c, 30 ), Chr( 10 ) )
   n := 0
   FOR i := 4503599627370490 TO 4503599627370500 // around 2^52
      n += Int( i / 3 ) - 1501199875790163
   NEXT
   OutStd( n, Chr( 10 ) )
   FOR i := 99999999980 TO 99999999999 STEP 9 // quotients around 9999999999
      OutStd( Str( Int( i / 10 ) ), Len( Str( Int( i / 10 ) ) ), Chr( 10 ) )
   NEXT
   FOR i := -99999999999 TO -99999999980 STEP 9
      OutStd( Str( Int( i / 10 ) ), Chr( 10 ) )
   NEXT
RETURN

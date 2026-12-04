// % of two integers is their remainder as an integer, as C# gives it (the dividend's sign; 0 for a divisor of -1);
// with a double either side it is fmod's double with SET DECIMALS decimals; a zero divisor is an error. The same
// cases folded from constants, computed at run time from the arguments (10 3 10.5 3.5), through a macro, with %= and
// in a typed loop.
PROCEDURE Main( cA, cB, cC, cD )
   LOCAL a := Val( cA ), b := Val( cB ), c := Val( cC ), d := Val( cD ), x, i, s := 0, e
   ? "folded:", 10 % 3, 10.5 % 3, 10 % 3.5, ValType( 10 % 3 ), Len( Str( 10 % 3 ) ), Len( Str( 10.5 % 3 ) )
   ? "run time:", a % b, c % b, a % d, ValType( a % b ), Len( Str( a % b ) ), Len( Str( c % b ) )
   ? "macro:", &( "10 % 3" ), &( "10.5 % 3" ), &( "10 % 3.5" ), ValType( &( "10 % 3" ) ), Len( Str( &( "10 % 3" ) ) )
   ? "signs:", -a % b, a % -b, -a % -b, -c % b, c % -b, -a % d
   ? "minus one:", a % -1, -a % -1, ( -9223372036854775807 - 1 ) % -1, c % -1
   ? "extremes:", 9223372036854775807 % a, ( -9223372036854775807 - 1 ) % a, 9223372036854775807 % 9223372036854775807
   ? "exact:", ( 1103515245 * 2147483647 + 12345 ) % 2147483648, 0 % b, b % a
   x := a
   x %= b
   ? "compound:", x, ValType( x )
   x := c
   x %= b
   ? "compound double:", x
   FOR i := 1 TO 1000
      s += i % 7
   NEXT
   ? "loop:", s, ValType( s )
   x := 7
   s := 0
   FOR i := 1 TO 1000 // a linear congruential generator past 2^53, exact
      x := ( x * 1103515245 + 12345 ) % 2147483648
      s += x % b
   NEXT
   ? "lcg:", x, s
   s := ""
   FOR i := -6 TO 6 // remainders of at most 4 times 2^61: 4 of them past 2^63, doubles
      x := ( i % 5 ) * 2305843009213693952
      s += ValType( x ) + IIf( x == Int( x ), "", "?" ) + LTrim( Str( x / 2305843009213693952 ) ) + " "
      x := ( i % -5 ) * -2305843009213693952
      s += LTrim( Str( x / 2305843009213693952 ) ) + " "
   NEXT
   ? "range:", s
   FOR EACH e IN { {|| a % 0 }, {|| c % 0 }, {|| a % "3" } }
      BEGIN SEQUENCE WITH {| o | Break( o ) }
         ? "no error:", Eval( e )
      RECOVER USING x
         ? "error:", x:subCode, x:description, x:operation
      END SEQUENCE
   NEXT
RETURN

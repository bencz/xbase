// Atn2() of operands far apart: a ratio below 2^-300 with nX above 0 is the ratio rounded once, toward 0 at a tie
// (where the division rounds to even), down to the subnormals; nX below 0 gives pi; a ratio past the doubles' range of
// the larger operand (one near 2^-1022, the other near 1) is rounded correctly too: the values an arbitrary-precision
// library gives (the reference, through the C library's atan2, gets the ties and the least results wrong). -O0 prints
// the same.
#define NL Chr( 10 )

PROCEDURE Main()
   LOCAL t := 2 ^ -1074, y, x
   OutStd( "ties", Atn2( 3 * t, 2 ) == t, 3 * t / 2 == 2 * t, Atn2( 7 * t, 2 ) == 3 * t, Atn2( -3 * t, 2 ) == -t, NL )
   OutStd( "below", Atn2( 3 * t, 4 ) == t, Atn2( t, 2 ) == 0, Atn2( 2 ^ -700, 2 ^ 500 ) == 0, NL )
   y := 2 ^ -1022
   x := 1 - 2 ^ -53
   OutStd( "rounded", Atn2( y, x ) == y * ( 1 + 2 ^ -52 ), Atn2( y, x ) == y / x, NL )
   OutStd( "negative x", Atn2( 3 * t, -2 ) == Pi(), Atn2( -3 * t, -2 ) == -Pi(), NL )
   OutStd( "ratio", Atn2( 5 * 2 ^ -1000, 3 ) == 5 * 2 ^ -1000 / 3, Atn2( 1, 2 ^ 400 ) == 2 ^ -400, NL )
   RETURN

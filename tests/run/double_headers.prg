// Doubles added, subtracted and multiplied in loops, the compiled double paths, which compute the result's header from
// the operands' header words: no width of its own, the larger decimals of + and -, the sum of those of * (wrapping at 16
// bits), whatever widths the operands carry (literals, Round(), Val()) and whatever decimals; shown by Str() and by the
// length of a product's text whose decimals wrapped. -O0 prints the same.
#define NL Chr( 10 )

PROCEDURE Main()
   LOCAL a := { 1.5, 2.25, 10.125, 3.0, 1234567.5 }, b := { 0.5, 1.75, 2.0, 0.125, 0.0625 }, i, x, y, s
   FOR i := 1 TO Len( a )
      OutStd( Str( a[ i ] + b[ i ] ), Str( a[ i ] - b[ i ] ), Str( a[ i ] * b[ i ] ), Str( b[ i ] - a[ i ] ), NL )
   NEXT
   x := 1.0
   FOR i := 1 TO 6
      x := x * 1.5
      OutStd( "grow", Str( x ), Len( Str( x ) ), NL )
   NEXT
   x := Round( 2.345, 2 )
   y := Val( "12.5" )
   s := 0.0
   FOR i := 1 TO 3
      s := s + x * y - Round( 0.5, 1 )
      OutStd( "widths", Str( s ), Str( x + y ), Str( y * y ), NL )
   NEXT
   x := 1.0
   FOR i := 1 TO 3300
      x := x * 1.00000000000000000001
   NEXT
   OutStd( "wrapped", Len( Str( x ) ), NL )
   s := 0.0
   FOR i := 1 TO 1000
      s := s + a[ i % 5 + 1 ] * b[ i % 5 + 1 ]
   NEXT
   OutStd( "sum", Str( s ), NL )
   RETURN

// Loops whose typed code meets a value of another type midway, so that its generic copy (a function of its own, called
// with the values it uses and giving back those used after it) runs the rest: elements that turn from integers to a
// double and to a string, a sum past int64, an error whose handler substitutes a value, several ways into one copy
// (each its own value), a RETURN from inside the copy, values the copy gives back to the code after the loop.
PROCEDURE Main()
   LOCAL a := Array( 2000 ), i, bOld
   FOR i := 1 TO Len( a )
      a[ i ] := i
   NEXT
   a[ 700 ] := 0.25
   ? "sum:", Sum( a ), SumEach( a )
   a[ 1500 ] := "x"
   ? "mixed:", Mixed( a )
   ? "first text:", FirstText( a ), FirstText( { 1, 2, 3 } )
   ? "overflow:", Grow( 9223372036854775000, 200 )
   bOld := ErrorBlock( {| e | 1000 } )
   ? "substituted:", Scaled( a )
   ErrorBlock( bOld )
   ? "ways:", Ways( 10 ), Ways( 1000 )
   ? "after:", After( a )
RETURN

STATIC FUNCTION Sum( a )
   LOCAL n := 0, i
   FOR i := 1 TO Len( a )
      n += a[ i ] * 2
   NEXT
RETURN n

STATIC FUNCTION SumEach( a )
   LOCAL n := 0, x
   FOR EACH x IN a
      n += x - 1
   NEXT
RETURN n

// Numbers summed, a string's length counted, wherever they come.
STATIC FUNCTION Mixed( a )
   LOCAL n := 0, k := 0, i
   FOR i := 1 TO Len( a )
      IF ValType( a[ i ] ) == "N"
         n += a[ i ] * 3 - 1
      ELSE
         k += Len( a[ i ] )
      ENDIF
   NEXT
RETURN LTrim( Str( n ) ) + "/" + LTrim( Str( k ) )

// A RETURN from where the loop meets a string.
STATIC FUNCTION FirstText( a )
   LOCAL i, n := 0
   FOR i := 1 TO Len( a )
      IF ValType( a[ i ] ) == "C"
         RETURN "at " + LTrim( Str( i ) ) + " after " + LTrim( Str( n ) )
      ENDIF
      n += a[ i ]
   NEXT
RETURN "none after " + LTrim( Str( n ) )

STATIC FUNCTION Grow( n, k )
   LOCAL i
   FOR i := 1 TO k
      n += 7
   NEXT
RETURN n

// x * 2 fails on the string: the handler's 1000 goes on in the copy.
STATIC FUNCTION Scaled( a )
   LOCAL n := 0, i
   FOR i := 1 TO Len( a )
      n += a[ i ] * 2
   NEXT
RETURN n

// Two values that may leave their types at different points: the copy is entered by either way.
STATIC FUNCTION Ways( nTurn )
   LOCAL x := 0, y := 0, i
   FOR i := 1 TO 2000
      x += IIf( i == nTurn, 0.5, 1 )
      y += IIf( i == nTurn * 2, 0.5, 2 )
   NEXT
RETURN LTrim( Str( x, 12, 1 ) ) + "/" + LTrim( Str( y, 12, 1 ) )

// What the loop leaves, used after it.
STATIC FUNCTION After( a )
   LOCAL n := 0, m := 0, i
   FOR i := 1 TO 1400
      n += a[ i ]
      m := Max( m, a[ i ] )
   NEXT
   n := n * 2 + m
RETURN n

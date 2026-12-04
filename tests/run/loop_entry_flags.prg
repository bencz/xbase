// A loop whose generic copy brings an array's type unknown, which a fast pass leaves known: its fast copy is versioned
// on the flag's value on entry (an elimination's row update, as gaussian_elimination's). Every way out: a value of
// another type midway (the generic copy, then the loop again), an index past the row (BASE/1132), a NIL row and a
// pivot that is a number (BASE/1068).
PROCEDURE Main()
   LOCAL a, e
   ? "plain:", Show( Eliminate( Matrix( 5 ), 5, 6 ) )
   a := Matrix( 5 )
   a[ 4, 3 ] := "x"
   ? "string:", Try( {|| Eliminate( a, 5, 6 ) } )
   a := Matrix( 5 )
   a[ 3, 2 ] := 7
   ? "integer midway:", Show( Eliminate( a, 5, 6 ) )
   ? "past the row:", Try( {|| Eliminate( Matrix( 5 ), 5, 7 ) } )
   a := Matrix( 5 )
   a[ 4 ] := NIL
   ? "nil row:", Try( {|| Eliminate( a, 5, 6 ) } )
   a := Matrix( 5 )
   a[ 1 ] := 3
   ? "number pivot:", Try( {|| Eliminate( a, 5, 6 ) } )
RETURN

STATIC FUNCTION Matrix( n )
   LOCAL a := Array( n, n + 1 ), i, j
   FOR i := 1 TO n
      FOR j := 1 TO n + 1
         a[ i, j ] := ( ( i * 7 + j * 3 ) % 11 ) + 0.5
      NEXT
   NEXT
RETURN a

// The rows below each pivot minus the pivot's row times their factor, columns k to nLast.
STATIC FUNCTION Eliminate( a, n, nLast )
   LOCAL aRow, aPiv, f, i, j, k
   FOR k := 1 TO n
      aPiv := a[ k ]
      FOR i := k + 1 TO n
         aRow := a[ i ]
         f := aRow[ k ] / aPiv[ k ]
         FOR j := k TO nLast
            aRow[ j ] := aRow[ j ] - f * aPiv[ j ]
         NEXT
      NEXT
   NEXT
RETURN a

STATIC FUNCTION Try( b )
   LOCAL e, x
   BEGIN SEQUENCE WITH {| o | Break( o ) }
      x := Show( Eval( b ) )
   RECOVER USING e
      x := e:subSystem + "/" + LTrim( Str( e:subCode ) ) + " " + e:description + " line " + LTrim( Str( ProcLine( 1 ) ) )
   END SEQUENCE
RETURN x

STATIC FUNCTION Show( a )
   LOCAL c := "", aRow
   FOR EACH aRow IN a
      c += LTrim( Str( aRow[ Len( aRow ) ], 12, 4 ) ) + " "
   NEXT
RETURN c

// Loops over arrays of compact forms (integers, logicals) run a copy with the compact paths alone, versioned on the
// forms the arrays hold on entry, all at once or one array at a time. Every way out of that copy: a store the form does
// not take (a double, a string) turns the array to items midway, a NIL among the integers, an array of NILs given its
// form by the first store, one array passed under two names, a compact array counted into from one of items, a merge
// sort's recursion over two of them.
PROCEDURE Main()
   LOCAL a := Array( 2000 ), w := Array( 2000 ), i, n := 0, v := 0, b := Array( 50 ), l := Array( 100 )
   LOCAL keys := Array( 300 ), counts := Array( 10 )
   FOR i := 1 TO Len( a )
      v += 7919
      DO WHILE v >= 2003
         v -= 2003
      ENDDO
      a[ i ] := v
   NEXT
   MergeSort( a, w, 1, Len( a ) )
   FOR i := 2 TO Len( a )
      IF a[ i - 1 ] > a[ i ]
         n++
      ENDIF
   NEXT
   ? "sorted:", n, a[ 1 ], a[ 1000 ], a[ 2000 ]
   ? "turns:", Turns( a, 1200, 0.5 ), Turns( a, 1300, "x" ), ValType( a[ 1300 ] )
   a[ 10 ] := NIL
   ? "nil:", Copy( a, w ), ValType( w[ 10 ] ), w[ 11 ]
   ? "fresh:", Copy( a, b ), Len( b ), b[ 50 ]
   ? "same:", Shift( w )
   AFill( w, 3 )
   ? "two names:", Twice( w, w, 500 ), w[ 499 ], w[ 500 ], w[ 501 ], ValType( w[ 500 ] )
   FOR i := 1 TO Len( keys )
      keys[ i ] := i % 10 + 1
   NEXT
   AFill( counts, 0 )
   ? "tally items:", Tally( keys, counts ), counts[ 1 ], counts[ 10 ]
   FOR i := 1 TO Len( keys )
      keys[ i ] := Int( keys[ i ] )
   NEXT
   AFill( counts, 0 )
   ? "tally ints:", Tally( keys, counts ), counts[ 1 ], counts[ 10 ]
   counts[ 5 ] := 0.25
   ? "tally doubles:", Tally( keys, counts ), counts[ 5 ], counts[ 6 ]
   FOR i := 1 TO Len( l )
      l[ i ] := i % 3 == 0
   NEXT
   ? "logicals:", Count( l ), Flip( l ), Count( l )
   l[ 50 ] := NIL
   ? "logicals nil:", Count( l ), ValType( l[ 50 ] )
RETURN

STATIC PROCEDURE MergeSort( a, w, lo, hi )
   LOCAL mid, i, j, k
   IF hi - lo < 1
      RETURN
   ENDIF
   mid := Int( ( lo + hi ) / 2 )
   MergeSort( a, w, lo, mid )
   MergeSort( a, w, mid + 1, hi )
   i := lo
   j := mid + 1
   k := lo
   DO WHILE i <= mid .AND. j <= hi
      IF a[ j ] < a[ i ]
         w[ k ] := a[ j ]
         j++
      ELSE
         w[ k ] := a[ i ]
         i++
      ENDIF
      k++
   ENDDO
   DO WHILE i <= mid
      w[ k ] := a[ i ]
      i++
      k++
   ENDDO
   DO WHILE j <= hi
      w[ k ] := a[ j ]
      j++
      k++
   ENDDO
   FOR k := lo TO hi
      a[ k ] := w[ k ]
   NEXT
RETURN

// Each element doubled, `x` stored at `at` midway: the array turns to items there.
STATIC FUNCTION Turns( a, at, x )
   LOCAL i, s := 0
   FOR i := 1 TO Len( a )
      IF i == at
         a[ i ] := x
      ELSEIF ValType( a[ i ] ) == "N"
         a[ i ] := a[ i ] * 2
         s += a[ i ]
      ENDIF
   NEXT
RETURN s

STATIC FUNCTION Copy( a, w )
   LOCAL i, n := 0
   FOR i := 1 TO Min( Len( a ), Len( w ) )
      w[ i ] := a[ i ]
      IF w[ i ] == NIL
         n++
      ENDIF
   NEXT
RETURN n

// Read and written as one array: each element the next one's.
STATIC FUNCTION Shift( w )
   LOCAL i
   FOR i := 1 TO Len( w ) - 1
      w[ i ] := w[ i + 1 ]
   NEXT
RETURN LTrim( Str( w[ 1 ] ) ) + " " + LTrim( Str( w[ Len( w ) - 1 ] ) )

STATIC FUNCTION Count( l )
   LOCAL i, n := 0
   FOR i := 1 TO Len( l )
      IF l[ i ] == .T.
         n++
      ENDIF
   NEXT
RETURN n

STATIC FUNCTION Flip( l )
   LOCAL i
   FOR i := 1 TO Len( l )
      l[ i ] := ! l[ i ]
   NEXT
RETURN Len( l )

// x and y the same array: the string stored through y at `at` turns it to items, which x reads after.
STATIC FUNCTION Twice( x, y, at )
   LOCAL i, s := 0
   FOR i := 1 TO Len( x )
      s += x[ i ]
      IF i == at
         y[ i ] := "s"
         s += Len( x[ i ] )
         i++
      ENDIF
      y[ i ] := x[ i ] + 1
   NEXT
RETURN s

// Each key counted: keys of items (doubles from %) or integers, counts integers or turned to items by a double.
STATIC FUNCTION Tally( keys, counts )
   LOCAL i, s := 0
   FOR i := 1 TO Len( keys )
      counts[ keys[ i ] ]++
      s += counts[ keys[ i ] ]
   NEXT
RETURN s

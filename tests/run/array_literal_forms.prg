// An array literal whose element may be of a type the compact forms hold or not (NIL, an integer, a logical, or an
// array, a string, a double): made in place when one is not (an array of items, as the runtime makes it), else by the
// runtime (a compact form when they fit one); either way the elements read back, and stores of other types turn it.
PROCEDURE Main()
   LOCAL aValues := { NIL, { 1, 2 }, 7, .T., "s", 2.5, 0 }, x, a, n := 0, c := ""
   FOR EACH x IN aValues
      a := { n, x }
      c += ValType( a[ 2 ] )
      a[ 1 ] := "turned"
      a[ 2 ] := IIf( ValType( x ) == "A", Len( x ), x )
      c += ValType( a[ 1 ] ) + ValType( a[ 2 ] ) + " "
      n++
   NEXT
   OutStd( c, Chr( 10 ) )
   a := Chain( 5 )
   OutStd( Len( a ), a[ 1 ], a[ 2 ][ 1 ], a[ 2 ][ 2 ][ 1 ], Chr( 10 ) )
RETURN

// A list of { value, rest }, its last rest NIL: the first literal holds NIL, the others an array.
STATIC FUNCTION Chain( nCount )
   LOCAL head := NIL, i
   FOR i := 1 TO nCount
      head := { i, head }
   NEXT
RETURN head

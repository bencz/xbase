// A FOR EACH's versions (array, string, hash, any) are a choice, none rare, so the array's loop is split like any
// other; a compact array's elements, read on the path of its form, and a send's older cache ways, which a send that
// sees several classes takes on most passes, keep the loop fast. Every way out still gives what it gave: an array of
// integers turned to items midway, NIL among the logicals, an array of NILs and one partly filled, a string, a hash,
// objects of four classes, one of them new midway.
PROCEDURE Main()
   LOCAL aInts := Array( 200 ), aLogs := Array( 50 ), aShapes := {}, i, h := { "a" => 1, "b" => 2 }
   FOR i := 1 TO Len( aInts )
      aInts[ i ] := i * 3
   NEXT
   FOR i := 1 TO Len( aLogs )
      aLogs[ i ] := i % 3 == 0
   NEXT
   ? "ints:", Sum( aInts )
   ? "turning:", Turning( aInts )
   aLogs[ 20 ] := NIL
   ? "logicals:", Trues( aLogs )
   ? "string:", Sum( "abc" ), "hash:", Sum( h )
   ? "nil form:", Nils( Array( 5 ) ), "partly filled:", Nils( Partly() )
   FOR i := 1 TO 40
      AAdd( aShapes, IIF( i % 4 == 0, Square():New( i ), IIF( i % 4 == 1, Circle():New( i ), ;
         IIF( i % 4 == 2, Rect():New( i, 2 ), Tri():New( i ) ) ) ) )
   NEXT
   ? "areas:", Areas( aShapes )
   aShapes[ 30 ] := Hexagon():New( 5 )
   ? "with a new class:", Areas( aShapes )
RETURN

STATIC FUNCTION Sum( x )
   LOCAL e, n := 0
   FOR EACH e IN x
      n += IIF( ValType( e ) == "C", Asc( e ), e )
   NEXT
RETURN n

// Each element doubled; at the hundredth a string enters, which turns the array to items.
STATIC FUNCTION Turning( a )
   LOCAL e, n := 0, k := 0
   FOR EACH e IN a
      IF ++k == 100
         a[ k + 1 ] := "x"
      ENDIF
      n += IIF( ValType( e ) == "N", e * 2, 1 )
   NEXT
RETURN n

// The NILs of an array of NILs (its form NIL until a store gives it one) or of one partly filled.
STATIC FUNCTION Nils( a )
   LOCAL e, n := 0
   FOR EACH e IN a
      IF e == NIL
         n++
      ENDIF
   NEXT
RETURN n

STATIC FUNCTION Partly()
   LOCAL a := Array( 6 )
   a[ 2 ] := 7
   a[ 5 ] := 9
RETURN a

STATIC FUNCTION Trues( a )
   LOCAL e, n := 0
   FOR EACH e IN a
      IF e == .T.
         n++
      ENDIF
   NEXT
RETURN n

STATIC FUNCTION Areas( a )
   LOCAL o, n := 0
   FOR EACH o IN a
      n += o:Area()
   NEXT
RETURN n

CLASS Square
   VAR n
   METHOD New( n ) INLINE ::n := n, Self
   METHOD Area() INLINE ::n * ::n
ENDCLASS

CLASS Circle
   VAR n
   METHOD New( n ) INLINE ::n := n, Self
   METHOD Area() INLINE ::n * 3
ENDCLASS

CLASS Rect
   VAR n, m
   METHOD New( n, m ) INLINE ::n := n, ::m := m, Self
   METHOD Area() INLINE ::n * ::m
ENDCLASS

CLASS Tri
   VAR n
   METHOD New( n ) INLINE ::n := n, Self
   METHOD Area() INLINE Int( ::n * ::n / 2 )
ENDCLASS

CLASS Hexagon
   VAR n
   METHOD New( n ) INLINE ::n := n, Self
   METHOD Area() INLINE ::n * 6
ENDCLASS

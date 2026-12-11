// Element reads guarded by the one number type the module's code stores into the arrays it makes (docs/xir.md, element
// hints): a hint, every value that breaks it takes the generic copy with the same results. Arrays of doubles and of
// integers made by literals and Array(), flat and nested (rows read through a variable, also one a loop carries, rows
// swapped), read by + alone; an array filled by one STATIC function and read by another (also recursive ones), one
// whose elements AFill() sets, one AClone() copies; an object's operator method that stores a string, an integer or a
// double into the array it is given (a way the hint does not see, as an error block's own arguments are), also into an
// array the callees take as doubles; the ways that take the evidence away (FOR EACH, AFill() of another type, @, a
// codeblock, a function called through a macro, a parameter of callers of mixed types); an error in the loop that an
// error block substitutes; integer elements a product takes past the integers. -O0 gives the same output, as does the
// reference.
#define NL Chr( 10 )

PROCEDURE Main()
   LOCAL x := { 1.5, 2.5, 3.5, 4.5 }, v := { 0.25, 0.5, 0.75, 1.0 }, w := { 1, 2, 3, 4, 5 }
   LOCAL a, aRow, i, j, k, n, s, o := Spoiler():New(), bOld, oErr, e

   s := 0.0
   FOR i := 1 TO 4
      FOR j := i + 1 TO 4
         s += ( x[ i ] - x[ j ] ) * v[ j ]
      NEXT
   NEXT
   OutStd( "doubles", s, NL )
   s := 0
   FOR k := 1 TO 3
      FOR i := 1 TO 5
         w[ i ] := w[ i ] * 2 - 1
         s += w[ i ]
      NEXT
   NEXT
   OutStd( "ints", s, NL )

   o:xValue := 7
   o := o + x                // the operator stores an integer into x[ 2 ]
   o:xValue := 2.5
   o := o + w                // a double into w[ 2 ]
   s := 0
   FOR k := 1 TO 2
      FOR i := 1 TO 4
         x[ i ] := x[ i ] * 2.0 - 1.0
         s += x[ i ] - w[ i ] * 2
      NEXT
   NEXT
   OutStd( "operator", s, x[ 2 ], w[ 2 ], NL )
   o:xValue := "str"
   o := o + v
   bOld := ErrorBlock( {| e | Break( e ) } )
   BEGIN SEQUENCE
      s := 0
      FOR i := 1 TO 4
         s += v[ i ] * 2.0
      NEXT
   RECOVER USING oErr
      s := "error " + oErr:operation
   END SEQUENCE
   ErrorBlock( bOld )
   OutStd( "string", s, NL )

   w := { 1, 2, 3, 4 }       // integers only: their reads guarded against the integers
   o:xValue := 2.5
   o := o + w
   s := 0
   FOR i := 1 TO 4
      s += w[ i ] * 3
   NEXT
   OutStd( "int guard", s, NL )
   w := { 1, 2, 3, 4 }       // read by + alone: numbers once their one type is known
   o:xValue := "x"
   o := o + w
   bOld := ErrorBlock( {| e | Break( e ) } )
   BEGIN SEQUENCE
      s := 0
      FOR i := 1 TO 4
         s += w[ i ]
      NEXT
   RECOVER USING oErr
      s := "error " + oErr:operation + " " + LTrim( Str( i ) )
   END SEQUENCE
   ErrorBlock( bOld )
   OutStd( "add", s, NL )
   w := { 1, 2, 3, 4 }
   ErrorBlock( {| e | e:args[ 1 ][ 3 ] := 0.5, 0 } )
   s := w - 1                // the error block stores a double into w[ 3 ] through its arguments
   ErrorBlock( bOld )
   s := 0
   FOR i := 1 TO 4
      s += w[ i ] * 3
   NEXT
   OutStd( "error block", s, NL )

   x := { 1.5, 2.5, 3.5, 4.5 }
   k := 0
   FOR EACH e IN x
      IF ++k == 3
         e := 30
      ENDIF
   NEXT
   OutStd( "for each", Sum( x ), NL )
   x := { 1.5, 2.5, 3.5, 4.5 }
   Set2( @x[ 1 ], 10 )
   OutStd( "by reference", Sum( x ), NL )
   x := Array( 4 )
   AFill( x, 2 )
   FOR i := 1 TO 3
      x[ i ] := x[ i ] * 0.5
   NEXT
   OutStd( "afill", Sum( x ), NL )
   w := { 1, 2, 3, 4 }
   Eval( {|| w[ 4 ] := 0.125 } )
   OutStd( "block", Sum( w ), NL )
   w := { 1, 2, 3, 4 }
   Eval( &( "{| a | SpoilPublic( a ) }" ), w )
   OutStd( "macro", Sum( w ), NL )
   w := { 1, 2, 3, 4 }
   OutStd( "parameter", Scale( w ), NL )
   x := Array( 6 )
   FillHalves( x )
   OutStd( "across calls", Total( x ), Total( AClone( x ) ), NL )
   x := Array( 6 )
   AFill( x, 0.25 )
   FOR i := 1 TO 6
      x[ i ] += i
   NEXT
   OutStd( "afill store", Total( x ), NL )
   x := Array( 6 )
   FillHalves( x )
   o:xValue := 4                 // an integer into an array the callees take as doubles
   o := o + x
   OutStd( "across calls broken", Total( x ), NL )
   x := Array( 8 )
   FillDeep( x, 1 )               // recursive: not inlined, its parameter joined to the calls' arguments
   OutStd( "across recursive calls", TotalDeep( x, 1 ), NL )

   n := 4
   a := Array( n, n )
   FOR i := 1 TO n
      FOR j := 1 TO n
         a[ i, j ] := i * 0.5 + j * 0.25
      NEXT
   NEXT
   aRow := a[ 1 ]
   a[ 1 ] := a[ 3 ]
   a[ 3 ] := aRow
   s := 0
   aRow := a[ 1 ]
   FOR i := 1 TO n
      FOR j := 1 TO n
         s += aRow[ j ] * 2.0 - a[ i, j ]
      NEXT
      aRow[ 2 ] := 5          // an integer through the row the loop carries
      aRow := a[ i ]
   NEXT
   OutStd( "rows", s, a[ 3, 2 ], NL )
   o:xValue := 9
   o := o + a[ 4 ]           // an integer into a row
   s := 0
   FOR i := 1 TO n
      FOR j := 1 TO n
         s += a[ i, j ] * 2.0
      NEXT
   NEXT
   OutStd( "row guard", s, NL )
   ErrorBlock( {| e | iif( e:genCode == 1, 0, 100 ) } )
   a[ 2, 4 ] := "str"
   s := 0
   FOR i := 1 TO n
      FOR j := 1 TO n
         s += a[ i, j ] - a[ j, i ]
      NEXT
   NEXT
   OutStd( "substituted", s, NL )
   ErrorBlock( bOld )
   Overflow()
   RETURN

// Integers + - * changes count as integers (only an overflow makes a double): products past the integers, read again
// in the same loop, take the generic copy.
STATIC PROCEDURE Overflow()
   LOCAL p := { 3, 5, 7 }, i, k, s := 0
   FOR k := 1 TO 45
      FOR i := 1 TO 3
         p[ i ] := p[ i ] * 3 - 1
         s += p[ i ] % 1000
      NEXT
   NEXT
   OutStd( "overflow", ValType( p[ 1 ] ), Str( p[ 3 ] / p[ 1 ], 10, 4 ), s > 0, NL )
   RETURN

STATIC FUNCTION Sum( a )
   LOCAL s := 0, i
   FOR i := 1 TO Len( a )
      s += a[ i ] * 1.0
   NEXT
   RETURN s

STATIC PROCEDURE FillHalves( a )
   LOCAL i
   FOR i := 1 TO Len( a )
      a[ i ] := i * 0.5
   NEXT
   RETURN

STATIC FUNCTION Total( a )
   LOCAL i, s := 0
   FOR i := 1 TO Len( a )
      s += a[ i ] * 2
   NEXT
   RETURN s

STATIC PROCEDURE FillDeep( a, i )
   IF i <= Len( a )
      a[ i ] := i * 0.75
      FillDeep( a, i + 1 )
   ENDIF
   RETURN

STATIC FUNCTION TotalDeep( a, i )
   LOCAL s := 0, j
   FOR j := i TO Len( a )
      s += a[ j ] * 2
   NEXT
   IF i < 3
      s += TotalDeep( a, i + 1 )
   ENDIF
   RETURN s

STATIC FUNCTION Scale( a )
   LOCAL i, s := 0
   FOR i := 1 TO Len( a )
      a[ i ] := a[ i ] * 0.5
      s += a[ i ] * 2.0
   NEXT
   RETURN s

STATIC PROCEDURE Set2( x, xValue )
   x := xValue
   RETURN

FUNCTION SpoilPublic( a )
   a[ 2 ] := 2.75
   RETURN NIL

CLASS Spoiler
   VAR xValue
   OPERATOR "+" ARG a INLINE ( a[ 2 ] := ::xValue, Self )
ENDCLASS

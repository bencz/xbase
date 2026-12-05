// A shared LOCAL reached after a codeblock captured it or a reference to it was made is in its cell: reads, writes
// and barriers there, in loops, across sequences, with strings and arrays as values, and where the cell is not sure:
// before the capture in a loop, fresh cells, generators, captured parameters, RECOVER, DO CASE exits, errors, joins.
PROCEDURE Main()
   LOCAL n := 0, s := "", a := {}, b, i, r, x, o
   // before any capture: the variable's own item
   FOR i := 1 TO 5
      n += i
   NEXT
   ? n
   b := {| v | n += v, s += "x", AAdd( a, v ) }
   // after the capture: the cell, read and written here and by the block
   FOR i := 1 TO 5
      n += i
      Eval( b, i )
      s += LTrim( Str( i ) )
   NEXT
   ? n, s, Len( a )
   AEval( { 10, 20, 30 }, {| e, k | n += e * k } )
   ? n
   // a reference to the variable makes its cell
   r := 1
   Bump( @r )
   r += 10
   Bump( @r )
   ? r
   // the capture on one path only: the test stays
   x := 5
   FOR i := 1 TO 4
      IF i == 3
         b := {|| x *= 2 }
      ENDIF
      x += 1
      IF i >= 3
         Eval( b )
      ENDIF
   NEXT
   ? x
   // a capture inside a sequence that breaks before and after it
   ? Seq( .F. ), Seq( .T. )
   // values that live in the heap, replaced through the cell
   o := { 1, 2 }
   b := {|| AAdd( o, Len( o ) + 1 ) }
   FOR i := 1 TO 3
      Eval( b )
      o := AClone( o )
      o[ 1 ] += i
   NEXT
   ? Len( o ), o[ 1 ], o[ Len( o ) ]
   ? Counter(), Nested(), Loops( 1000 )
   // an access before the capture in the same pass, fresh cells from an inlined function in a loop, a FOR EACH
   // variable captured, a generator's capture, @ of a variable to a function that captures its parameter
   ? BeforeInLoop(), FreshCells(), EachCaptured(), Generated(), CapturedParam()
   // a capture in RECOVER, under DO CASE with LOOP and EXIT, an error before or after the capture from an inlined
   // call, a reference on one branch and a capture on the other
   ? InRecover(), CaseExits(), ErrSeq( .F. ), ErrSeq( .T. ), Joined( .T. ), Joined( .F. )
   RETURN

STATIC PROCEDURE Bump( n )
   n += 1
   RETURN

STATIC FUNCTION Seq( lEarly )
   LOCAL n := 1, b
   BEGIN SEQUENCE
      IF lEarly
         BREAK
      ENDIF
      b := {|| n += 100 }
      Eval( b )
      n += 10
      BREAK
   RECOVER
      n += 1000
   END SEQUENCE
   n += 5
   RETURN n

STATIC FUNCTION Counter()
   LOCAL n := 0, bInc := {|| ++n }, bGet := {|| n }
   Eval( bInc )
   n += 5
   Eval( bInc )
   RETURN Eval( bGet ) + n

STATIC FUNCTION Nested()
   LOCAL t := 0, i, j
   FOR i := 1 TO 3
      AEval( { 1, 2, 3 }, {| e | t += e * i } )
      FOR j := 1 TO 2
         t += j
      NEXT
   NEXT
   RETURN t

STATIC FUNCTION Loops( nTimes )
   LOCAL n := 0, d := 0.5, c := "", i, b := {|| n += 1, d += 0.25 }
   FOR i := 1 TO nTimes
      n += i
      d += n / 2
      IF i % 250 == 0
         Eval( b )
         c += "."
      ENDIF
   NEXT
   RETURN LTrim( Str( n ) ) + c + LTrim( Str( d ) )

STATIC FUNCTION BeforeInLoop()
   LOCAL n := 1, b, i, c := ""
   FOR i := 1 TO 3
      c += ValType( n )
      n += i
      b := {|| n * 10 }
      c += LTrim( Str( Eval( b ) ) ) + " "
   NEXT
   RETURN c

STATIC FUNCTION Fresh( k )
   LOCAL n := k, b := {|| ++n }
   Eval( b )
   n += 1
   RETURN n

STATIC FUNCTION FreshCells()
   LOCAL i, s := 0
   FOR i := 1 TO 4
      s += Fresh( i )
   NEXT
   RETURN s

STATIC FUNCTION EachCaptured()
   LOCAL a := { 1, 2, 3 }, x, s := 0, aB := {}
   FOR EACH x IN a
      AAdd( aB, {|| x * 2 } )
      s += x
   NEXT
   AEval( aB, {| b | s += Eval( b ) } )
   RETURN s

STATIC FUNCTION Gen( n )
   LOCAL i, b := {|| n * 2 }
   FOR i := 1 TO 3
      n++
      YIELD Eval( b )
   NEXT
   RETURN

STATIC FUNCTION Generated()
   LOCAL y, c := ""
   FOR EACH y IN Gen( 5 )
      c += LTrim( Str( y ) ) + ","
   NEXT
   RETURN c

STATIC PROCEDURE Capt( v )
   LOCAL b := {|| v += 7 }
   Eval( b )
   v += 1
   RETURN

STATIC FUNCTION CapturedParam()
   LOCAL x := 1
   Capt( @x )
   RETURN x

STATIC FUNCTION InRecover()
   LOCAL n := 1, b
   BEGIN SEQUENCE
      n += 1
      Break( NIL )
   RECOVER
      b := {|| n += 10 }
      Eval( b )
   END SEQUENCE
   n += 100
   RETURN n

STATIC FUNCTION CaseExits()
   LOCAL n := 0, i, b
   FOR i := 1 TO 6
      DO CASE
      CASE i == 2
         b := {|| n += 1000 }
         LOOP
      CASE i == 5
         EXIT
      OTHERWISE
         n += i
      ENDCASE
      IF b != NIL
         Eval( b )
      ENDIF
   NEXT
   RETURN n

STATIC FUNCTION Boom( x )
   RETURN x + "a"

STATIC FUNCTION ErrSeq( lAfter )
   LOCAL n := 1, b, e
   BEGIN SEQUENCE WITH {| o | Break( o ) }
      IF ! lAfter
         Boom( n )
      ENDIF
      b := {|| n += 5 }
      Eval( b )
      IF lAfter
         Boom( n )
      ENDIF
   RECOVER USING e
      n += 100
   END SEQUENCE
   RETURN n

STATIC PROCEDURE AddTwo( v )
   v += 2
   RETURN

STATIC FUNCTION Joined( l )
   LOCAL n := 1, b
   IF l
      AddTwo( @n )
   ELSE
      b := {|| n += 3 }
      Eval( b )
   ENDIF
   n += 10
   RETURN n

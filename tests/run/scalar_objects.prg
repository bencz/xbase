// Objects that no code but their own function sees (scalar-replace-objects): made, their variables read and written,
// carried from one pass of a loop to the next, they are no objects at all and give the same values; INIT values and NIL
// for none, a variable never assigned, a class line with a parent. Those that escape stay objects: passed to a
// function, kept in an array or a codeblock, compared with ==, sent a message the compiler leaves to the runtime
// (ClassName()), carried past the loop into a variable read later; classes with a DESTRUCTOR or an INIT array. An error
// in a method of such an object reports as before. Objects on ways that join them: swapped, one of two chosen, left at
// a conditional EXIT, under two names; a carried value that becomes a string (the loop's copy for the class left for
// the original); one an inlined function reads as received (its error's arguments); a class whose INIT runs code (a
// class variable's). -O2 prints as -O0, as does the reference.
#define NL Chr( 10 )

STATIC nGone := 0

PROCEDURE Main()
   LOCAL i, v, s := TVec():New( 0, 0 ), n := 0, a := {}, o, b, p, bOld, oErr
   FOR i := 1 TO 1000
      v := TVec():New( i - Int( i / 10 ) * 10, i - Int( i / 7 ) * 7 - 3 )
      s := s:Add( v )
      n += v:Dot( s:Scaled( 2 ) ) + v:x
   NEXT
   OutStd( "loop", s:x, s:y, n, NL )
   o := TPoint3():New()
   o:z := 5
   OutStd( "inherited", o:x, o:y, o:z, o:w, o:Sum(), NL )
   v := TVec():New( 1, 2 )
   Keep( v, a )
   OutStd( "passed", Len( a ), a[ 1 ]:x, NL )
   v := TVec():New( 3, 4 )
   b := {|| v:x * 10 }
   OutStd( "block", Eval( b ), NL )
   v := TVec():New( 5, 6 )
   p := v
   OutStd( "same", v == p, TVec():New( 5, 6 ) == v, NL )
   OutStd( "classname", TVec():New( 7, 8 ):ClassName(), NL )
   o := TBag():New()
   AAdd( o:aItems, 1 )
   OutStd( "init array", Len( o:aItems ), Len( TBag():New():aItems ), NL )
   o := TGone():New()
   OutStd( "destructor", o:Count(), o:ClassName(), NL )
   bOld := ErrorBlock( {| e | Break( e ) } )
   BEGIN SEQUENCE
      v := TVec():New( 1, "two" )
      OutStd( "error", v:Dot( TVec():New( 3, 4 ) ), NL )
   RECOVER USING oErr
      OutStd( "error", oErr:operation, oErr:description, NL )
   END SEQUENCE
   ErrorBlock( bOld )
   Ways( 3 )
   ArgsSeen( 3 )
   InitRuns( 3 )
   RETURN

// A class whose INIT does more than give values (a class variable's, here in a subclass of no variables of its own)
// stays: making its first object runs it.
STATIC PROCEDURE InitRuns( n )
   LOCAL o, i, s := 0
   FOR i := 1 TO n
      o := TTickDer():New()
      o:nX := i
      s += o:nX
   NEXT
   OutStd( "init runs", s, NL )
   RETURN

STATIC FUNCTION Tick()
   OutStd( "tick", NL )
   RETURN 7

// An object given to a function that reads its arguments as received (an ARGS function: the error's args) stays one.
STATIC PROCEDURE ArgsSeen( n )
   LOCAL p := TPt2():New( n ), bOld := ErrorBlock( {| e | Break( e ) } ), oErr
   p:x += 1
   BEGIN SEQUENCE
      Bad( p )
   RECOVER USING oErr
      OutStd( "args", ValType( oErr:args[ 1 ] ), oErr:args[ 1 ]:x, NL )
   END SEQUENCE
   ErrorBlock( bOld )
   RETURN

STATIC FUNCTION Bad( o )
   RETURN __ArgError( 3012 )

// Objects joined on ways, each in a function of its own: two swapped each pass, one of two chosen, one carried and
// left at a conditional EXIT, one object under two names, a carried value that turns into a string.
STATIC PROCEDURE Ways( n )
   Swap( n )
   Chosen( n )
   LeftAtExit( n )
   TwoNames( n )
   Turns()
   RETURN

STATIC PROCEDURE Swap( n )
   LOCAL a := TPt():New(), b := TPt():New(), t, i
   b:x := 10
   FOR i := 1 TO n
      a:x += 1
      t := a
      a := b
      b := t
      OutStd( "swap", a:x, b:x, NL )
   NEXT
   RETURN

STATIC PROCEDURE Chosen( n )
   LOCAL a := TPt2():New( n ), b := TPt2():New( n * 10 ), o := IIf( n > 0, a, b )
   OutStd( "chosen", o:x, NL )
   RETURN

STATIC PROCEDURE LeftAtExit( n )
   LOCAL p := TPt2():New( 0 ), v, i := 0
   DO WHILE .T.
      i++
      v := TPt2():New( i )
      IF i >= n + 2
         EXIT
      ENDIF
      p := v
   ENDDO
   OutStd( "exit", p:x, NL )
   RETURN

STATIC PROCEDURE TwoNames( n )
   LOCAL a := TPt():New(), b, t, i
   b := a
   FOR i := 1 TO n
      a:x := i
      OutStd( "alias", a:x, b:x, NL )
      t := TPt():New()
      a := t
      b := t
   NEXT
   RETURN

STATIC PROCEDURE Turns()
   LOCAL c := TNode():New( 1 )
   DO WHILE ValType( c ) == "O"
      OutStd( "node", c:Name(), NL )
      c := c:Next()
   ENDDO
   OutStd( "after", c, NL )
   RETURN

STATIC PROCEDURE Keep( o, a )
   AAdd( a, o )
   RETURN

CLASS TVec
   VAR x INIT 0
   VAR y INIT 0
   METHOD New( nX, nY )
   METHOD Add( o ) INLINE TVec():New( ::x + o:x, ::y + o:y )
   METHOD Scaled( k ) INLINE TVec():New( ::x * k, ::y * k )
   METHOD Dot( o ) INLINE ::x * o:x + ::y * o:y
ENDCLASS

METHOD New( nX, nY ) CLASS TVec
   ::x := nX
   ::y := nY
   RETURN Self

CLASS TPoint2
   VAR x INIT 1
   VAR y INIT 2
ENDCLASS

CLASS TPoint3 INHERIT TPoint2
   VAR z INIT 3
   VAR w
   METHOD Sum() INLINE ::x + ::y + ::z
ENDCLASS

CLASS TBag
   VAR aItems INIT {}
ENDCLASS

CLASS TGone
   METHOD Count() INLINE nGone
   DESTRUCTOR Bye()
ENDCLASS

METHOD Bye() CLASS TGone
   nGone++
   RETURN NIL

CLASS TPt
   VAR x INIT 0
ENDCLASS

CLASS TPt2
   VAR x INIT 0
   METHOD New( n )
ENDCLASS

METHOD New( n ) CLASS TPt2
   ::x := n
   RETURN Self

CLASS TTickBase
   VAR nX INIT 1
ENDCLASS

CLASS TTickDer INHERIT TTickBase
   CLASS VAR nK INIT Tick()
ENDCLASS

CLASS TNode
   VAR n INIT 0
   METHOD New( n )
   METHOD Name() INLINE "N" + LTrim( Str( ::n ) )
   METHOD Next() INLINE IIf( ::n < 3, TNode():New( ::n + 1 ), "done" )
ENDCLASS

METHOD New( n ) CLASS TNode
   ::n := n
   RETURN Self

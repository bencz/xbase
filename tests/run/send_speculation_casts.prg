// A send speculated on its receiver's class (speculate-sends: a loop versioned on one class, a send tested on each of
// the classes that answer it with methods of their own) reaches what the class answers only for an object seen as
// itself: a cast (o:TParent, the object seen as an ancestor) answers what that class answers, so the test that leads
// to a class's members fails for it (object.is), and the send answers it. An ABSTRACT ancestor (which no test counts:
// it makes no objects) and an ancestor of its own seen through a cast, in a loop and in sends of several classes;
// classes that share a method (one test for them), a value that is no object, a method too big for the chain.
// -O2 prints as -O0, as does the reference.
#define NL Chr( 10 )

PROCEDURE Main()
   LOCAL o := &( "TM():New()" ), oc, i, n := 0, a, x
   oc := o:TA
   FOR i := 1 TO 3
      n += oc:Val()
   NEXT
   OutStd( "loop cast", n, NL )
   n := 0
   FOR i := 1 TO 3
      n += o:Val()
   NEXT
   OutStd( "loop itself", n, NL )
   a := { &( "TP1():New()" ), &( "TP2():New()" ), &( "TP3():New()" ) }
   a := { a[ 1 ], a[ 2 ], a[ 3 ], a[ 2 ]:TP1, a[ 3 ]:TP1 }
   n := 0
   FOR EACH x IN a
      n += x:Area()
      OutStd( "", x:Area() )
   NEXT
   OutStd( NL, "polymorphic", n, NL )
   a := { &( "TP4():New()" ), &( "TP5():New()" ), &( "TP1():New()" ), 7, &( "TP2():New()" ) }
   n := 0
   FOR EACH x IN a                  // TP4 and TP1 share TP1's Area, TP5 and TP2 TP2's: one test each pair
      n += Area( x )
   NEXT
   OutStd( "shared methods", n, NL )
   n := 0
   FOR EACH x IN { &( "TBig():New()" ), &( "TP1():New()" ) }
      n += x:Weigh()                // TBig's Weigh is too big to inline: the send stays the runtime's
   NEXT
   OutStd( "big method", n, NL )
   RETURN

// x:Area(), -1 for a value that answers no Area (a number).
STATIC FUNCTION Area( x )
   LOCAL bOld := ErrorBlock( {| e | Break( e ) } ), n := -1
   BEGIN SEQUENCE
      n := x:Area()
   END SEQUENCE
   ErrorBlock( bOld )
   RETURN n

ABSTRACT CLASS TA
   METHOD Val() INLINE 1
ENDCLASS

CLASS TM INHERIT TA
   METHOD Val() INLINE 100
ENDCLASS

CLASS TP1
   METHOD Area() INLINE 10
   METHOD Weigh() INLINE 1
ENDCLASS

CLASS TP2 INHERIT TP1
   METHOD Area() INLINE 20
ENDCLASS

CLASS TP3 INHERIT TP1
   METHOD Area() INLINE 30
ENDCLASS

CLASS TP4 INHERIT TP1
ENDCLASS

CLASS TP5 INHERIT TP2
ENDCLASS

CLASS TBig
   METHOD Weigh()
ENDCLASS

METHOD Weigh() CLASS TBig
   LOCAL n := 0, i
   FOR i := 1 TO 5
      n += i * 3
      IF n > 20
         n -= 2
      ENDIF
      n += Len( Str( i ) ) + Len( LTrim( Str( n ) ) ) + Asc( "A" ) - 65 + Int( n / 7 )
   NEXT
   RETURN n

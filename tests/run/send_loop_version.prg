// A loop whose sends to a receiver made outside it (by a macro: its class not known) all reach members of one class is
// versioned whole on that class (speculate-sends): one test before the loop, a copy with every send resolved (Self's
// sends of the methods inlined there too), the original with the sends kept, which an object of another class takes
// (here one that answers only the messages the loop reaches for it). The values the loop leaves (a sum, the last value,
// a counter at EXIT, a variable the methods assign) are the same after either copy; a nested loop, an error
// substituted, a loop inside BEGIN SEQUENCE (not versioned), a loop that sends to three values of three classes. -O2
// prints as -O0, as does the reference.
#define NL Chr( 10 )

PROCEDURE Main()
   LOCAL o1 := &( "TOne():New()" ), o2 := &( "TTwo():New()" ), o3 := &( "TThree():New()" ), i, n := 0
   Exercise( &( "TOne():New()" ), .T. )
   Exercise( &( "TOther():New()" ), .F. )
   FOR i := 1 TO 10          // three receivers, each of its own class: one copy each, not one per combination
      n += o1:OnlyOne() + o2:OnlyTwo() + o3:OnlyThree() + o1:OnlyOne()
   NEXT
   OutStd( "receivers", n, NL )
   RETURN

STATIC PROCEDURE Exercise( o, lOne )
   LOCAL i, j, n := 0, nLast := 0, nAt := 0, bOld, oErr, x
   FOR i := 1 TO 100
      n += o:Get() + o:Twice( i ) + o:nBase
      IF lOne
         n += o:OnlyOne()
      ENDIF
      nLast := o:Twice( i )
      o:Limit := Int( i % 7 )
   NEXT
   OutStd( o:ClassName(), "sum", n, nLast, o:nLimit, NL )
   FOR i := 1 TO 100
      IF o:Twice( i ) > 50 .OR. ( lOne .AND. o:OnlyOne() > 99 )
         nAt := i
         EXIT
      ENDIF
      o:nBase++
   NEXT
   OutStd( o:ClassName(), "exit", nAt, o:nBase, NL )
   n := 0
   FOR i := 1 TO 10
      FOR j := 1 TO 10
         n += o:Twice( j ) - o:Get() + iif( lOne, o:OnlyOne(), 0 )
      NEXT
   NEXT
   OutStd( o:ClassName(), "nested", n, NL )
   bOld := ErrorBlock( {| e | iif( e:genCode == 5, -1, 0 ) } )   // division by zero gives -1
   n := 0
   FOR i := 0 TO 4
      n += o:Ratio( i ) + iif( lOne, o:OnlyOne(), 0 )
   NEXT
   ErrorBlock( bOld )
   OutStd( o:ClassName(), "error", n, NL )
   bOld := ErrorBlock( {| e | Break( e ) } )
   BEGIN SEQUENCE
      n := 0
      FOR i := 1 TO 10
         n += o:Twice( i ) + iif( lOne, o:OnlyOne(), 0 )
         IF i == 5
            x := o:Missing()
         ENDIF
      NEXT
   RECOVER USING oErr
      n := "error " + oErr:description
   END SEQUENCE
   ErrorBlock( bOld )
   OutStd( o:ClassName(), "sequence", n, NL )
   RETURN

CLASS TOne
   VAR nBase INIT 1
   VAR nLimit INIT 0
   METHOD Get() INLINE ::nBase * 2
   METHOD Twice( x ) INLINE x + x
   METHOD Ratio( x ) INLINE 10 / x
   METHOD OnlyOne() INLINE ::nBase + 1
   ASSIGN Limit( x ) INLINE ::nLimit := x * 10
   METHOD Missing() INLINE ::NoSuchMessage()
ENDCLASS

CLASS TOther
   VAR nBase INIT 5
   VAR nLimit INIT 0
   METHOD Get() INLINE 7
   METHOD Twice( x ) INLINE x - 1
   METHOD Ratio( x ) INLINE x
   ASSIGN Limit( x ) INLINE ::nLimit := x
   METHOD Missing() INLINE 0
ENDCLASS

CLASS TTwo
   METHOD OnlyTwo() INLINE 20
ENDCLASS

CLASS TThree
   METHOD OnlyThree() INLINE 300
ENDCLASS

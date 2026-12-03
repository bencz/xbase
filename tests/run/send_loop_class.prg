// Sends in a loop to a receiver made outside it (by a macro: its class not known) are versioned on the one class that
// answers every message the loop sends it (speculate-sends): an object of that class takes the resolved members, one of
// another class (here one that answers only the messages the loop reaches for it) the dispatched sends; -O2 prints as
// -O0.
PROCEDURE Main()
   OutStd( Run( &( "TDeep():New()" ), .T. ), Chr( 10 ) )
   OutStd( Run( &( "TOther():New()" ), .F. ), Chr( 10 ) )
RETURN

STATIC FUNCTION Run( o, lDeep )
   LOCAL i, n := 0
   FOR i := 1 TO 1000
      n += o:Depth() + o:v0
      IF lDeep
         n += o:vDeep
      ENDIF
      o:v0 := i % 5
   NEXT
RETURN n

CLASS TBase
   VAR v0 INIT 0
   METHOD Depth() INLINE 1
ENDCLASS

CLASS TDeep INHERIT TBase
   VAR vDeep INIT 10
   METHOD Depth() INLINE ::Super:Depth() + 2
ENDCLASS

CLASS TOther
   VAR v0 INIT 100
   METHOD Depth() INLINE 7
ENDCLASS

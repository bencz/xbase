// The types a STATIC may hold, as its module's stores give them: each read must take every value any of them stores.
// A STATIC read before its first store (NIL), one an initializer gives a number and another function a string, one a
// codeblock changes, one passed by reference and changed through it, a FOR EACH variable, one a += appends to, one an
// error handler gives the value of an operation that failed, one whose initializer has SET DECIMALS' decimals.
STATIC s_xLate
STATIC s_nMixed := 1
STATIC s_nSum := 0
STATIC s_xByRef := 5
STATIC s_xEach := 0
STATIC s_cText := "a"
STATIC s_xFailed := 10
STATIC s_nQuarter := 10 / 4

PROCEDURE Main()
   LOCAL i, bOld
   ? "late:", ValType( s_xLate ), Late()
   ? "mixed:", Mixed( 3 ), Mixed( 0 ), Mixed( 2 )
   AEval( { 1, 2.5, 3 }, {| x | s_nSum += x } )
   ? "block:", s_nSum, s_nSum * 2
   SetTo( @s_xByRef )
   ? "byref:", ValType( s_xByRef ), s_xByRef
   FOR EACH s_xEach IN { "x", 2, .T. }
      ? "each:", ValType( s_xEach )
   NEXT
   ? "after each:", s_xEach
   FOR i := 1 TO 3
      s_cText += "b"
   NEXT
   ? "append:", s_cText, Len( s_cText )
   bOld := ErrorBlock( {| e | "substituted" } )
   s_xFailed := s_xFailed + {}
   ErrorBlock( bOld )
   ? "failed:", ValType( s_xFailed ), s_xFailed
   ? "quarter:", s_nQuarter, s_nQuarter * 2
RETURN

STATIC FUNCTION Late()
   s_xLate := 7
   s_xLate := s_xLate * 6
RETURN s_xLate

// Numbers until a zero turns it into a string, which the next call reads.
STATIC FUNCTION Mixed( n )
   IF n == 0
      s_nMixed := "text"
      RETURN s_nMixed
   ENDIF
   IF ValType( s_nMixed ) == "C"
      RETURN s_nMixed + LTrim( Str( n ) )
   ENDIF
   s_nMixed := s_nMixed * n + 1
RETURN s_nMixed

STATIC PROCEDURE SetTo( x )
   x := "by reference"
RETURN

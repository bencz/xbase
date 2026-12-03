// MemoEdit()'s user function, as Clipper's (checked against CA-Clipper 5.3): its calls (ME_INIT until it gives 0,
// ME_UNKEY and ME_UNKEYX for the keys left to it, with the line and the column; ME_IDLE comes only when no key waits,
// and here the keys all wait in the input), and what it gives back (a key's action, ME_IGNORE, ME_WORDRIGHT,
// ME_BOTTOMRIGHT, the default action), and a user function .F. (the text shown, given back at once).
#include "inkey.ch"
#include "memoedit.ch"
#define NL Chr( 10 )
STATIC nInits := 0
PROCEDURE Main()
   LOCAL c
   SetColor( "W/B,N/W" )
   CLS
   c := MemoEdit( "one two three" + Chr( 13 ) + Chr( 10 ) + "four five", 2, 2, 8, 30, .T., "MemoUdf" )
   OutStd( "result", StrTran( c, Chr( 13 ) + Chr( 10 ), "|" ), NL )
   c := MemoEdit( "shown", 10, 2, 12, 30, .T., .F. )
   OutStd( "false", c, Row(), Col(), NL )
RETURN

FUNCTION MemoUdf( nMode, nLine, nCol )
   LOCAL nKey := LastKey(), nResult := ME_DEFAULT
   OutStd( "udf", nMode, nLine, nCol, IIf( nMode == ME_INIT, 0, nKey ), NL )
   DO CASE
   CASE nMode == ME_INIT
      nResult := IIf( ++nInits == 1, ME_TOGGLESCROLL, IIf( nInits == 2, ME_TOGGLESCROLL, ME_DEFAULT ) )
   CASE nMode == ME_IDLE
   CASE nKey == K_F2
      nResult := ME_WORDRIGHT
   CASE nKey == K_F3
      nResult := ME_BOTTOMRIGHT
   CASE nKey == K_F4
      nResult := ME_IGNORE
   CASE nKey == K_ALT_X
      nResult := K_CTRL_W
   ENDCASE
RETURN nResult

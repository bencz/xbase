// MemoEdit()'s keys whose codes Clipper gives to two keys, and its cuts, as Clipper's (checked against CA-Clipper 5.3,
// screen by screen): Ctrl+A and Ctrl+F typed (words) against Home and End, Ctrl+B typed (the paragraph cut again)
// against Ctrl+Right, Ctrl+Left; Del joining two lines where the cut comes before the cursor (the cursor on its
// character); Ctrl+B after a line was shortened; Backspace over a tab; word wrap turned off by the user function
// (the text not cut); a window of one cell.
#include "memoedit.ch"
#define NL Chr( 10 )
STATIC nInits := 0
PROCEDURE Main()
   SetColor( "W/B,N/W" )
   CLS
   Set( _SET_INSERT, .F. )
   Out( "words", MemoEdit( "one two three four", 2, 2, 8, 30, .T. ) )
   Out( "reform", MemoEdit( "aaa bbb ccc ddd eee fff", 2, 2, 8, 30, .T., , 10 ) )
   Out( "join", MemoEdit( "abc def" + Chr( 13 ) + Chr( 10 ) + "ghijkl", 2, 2, 8, 30, .T., , 10 ) )
   Out( "tab", MemoEdit( "a" + Chr( 9 ) + "b", 2, 2, 8, 30, .T. ) )
   Out( "nowrap", MemoEdit( "aaaa bbbb cccc dddd eeee ffff", 2, 2, 8, 30, .T., "WrapOff", 10 ) )
   CLS
   Out( "cell", MemoEdit( "abc", 5, 5, 5, 5, .T. ) )
RETURN

FUNCTION WrapOff( nMode )
RETURN IIf( nMode == ME_INIT .AND. ++nInits == 1, ME_TOGGLEWRAP, ME_DEFAULT )

STATIC PROCEDURE Out( cCase, x )
   x := StrTran( StrTran( StrTran( x, Chr( 13 ), "<CR>" ), Chr( 10 ), "<LF>" ), Chr( 141 ), "<SCR>" )
   x := StrTran( x, Chr( 9 ), "<TAB>" )
   OutStd( cCase, x, Row(), Col(), NL )
   @ 22, 0 SAY PadR( cCase, 10 )
RETURN

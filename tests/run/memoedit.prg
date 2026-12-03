// MemoEdit(), as Clipper's (checked against CA-Clipper 5.3, screen by screen): browsing (Up and Down move the text,
// PgDn, Right, Esc gives the text back as it was), editing (overstrike, Ins and the scoreboard's mark, Down past a
// line's end, Ctrl+W gives the lines back with soft returns where long lines were cut), Esc after a change (the
// scoreboard's question, n goes on, y gives the text back), word wrap while typing (a soft return), Enter, the keys
// past a line's end (blanks up to the cursor), Home, End, Left at a line's start, Tab in overstrike, Del at a line's
// end (the paragraph cut again), PgUp, PgDn, Ctrl+Home, Ctrl+End, Ctrl+PgDn, Ctrl+T; a tab kept in the text.
#include "set.ch"
#define NL Chr( 10 )
PROCEDURE Main()
   LOCAL c, i
   SetColor( "W/B,N/W" )
   CLS
   Set( _SET_INSERT, .F. )
   c := "First line" + Chr( 13 ) + Chr( 10 ) + ;
        "A long paragraph that goes on and on past the edge of the window to wrap" + Chr( 13 ) + Chr( 10 ) + ;
        "Tab" + Chr( 9 ) + "here" + Chr( 13 ) + Chr( 10 ) + Chr( 13 ) + Chr( 10 ) + "After blank"
   FOR i := 1 TO 12
      c += Chr( 13 ) + Chr( 10 ) + "Line " + LTrim( Str( i ) )
   NEXT
   @ 1, 1 TO 9, 31
   SetPos( 20, 5 )
   Out( "browse", MemoEdit( c, 2, 2, 8, 30, .F. ) == c )
   Out( "edit", MemoEdit( "abc def" + Chr( 13 ) + Chr( 10 ) + "ghi", 2, 2, 8, 30, .T. ) )
   Out( "abort", MemoEdit( "abc def", 2, 2, 8, 30, .T. ) )
   CLS
   Set( _SET_INSERT, .F. )
   @ 1, 1 TO 9, 21
   Out( "wrap", MemoEdit( "", 2, 2, 8, 20, .T. ) )
   c := ""
   FOR i := 1 TO 12
      c += "line " + LTrim( Str( i ) ) + IIf( i % 3 == 0, " longer text here", "" ) + Chr( 13 ) + Chr( 10 )
   NEXT
   c += "end"
   CLS
   Out( "keys", MemoEdit( c, 2, 2, 6, 20, .T. ) )
   c := "A long paragraph that goes on and on past the edge of the window to wrap here" + Chr( 13 ) + Chr( 10 ) + ;
        "second"
   CLS
   Out( "load", MemoEdit( c, 2, 2, 8, 20, .T. ) )
   Out( "first", MemoEdit( c, 2, 2, 8, 20, .T. ) )
   Out( "words", MemoEdit( "alpha beta gamma" + Chr( 13 ) + Chr( 10 ) + "delta", 2, 2, 8, 20, .T. ) )
   Out( "tab", MemoEdit( "a" + Chr( 9 ) + "b c", 2, 2, 8, 20, .T. ) )
RETURN

STATIC PROCEDURE Out( cCase, x )
   IF ValType( x ) == "C"
      x := StrTran( StrTran( StrTran( x, Chr( 13 ), "<CR>" ), Chr( 10 ), "<LF>" ), Chr( 141 ), "<SCR>" )
      x := StrTran( x, Chr( 9 ), "<TAB>" )
   ENDIF
   OutStd( cCase, x, Row(), Col(), NL )
   @ 22, 0 SAY PadR( cCase, 10 )
RETURN

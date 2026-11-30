// The console's Chr(8), as Clipper's (checked against CA-Clipper 5.3): a column back, that column blanked in the
// selected color; from a line's start to the last column of the line before; at the top left, nothing. The cells shown
// as character/attribute. Then xbase's own: Chr(8) back over both columns of a wide character, a combining mark right
// after it going on no character; ACCEPT's Backspace taking back a wide character, and a character with its mark.
#define NL Chr( 10 )

PROCEDURE Main()
   LOCAL i, s, t, k, x
   CLS
   QQOut( "abc" + Chr( 8 ) )
   OutStd( "end:", Row(), Col(), NL )
   ? "xyz" + Chr( 8 ) + Chr( 8 ) + "q"
   SetPos( 2, 0 )
   QQOut( "abcdef" )
   SetPos( 3, 0 )
   SetColor( "R/B" )
   QQOut( Chr( 8 ) )
   OutStd( "at 0:", Row(), Col(), NL )
   SetPos( 2, 3 )
   QQOut( Chr( 8 ) + Chr( 8 ) )
   OutStd( "two:", Row(), Col(), NL )
   SetPos( 0, 0 )
   QQOut( Chr( 8 ) + "T" )
   OutStd( "top:", Row(), Col(), NL )
   FOR i := 0 TO 3
      s := SaveScreen( i, 0, i, 79 )
      t := ""
      FOR k := 1 TO 8 * 2 STEP 2
         t += SubStr( s, k, 1 ) + "/" + LTrim( Str( Asc( SubStr( s, k + 1, 1 ) ) ) ) + " "
      NEXT
      t += SubStr( s, 159, 1 ) + "/" + LTrim( Str( Asc( SubStr( s, 160, 1 ) ) ) )
      OutStd( Str( i, 2 ) + "|" + t + NL )
   NEXT
   SetColor( "" )
   CLS
   ? "日本" + Chr( 8 ) + "x"
   ? "ef" + Chr( 8 ) + Chr( 0xCC ) + Chr( 0x81 )
   KEYBOARD "a日" + Chr( 8 ) + "b" + "e" + Chr( 0xCC ) + Chr( 0x81 ) + Chr( 8 ) + "c" + Chr( 13 )
   ACCEPT TO x
   OutStd( "accept", x, Len( x ), NL )
RETURN

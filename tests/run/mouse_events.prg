// The mouse's reports in the standard input (mouse_events.in, read with the Dump driver, which has a mouse), each group
// ended by "|" and the whole by "!": SGR's presses and releases of the left and right buttons, with MRow() and MCol()
// the cell of the event Inkey() took (later reports already read do not change them); a second press of the left
// button in the same cell within the double-click time as K_LDBLCLK (a third as a press again, one in another cell as
// a press); moves right after one another as one move, at the last cell (a drag's too); the middle button and the
// wheel and the buttons past the fifth (SGR's 128 on) as no event; X10's reports (a release naming no button: the one
// down; a cell past the screen brought within it). Then the event masks: NextKey() finding
// an event of its mask past others, which stay; Inkey() with INKEY_KEYBOARD dropping the mouse's events before a key,
// the next event after it; MLeftDown() and MRightDown() as the last report left them.
#include "inkey.ch"

#define NL Chr( 10 )

PROCEDURE Main()
   LOCAL n, c := ""

   MDblClk( 60000 ) // two reads of the input a moment apart are within it, however slow the machine
   OutStd( "present", MPresent(), NL )
   DO WHILE ( n := Inkey( 0, INKEY_ALL ) ) != Asc( "!" )
      IF n == Asc( "|" )
         OutStd( c + NL )
         c := ""
      ELSEIF n >= K_MOUSEMOVE .AND. n <= K_RDBLCLK
         c += " " + LTrim( Str( n ) ) + "@" + LTrim( Str( MRow() ) ) + "," + LTrim( Str( MCol() ) )
      ELSE
         c += " " + LTrim( Str( n ) )
      ENDIF
   ENDDO
   OutStd( "next lup", NextKey( INKEY_LUP ), "next all", NextKey( INKEY_ALL ), NL )
   OutStd( "keyboard", Inkey( 0, INKEY_KEYBOARD ), "after", Inkey( 0.1, INKEY_ALL ), ;
      "then", Inkey( 0.1, INKEY_ALL ), NL )
   OutStd( "down", MLeftDown(), MRightDown(), NL )
RETURN

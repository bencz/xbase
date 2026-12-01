// The Windows console's events, as the gt library's ConsoleKeys translates them, made keys by the runtime's decoder
// (term_console_keys.rt: a driver whose input is that translation of events it makes): characters (with Shift, with
// AltGr), the keys of their own with modifiers (Alt with the gray Home; the keypad's Home with Alt types a code: no
// key), Enter alone and with Ctrl, Escape, Shift+Tab, Backspace, Ctrl+C, Alt with letters and digits by their keys
// (a Cyrillic layout's Alt+F, AZERTY's Alt+1, Ctrl+Alt with a letter: Alt's), a key repeated; the mouse's left button
// pressed, dragged and let go, the right one pressed and let go (where: MRow(), MCol()); the wheel, no event. The
// console's text (??) written on the screen as with any driver, read back from it.
#include "inkey.ch"

PROCEDURE Main()
   LOCAL n

   SET EVENTMASK TO INKEY_ALL
   DO WHILE ( n := Inkey( 0.5 ) ) != 0 // the driver's screen shows nothing: the standard output
      OutStd( LTrim( Str( n ) ) )
      IF n >= K_MOUSEMOVE .AND. n <= K_RDBLCLK
         OutStd( "@" + LTrim( Str( MRow() ) ) + "," + LTrim( Str( MCol() ) ) )
      ENDIF
      OutStd( " " )
   ENDDO
   // The console's text goes on the screen at the cursor (this driver shows none of it): read back from there.
   SetPos( 5, 3 )
   ?? "seen"
   OutStd( Chr( 10 ) + "console text", Row(), Col(), SaveScreen( 5, 3, 5, 6 ) == "s" + Chr( 7 ) + "e" + Chr( 7 ) + ;
      "e" + Chr( 7 ) + "n" + Chr( 7 ) )
RETURN

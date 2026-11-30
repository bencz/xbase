// The VT driver's screen and keys in a pseudo-terminal (vt_keys.script). The screen: colors as SGR's (bright
// backgrounds with SetBlink( .F. ), then, after "b", blinking with SetBlink( .T. )), a wide character and a combining
// mark, the control characters as DOS's pictures, a C1 control as U+FFFD, a box, the cursor's shapes and its hiding,
// held updates (DispBegin()), the title (a C1 control in it left out). The keys as a terminal sends them: the cursor
// keys (CSI and SS3), with Ctrl, Alt and Shift, the function keys, Alt with a key as Escape and the key, Backspace (the
// terminal's erase byte, DEL) and Ctrl+Backspace (BS), Enter (CR) and Ctrl+Enter (LF), the control keys that a
// terminal's line discipline would take (Ctrl+C, Ctrl+Z, Ctrl+S, Ctrl+Q, Ctrl+\), Shift+Tab, a UTF-8 character's
// bytes, bracketed paste (its end coming late), a lone Escape (after its wait), two Escapes, the start of a sequence
// whose rest comes after its wait (Alt and the byte, then the rest as keys). "q" ends it.
#include "inkey.ch"
#include "setcurs.ch"

PROCEDURE Main()
   LOCAL n, c := "", nRow := 9

   SET WINDOW TITLE TO "vt keys" + Chr( 0xC2 ) + Chr( 0x9C ) + "!"
   CLS
   @ 0, 0 SAY "bright" COLOR "W+/B"
   SetBlink( .F. )
   @ 0, 10 SAY "bg" COLOR "N/W*"
   @ 0, 15 SAY "blink" COLOR "GR+/R*"
   @ 1, 0 SAY "宽 e" + Chr( 0xCC ) + Chr( 0x81 ) + " " + Chr( 1 ) + Chr( 16 ) + Chr( 30 ) + Chr( 127 ) + ;
      Chr( 0xC2 ) + Chr( 0x90 )
   DispBox( 2, 0, 4, 10, 1 )
   DispBegin()
   @ 3, 2 SAY "held"
   DispEnd()
   SetCursor( SC_INSERT )
   @ 6, 0 SAY "keys:"
   DO WHILE ( n := Inkey( 0 ) ) != Asc( "q" )
      IF n == Asc( "b" )
         SetBlink( .T. )
         LOOP
      ENDIF
      IF n == K_F10
         SetCursor( SC_NONE )
         @ 7, 0 SAY "no cursor"
         LOOP
      ENDIF
      c += " " + LTrim( Str( n ) )
      IF Len( c ) > 34
         @ nRow++, 0 SAY c
         c := ""
      ENDIF
      @ 6, 6 SAY PadR( c, 34 )
   ENDDO
   @ nRow, 0 SAY c
RETURN

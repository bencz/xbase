// The mouse in a pseudo-terminal (vt_mouse.script): MPresent() .T.; the terminal's SGR reports as Inkey()'s events
// with MRow() and MCol() the event's cell; a drag followed by MLeftDown(), MRow() and MCol() alone, which read the
// terminal without waiting, also while the keys typed meanwhile fill the typeahead (those past it lost) and with SET
// TYPEAHEAD TO 0 (after "T"); a double click; the event mask leaving the mouse's events out by default.
#include "inkey.ch"
#include "set.ch"

PROCEDURE Main()
   LOCAL n, nRow := 3, nKeys := 0

   CLS
   @ 0, 0 SAY "present " + IIf( MPresent(), "yes", "no" )
   @ 1, 0 SAY "ready"
   DO WHILE ( n := Inkey( 0, INKEY_ALL ) ) != Asc( "q" )
      IF n == Asc( "T" )
         Set( _SET_TYPEAHEAD, 0 )
         @ 1, 10 SAY "typeahead 0"
         LOOP
      ENDIF
      IF n < K_MOUSEMOVE
         @ 1, 25 SAY "keys " + LTrim( Str( ++nKeys ) )
         LOOP
      ENDIF
      @ nRow++, 0 SAY PadR( LTrim( Str( n ) ) + " at " + LTrim( Str( MRow() ) ) + "," + LTrim( Str( MCol() ) ), 15 )
      IF nRow > 14
         nRow := 3
      ENDIF
      IF n == K_LBUTTONDOWN .AND. MRow() == 5 .AND. MCol() == 5
         @ 1, 0 SAY "dragging"
         DO WHILE MLeftDown()
            @ 2, 0 SAY PadR( "drag " + LTrim( Str( MRow() ) ) + "," + LTrim( Str( MCol() ) ), 20 )
         ENDDO
         @ 2, 0 SAY PadR( "dropped " + LTrim( Str( MRow() ) ) + "," + LTrim( Str( MCol() ) ), 20 )
      ENDIF
   ENDDO
   @ 15, 0 SAY "keys only: " + LTrim( Str( Inkey( 0 ) ) )
RETURN

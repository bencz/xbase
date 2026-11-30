// The terminal's size in a pseudo-terminal (vt_resize.script): MaxRow() and MaxCol() follow it from the start; a
// resize while the program is still in line mode comes as K_RESIZE with the new size; once the program has the whole
// terminal, each resize comes as K_RESIZE too, the cells that still fit kept, and the program draws itself again from
// MaxRow() and MaxCol(). SetMode() of another size is refused (a terminal keeps its own), of the size it has accepted.
// The mouse's bounds become the whole new screen.
#include "inkey.ch"

PROCEDURE Main()
   LOCAL n

   ? "lines", MaxRow(), MaxCol()
   n := Inkey( 0 )
   ? "key", n, MaxRow(), MaxCol()
   ? "setmode", SetMode( 30, 100 ), SetMode( MaxRow() + 1, MaxCol() + 1 ), MaxRow(), MaxCol()
   Inkey( 0 )
   MSetBounds( 1, 1, 3, 3 )
   Draw()
   DO WHILE ( n := Inkey( 0 ) ) != Asc( "q" )
      IF n == K_RESIZE
         Draw()
      ENDIF
   ENDDO
RETURN

STATIC PROCEDURE Draw()
   CLS
   DispBox( 0, 0, MaxRow(), MaxCol(), 1 )
   MSetPos( 99, 99 )
   @ 1, 1 SAY "size " + LTrim( Str( MaxRow() + 1 ) ) + "x" + LTrim( Str( MaxCol() + 1 ) )
   @ 2, 1 SAY "mouse " + LTrim( Str( MRow() ) ) + "," + LTrim( Str( MCol() ) )
RETURN

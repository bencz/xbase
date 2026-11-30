// Scrolls of the whole screen in a pseudo-terminal (vt_scroll.script), which the VT driver makes with the terminal's
// own scroll and then draws the rows that changed: the console's lines past the bottom row once the program has the
// whole terminal, Scroll() of the whole screen up and down by some rows, by all of them and by more, and a scroll of a
// part of the screen (drawn as its cells). Then an update held by DispBegin(), shown only at DispEnd().
PROCEDURE Main()
   LOCAL n

   CLS
   FOR n := 0 TO MaxRow()
      @ n, 0 SAY "row " + LTrim( Str( n ) ) COLOR IIf( n % 2 == 0, "W+/B", "N/W" )
   NEXT
   SetPos( MaxRow(), 10 )
   FOR n := 1 TO 3
      ? "line", n
   NEXT
   Inkey( 0 )
   Scroll( 0, 0, MaxRow(), MaxCol(), -2 )
   Inkey( 0 )
   Scroll( 0, 0, MaxRow(), MaxCol(), 2 )
   Scroll( 2, 5, 4, 15, 1 )
   Inkey( 0 )
   Scroll( 0, 0, MaxRow(), MaxCol(), MaxRow() + 5 )
   @ 1, 1 SAY "after all"
   Inkey( 0 )
   DispBegin()
   @ 3, 1 SAY "held back"
   Inkey( 0 )
   DispEnd()
   Inkey( 0 )
RETURN

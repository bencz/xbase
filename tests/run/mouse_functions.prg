// The mouse's functions. As CA-Clipper 5.3's: MDblClk() 168 at the start, returning the time after the call (a
// negative one 0, a fraction cut, another value no change); MSetCursor() .F. at the start, a value not logical no
// change; MSetPos() kept within the screen; MSetBounds() keeping the position within them (MSetPos() too), with a top
// below the bottom changing nothing, all omitted the whole screen again; MSaveState() and MRestState() the position,
// the visibility and the bounds; NIL from MSetPos(), MSetBounds() and MRestState(). xbase's own, where Clipper's
// differs: a negative position as 0 (Clipper's wraps to the last cell), a fraction cut (Clipper's gives 0), the
// omitted bounds as 0, 0, MaxRow(), MaxCol() (Clipper's leaves partial bounds out), bounds kept within the screen
// (Clipper's lets the mouse past it), a string MSaveState() did not make changing nothing (Clipper's halts), the
// bounds the whole screen again after SetMode(). MShow() and MHide() (llibg.ch's in Clipper): the pointer shown and
// hidden, the shape before the call (LLM_CURSOR_ARROW, -1, at the start), a position in cells. With MDblClk( 0 ) two
// presses in one cell are two presses (mouse_functions.in).
#include "inkey.ch"

#define NL Chr( 10 )

PROCEDURE Main()
   LOCAL c

   OutStd( "dblclk", MDblClk(), MDblClk( 300 ), MDblClk(), NL )
   OutStd( "dbl", MDblClk( 0 ), MDblClk(), MDblClk( -5 ), MDblClk( "x" ), MDblClk( 2.7 ), MDblClk(), NL )
   OutStd( "row col", MRow(), MCol(), NL )
   OutStd( "cursor", MSetCursor(), MSetCursor( .F. ), MSetCursor(), MSetCursor( .T. ), MSetCursor( 1 ), ;
      MSetCursor(), NL )
   MSetCursor( .F. )
   MSetPos( 5, 7 )
   OutStd( "setpos", MRow(), MCol(), NL )
   c := MSaveState()
   OutStd( "save", ValType( c ), NL )
   MSetBounds( 2, 3, 10, 20 )
   MSetPos( 15, 30 )
   OutStd( "bounded", MRow(), MCol(), NL )
   MSetPos( 0, 0 )
   OutStd( "bounded0", MRow(), MCol(), NL )
   MRestState( c )
   OutStd( "restored", MRow(), MCol(), MSetCursor(), NL )
   MSetPos( 15, 30 )
   OutStd( "after restore bounds", MRow(), MCol(), NL )
   MSetPos( 30, 100 )
   OutStd( "outside", MRow(), MCol(), NL )
   MSetBounds( 2, 3, 10, 20 )
   MSetBounds()
   MSetPos( 15, 30 )
   OutStd( "bounds reset", MRow(), MCol(), NL )
   MSetBounds( 10, 10, 5, 5 )
   MSetPos( 7, 7 )
   OutStd( "bounds swapped", MRow(), MCol(), NL )
   OutStd( "nil", MSetPos( 1, 1 ), MSetBounds(), MRestState( c ), NL )
   MSetPos( -3, -4 )
   OutStd( "negative", MRow(), MCol(), NL )
   MSetPos( 3.7, 4.2 )
   OutStd( "fraction", MRow(), MCol(), NL )
   MSetBounds( 5 )
   MSetPos( 1, 1 )
   OutStd( "top only", MRow(), MCol(), NL )
   MSetPos( 30, 100 )
   OutStd( "top only far", MRow(), MCol(), NL )
   MSetBounds( 0, 0, 100, 200 )
   MSetPos( 60, 150 )
   OutStd( "bounds large", MRow(), MCol(), NL )
   MSetBounds( 3, 3, 6, 6 )
   MRestState( "abc" )
   MRestState( c + " 1" )
   MSetPos( 0, 0 )
   OutStd( "bad state", MRow(), MCol(), NL )
   SetMode( 30, 90 )
   MSetPos( 28, 88 )
   OutStd( "mode", MRow(), MCol(), NL )
   OutStd( "show", MShow(), MSetCursor(), MShow( -9 ), MShow(), MShow( 3 ), MShow(), NL )
   OutStd( "hide", MHide(), MSetCursor(), NL )
   OutStd( "show at", MShow( 12, 4 ), MRow(), MCol(), MShow( 1, 1, .T. ), MRow(), MCol(), NL )
   MDblClk( 0 )
   OutStd( "events", Inkey( 0, INKEY_ALL ), Inkey( 0, INKEY_ALL ), Inkey( 0, INKEY_ALL ), Inkey( 0, INKEY_ALL ), NL )
RETURN

// Alt+C from the device (set_cancel.in: CSI 99 ; 3 u, as a terminal sends it with its keys named by code). While
// SetCancel() is off it is a key like another (302); with a block SetKey() gave it, it is a key too, whose block a wait
// state runs; else it ends the program as Clipper's does: "Cancelled at: SUB (line)" after a blank line on the
// standard error (set_cancel.err), exit code 1 (set_cancel.rc). SetCancel() and Set( _SET_CANCEL ) are one setting,
// .T. at the start.
#include "inkey.ch"
#include "set.ch"

#define NL Chr( 10 )

PROCEDURE Main()
   LOCAL x

   OutStd( "cancel", SetCancel(), Set( _SET_CANCEL ), SetCancel( .F. ), Set( _SET_CANCEL ), NL )
   OutStd( "off", Inkey( 0 ), NL )
   Set( _SET_CANCEL, .T. )
   SetKey( K_ALT_C, {|| OutStd( "block", NL ) } )
   OutStd( "with block", Inkey( 0 ), NL )
   WAIT "" TO x
   OutStd( "wait", x, NL )
   SetKey( K_ALT_C, NIL )
   OutStd( "cancel", SetCancel(), NL )
   Sub()
RETURN

PROCEDURE Sub()
   OutStd( "before", NL )
   Inkey( 0 )
   OutStd( "not reached", NL )
RETURN

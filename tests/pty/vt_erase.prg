// A terminal whose Backspace sends BS (vt_erase.script: its modes' erase byte ^H): BS is K_BS and DEL K_CTRL_BS.
#include "inkey.ch"

PROCEDURE Main()
   CLS
   @ 0, 0 SAY "ready"
   @ 1, 0 SAY "keys " + LTrim( Str( Inkey( 0 ) ) ) + " " + LTrim( Str( Inkey( 0 ) ) )
   Inkey( 0 )
RETURN

// The reference's MMiddleDown(): the middle button as the device last reported it (mouse_middle.in: the middle
// button pressed, then the left one pressed and released; the Dump driver reads all of them at once). The middle
// button's reports make no key of their own, as Clipper's keys have none for it.
#include "inkey.ch"

#define NL Chr( 10 )

PROCEDURE Main()
   OutStd( "start", MMiddleDown(), NL )
   OutStd( "left down", Inkey( 0, INKEY_ALL ) == K_LBUTTONDOWN, NL )
   OutStd( "left up", Inkey( 0, INKEY_ALL ) == K_LBUTTONUP, "middle down", MMiddleDown(), "left down", MLeftDown(), ;
      "no other key", Inkey( 0.1, INKEY_ALL ), NL )
RETURN

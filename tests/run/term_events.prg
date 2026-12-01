// A driver whose events come as such (term_events.rt: a window's, posted through its methods, from any thread): the
// screen takes its size when it opens; a key, a mouse's press and release (Clipper's events and MRow(), MCol()), a
// new size (K_RESIZE, MaxRow(), MaxCol()), a key posted by another thread while the program waits; arguments that are
// no such event (0, the Dump driver's snapshot), and another driver's posts, are refused. K_WINDOW_CLOSE comes as a
// key while SetKey() gives it a block; without one it ends the program as QUIT does (the EXIT procedures run, the exit
// code 0), the code after the wait not run; it is not lost to a full buffer, CLEAR TYPEAHEAD or KEYBOARD, whose keys
// come first.
#include "inkey.ch"
#include "terminal.ch"

#define NL Chr( 10 )

PROCEDURE Main()
   LOCAL oDriver := TerminalInUse(), oThread, oOther, n

   OutStd( "size", MaxRow() + 1, MaxCol() + 1, "mouse", MPresent(), NL )
   SET EVENTMASK TO INKEY_ALL
   oDriver:PostKey( Asc( "a" ) )
   oDriver:PostMouse( TERM_MOUSE_PRESS, TERM_MOUSE_LEFT, 2, 3 )
   oDriver:PostMouse( TERM_MOUSE_RELEASE, TERM_MOUSE_LEFT, 2, 4 )
   oDriver:PostMouse( TERM_MOUSE_PRESS, TERM_MOUSE_MIDDLE, 5, 6 )
   oDriver:Resized( 40, 120 )
   OutStd( "key", Inkey( 0 ), NL )
   OutStd( "press", Inkey( 0 ), MRow(), MCol(), NL )
   OutStd( "release", Inkey( 0 ), MRow(), MCol(), NL )
   OutStd( "resize", Inkey( 0 ) == K_RESIZE, MaxRow() + 1, MaxCol() + 1, NL )
   OutStd( "none", Inkey( 0.05 ), NL )
   OutStd( "refused", oDriver:PostKey( "x" ), oDriver:PostKey( 0 ), oDriver:PostKey( -2147483648 ), ;
      oDriver:PostMouse( 9, TERM_MOUSE_LEFT, 0, 0 ), oDriver:PostMouse( TERM_MOUSE_MOVE, 7, 0, 0 ), ;
      oDriver:Resized( 0, 10 ), oDriver:Resized( 10 ), NL )
   oOther := TerminalDriver():New( "other" )
   OutStd( "another driver's", oOther:PostKey( 65 ), oOther:PostMouse( TERM_MOUSE_PRESS, TERM_MOUSE_LEFT, 0, 0 ), ;
      oOther:Resized( 10, 10 ), oOther:WholeScreen(), Inkey( 0.05 ), NL )
   oThread := ThreadStart( {|| oDriver:PostKey( Asc( "b" ) ) } )
   OutStd( "from a thread", Inkey( 0 ), NL )
   oThread:Join()
   SetKey( K_WINDOW_CLOSE, {|| NIL } )
   oDriver:PostKey( K_WINDOW_CLOSE )
   OutStd( "close with a block", Inkey( 0 ) == K_WINDOW_CLOSE, NL )
   SetKey( K_WINDOW_CLOSE, NIL )
   FOR n := 1 TO 60 // past the typeahead's 50: the buffer full
      oDriver:PostKey( Asc( "k" ) )
   NEXT
   oDriver:PostKey( K_WINDOW_CLOSE )
   CLEAR TYPEAHEAD
   KEYBOARD "x"
   OutStd( "keyboard first", Inkey( 0 ), NL )
   Inkey( 0 )
   OutStd( "not reached", NL )
RETURN

EXIT PROCEDURE AtEnd()
   OutStd( "exit procedure", NL )
RETURN

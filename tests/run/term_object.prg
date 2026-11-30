// A terminal driver written in xBase (term_object.rt: a class that inherits TerminalDriver, registered as the default
// by a library's INIT procedure): the program uses it without //TERM:; the runtime sends it Open() when the terminal
// opens, Show() after each change of the screen (Changes() giving the rows that changed; nothing shown while
// DispBegin() holds the updates, all of it at DispEnd(); none for a query, SetCursor() or SetBlink() without a value),
// Input() for the keys (an error raised in it caught by the program, the keys going on after it), Title() (also for a
// title a library's INIT procedure set before the terminal opened), SetSize() for SetMode() (the screen taking the
// size it accepts), End().
#define NL Chr( 10 )

PROCEDURE Main()
   CLS
   @ 1, 2 SAY "hello" COLOR "W+/B"
   ? "line"
   DispBegin()
   @ 3, 0 SAY "held"
   @ 4, 0 SAY "too"
   DispEnd()
   SetCursor()
   SetBlink()
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      Inkey( 0 )
   RECOVER
      OutStd( "input error caught", NL )
   END SEQUENCE
   OutStd( "keys", Inkey( 0 ), Inkey( 0 ), Inkey( 0.1 ), NL )
   SET WINDOW TITLE TO "xbase"
   OutStd( "setmode", SetMode( 30, 90 ), MaxRow() + 1, SetMode( 60, 90 ), MaxRow() + 1, NL )
RETURN

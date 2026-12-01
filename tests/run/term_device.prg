// TerminalDevice away from a terminal (the standard input a file, term_device.in; the output a pipe): it cannot be
// taken, tells no size, Backspace's byte is DEL, the standard error is no terminal, nothing happened; its input reads
// the file's bytes, then NIL once they ended; what it writes reaches the standard output at once.
#include "terminal.ch"

#define NL Chr( 10 )

PROCEDURE Main()
   LOCAL oDevice := TerminalDevice()

   OutStd( "open", oDevice:Open(), "size", oDevice:Size(), "erase", oDevice:Erase(), "stderr", ;
      oDevice:ErrorIsTerminal(), "events", oDevice:Events(), NL )
   oDevice:Write( "written" + NL )
   OutStd( "read", '"' + oDevice:Read( 100 ) + '"', NL )
   OutStd( "then", oDevice:Read( 0 ), NL )
   oDevice:Mode( TERM_TTY_FOUND )
   oDevice:Close()
RETURN

// A driver with a main loop on the process's first thread (term_main_loop.rt): it runs while the program runs on its
// own thread (the program waits for it to start, which it could not do on one thread), past the program's end (a
// thread still running is ended by a QUIT, which passes the loop by) and its EXIT procedures, and returns once End()
// told it to; the process then ends with the program's exit code.
#define NL Chr( 10 )

PROCEDURE Main()
   TerminalInUse():oStarted:Wait()
   OutStd( "main sees the loop running", NL )
   ThreadStart( {|| Inkey( 10 ) } )
   ErrorLevel( 3 )
RETURN

EXIT PROCEDURE AtEnd()
   OutStd( "exit procedure, loop returned", TerminalInUse():lReturned, NL )
RETURN

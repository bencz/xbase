// An error nothing handles in a driver's main loop (term_main_loop_error.rt) ends the program, which waits for a key
// that never comes: its EXIT procedures run, the exit code is the error's (1).
#define NL Chr( 10 )

PROCEDURE Main()
   Inkey( 0 )
   OutStd( "not reached", NL )
RETURN

EXIT PROCEDURE AtEnd()
   OutStd( "exit procedure", NL )
RETURN

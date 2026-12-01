// Another thread while RUN's command has the terminal (vt_run_threads.script): its first key read and a new title
// leave the terminal's modes as the command found them (the shell's). The command and the thread meet through two
// files: the command makes "running", waits for "done" (which the thread makes after its read and its title), then
// shows the modes it has.
PROCEDURE Main()
   LOCAL oThread

   FErase( "running" )
   FErase( "done" )
   ? "before"
   ?
   oThread := ThreadStart( {|| WhileRunning() } )
   RUN ( "touch running; while test ! -e done; do sleep 0.02; done; " + ;
         "stty -a | tr ' ;' '\n\n' | grep -x -E -- '-?(icanon|isig|echo)'" )
   oThread:Join()
   FErase( "running" )
   FErase( "done" )
   ? "after"
   Inkey( 0 )
RETURN

STATIC PROCEDURE WhileRunning()
   DO WHILE ! File( "running" )
      TaskDelay( 10 ):Wait()
   ENDDO
   Inkey( 0.05 )
   WindowTitle( "during" )
   MemoWrit( "done", "" )
RETURN

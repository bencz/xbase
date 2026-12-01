// A terminal driver written in xBase that runs a main loop on the process's first thread (MainThread(), as a window
// system's must): MainLoop() starts once the terminal opened, in the program's environment (its ErrorBlock()), tells
// the program so (oStarted), then waits until End() tells it to return (oStop): the program's end, with a thread
// still running, does not end it before (lReturned stays .F. through the EXIT procedures).
#define NL Chr( 10 )

INIT PROCEDURE LoopDriverRegistration()
   LoopDriver():New( "loop" ):Register( .T. )
RETURN

CLASS LoopDriver INHERIT TerminalDriver
   EXPORTED:
   VAR oStarted
   VAR oStop
   VAR lReturned INIT .F.
   METHOD Open()
   METHOD MainThread()
   METHOD MainLoop()
   METHOD End()
ENDCLASS

METHOD Open() CLASS LoopDriver
   ::oStarted := Semaphore( 0 )
   ::oStop := Semaphore( 0 )
RETURN .T.

METHOD MainThread() CLASS LoopDriver
RETURN .T.

METHOD MainLoop() CLASS LoopDriver
   TerminalDevice():Write( "[loop] started, error block " + ValType( ErrorBlock() ) + NL )
   ::oStarted:Release()
   ::oStop:Wait()
   ::lReturned := .T.
   TerminalDevice():Write( "[loop] returns" + NL )
RETURN NIL

METHOD End() CLASS LoopDriver
   TerminalDevice():Write( "[end] loop returned " + IIf( ::lReturned, ".T.", ".F." ) + NL )
   ::oStop:Release()
RETURN NIL

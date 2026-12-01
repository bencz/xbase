// A terminal driver whose main loop (MainThread()) raises an error nothing handles: the program's error handling
// reports it, and the program ends.
INIT PROCEDURE LoopDriverRegistration()
   FailingLoopDriver():New( "failing" ):Register( .T. )
RETURN

CLASS FailingLoopDriver INHERIT TerminalDriver
   EXPORTED:
   METHOD MainThread()
   METHOD MainLoop()
ENDCLASS

METHOD MainThread() CLASS FailingLoopDriver
RETURN .T.

METHOD MainLoop() CLASS FailingLoopDriver
RETURN 1 + "a"

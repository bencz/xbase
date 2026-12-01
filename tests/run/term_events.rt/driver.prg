// A terminal driver written in xBase whose events come as such (a window's): no bytes (Input() gives NIL), a size of
// its own when it opens, a mouse; the program posts the events through it (TerminalInUse()).
INIT PROCEDURE EventDriverRegistration()
   EventDriver():New( "events" ):Register( .T. )
RETURN

CLASS EventDriver INHERIT TerminalDriver
   EXPORTED:
   METHOD Size()
   METHOD Mouse()
ENDCLASS

METHOD Size() CLASS EventDriver
RETURN { 30, 100 }

METHOD Mouse() CLASS EventDriver
RETURN .T.

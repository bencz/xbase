// DumpDriver: the screen in memory, written as text when the program ends (docs/terminal.md#drivers, for tests). Its
// keys come from the standard input (a test's .in file), the mouse's reports too; a form feed there is no key but a
// snapshot: the screen written when the program comes to it.

CLASS DumpDriver INHERIT TerminalDriver
   EXPORTED:
   METHOD New( cName ) CONSTRUCTOR
   METHOD Input( nMilliseconds )
   METHOD Mouse()
   METHOD Snapshots()
   METHOD Snapshot()
   METHOD End()
   HIDDEN:
   VAR oDevice
ENDCLASS

METHOD New( cName ) CLASS DumpDriver
   ::Super:New( cName )
   ::oDevice := TerminalDevice()
RETURN Self

METHOD Input( nMilliseconds ) CLASS DumpDriver
RETURN ::oDevice:Read( nMilliseconds )

METHOD Mouse() CLASS DumpDriver
RETURN .T.

METHOD Snapshots() CLASS DumpDriver
RETURN .T.

METHOD Snapshot() CLASS DumpDriver
RETURN __ScreenDump()

METHOD End() CLASS DumpDriver
RETURN __ScreenDump()

// A driver written in xBase whose Open() raises an error: the program ends there, before its INIT procedures and its
// start function run.
INIT PROCEDURE BadDriverRegistration()
   BadDriver():New( "bad" ):Register( .T. )
RETURN

CLASS BadDriver INHERIT TerminalDriver
   EXPORTED:
   METHOD Open()
ENDCLASS

METHOD Open() CLASS BadDriver
RETURN 1 + "x"

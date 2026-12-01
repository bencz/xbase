// The library of the terminal's drivers (docs/terminal.md#the-drivers-in-the-gt-library), which every program links:
// its INIT procedure registers them by name, none as the default, before the terminal opens, each giving way to a
// driver another registered under its name (whatever the order of the INIT procedures). The runtime opens the
// platform's when nothing chose another (VT on POSIX systems, CONSOLE on Windows; one that cannot open leaves the
// Stream driver); //TERM:DUMP chooses Dump.

INIT PROCEDURE GtRegistration()
   VtDriver():New( "VT" ):Register( .F., .T. )
   ConsoleDriver():New( "CONSOLE" ):Register( .F., .T. )
   DumpDriver():New( "DUMP" ):Register( .F., .T. )
RETURN

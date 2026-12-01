// The library of the terminal's drivers (docs/terminal.md#the-drivers-in-the-gt-library), which every program links:
// its INIT procedure registers them by name, none as the default, before the terminal opens, each giving way to a
// driver another registered under its name (whatever the order of the INIT procedures). The runtime opens VT when
// nothing chose another; //TERM:DUMP chooses Dump.

INIT PROCEDURE GtRegistration()
   VtDriver():New( "VT" ):Register( .F., .T. )
   DumpDriver():New( "DUMP" ):Register( .F., .T. )
RETURN

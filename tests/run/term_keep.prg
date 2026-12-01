// Registrations by name (term_keep.rt): one with lKeep gives way to a driver another registered under its name, but
// not to the runtime's own (Stream); gt's drivers register so, so the program's DUMP driver, registered before them,
// is the one //TERM:DUMP (term_keep.args) opens.
#define NL Chr( 10 )

PROCEDURE Main()
   OutStd( "in use", TerminalInUse():Name(), NL )
RETURN

// A library's INIT procedure, which runs before the terminal opens: it registers term_driver.c's drivers, none as the
// default, so the runtime's choice and //TERM: decide.
EXTERN FUNCTION TermDriverRegister( lLogDefault ) NATIVE

INIT PROCEDURE TermDriverRegistration()
   TermDriverRegister( .F. )
RETURN

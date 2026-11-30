// A library's INIT procedure, which runs before the terminal opens: it registers term_driver.c's drivers, LOG as the
// default.
EXTERN FUNCTION TermDriverRegister( lLogDefault ) NATIVE

INIT PROCEDURE TermDriverRegistration()
   TermDriverRegister( .T. )
RETURN

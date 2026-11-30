// A driver written in xBase registered as the default under "xreg", then another under "XREG" (not as the default):
// the name's driver replaces the first, and the default follows the name.
#define NL Chr( 10 )

INIT PROCEDURE RegistryRegistration()
   NamedDriver():New( "xreg" ):Register( .T. )
   NamedDriver():New( "XREG" ):Register()
   OutStd( "refused:", __TermRegister( "not an object", "x", .F. ), NL )
RETURN

CLASS NamedDriver INHERIT TerminalDriver
   EXPORTED:
   METHOD Open()
ENDCLASS

METHOD Open() CLASS NamedDriver
   OutStd( "[" + ::Name() + "] open", NL )
RETURN .T.

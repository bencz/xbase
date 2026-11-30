// Two drivers written in xBase: "refuses", the default, whose Open() returns .F.; and one registered under the name
// "stream", which replaces the runtime's Stream driver and is opened in its place.
#define NL Chr( 10 )

INIT PROCEDURE FallbackRegistration()
   NamedDriver():New( "refuses" ):Register( .T. )
   NamedDriver():New( "stream" ):Register()
RETURN

CLASS NamedDriver INHERIT TerminalDriver
   EXPORTED:
   METHOD Open()
   METHOD Show()
ENDCLASS

METHOD Open() CLASS NamedDriver
   OutStd( "[" + ::Name() + "] open", NL )
RETURN ::Name() != "refuses"

METHOD Show() CLASS NamedDriver
   OutStd( "[" + ::Name() + "] show", Row(), Col(), NL )
RETURN NIL

// Drivers registered before the gt library's INIT procedure (a module of the runtime's level runs first): a name
// registered once and again with lKeep (refused: the first stays), the runtime's Stream replaced even with lKeep, and
// DUMP, to which gt's Dump driver gives way.
#define NL Chr( 10 )

INIT PROCEDURE KeepRegistration()
   OutStd( "plain", NamedDriver():New( "xkeep" ):Register(), NL )
   OutStd( "kept", NamedDriver():New( "xkeep" ):Register( .F., .T. ), NL )
   OutStd( "over the Stream", NamedDriver():New( "stream" ):Register( .F., .T. ), NL )
   OutStd( "dump", NamedDriver():New( "dump" ):Register(), NL )
RETURN

CLASS NamedDriver INHERIT TerminalDriver
   EXPORTED:
   METHOD Open()
ENDCLASS

METHOD Open() CLASS NamedDriver
   OutStd( "[" + ::Name() + "] open", NL )
RETURN .T.

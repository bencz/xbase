// A terminal driver written in xBase, as a library has one: a class that inherits TerminalDriver, registered as the
// default by the library's INIT procedure, before the terminal opens (with a title set before, which it is given when
// it opens). It writes what the runtime sends it to the standard output; its input: first an error (the keys go on),
// then Inkey( 0 ) asked inside it (no key, no wait), then "ab", then nothing more.
#define NL Chr( 10 )

STATIC s_nInputs := 0

INIT PROCEDURE LogDriverRegistration()
   SET WINDOW TITLE TO "from init"
   OutStd( "registered", LogDriver():New( "xlog" ):Register( .T. ), NL )
RETURN

CLASS LogDriver INHERIT TerminalDriver
   EXPORTED:
   METHOD Open()
   METHOD Show()
   METHOD Input( nMilliseconds )
   METHOD Title( cTitle )
   METHOD SetSize( nRows, nCols )
   METHOD End()
ENDCLASS

METHOD Open() CLASS LogDriver
   OutStd( "[" + ::Name() + "] open", MaxRow() + 1, MaxCol() + 1, NL )
RETURN .T.

METHOD Show() CLASS LogDriver
   LOCAL aRow, cText, c

   FOR EACH aRow IN ::Changes()
      cText := ""
      FOR EACH c IN aRow[ 2 ]
         cText += c
      NEXT
      IF ! Empty( cText )
         OutStd( "[show] row", aRow[ 1 ], '"' + RTrim( cText ) + '"', "attr", Asc( SubStr( aRow[ 3 ], 3, 1 ) ), ;
            Len( aRow[ 2 ] ), Len( aRow[ 3 ] ), NL )
      ENDIF
   NEXT
   OutStd( "[show] cursor", Row(), Col(), "held", DispCount(), NL )
RETURN NIL

METHOD Input( nMilliseconds ) CLASS LogDriver
   s_nInputs++
   DO CASE
   CASE s_nInputs == 1
      RETURN 1 + "x"
   CASE s_nInputs == 2
      OutStd( "[input] inkey inside", Inkey( 0 ), NL )
      RETURN ""
   CASE s_nInputs == 3
      RETURN "ab"
   ENDCASE
RETURN NIL

METHOD Title( cTitle ) CLASS LogDriver
   OutStd( "[title]", cTitle, NL )
RETURN NIL

METHOD SetSize( nRows, nCols ) CLASS LogDriver
   OutStd( "[size]", nRows, nCols, NL )
RETURN nRows <= 50

METHOD End() CLASS LogDriver
   OutStd( "[end]", NL )
RETURN NIL

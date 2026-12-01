// A terminal driver written in xBase that starts with the line output, as a terminal's does: the console's text and
// the standard output's go to the standard output as a stream until its Show() sees the program wrote on the screen
// otherwise and takes the whole screen (WholeScreen()). It logs the rows Show() gets with the frame they were read
// with, a forced Show(), Resizable(), and the snapshots its input asks for (Snapshots(): its bytes "a", a form feed,
// "b", then none), straight to the terminal (TerminalDevice():Write(): the standard output's text goes on the screen
// once the driver has it).
#include "terminal.ch"

#define NL Chr( 10 )

INIT PROCEDURE LinesDriverRegistration()
   WindowResizable( .T. ) // before the terminal opens: the driver is told once it has
   LinesDriver():New( "lines" ):Register( .T. )
RETURN

CLASS LinesDriver INHERIT TerminalDriver
   EXPORTED:
   VAR lWhole INIT .F.
   VAR nInputs INIT 0
   METHOD Lines()
   METHOD Show( lForce )
   METHOD Input( nMilliseconds )
   METHOD Resizable( lOn )
   METHOD Snapshots()
   METHOD Snapshot()
   METHOD End()
ENDCLASS

METHOD Lines() CLASS LinesDriver
RETURN .T.

METHOD Show( lForce ) CLASS LinesDriver
   LOCAL aFrame := {}, aRows, aRow, cText, c

   IF ! ::lWhole
      IF ! ::Frame()[ TERM_FRAME_DIRECT ]
         Trace( "[show] lines" )
         RETURN NIL
      ENDIF
      ::WholeScreen()
      ::lWhole := .T.
      Trace( "[show] whole screen" )
   ENDIF
   aRows := ::Changes( .F., aFrame )
   Trace( "[show] forced", lForce, "held", aFrame[ TERM_FRAME_HELD ], "cursor", aFrame[ TERM_FRAME_ROW ], ;
      aFrame[ TERM_FRAME_COL ], "size", aFrame[ TERM_FRAME_ROWS ], aFrame[ TERM_FRAME_COLS ] )
   FOR EACH aRow IN aRows
      cText := ""
      FOR EACH c IN aRow[ 2 ]
         cText += c
      NEXT
      IF ! Empty( cText )
         Trace( "[show] row", aRow[ 1 ], '"' + RTrim( cText ) + '"' )
      ENDIF
   NEXT
RETURN NIL

METHOD Input( nMilliseconds ) CLASS LinesDriver
   ::nInputs++
RETURN IIf( ::nInputs == 1, "a" + Chr( 12 ) + "b", NIL )

METHOD Resizable( lOn ) CLASS LinesDriver
   Trace( "[resizable]", lOn )
RETURN NIL

METHOD Snapshots() CLASS LinesDriver
RETURN .T.

METHOD Snapshot() CLASS LinesDriver
   Trace( "[snapshot] cursor", Row(), Col() )
RETURN NIL

METHOD End() CLASS LinesDriver
   Trace( "[end]" )
RETURN NIL

STATIC PROCEDURE Trace( ... )
   LOCAL aValues := { ... }, cText := Text( aValues[ 1 ] ), n

   FOR n := 2 TO Len( aValues )
      cText += " " + Text( aValues[ n ] )
   NEXT
   TerminalDevice():Write( cText + NL )
RETURN

STATIC FUNCTION Text( x )
   DO CASE
   CASE ValType( x ) == "N"
      RETURN LTrim( Str( x ) )
   CASE ValType( x ) == "L"
      RETURN IIf( x, ".T.", ".F." )
   ENDCASE
RETURN x

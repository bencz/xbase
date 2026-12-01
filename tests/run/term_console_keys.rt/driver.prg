// A terminal driver written in xBase whose input is the gt library's ConsoleKeys translation of Windows console
// events made here (term_console_keys.prg reads the keys the runtime's decoder makes of them): its first read gives
// them all, the next one ends the input.
#include "terminal.ch"

EXTERN FUNCTION ConsoleKeys() LIBRARY GT
EXTERN FUNCTION CellText() LIBRARY GT

INIT PROCEDURE ConsoleKeysDriverRegistration()
   ConsoleKeysDriver():New( "consolekeys" ):Register( .T. )
RETURN

CLASS ConsoleKeysDriver INHERIT TerminalDriver
   EXPORTED:
   METHOD Input( nMilliseconds )
   METHOD Keyboard()
   METHOD Mouse()
   HIDDEN:
   VAR lRead INIT .F.
ENDCLASS

// The events' bytes (the library's classes made here: its module registers them after the runtime's modules).
METHOD Input( nMilliseconds ) CLASS ConsoleKeysDriver
   LOCAL oKeys, aEvent, cBytes := ""

   IF ::lRead
      RETURN NIL
   ENDIF
   ::lRead := .T.
   oKeys := ConsoleKeys():New( CellText():New() )
   FOR EACH aEvent IN Events()
      cBytes += oKeys:Bytes( aEvent )
   NEXT
RETURN cBytes

METHOD Keyboard() CLASS ConsoleKeysDriver
RETURN .T.

METHOD Mouse() CLASS ConsoleKeysDriver
RETURN .T.

STATIC FUNCTION Events()
RETURN { Key( 0x41, Asc( "a" ), 0 ), Key( 0x41, Asc( "A" ), 0x10 ), Key( 0x51, Asc( "@" ), 0x09 ), ;
         Key( 0x26, 0, 0 ), Key( 0x27, 0, 0x08 ), Key( 0x24, 0, 0x0102 ), Key( 0x24, 0, 0x02 ), ;
         Key( 0x70, 0, 0x10 ), Key( 0x74, 0, 0x10 ), Key( 0x7B, 0, 0x04 ), Key( 0x2E, 0, 0 ), Key( 0x22, 0, 0 ), ;
         Key( 0x0D, 13, 0 ), Key( 0x0D, 13, 0x08 ), Key( 0x1B, 27, 0 ), Key( 0x09, 9, 0x10 ), Key( 0x08, 8, 0 ), ;
         Key( 0x43, 3, 0x08 ), Key( 0x58, Asc( "x" ), 0x02 ), Key( 0x35, Asc( "5" ), 0x02 ), ;
         Key( 0x46, 0x0444, 0x02 ), Key( 0x31, Asc( "&" ), 0x02 ), Key( 0x41, 0, 0x0A ), ;
         Key( 0x5A, Asc( "z" ), 0, 2 ), ;
         Mouse( 2, 5, 0x0001, 0 ), Mouse( 3, 6, 0x0001, 0x0001 ), Mouse( 3, 6, 0, 0 ), Mouse( 4, 7, 0x0002, 0 ), ;
         Mouse( 4, 7, 0, 0 ), Mouse( 0, 0, 0x00780000, 0x0004 ), Mouse( 0, 0, -0x00780000, 0x0004 ) }

STATIC FUNCTION Key( nKey, nChar, nState, nRepeat )
RETURN { TERM_CONSOLE_KEY, nKey, nChar, nState, IIf( nRepeat == NIL, 1, nRepeat ), 0, 0, 0, 0 }

STATIC FUNCTION Mouse( nRow, nCol, nButtons, nFlags )
RETURN { TERM_CONSOLE_MOUSE, 0, 0, 0, 0, nRow, nCol, nButtons, nFlags }

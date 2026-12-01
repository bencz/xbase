// VtDriver: xbase's own terminal driver (docs/terminal.md#the-vt-driver), for the terminals that follow xterm's
// sequences, on the systems whose platform has the terminal (TerminalDevice:Open()).
//
// It starts with the line output: the console's text goes to the terminal as the program writes it, as the Stream
// driver's does. The first time the program writes on the screen otherwise (@ SAY, CLS, SetPos, a box, a restored
// screen), its Show() takes the whole terminal: the shell's lines go up into the scrollback, and from then on the
// terminal shows the screen, each change as the bytes that make it (VtScreen). When the program ends the terminal
// keeps the last screen, as a DOS screen did, the cursor on a line of its own. Show() and Input() may run at once on
// two threads, and the program's thread sends the rest: what they share is held by a lock.
#include "terminal.ch"
#include "vt.ch"

#define NL Chr( 10 )

CLASS VtDriver INHERIT TerminalDriver
   EXPORTED:
   METHOD New( cName ) CONSTRUCTOR
   METHOD Open()
   METHOD Size()
   METHOD Show( lForce )
   METHOD Input( nMilliseconds )
   METHOD Keyboard()
   METHOD Mouse()
   METHOD Lines()
   METHOD Erase()
   METHOD Title( cTitle )
   METHOD SetSize( nRows, nCols )
   METHOD Suspend( lSuspended )
   METHOD End()
   HIDDEN:
   VAR oDevice
   VAR oSeq
   VAR oScreen
   VAR oLock
   VAR nMode INIT VT_LINES
   VAR nInput INIT TERM_TTY_KEYS
   VAR nErase INIT 127
   VAR nSeen INIT -1 // the screen's count of changes drawn
   VAR lSuspended INIT .F.
   VAR lTitled INIT .F.
   VAR lEnded INIT .F.
   VAR cOut INIT ""
   METHOD Draw( lForce )
   METHOD TakeTerminal( aFrame )
   METHOD Events()
   METHOD SetModes()
   METHOD Flush()
ENDCLASS

METHOD New( cName ) CLASS VtDriver
   ::Super:New( cName )
   ::oDevice := TerminalDevice()
   ::oSeq := VtSequences():New()
   ::oScreen := VtScreen():New( ::oSeq )
   ::oLock := Mutex()
RETURN Self

// The terminal taken at the start, its keys as typed from then on (a key typed before the program reads one is not the
// line discipline's), Ctrl+C still the system's until the program reads a key.
METHOD Open() CLASS VtDriver
   IF ! ::oDevice:Open()
      RETURN .F.
   ENDIF
   ::nMode := VT_LINES
   ::nInput := TERM_TTY_KEYS
   ::nErase := ::oDevice:Erase()
   ::oScreen:ForgetSettings()
   ::SetModes()
RETURN .T.

METHOD Size() CLASS VtDriver
RETURN ::oDevice:Size()

METHOD Show( lForce ) CLASS VtDriver
   SYNCHRONIZED ::oLock
      ::Events()
      ::Draw( lForce == .T. )
   END
RETURN NIL

// The terminal's input raw from the first read (before a prompt shows, so no key typed after it is the line
// discipline's): its bytes, after what its signals told.
METHOD Input( nMilliseconds ) CLASS VtDriver
   LOCAL cBytes

   SYNCHRONIZED ::oLock
      IF ::nInput != TERM_TTY_RAW .AND. ! ::lSuspended // RUN's command has the terminal: raw once it is back
         ::nInput := TERM_TTY_RAW
         ::SetModes()
      ENDIF
      ::Events()
   END
   cBytes := ::oDevice:Read( nMilliseconds )
   IF cBytes == ""
      SYNCHRONIZED ::oLock
         ::Events()
      END
   ENDIF
RETURN cBytes

METHOD Keyboard() CLASS VtDriver
RETURN .T.

METHOD Mouse() CLASS VtDriver
RETURN .T.

METHOD Lines() CLASS VtDriver
RETURN .T.

METHOD Erase() CLASS VtDriver
RETURN ::nErase

// The title as xterm's (OSC 2), the terminal's own kept on its title stack the first time.
METHOD Title( cTitle ) CLASS VtDriver
   SYNCHRONIZED ::oLock
      IF ! ::lEnded
         IF ! ::lTitled
            ::cOut += ::oSeq:cTitlePush
            ::lTitled := .T.
         ENDIF
         ::cOut += ::oSeq:Title( cTitle )
         IF ! ::lSuspended // RUN's command has the terminal: its modes stay
            ::SetModes()
         ENDIF
         ::Flush()
      ENDIF
   END
RETURN NIL

// A terminal cannot be given another size by the program: only the one it has is had.
METHOD SetSize( nRows, nCols ) CLASS VtDriver
RETURN nRows == MaxRow() + 1 .AND. nCols == MaxCol() + 1

// RUN: the terminal as it was found while the command runs (the cursor at the screen's), taken again after it; what
// the command wrote is not known, so a row the program writes is drawn whole.
METHOD Suspend( lSuspended ) CLASS VtDriver
   SYNCHRONIZED ::oLock
      IF ! ::lEnded
         IF lSuspended
            ::Draw( .F. )
            IF ::nMode == VT_FULL
               ::cOut += ::oScreen:DrawCursor( ::Frame() ) + ::oSeq:cFullLeave
            ENDIF
            ::Flush()
            ::oDevice:Mode( TERM_TTY_FOUND, NIL, NIL, ::oSeq:EndText( VT_LINES, ::lTitled ) )
            ::lSuspended := .T.
         ELSE
            ::lSuspended := .F.
            IF ::nMode == VT_FULL
               ::cOut += ::oSeq:cFullEnter
            ENDIF
            IF ::oScreen:nRows > 0
               ::oScreen:Forget( 0, ::oScreen:nRows - 1 )
            ENDIF
            ::oScreen:ForgetSettings()
            ::SetModes()
            ::Flush()
            ::Draw( .F. )
         ENDIF
      ENDIF
   END
RETURN NIL

// The program's end: the last screen shown, the cursor on a line of its own, the terminal's modes given back.
METHOD End() CLASS VtDriver
   LOCAL aFrame, cEnd, nRow, nCol

   SYNCHRONIZED ::oLock
      IF ::nMode == VT_FULL
         ::Draw( .T. )
         aFrame := ::Frame()
         nRow := Max( 0, Min( aFrame[ TERM_FRAME_ROW ], aFrame[ TERM_FRAME_ROWS ] - 1 ) )
         nCol := Max( 0, Min( aFrame[ TERM_FRAME_COL ], aFrame[ TERM_FRAME_COLS ] - 1 ) )
         ::cOut += ::oSeq:cReset + ::oSeq:MoveTo( nRow, nCol )
         IF aFrame[ TERM_FRAME_COL ] > 0
            ::cOut += Chr( 13 ) + NL // the shell's prompt on a line of its own
         ENDIF
      ENDIF
      cEnd := ::oSeq:EndText( ::nMode, ::lTitled )
      IF cEnd != NIL
         ::cOut += cEnd
      ENDIF
      ::Flush()
      ::lEnded := .T.
      ::oDevice:Mode( TERM_TTY_FOUND )
      ::oDevice:Close()
   END
RETURN NIL

// The screen's changes drawn, once the program writes on it other than through the console and no update is held
// (DispBegin()), unless lForce (the standard output's text, an error's report, the program's end).
METHOD Draw( lForce ) CLASS VtDriver
   LOCAL aFrame, aRows, aRow, nBy

   IF ::lSuspended .OR. ::lEnded
      RETURN NIL
   ENDIF
   aFrame := ::Frame()
   IF ( aFrame[ TERM_FRAME_HELD ] > 0 .AND. ! lForce ) .OR. ( ::nMode == VT_LINES .AND. ! aFrame[ TERM_FRAME_DIRECT ] )
      RETURN NIL
   ENDIF
   IF ::nMode == VT_LINES
      ::TakeTerminal( aFrame )
   ENDIF
   IF aFrame[ TERM_FRAME_VERSION ] == ::nSeen .AND. ::oScreen:nRows > 0
      RETURN NIL
   ENDIF
   aRows := ::Changes( .F., aFrame )
   nBy := aFrame[ TERM_FRAME_SCROLLED ] - ::oScreen:nScrolled
   IF aFrame[ TERM_FRAME_ROWS ] != ::oScreen:nRows .OR. aFrame[ TERM_FRAME_COLS ] != ::oScreen:nCols .OR. ;
      aFrame[ TERM_FRAME_BLINK ] != ::oScreen:lBlink .OR. Abs( nBy ) >= aFrame[ TERM_FRAME_ROWS ]
      aRows := ::Changes( .T., aFrame ) // every row, to draw them all
      ::cOut += ::oScreen:DrawAnew( aFrame )
   ELSE
      ::cOut += ::oScreen:Scroll( aFrame )
   ENDIF
   FOR EACH aRow IN aRows
      ::cOut += ::oScreen:DrawRow( aRow[ 1 ], aRow[ 2 ], aRow[ 3 ] )
   NEXT
   ::cOut += ::oScreen:DrawCursor( aFrame )
   ::nSeen := aFrame[ TERM_FRAME_VERSION ]
   ::Flush()
RETURN NIL

// The whole terminal taken: the line output ended, its input raw, the shell's lines up into the scrollback (a new
// line for each row), its modes set.
METHOD TakeTerminal( aFrame ) CLASS VtDriver
   ::WholeScreen()
   ::nMode := VT_FULL
   ::nInput := TERM_TTY_RAW
   ::SetModes()
   ::cOut += Replicate( NL, aFrame[ TERM_FRAME_ROWS ] ) + ::oSeq:cFullEnter
   ::oScreen:nRows := 0
   ::oScreen:nShape := ::oScreen:nCursorOn := VT_UNKNOWN
RETURN NIL

// What the signals' handlers told: a new size (the screen takes it, a K_RESIZE comes; the terminal reflowed its lines
// even when it came back to the size it had: drawn anew), a continue after a stop (drawn anew).
METHOD Events() CLASS VtDriver
   LOCAL nEvents := ::oDevice:Events(), aSize

   IF BitAnd( nEvents, TERM_TTY_RESIZED ) != 0
      aSize := ::oDevice:Size()
      IF aSize != NIL .AND. ( aSize[ 1 ] != MaxRow() + 1 .OR. aSize[ 2 ] != MaxCol() + 1 )
         ::Resized( aSize[ 1 ], aSize[ 2 ] )
      ENDIF
      ::oScreen:nRows := 0
   ENDIF
   IF BitAnd( nEvents, TERM_TTY_CONTINUED ) != 0
      ::oScreen:nRows := 0
      ::oScreen:ForgetSettings()
   ENDIF
   IF nEvents != 0
      ::Draw( .F. )
   ENDIF
RETURN NIL

// The input's mode and what the platform writes when the program continues after a stop, stops, or ends by a signal.
METHOD SetModes() CLASS VtDriver
   LOCAL lFull := ::nMode == VT_FULL

   ::oDevice:Mode( ::nInput, IIf( lFull, ::oSeq:cFullEnter, NIL ), IIf( lFull, ::oSeq:cFullLeave, NIL ), ;
      ::oSeq:EndText( ::nMode, ::lTitled ) )
RETURN NIL

// What was gathered, to the terminal at once, whole.
METHOD Flush() CLASS VtDriver
   IF ! ::cOut == ""
      ::oDevice:Write( ::cOut )
      ::cOut := ""
   ENDIF
RETURN NIL

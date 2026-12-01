// ConsoleDriver: the Windows console's driver (docs/terminal.md#the-console-driver), over the console's own functions
// (ConsoleDevice). As the VT driver, it starts with the line output: the console's text goes to the console as the
// program writes it. The first time the program writes on the screen otherwise, it takes the whole window: the lines
// there move up into the console's buffer (a new line for each row), and from then on the window shows the screen,
// each row's changed cells written at once, the cursor where the screen's is (its shape as its size). Its keys and
// mouse are ConsoleKeys' bytes, which the runtime decodes as a terminal's; the window's size is followed (a K_RESIZE
// for each new one). When the program ends the window keeps the last screen, the cursor on a line of its own, and the
// console gets its modes back. Show() and Input() may run at once on two threads: what they share is held by a lock.
#include "terminal.ch"
#include "console.ch"

#define CRLF ( Chr( 13 ) + Chr( 10 ) )

CLASS ConsoleDriver INHERIT TerminalDriver
   EXPORTED:
   METHOD New( cName ) CONSTRUCTOR
   METHOD Open()
   METHOD Size()
   METHOD Show( lForce )
   METHOD Input( nMilliseconds )
   METHOD Keyboard()
   METHOD Mouse()
   METHOD Lines()
   METHOD Title( cTitle )
   METHOD SetSize( nRows, nCols )
   METHOD Suspend( lSuspended )
   METHOD End()
   HIDDEN:
   VAR oDevice
   VAR oKeys
   VAR oText
   VAR oLock
   VAR nMode INIT CONSOLE_LINES
   VAR lRaw INIT .F.
   VAR lSuspended INIT .F.
   VAR lEnded INIT .F.
   VAR nRows INIT 0 // the window's cells as drawn: 0 when it is to be drawn anew
   VAR nCols INIT 0
   VAR lBlink INIT .T.
   VAR aChars // per row, its cells' text as the window shows them (NIL: not known)
   VAR aAttrs // per row, its cells' attributes (a byte each)
   VAR nSeen INIT -1 // the screen's count of changes drawn
   VAR aCursor // the cursor as shown: { nRow, nCol, nSize }
   VAR aAsked // the size SetSize() gave the window, until the screen takes it
   METHOD Draw( lForce )
   METHOD TakeWindow( aFrame )
   METHOD DrawRow( nRow, aChars, cAttrs )
   METHOD DrawCursor( aFrame )
   METHOD FollowSize()
ENDCLASS

METHOD New( cName ) CLASS ConsoleDriver
   ::Super:New( cName )
   ::oDevice := ConsoleDevice()
   ::oText := CellText():New()
   ::oKeys := ConsoleKeys():New( ::oText )
   ::oLock := Mutex()
RETURN Self

// The console taken, Ctrl+C still the system's until the program reads a key.
METHOD Open() CLASS ConsoleDriver
   IF ! ::oDevice:Open()
      RETURN .F.
   ENDIF
   ::nMode := CONSOLE_LINES
   ::lRaw := .F.
   ::nRows := 0
RETURN .T.

METHOD Size() CLASS ConsoleDriver
RETURN ::oDevice:Size()

METHOD Show( lForce ) CLASS ConsoleDriver
   SYNCHRONIZED ::oLock
      ::FollowSize()
      ::Draw( lForce == .T. )
   END
RETURN NIL

// The console's events once some are there: the bytes of its keys and mouse (Ctrl+C one of them from the first read),
// a new size of its window followed.
METHOD Input( nMilliseconds ) CLASS ConsoleDriver
   LOCAL aEvents, aEvent, cBytes := ""

   SYNCHRONIZED ::oLock
      IF ! ::lRaw .AND. ! ::lSuspended // RUN's command has the console: raw once it is back
         ::oDevice:Raw()
         ::lRaw := .T.
      ENDIF
      ::FollowSize()
   END
   aEvents := ::oDevice:Read( nMilliseconds )
   IF aEvents == NIL
      RETURN NIL
   ENDIF
   FOR EACH aEvent IN aEvents
      IF aEvent[ TERM_EVENT_KIND ] == TERM_CONSOLE_SIZE
         SYNCHRONIZED ::oLock
            ::FollowSize()
         END
      ELSE
         cBytes += ::oKeys:Bytes( aEvent )
      ENDIF
   NEXT
RETURN cBytes

METHOD Keyboard() CLASS ConsoleDriver
RETURN .T.

METHOD Mouse() CLASS ConsoleDriver
RETURN .T.

METHOD Lines() CLASS ConsoleDriver
RETURN .T.

// The window's title, the console's own given back at the end.
METHOD Title( cTitle ) CLASS ConsoleDriver
   SYNCHRONIZED ::oLock
      IF ! ::lEnded
         ::oDevice:Title( cTitle )
      ENDIF
   END
RETURN NIL

// The window (and its buffer when smaller) made that size: whether it is now, the screen then drawn anew from its
// top left; the screen takes the size itself (SetMode()), not as a resize of the window's.
METHOD SetSize( nRows, nCols ) CLASS ConsoleDriver
   LOCAL lDone

   SYNCHRONIZED ::oLock
      lDone := ::oDevice:Resize( nRows, nCols )
      IF lDone
         ::aAsked := { nRows, nCols }
         ::oDevice:Home()
         ::nRows := 0
      ENDIF
   END
RETURN lDone

// RUN: the console given back as it was found while the command runs (the cursor at the screen's; a key read meanwhile
// finds nothing), taken again after it as the program had it, the screen from the window's top left. What the command
// wrote stays, as on DOS, until the program writes in its rows, which are then drawn whole (not known).
METHOD Suspend( lSuspended ) CLASS ConsoleDriver
   SYNCHRONIZED ::oLock
      IF ! ::lEnded
         IF lSuspended
            ::Draw( .F. )
            ::oDevice:Suspend()
            ::lSuspended := .T.
         ELSE
            ::lSuspended := .F.
            ::oDevice:Resume()
            ::oDevice:Home()
            IF ::nRows > 0
               ::aChars := Array( ::nRows )
            ENDIF
            ::aCursor := NIL
            ::Draw( .F. )
         ENDIF
      ENDIF
   END
RETURN NIL

// The program's end: the last screen shown, the cursor on a line of its own, the console's modes given back.
METHOD End() CLASS ConsoleDriver
   LOCAL aFrame, nRow, nCol

   SYNCHRONIZED ::oLock
      IF ::nMode == CONSOLE_FULL .AND. ! ::lSuspended
         ::Draw( .T. )
         aFrame := ::Frame()
         nRow := Max( 0, Min( aFrame[ TERM_FRAME_ROW ], aFrame[ TERM_FRAME_ROWS ] - 1 ) )
         nCol := Max( 0, Min( aFrame[ TERM_FRAME_COL ], aFrame[ TERM_FRAME_COLS ] - 1 ) )
         ::oDevice:Cursor( nRow, nCol, 25 )
         IF aFrame[ TERM_FRAME_COL ] > 0
            ::oDevice:Text( CRLF ) // the shell's prompt on a line of its own
         ENDIF
      ENDIF
      ::lEnded := .T.
      ::oDevice:Close()
   END
RETURN NIL

// The screen's changes drawn, once the program writes on it other than through the console and no update is held
// (DispBegin()), unless lForce (the standard output's text, an error's report, the program's end).
METHOD Draw( lForce ) CLASS ConsoleDriver
   LOCAL aFrame, aRows, aRow

   IF ::lSuspended .OR. ::lEnded
      RETURN NIL
   ENDIF
   aFrame := ::Frame()
   IF ( aFrame[ TERM_FRAME_HELD ] > 0 .AND. ! lForce ) .OR. ;
      ( ::nMode == CONSOLE_LINES .AND. ! aFrame[ TERM_FRAME_DIRECT ] )
      RETURN NIL
   ENDIF
   IF ::nMode == CONSOLE_LINES
      ::TakeWindow( aFrame )
   ENDIF
   IF aFrame[ TERM_FRAME_VERSION ] == ::nSeen .AND. ::nRows > 0
      RETURN NIL
   ENDIF
   aRows := ::Changes( .F., aFrame )
   IF aFrame[ TERM_FRAME_ROWS ] != ::nRows .OR. aFrame[ TERM_FRAME_COLS ] != ::nCols .OR. ;
      aFrame[ TERM_FRAME_BLINK ] != ::lBlink
      aRows := ::Changes( .T., aFrame ) // every row, to draw them all
      ::nRows := aFrame[ TERM_FRAME_ROWS ]
      ::nCols := aFrame[ TERM_FRAME_COLS ]
      ::lBlink := aFrame[ TERM_FRAME_BLINK ]
      ::aChars := Array( ::nRows )
      ::aAttrs := Array( ::nRows )
   ENDIF
   FOR EACH aRow IN aRows
      ::DrawRow( aRow[ 1 ], aRow[ 2 ], aRow[ 3 ] )
   NEXT
   ::DrawCursor( aFrame )
   ::nSeen := aFrame[ TERM_FRAME_VERSION ]
RETURN NIL

// The whole window taken: the line output ended, the lines there up into the console's buffer, the screen from the
// window's top left, the input raw.
METHOD TakeWindow( aFrame ) CLASS ConsoleDriver
   ::WholeScreen()
   ::nMode := CONSOLE_FULL
   ::oDevice:Text( Replicate( CRLF, aFrame[ TERM_FRAME_ROWS ] ) )
   ::oDevice:Home()
   ::nRows := 0
   ::aCursor := NIL
   IF ! ::lRaw
      ::oDevice:Raw()
      ::lRaw := .T.
   ENDIF
RETURN NIL

// A row's cells that changed (TerminalDriver:Changes()'s aChars and cAttrs), from the first to the last, written at
// once (a wide character whole); with SetBlink() on, a background's bright bit, which would blink on DOS, shows the
// dark color (the console does not blink).
METHOD DrawRow( nRow, aChars, cAttrs ) CLASS ConsoleDriver
   LOCAL aFront := ::aChars[ nRow + 1 ], cFront := ::aAttrs[ nRow + 1 ], nFirst := 1, nLast := ::nCols
   LOCAL aCells, cShown := "", nCol, nAttr

   IF aFront != NIL
      DO WHILE nFirst <= ::nCols .AND. aFront[ nFirst ] == aChars[ nFirst ] .AND. ;
         SubStr( cFront, nFirst, 1 ) == SubStr( cAttrs, nFirst, 1 )
         nFirst++
      ENDDO
      IF nFirst > ::nCols
         RETURN NIL
      ENDIF
      DO WHILE nLast > nFirst .AND. aFront[ nLast ] == aChars[ nLast ] .AND. ;
         SubStr( cFront, nLast, 1 ) == SubStr( cAttrs, nLast, 1 )
         nLast--
      ENDDO
      IF nFirst > 1 .AND. aChars[ nFirst ] == ""
         nFirst-- // a wide character's second half: written from its first
      ENDIF
      IF nLast < ::nCols .AND. aChars[ nLast + 1 ] == ""
         nLast++
      ENDIF
   ENDIF
   aCells := Array( nLast - nFirst + 1 )
   FOR nCol := nFirst TO nLast
      aCells[ nCol - nFirst + 1 ] := IIf( aChars[ nCol ] == "", "", ::oText:Shown( aChars[ nCol ] ) )
      nAttr := Asc( SubStr( cAttrs, nCol, 1 ) )
      cShown += Chr( IIf( ::lBlink, BitAnd( nAttr, 0x7F ), nAttr ) )
   NEXT
   ::oDevice:Cells( nRow, nFirst - 1, aCells, cShown )
   ::aChars[ nRow + 1 ] := aChars
   ::aAttrs[ nRow + 1 ] := cAttrs
RETURN NIL

// The cursor at the screen's while its shape is not none and it lies on the screen (one past the last column: in
// the last), its size as the shape (SetCursor()'s 1 normal: a quarter of the cell; 2 insert and 4 special: half; 3
// special: the whole cell), hidden otherwise; written when it changed.
METHOD DrawCursor( aFrame ) CLASS ConsoleDriver
   STATIC s_aSizes := { 25, 50, 100, 50 }
   LOCAL nRow := aFrame[ TERM_FRAME_ROW ], nCol := aFrame[ TERM_FRAME_COL ], nShape := aFrame[ TERM_FRAME_SHAPE ]
   LOCAL aCursor

   IF nShape > 0 .AND. nRow >= 0 .AND. nRow < aFrame[ TERM_FRAME_ROWS ] .AND. nCol >= 0 .AND. ;
      nCol <= aFrame[ TERM_FRAME_COLS ]
      aCursor := { nRow, Min( nCol, aFrame[ TERM_FRAME_COLS ] - 1 ), s_aSizes[ Min( nShape, 4 ) ] }
   ELSE
      aCursor := { 0, 0, 0 }
   ENDIF
   IF ::aCursor == NIL .OR. aCursor[ 1 ] != ::aCursor[ 1 ] .OR. aCursor[ 2 ] != ::aCursor[ 2 ] .OR. ;
      aCursor[ 3 ] != ::aCursor[ 3 ]
      ::oDevice:Cursor( aCursor[ 1 ], aCursor[ 2 ], aCursor[ 3 ] )
      ::aCursor := aCursor
   ENDIF
RETURN NIL

// The window's size followed: a new one the screen takes (a K_RESIZE comes), drawn anew from the window's top left. The
// size SetSize() gave it is the screen's to take (SetMode()), no resize of the window's.
METHOD FollowSize() CLASS ConsoleDriver
   LOCAL aSize := ::oDevice:Size()

   IF ::aAsked != NIL
      IF ::aAsked[ 1 ] == MaxRow() + 1 .AND. ::aAsked[ 2 ] == MaxCol() + 1
         ::aAsked := NIL // the screen took it
      ELSEIF aSize != NIL .AND. aSize[ 1 ] == ::aAsked[ 1 ] .AND. aSize[ 2 ] == ::aAsked[ 2 ]
         RETURN NIL
      ENDIF
   ENDIF
   IF aSize != NIL .AND. ( aSize[ 1 ] != MaxRow() + 1 .OR. aSize[ 2 ] != MaxCol() + 1 )
      ::aAsked := NIL
      ::Resized( aSize[ 1 ], aSize[ 2 ] )
      ::oDevice:Home()
      ::nRows := 0
      ::Draw( .F. )
   ENDIF
RETURN NIL

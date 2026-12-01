// VtScreen: what the terminal shows (its front), kept to send only what changed (docs/terminal.md#the-vt-driver): the
// cells of a row from the first that changed to the last, a scroll of the whole screen as the terminal's own, the
// cursor. Its methods return the bytes to send; the VT driver sends them.
#include "terminal.ch"
#include "vt.ch"

CLASS VtScreen
   EXPORTED:
   VAR nRows INIT 0 // the front's size: 0 when the terminal is to be drawn anew
   VAR nCols INIT 0
   VAR lBlink INIT .T.
   VAR nScrolled INIT 0 // the screen's scrolls drawn
   VAR nAttr INIT VT_UNKNOWN // the terminal's color attribute, cursor shape and visibility (1, 0)
   VAR nShape INIT VT_UNKNOWN
   VAR nCursorOn INIT VT_UNKNOWN
   METHOD New( oSequences ) CONSTRUCTOR
   METHOD ForgetSettings()
   METHOD Forget( nFrom, nTo )
   METHOD DrawAnew( aFrame )
   METHOD Scroll( aFrame )
   METHOD DrawRow( nRow, aChars, cAttrs )
   METHOD DrawCursor( aFrame )
   HIDDEN:
   VAR oSeq
   VAR oText
   VAR aChars // per row, its cells' text as the terminal shows them (NIL: not known)
   VAR aAttrs // per row, its cells' attributes (a byte each)
ENDCLASS

METHOD New( oSequences ) CLASS VtScreen
   ::oSeq := oSequences
   ::oText := CellText():New()
   ::aChars := {}
   ::aAttrs := {}
RETURN Self

// The terminal's settings no longer known (it continued after a stop, it was drawn anew).
METHOD ForgetSettings() CLASS VtScreen
   ::nAttr := ::nShape := ::nCursorOn := VT_UNKNOWN
RETURN NIL

// The rows nFrom to nTo (from 0) not known: each cell is drawn when the model's is.
METHOD Forget( nFrom, nTo ) CLASS VtScreen
   LOCAL nRow

   FOR nRow := nFrom TO nTo
      ::aChars[ nRow + 1 ] := Array( ::nCols )
      ::aAttrs[ nRow + 1 ] := Replicate( Chr( 0 ), ::nCols )
   NEXT
RETURN NIL

// The terminal to be drawn whole: the front sized as the model and not known, the screen cleared.
METHOD DrawAnew( aFrame ) CLASS VtScreen
   ::nRows := aFrame[ TERM_FRAME_ROWS ]
   ::nCols := aFrame[ TERM_FRAME_COLS ]
   ::lBlink := aFrame[ TERM_FRAME_BLINK ]
   ::nScrolled := aFrame[ TERM_FRAME_SCROLLED ]
   ::aChars := Array( ::nRows )
   ::aAttrs := Array( ::nRows )
   ::Forget( 0, ::nRows - 1 )
   ::nAttr := VT_UNKNOWN
RETURN ::oSeq:cClear

// The model's scrolls of the whole screen since the last drawing, as the terminal's own (VtSequences:Scroll()); the
// rows that come in are not known until the model's are drawn there.
METHOD Scroll( aFrame ) CLASS VtScreen
   LOCAL nBy := aFrame[ TERM_FRAME_SCROLLED ] - ::nScrolled, nCount := Abs( nBy ), nKeep := ::nRows - nCount
   LOCAL aChars, aAttrs, nRow

   ::nScrolled := aFrame[ TERM_FRAME_SCROLLED ]
   IF nBy == 0
      RETURN ""
   ENDIF
   ::nAttr := VT_UNKNOWN
   aChars := Array( ::nRows )
   aAttrs := Array( ::nRows )
   FOR nRow := 1 TO nKeep
      aChars[ IIf( nBy > 0, nRow, nRow + nCount ) ] := ::aChars[ IIf( nBy > 0, nRow + nCount, nRow ) ]
      aAttrs[ IIf( nBy > 0, nRow, nRow + nCount ) ] := ::aAttrs[ IIf( nBy > 0, nRow + nCount, nRow ) ]
   NEXT
   ::aChars := aChars
   ::aAttrs := aAttrs
   IF nBy > 0
      ::Forget( nKeep, ::nRows - 1 )
   ELSE
      ::Forget( 0, nCount - 1 )
   ENDIF
RETURN ::oSeq:Scroll( nBy )

// A row's cells that changed (TerminalDriver:Changes()'s aChars and cAttrs), from the first to the last, drawn (a
// wide character whole, its second cell ""); the row, the same as the terminal's outside them, is the front then.
METHOD DrawRow( nRow, aChars, cAttrs ) CLASS VtScreen
   LOCAL aFront := ::aChars[ nRow + 1 ], cFront := ::aAttrs[ nRow + 1 ], nFirst := 1, nLast := ::nCols
   LOCAL cOut, nCol, nAttr, nAttrNow := ::nAttr, cCell

   DO WHILE nFirst <= ::nCols .AND. aFront[ nFirst ] == aChars[ nFirst ] .AND. ;
      SubStr( cFront, nFirst, 1 ) == SubStr( cAttrs, nFirst, 1 )
      nFirst++
   ENDDO
   IF nFirst > ::nCols
      RETURN ""
   ENDIF
   DO WHILE nLast > nFirst .AND. aFront[ nLast ] == aChars[ nLast ] .AND. ;
      SubStr( cFront, nLast, 1 ) == SubStr( cAttrs, nLast, 1 )
      nLast--
   ENDDO
   IF nFirst > 1 .AND. aChars[ nFirst ] == ""
      nFirst-- // a wide character's second half: drawn from its first
   ENDIF
   IF nLast < ::nCols .AND. aChars[ nLast + 1 ] == ""
      nLast++
   ENDIF
   cOut := ::oSeq:MoveTo( nRow, nFirst - 1 )
   FOR nCol := nFirst TO nLast
      cCell := aChars[ nCol ]
      IF cCell == ""
         LOOP
      ENDIF
      nAttr := Asc( SubStr( cAttrs, nCol, 1 ) )
      IF nAttr != nAttrNow
         cOut += ::oSeq:Color( nAttr, ::lBlink )
         nAttrNow := nAttr
      ENDIF
      cOut += ::oText:Shown( cCell )
      IF nCol + 2 <= nLast .AND. aChars[ nCol + 1 ] == ""
         cOut += ::oSeq:MoveTo( nRow, nCol + 1 ) // the terminal may think the wide character narrower
      ENDIF
   NEXT
   ::nAttr := nAttrNow
   ::aChars[ nRow + 1 ] := aChars
   ::aAttrs[ nRow + 1 ] := cAttrs
RETURN cOut

// The cursor at the model's while its shape is not none and it lies on the screen (one past the last column: in the
// last), hidden otherwise; its shape when it changed.
METHOD DrawCursor( aFrame ) CLASS VtScreen
   LOCAL nRow := aFrame[ TERM_FRAME_ROW ], nCol := aFrame[ TERM_FRAME_COL ], nShape := aFrame[ TERM_FRAME_SHAPE ]
   LOCAL nOn, cOut := ""

   nOn := IIf( nShape > 0 .AND. nRow >= 0 .AND. nRow < aFrame[ TERM_FRAME_ROWS ] .AND. nCol >= 0 .AND. ;
      nCol <= aFrame[ TERM_FRAME_COLS ], 1, 0 )
   IF nOn == 1
      cOut += ::oSeq:MoveTo( nRow, Min( nCol, aFrame[ TERM_FRAME_COLS ] - 1 ) )
      nShape := IIf( nShape <= 4, nShape, 1 )
      IF nShape != ::nShape
         cOut += ::oSeq:Shape( nShape )
      ENDIF
      ::nShape := nShape
   ENDIF
   IF nOn != ::nCursorOn
      cOut += ::oSeq:CursorOn( nOn == 1 )
   ENDIF
   ::nCursorOn := nOn
RETURN cOut

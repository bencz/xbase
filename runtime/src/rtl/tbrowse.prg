// TBrowse and TBColumn (docs/terminal.md#tbrowse): a browse of table-oriented data in a rectangle of the screen, its
// rows from code blocks that move a data source, as Clipper's, checked against CA-Clipper 5.3 screen by screen.
#include "button.ch"
#include "inkey.ch"
#include "tbrowse.ch"

// A cell of a fetched row: its text as shown, its offset in the column, its colors (two pairs of colorSpec).
#define CELL_TEXT 1
#define CELL_OFFSET 2
#define CELL_COLORS 3
// A column shown: its number, the screen column of its cells and of the separator on its left (NIL: none).
#define SHOWN_COLUMN 1
#define SHOWN_COL 2
#define SHOWN_SEP 3
// The styles a dictionary starts with (setStyle()): TBR_SIZE's and TBC_SIZE's.
#define BROWSE_STYLES 5
#define COLUMN_STYLES 3
// The most styles a dictionary holds.
#define STYLES_MAX 4096
// What a row of the data area holds: nothing fetched yet, the row's cells (to show again, or shown), no data.
#define ROW_FETCH 0
#define ROW_DRAW 1
#define ROW_SHOWN 2
#define ROW_EMPTY 3
// Where the columns shown are laid from: the leftmost one or the rightmost one.
#define FROM_LEFT 1
#define FROM_RIGHT 2

CLASS TBColumn
   EXPORTED:
   VAR block
   VAR cargo
   VAR colorBlock INIT {|| NIL }
   VAR colSep
   VAR defColor INIT { 1, 2 }
   VAR footing INIT ""
   VAR footSep
   VAR heading INIT ""
   VAR headSep
   VAR picture
   VAR postBlock
   VAR preBlock
   VAR width
   METHOD New( cHeading, bBlock ) CONSTRUCTOR
   METHOD setStyle( nStyle, lSetting )
   HIDDEN:
   VAR aStyles
ENDCLASS

// TBColumnNew( cHeading, bBlock ): a column of a browse, its heading and the block that gives its value.
FUNCTION TBColumnNew( cHeading, bBlock )
RETURN TBColumn():New( cHeading, bBlock )

METHOD New( cHeading, bBlock ) CLASS TBColumn
   ::heading := cHeading
   ::block := bBlock
   ::aStyles := Array( COLUMN_STYLES )
   AFill( ::aStyles, .F. )
RETURN Self

METHOD setStyle( nStyle, lSetting ) CLASS TBColumn
RETURN Styled( ::aStyles, nStyle, lSetting )

CLASS TBrowse
   EXPORTED:
   VAR autoLite INIT .T.
   VAR cargo
   VAR goBottomBlock INIT {|| NIL }
   VAR goTopBlock INIT {|| NIL }
   VAR hitBottom INIT .F.
   VAR hitTop INIT .F.
   VAR mColPos INIT 0
   VAR mRowPos INIT 0
   VAR message
   VAR skipBlock INIT {|| 0 }
   VAR stable INIT .F.
   ACCESS border
   ASSIGN border( cBorder )
   ACCESS colCount
   ACCESS colorSpec
   ASSIGN colorSpec( cColorSpec )
   ACCESS colPos
   ASSIGN colPos( nColPos )
   ACCESS colSep
   ASSIGN colSep( cColSep )
   ACCESS footSep
   ASSIGN footSep( cFootSep )
   ACCESS freeze
   ASSIGN freeze( nFreeze )
   ACCESS headSep
   ASSIGN headSep( cHeadSep )
   ACCESS leftVisible
   ACCESS nBottom
   ASSIGN nBottom( nBottom )
   ACCESS nLeft
   ASSIGN nLeft( nLeft )
   ACCESS nRight
   ASSIGN nRight( nRight )
   ACCESS nTop
   ASSIGN nTop( nTop )
   ACCESS rightVisible
   ACCESS rowCount
   ACCESS rowPos
   ASSIGN rowPos( nRowPos )
   METHOD New( nTop, nLeft, nBottom, nRight ) CONSTRUCTOR
   METHOD down()
   METHOD end()
   METHOD goBottom()
   METHOD goTop()
   METHOD home()
   METHOD left()
   METHOD pageDown()
   METHOD pageUp()
   METHOD panEnd()
   METHOD panHome()
   METHOD panLeft()
   METHOD panRight()
   METHOD right()
   METHOD up()
   METHOD addColumn( oColumn )
   METHOD applyKey( nKey )
   METHOD colorRect( aRect, aColors )
   METHOD colWidth( nColumn )
   METHOD configure()
   METHOD deHilite()
   METHOD delColumn( nPos )
   METHOD forceStable()
   METHOD getColumn( nColumn )
   METHOD hilite()
   METHOD hitTest( nRow, nCol )
   METHOD insColumn( nPos, oColumn )
   METHOD invalidate()
   METHOD refreshAll()
   METHOD refreshCurrent()
   METHOD setColumn( nColumn, oColumn )
   METHOD setKey( nKey, bBlock )
   METHOD setStyle( nStyle, lSetting )
   METHOD stabilize()
   HIDDEN:
   VAR cBorder
   VAR cColorSpec
   VAR nColPosV INIT 1
   VAR cColSep INIT " "
   VAR cFootSep INIT ""
   VAR nFreeze INIT 0
   VAR cHeadSep INIT ""
   VAR nTopV
   VAR nLeftV
   VAR nBottomV
   VAR nRightV
   VAR nRowPosV INIT 1
   VAR aColumns INIT {}
   VAR aWidths INIT {}       // each column's width
   VAR lLayout INIT .T.      // the rows and the columns shown to be laid out again
   VAR lFrame INIT .T.       // the headings, the footings, the separators and the border to be shown
   VAR nHeadLines INIT 0     // the most lines of a heading, of a footing
   VAR nFootLines INIT 0
   VAR nHeadRows INIT 0      // the rows they have (fewer in a small rectangle)
   VAR nFootRows INIT 0
   VAR aIn INIT {}           // the rectangle inside the border (Inside()), at the last layout
   VAR aPairs INIT {}        // colorSpec's pairs, at the last layout
   VAR lHeadSep INIT .F.
   VAR lFootSep INIT .F.
   VAR nFirst INIT 0         // the screen row of the first data row
   VAR nRows INIT 0          // the data rows
   VAR aShown INIT {}        // the columns shown (SHOWN_*)
   VAR nLeftVis INIT 0
   VAR nRightVis INIT 0
   VAR nFrom INIT FROM_LEFT
   VAR aRows INIT {}         // each data row's ROW_* state
   VAR aCells INIT {}        // each data row's cells, by column number
   VAR aRect INIT {}         // each data row's colors given by colorRect(), by column number
   VAR nDataRow INIT 1       // the data row the data source stands at
   VAR nFilled INIT 0        // the data rows that hold data
   VAR nMove INIT 0          // the rows to move, from the moves asked since the browse was stable
   VAR nGo INIT 0            // 1: to the top, 2: to the bottom (goTop(), goBottom())
   VAR hKeys
   VAR aStyles
   METHOD Inside()
   METHOD Layout()
   METHOD LayColumns( lPan )
   METHOD Span( nFrozen )
   METHOD Fits( nFrom, nTo )
   METHOD SepOf( nColumn )
   METHOD SepWidth( nColumn )
   METHOD Pair( nPair )
   METHOD Moved( lColumns, lPan, lKeepHits )
   METHOD Settle()
   METHOD Scrolled( nRows )
   METHOD Skipped( nRows )
   METHOD Fetch( nRow )
   METHOD FillAll()
   METHOD ShowFrame()
   METHOD ShowSepRow( nRow, cSep, lHead )
   METHOD ShowRow( nRow )
   METHOD ShowCell( nRow, lSelected )
   METHOD ShowRowCell( nRow, aShown )
   METHOD ShownOf( nColumn )
   METHOD Reset()
ENDCLASS

// TBrowseNew( nTop, nLeft, nBottom, nRight ): a browse of no column, its blocks doing nothing.
FUNCTION TBrowseNew( nTop, nLeft, nBottom, nRight )
RETURN TBrowse():New( nTop, nLeft, nBottom, nRight )

// TBrowseDB( nTop, nLeft, nBottom, nRight ): a browse of the work area selected when its blocks run: GO TOP, GO
// BOTTOM, and SKIP that stops at the first and the last record.
FUNCTION TBrowseDB( nTop, nLeft, nBottom, nRight )
   LOCAL oBrowse := TBrowse():New( nTop, nLeft, nBottom, nRight )
   oBrowse:goTopBlock := {|| DBGoTop() }
   oBrowse:goBottomBlock := {|| DBGoBottom() }
   oBrowse:skipBlock := {| n | __dbSkipRows( n ) }
RETURN oBrowse

// __dbSkipRows( nRows, [bShown], [lPastEnd], [bLast] ): the work area's records skipped of the nRows asked (back when
// negative), the rows of a browse: the records it shows (__dbShown()) that bShown (NIL: every one) shows, short of
// nRows at the first or the last record or at one bShown hides; with lPastEnd the record past the end counts as a row
// (a browse adding records). From past the end, bLast goes to the last row first. The records skipped; 0 in a table
// of none.
FUNCTION __dbSkipRows( nRows, bShown, lPastEnd, bLast )
   LOCAL nDone := 0, nWay := IIf( nRows < 0, -1, 1 )
   IF LastRec() == 0 .OR. nRows == 0
      IF LastRec() != 0
         dbSkip( 0 )
      ENDIF
      RETURN 0
   ENDIF
   IF nWay < 0 .AND. Eof() .AND. bLast != NIL
      Eval( bLast )
      nDone := -1
   ENDIF
   DO WHILE nDone != nRows .AND. !( nWay > 0 .AND. Eof() ) .AND. RowStep( nWay, bShown, lPastEnd == .T. )
      nDone += nWay
   ENDDO
RETURN nDone

// One record in direction nWay: whether it is a row. A record bShown hides ends the rows as the table's end does:
// forward with lPastEnd the row is then the record past the end (where a skip past the last record leaves the table);
// otherwise, and at the first record, the step is taken back.
STATIC FUNCTION RowStep( nWay, bShown, lPastEnd )
   dbSkip( nWay )
   IF nWay < 0 .AND. Bof()
      RETURN .F.
   ENDIF
   IF __dbShown() .AND. ( bShown == NIL .OR. Eval( bShown ) )
      RETURN .T.
   ENDIF
   IF nWay > 0 .AND. lPastEnd
      dbGoBottom()
      dbSkip()
      RETURN .T.
   ENDIF
   dbSkip( -nWay )
RETURN .F.

// TApplyKey( nKey, oBrowse ): oBrowse:applyKey( nKey ), as Clipper's function of the class.
FUNCTION TApplyKey( nKey, oBrowse )
RETURN oBrowse:applyKey( nKey )

// TBMouse( oBrowse, nRow, nCol ): the browse's cursor moved to the cell at the screen's row and column: TBR_CONTINUE;
// TBR_EXCEPTION when no cell is there.
FUNCTION TBMouse( oBrowse, nRow, nCol )
   IF oBrowse:hitTest( nRow, nCol ) != HTCELL
      RETURN TBR_EXCEPTION
   ENDIF
   oBrowse:rowPos := oBrowse:mRowPos
   oBrowse:colPos := oBrowse:mColPos
RETURN TBR_CONTINUE

METHOD New( nTop, nLeft, nBottom, nRight ) CLASS TBrowse
   ::nTopV := nTop
   ::nLeftV := nLeft
   ::nBottomV := nBottom
   ::nRightV := nRight
   ::cColorSpec := SetColor()
   ::aStyles := Array( BROWSE_STYLES )
   AFill( ::aStyles, .F. )
   ::hKeys := { K_DOWN => {| o | o:down(), TBR_CONTINUE }, ;
                K_END => {| o | o:end(), TBR_CONTINUE }, ;
                K_CTRL_PGDN => {| o | o:goBottom(), TBR_CONTINUE }, ;
                K_CTRL_PGUP => {| o | o:goTop(), TBR_CONTINUE }, ;
                K_HOME => {| o | o:home(), TBR_CONTINUE }, ;
                K_LEFT => {| o | o:left(), TBR_CONTINUE }, ;
                K_PGDN => {| o | o:pageDown(), TBR_CONTINUE }, ;
                K_PGUP => {| o | o:pageUp(), TBR_CONTINUE }, ;
                K_CTRL_END => {| o | o:panEnd(), TBR_CONTINUE }, ;
                K_CTRL_HOME => {| o | o:panHome(), TBR_CONTINUE }, ;
                K_CTRL_LEFT => {| o | o:panLeft(), TBR_CONTINUE }, ;
                K_CTRL_RIGHT => {| o | o:panRight(), TBR_CONTINUE }, ;
                K_RIGHT => {| o | o:right(), TBR_CONTINUE }, ;
                K_UP => {| o | o:up(), TBR_CONTINUE }, ;
                K_ESC => {|| TBR_EXIT }, ;
                K_LBUTTONDOWN => {| o | TBMouse( o, MRow(), MCol() ) } }
RETURN Self

ACCESS border CLASS TBrowse
RETURN ::cBorder

ASSIGN border( cBorder ) CLASS TBrowse
   ::cBorder := cBorder
   ::Reset()
RETURN cBorder

ACCESS colCount CLASS TBrowse
RETURN Len( ::aColumns )

ACCESS colorSpec CLASS TBrowse
RETURN ::cColorSpec

ASSIGN colorSpec( cColorSpec ) CLASS TBrowse
   ::cColorSpec := cColorSpec
   ::aPairs := __Split( IIf( ValType( cColorSpec ) $ "CM", cColorSpec, SetColor() ), "," )
   ::invalidate()
RETURN cColorSpec

ACCESS colPos CLASS TBrowse
RETURN ::nColPosV

ASSIGN colPos( nColPos ) CLASS TBrowse
   IF ValType( nColPos ) == "N"
      ::ShowCell( ::nRowPosV, .F. )
      ::nColPosV := Int( nColPos )
      ::Moved( .T., .F., .T. )
   ENDIF
RETURN nColPos

ACCESS colSep CLASS TBrowse
RETURN ::cColSep

ASSIGN colSep( cColSep ) CLASS TBrowse
   ::cColSep := cColSep
   ::Reset()
RETURN cColSep

ACCESS footSep CLASS TBrowse
RETURN ::cFootSep

ASSIGN footSep( cFootSep ) CLASS TBrowse
   ::cFootSep := cFootSep
   ::Reset()
RETURN cFootSep

ACCESS freeze CLASS TBrowse
RETURN ::nFreeze

// freeze: as many columns as there are at most, and only when they fit the browse (Clipper's); else unchanged.
ASSIGN freeze( nFreeze ) CLASS TBrowse
   LOCAL nWidth := 0, i
   IF ValType( nFreeze ) == "N"
      nFreeze := Max( 0, Min( Int( nFreeze ), Len( ::aColumns ) ) )
      FOR i := 1 TO nFreeze
         nWidth += ::aWidths[ i ] + IIf( i > 1, ::SepWidth( i ), 0 )
      NEXT
      IF nWidth <= ::Inside()[ 4 ] - ::Inside()[ 2 ] + 1
         ::nFreeze := nFreeze
         ::Reset()
      ENDIF
   ENDIF
RETURN nFreeze

ACCESS headSep CLASS TBrowse
RETURN ::cHeadSep

ASSIGN headSep( cHeadSep ) CLASS TBrowse
   ::cHeadSep := cHeadSep
   ::Reset()
RETURN cHeadSep

ACCESS leftVisible CLASS TBrowse
RETURN ::nLeftVis

ACCESS nBottom CLASS TBrowse
RETURN ::nBottomV

ASSIGN nBottom( nBottom ) CLASS TBrowse
   ::nBottomV := nBottom
   ::Reset()
RETURN nBottom

ACCESS nLeft CLASS TBrowse
RETURN ::nLeftV

ASSIGN nLeft( nLeft ) CLASS TBrowse
   ::nLeftV := nLeft
   ::Reset()
RETURN nLeft

ACCESS nRight CLASS TBrowse
RETURN ::nRightV

ASSIGN nRight( nRight ) CLASS TBrowse
   ::nRightV := nRight
   ::Reset()
RETURN nRight

ACCESS nTop CLASS TBrowse
RETURN ::nTopV

ASSIGN nTop( nTop ) CLASS TBrowse
   ::nTopV := nTop
   ::Reset()
RETURN nTop

ACCESS rightVisible CLASS TBrowse
RETURN ::nRightVis

ACCESS rowCount CLASS TBrowse
   IF ::lLayout
      ::Layout()
   ENDIF
RETURN ::nRows

ACCESS rowPos CLASS TBrowse
RETURN ::nRowPosV

ASSIGN rowPos( nRowPos ) CLASS TBrowse
   IF ValType( nRowPos ) == "N"
      ::ShowCell( ::nRowPosV, .F. )
      ::nRowPosV := Max( 1, Int( nRowPos ) )
      ::Moved( .F., .F., .T. )
   ENDIF
RETURN nRowPos

METHOD down() CLASS TBrowse
   ::nMove++
   ::Moved()
RETURN Self

METHOD up() CLASS TBrowse
   ::nMove--
   ::Moved()
RETURN Self

METHOD pageDown() CLASS TBrowse
   ::nMove += Max( 1, ::rowCount )
   ::Moved()
RETURN Self

METHOD pageUp() CLASS TBrowse
   ::nMove -= Max( 1, ::rowCount )
   ::Moved()
RETURN Self

METHOD goTop() CLASS TBrowse
   ::nGo := 1
   ::nMove := 0
   ::Moved()
RETURN Self

METHOD goBottom() CLASS TBrowse
   ::nGo := 2
   ::nMove := 0
   ::Moved()
RETURN Self

METHOD left() CLASS TBrowse
   ::hitTop := ::hitBottom := .F.
   IF ::nColPosV > 1
      ::colPos := ::nColPosV - 1
   ENDIF
RETURN Self

METHOD right() CLASS TBrowse
   ::hitTop := ::hitBottom := .F.
   IF ::nColPosV < Len( ::aColumns )
      ::colPos := ::nColPosV + 1
   ENDIF
RETURN Self

METHOD home() CLASS TBrowse
   ::hitTop := ::hitBottom := .F.
   ::colPos := Max( 1, ::nLeftVis )
RETURN Self

METHOD end() CLASS TBrowse
   ::hitTop := ::hitBottom := .F.
   ::colPos := IIf( ::nRightVis > 0, ::nRightVis, Min( ::nFreeze, Len( ::aColumns ) ) )
RETURN Self

METHOD panHome() CLASS TBrowse
   ::hitTop := ::hitBottom := .F.
   ::nLeftVis := ::nFreeze + 1
   ::nFrom := FROM_LEFT
   ::colPos := 1
RETURN Self

METHOD panEnd() CLASS TBrowse
   ::hitTop := ::hitBottom := .F.
   ::nRightVis := Len( ::aColumns )
   ::nFrom := FROM_RIGHT
   ::colPos := Len( ::aColumns )
RETURN Self

METHOD panLeft() CLASS TBrowse
   ::hitTop := ::hitBottom := .F.
   IF ::nLeftVis > ::nFreeze + 1
      ::deHilite()
      ::nLeftVis--
      ::nFrom := FROM_LEFT
      ::Moved( .T., .T. )
   ENDIF
RETURN Self

METHOD panRight() CLASS TBrowse
   ::hitTop := ::hitBottom := .F.
   IF ::nRightVis > 0 .AND. ::nRightVis < Len( ::aColumns )
      ::deHilite()
      ::nRightVis++
      ::nFrom := FROM_RIGHT
      ::Moved( .T., .T. )
   ENDIF
RETURN Self

METHOD addColumn( oColumn ) CLASS TBrowse
   AAdd( ::aColumns, oColumn )
   AAdd( ::aWidths, ColumnWidth( oColumn ) )
   ::Reset()
RETURN Self

METHOD insColumn( nPos, oColumn ) CLASS TBrowse
   IF ValType( nPos ) == "N" .AND. nPos >= 1 .AND. nPos <= Len( ::aColumns ) + 1
      AAdd( ::aColumns, NIL )
      AIns( ::aColumns, nPos )
      ::aColumns[ nPos ] := oColumn
      AAdd( ::aWidths, NIL )
      AIns( ::aWidths, nPos )
      ::aWidths[ nPos ] := ColumnWidth( oColumn )
      ::Reset()
   ENDIF
RETURN oColumn

METHOD delColumn( nPos ) CLASS TBrowse
   LOCAL oColumn
   IF ValType( nPos ) == "N" .AND. nPos >= 1 .AND. nPos <= Len( ::aColumns )
      oColumn := ::aColumns[ nPos ]
      ADel( ::aColumns, nPos )
      ASize( ::aColumns, Len( ::aColumns ) - 1 )
      ADel( ::aWidths, nPos )
      ASize( ::aWidths, Len( ::aWidths ) - 1 )
      ::nColPosV := Max( 1, Min( ::nColPosV, Len( ::aColumns ) ) )
      ::Reset()
   ENDIF
RETURN oColumn

METHOD setColumn( nColumn, oColumn ) CLASS TBrowse
   LOCAL oWas
   IF ValType( nColumn ) == "N" .AND. nColumn >= 1 .AND. nColumn <= Len( ::aColumns )
      oWas := ::aColumns[ nColumn ]
      ::aColumns[ nColumn ] := oColumn
      ::aWidths[ nColumn ] := ColumnWidth( oColumn )
      ::Reset()
   ENDIF
RETURN oWas

METHOD getColumn( nColumn ) CLASS TBrowse
RETURN IIf( ValType( nColumn ) == "N" .AND. nColumn >= 1 .AND. nColumn <= Len( ::aColumns ), ::aColumns[ nColumn ], ;
            NIL )

METHOD colWidth( nColumn ) CLASS TBrowse
RETURN IIf( ValType( nColumn ) == "N" .AND. nColumn >= 1 .AND. nColumn <= Len( ::aWidths ), ::aWidths[ nColumn ], 0 )

METHOD configure() CLASS TBrowse
   LOCAL i
   FOR i := 1 TO Len( ::aColumns )
      ::aWidths[ i ] := ColumnWidth( ::aColumns[ i ] )
   NEXT
   ::Reset()
RETURN Self

METHOD invalidate() CLASS TBrowse
   LOCAL i
   ::lFrame := .T.
   FOR i := 1 TO Len( ::aRows )
      IF ::aRows[ i ] == ROW_SHOWN
         ::aRows[ i ] := ROW_DRAW
      ENDIF
   NEXT
   ::stable := .F.
   ::hitTop := ::hitBottom := .F.
RETURN Self

// refreshAll(): every row fetched again, the data source taken to the top row now (the rows from the record there);
// the cursor keeps its row, also when fewer records come before the data source's than rows above it.
METHOD refreshAll() CLASS TBrowse
   LOCAL i
   ::Skipped( 1 - ::nDataRow )
   ::nDataRow := 1
   AFill( ::aRows, ROW_FETCH )
   FOR i := 1 TO Len( ::aRect )
      ::aRect[ i ] := Array( Len( ::aColumns ) )
   NEXT
   ::nFilled := ::nRows
   ::stable := .F.
   ::hitTop := ::hitBottom := .F.
RETURN Self

METHOD refreshCurrent() CLASS TBrowse
   IF ::nRowPosV <= Len( ::aRows )
      ::aRows[ ::nRowPosV ] := ROW_FETCH
      ::aRect[ ::nRowPosV ] := Array( Len( ::aColumns ) )
   ENDIF
   ::stable := .F.
   ::hitTop := ::hitBottom := .F.
RETURN Self

METHOD colorRect( aRect, aColors ) CLASS TBrowse
   LOCAL r, c, i
   IF ::lLayout
      ::Layout()
   ENDIF
   FOR r := Max( 1, aRect[ 1 ] ) TO Min( ::nRows, aRect[ 3 ] )
      FOR c := Max( 1, aRect[ 2 ] ) TO Min( Len( ::aColumns ), aRect[ 4 ] )
         ::aRect[ r ][ c ] := aColors
      NEXT
      IF ::aRows[ r ] == ROW_SHOWN
         FOR i := 1 TO Len( ::aShown )
            c := ::aShown[ i ][ SHOWN_COLUMN ]
            IF c >= aRect[ 2 ] .AND. c <= aRect[ 4 ]
               ::ShowRowCell( r, ::aShown[ i ] )
            ENDIF
         NEXT
      ENDIF
   NEXT
RETURN Self

METHOD hilite() CLASS TBrowse
   ::ShowCell( ::nRowPosV, .T. )
RETURN Self

METHOD deHilite() CLASS TBrowse
   ::ShowCell( ::nRowPosV, .F. )
   ::hitTop := ::hitBottom := .F.
RETURN Self

METHOD forceStable() CLASS TBrowse
   IF !::stable
      DO WHILE !::stabilize()
      ENDDO
   ENDIF
RETURN Self

// stabilize(): a step of the browse's display: the layout, the frame, the moves asked, then a row fetched (.F.); once
// every row is shown, the data source at the cursor's row, the cell highlighted (autoLite) and the cursor at its start
// (.T.); on a stable browse, the cursor put back at the cell's start.
METHOD stabilize() CLASS TBrowse
   LOCAL i
   IF ::stable
      ::ShowCell( ::nRowPosV, NIL )
      RETURN .T.
   ENDIF
   IF Empty( ::aColumns )
      IF ::nGo != 0
         Eval( IIf( ::nGo == 1, ::goTopBlock, ::goBottomBlock ) )
      ENDIF
      ::nGo := ::nMove := 0
      ::stable := .T.
      RETURN .T.
   ENDIF
   IF ::lLayout
      ::Layout()
   ENDIF
   IF ::lFrame
      ::ShowFrame()
   ENDIF
   IF ::nGo != 0 .OR. ::nMove != 0
      ::Settle()
   ENDIF
   i := AScan( ::aRows, ROW_FETCH )
   IF i > 0
      ::Fetch( i )
      RETURN .F.
   ENDIF
   FOR i := 1 TO ::nRows
      IF ::aRows[ i ] == ROW_DRAW
         ::ShowRow( i )
      ENDIF
   NEXT
   ::nRowPosV := Max( 1, Min( ::nRowPosV, ::nFilled ) )
   ::nDataRow += ::Skipped( ::nRowPosV - ::nDataRow )
   IF ::autoLite
      ::hilite()
   ELSE
      ::ShowCell( ::nRowPosV, NIL )
   ENDIF
   ::stable := .T.
RETURN .T.

METHOD applyKey( nKey ) CLASS TBrowse
   LOCAL bBlock := ::setKey( nKey )
   IF bBlock == NIL
      bBlock := ::setKey( 0 )
      IF bBlock == NIL
         RETURN TBR_EXCEPTION
      ENDIF
   ENDIF
RETURN Eval( bBlock, Self, nKey )

METHOD setKey( nKey, bBlock ) CLASS TBrowse
   LOCAL bWas := HGetDef( ::hKeys, nKey )
   IF PCount() > 1
      IF bBlock == NIL
         IF HHasKey( ::hKeys, nKey )
            HDel( ::hKeys, nKey )
         ENDIF
      ELSE
         ::hKeys[ nKey ] := bBlock
         RETURN bBlock
      ENDIF
   ENDIF
RETURN bWas

METHOD setStyle( nStyle, lSetting ) CLASS TBrowse
RETURN Styled( ::aStyles, nStyle, lSetting )

// hitTest( nRow, nCol ): where the screen's row and column are on the browse (button.ch's HT* codes); on a cell, its
// data row and column in mRowPos and mColPos.
METHOD hitTest( nRow, nCol ) CLASS TBrowse
   LOCAL aInside := ::Inside(), nAt, i
   IF ::lLayout
      ::Layout()
   ENDIF
   IF nRow < ::nTopV .OR. nRow > ::nBottomV .OR. nCol < ::nLeftV .OR. nCol > ::nRightV
      RETURN HTNOWHERE
   ENDIF
   IF !( aInside[ 1 ] == ::nTopV )
      DO CASE
      CASE nRow == ::nTopV
         RETURN IIf( nCol == ::nLeftV, HTTOPLEFT, IIf( nCol == ::nRightV, HTTOPRIGHT, HTTOP ) )
      CASE nRow == ::nBottomV
         RETURN IIf( nCol == ::nLeftV, HTBOTTOMLEFT, IIf( nCol == ::nRightV, HTBOTTOMRIGHT, HTBOTTOM ) )
      CASE nCol == ::nLeftV
         RETURN HTLEFT
      CASE nCol == ::nRightV
         RETURN HTRIGHT
      ENDCASE
   ENDIF
   DO CASE
   CASE nRow < aInside[ 1 ] + ::nHeadRows
      RETURN HTHEADING
   CASE ::lHeadSep .AND. nRow == ::nFirst - 1
      RETURN HTHEADSEP
   CASE nRow >= ::nFirst + ::nRows
      RETURN IIf( ::lFootSep .AND. nRow == ::nFirst + ::nRows, HTFOOTSEP, HTFOOTING )
   ENDCASE
   FOR i := 1 TO Len( ::aShown )
      nAt := ::aShown[ i ][ SHOWN_SEP ]
      IF nAt != NIL .AND. nCol >= nAt .AND. nCol < nAt + ::SepWidth( ::aShown[ i ][ SHOWN_COLUMN ] )
         RETURN HTCOLSEP
      ENDIF
      nAt := ::aShown[ i ][ SHOWN_COL ]
      IF nCol >= nAt .AND. nCol < nAt + ::aWidths[ ::aShown[ i ][ SHOWN_COLUMN ] ]
         ::mRowPos := nRow - ::nFirst + 1
         ::mColPos := ::aShown[ i ][ SHOWN_COLUMN ]
         RETURN HTCELL
      ENDIF
   NEXT
RETURN HTNOWHERE

// The rectangle inside the border: { top, left, bottom, right }.
METHOD Inside() CLASS TBrowse
   LOCAL nIn := IIf( ValType( ::cBorder ) $ "CM" .AND. CharLen( ::cBorder ) == 8, 1, 0 )
RETURN { ::nTopV + nIn, ::nLeftV + nIn, ::nBottomV - nIn, ::nRightV - nIn }

// The rows: the headings (as many as the most lines a heading has), the heading separator when one is given, the data
// rows, the footing separator, the footings; the columns shown.
METHOD Layout() CLASS TBrowse
   LOCAL nWas := ::nRows, nLeft, i
   ::aIn := ::Inside()
   ::aPairs := __Split( IIf( ValType( ::cColorSpec ) $ "CM", ::cColorSpec, SetColor() ), "," )
   ::nHeadLines := ::nFootLines := 0
   ::lHeadSep := !Empty( ::cHeadSep )
   ::lFootSep := !Empty( ::cFootSep )
   FOR i := 1 TO Len( ::aColumns )
      ::nHeadLines := Max( ::nHeadLines, Len( Lines( ::aColumns[ i ]:heading ) ) )
      ::nFootLines := Max( ::nFootLines, Len( Lines( ::aColumns[ i ]:footing ) ) )
      ::lHeadSep := ::lHeadSep .OR. !Empty( ::aColumns[ i ]:headSep )
      ::lFootSep := ::lFootSep .OR. !Empty( ::aColumns[ i ]:footSep )
   NEXT
   // A data row first; then, as the rows left allow, the heading separator, the footing separator, the headings'
   // lines (the first ones), the footings' (Clipper's order); the rest data rows.
   nLeft := ::aIn[ 3 ] - ::aIn[ 1 ]
   IF nLeft < 0
      ::lHeadSep := ::lFootSep := .F.
      ::nHeadRows := ::nFootRows := 0
      ::nRows := 0
   ELSE
      ::lHeadSep := ::lHeadSep .AND. nLeft > 0
      nLeft -= IIf( ::lHeadSep, 1, 0 )
      ::lFootSep := ::lFootSep .AND. nLeft > 0
      nLeft -= IIf( ::lFootSep, 1, 0 )
      ::nHeadRows := Min( ::nHeadLines, nLeft )
      nLeft -= ::nHeadRows
      ::nFootRows := Min( ::nFootLines, nLeft )
      ::nRows := 1 + nLeft - ::nFootRows
   ENDIF
   ::nFirst := ::aIn[ 1 ] + ::nHeadRows + IIf( ::lHeadSep, 1, 0 )
   IF ::nRows != nWas .OR. Len( ::aRows ) != ::nRows
      ASize( ::aRows, ::nRows )
      ASize( ::aCells, ::nRows )
      ASize( ::aRect, ::nRows )
   ENDIF
   AFill( ::aRows, ROW_FETCH )
   FOR i := 1 TO ::nRows
      IF ValType( ::aRect[ i ] ) != "A" .OR. Len( ::aRect[ i ] ) != Len( ::aColumns )
         ::aRect[ i ] := Array( Len( ::aColumns ) )
      ENDIF
   NEXT
   ::nFilled := ::nRows
   ::LayColumns()
   ::lLayout := .F.
   ::lFrame := .T.
RETURN NIL

// The columns shown: the frozen ones from the left, then, after the separator of the first unfrozen one shown, as many
// unfrozen ones as fit, from the leftmost one (or back from the rightmost one) the cursor's column among them, in the
// middle of the room left; with no frozen column, all in the middle; with every column frozen, none but them.
METHOD LayColumns( lPan ) CLASS TBrowse
   LOCAL aInside := ::aIn, nCount := Len( ::aColumns ), nFrozen, nAt, nWidth, i
   ::nColPosV := Max( 1, Min( ::nColPosV, nCount ) )
   nFrozen := Min( ::nFreeze, nCount )
   ::aShown := {}
   IF nCount == 0
      ::nLeftVis := ::nRightVis := 0
      RETURN NIL
   ENDIF
   ::Span( nFrozen )
   IF ::nColPosV > nFrozen .AND. ( ::nColPosV < ::nLeftVis .OR. ::nColPosV > ::nRightVis )
      IF lPan == .T. // a pan keeps the columns it shows: the cursor goes among them
         ::nColPosV := IIf( ::nColPosV < ::nLeftVis, ::nLeftVis, ::nRightVis )
      ELSE           // the cursor's column brought into view, from the side it is on
         ::nFrom := IIf( ::nColPosV < ::nLeftVis, FROM_LEFT, FROM_RIGHT )
         ::nLeftVis := ::nRightVis := ::nColPosV
         ::Span( nFrozen )
      ENDIF
   ENDIF
   nAt := aInside[ 2 ]
   FOR i := 1 TO nFrozen
      AAdd( ::aShown, { i, nAt + IIf( i > 1, ::SepWidth( i ), 0 ), IIf( i > 1, nAt, NIL ) } )
      nAt := ATail( ::aShown )[ SHOWN_COL ] + ::aWidths[ i ]
   NEXT
   IF ::nLeftVis > 0 .AND. ::nLeftVis <= nCount
      nWidth := 0
      FOR i := ::nLeftVis TO ::nRightVis
         nWidth += ::aWidths[ i ] + IIf( i > ::nLeftVis, ::SepWidth( i ), 0 )
      NEXT
      IF nFrozen > 0
         AAdd( ::aShown, { ::nLeftVis, 0, nAt } )
         nAt += ::SepWidth( ::nLeftVis )
      ELSE
         AAdd( ::aShown, { ::nLeftVis, 0, NIL } )
      ENDIF
      nAt += Max( 0, Int( ( aInside[ 4 ] + 1 - nAt - nWidth ) / 2 ) )
      ATail( ::aShown )[ SHOWN_COL ] := nAt
      nAt += ::aWidths[ ::nLeftVis ]
      FOR i := ::nLeftVis + 1 TO ::nRightVis
         AAdd( ::aShown, { i, nAt + ::SepWidth( i ), nAt } )
         nAt := ATail( ::aShown )[ SHOWN_COL ] + ::aWidths[ i ]
      NEXT
   ENDIF
RETURN NIL

// The unfrozen columns shown: from leftVisible on as many as fit, or back from rightVisible (nFrom); none when every
// column is frozen, leftVisible then past the last column and rightVisible the last one.
METHOD Span( nFrozen ) CLASS TBrowse
   LOCAL nCount := Len( ::aColumns ), nLeftVis, nRightVis
   IF nFrozen >= nCount
      ::nLeftVis := nCount + 1
      ::nRightVis := nCount
      RETURN NIL
   ENDIF
   IF ::nFrom == FROM_RIGHT
      nRightVis := Max( nFrozen + 1, Min( ::nRightVis, nCount ) )
      nLeftVis := nRightVis
      DO WHILE nLeftVis > nFrozen + 1 .AND. ::Fits( nLeftVis - 1, nRightVis )
         nLeftVis--
      ENDDO
   ELSE
      nLeftVis := Max( nFrozen + 1, Min( ::nLeftVis, nCount ) )
      nRightVis := nLeftVis
   ENDIF
   DO WHILE nRightVis < nCount .AND. ::Fits( nLeftVis, nRightVis + 1 )
      nRightVis++
   ENDDO
   ::nLeftVis := nLeftVis
   ::nRightVis := nRightVis
RETURN NIL

// Whether the unfrozen columns nFrom to nTo fit beside the frozen ones.
METHOD Fits( nFrom, nTo ) CLASS TBrowse
   LOCAL aInside := ::aIn, nWidth := 0, nFrozen := Min( ::nFreeze, Len( ::aColumns ) ), i
   FOR i := 1 TO nFrozen
      nWidth += ::aWidths[ i ] + IIf( i > 1, ::SepWidth( i ), 0 )
   NEXT
   FOR i := nFrom TO nTo
      nWidth += ::aWidths[ i ] + IIf( i > nFrom .OR. nFrozen > 0, ::SepWidth( i ), 0 )
   NEXT
RETURN nWidth <= aInside[ 4 ] - aInside[ 2 ] + 1

// The separator on the left of column nColumn: its own, else the browse's.
METHOD SepOf( nColumn ) CLASS TBrowse
   LOCAL cSep := ::aColumns[ nColumn ]:colSep
RETURN IIf( ValType( cSep ) $ "CM", cSep, IIf( ValType( ::cColSep ) $ "CM", ::cColSep, "" ) )

METHOD SepWidth( nColumn ) CLASS TBrowse
RETURN __ScreenCells( ::SepOf( nColumn ) )

// Pair nPair of colorSpec (the first one for a pair it does not have).
METHOD Pair( nPair ) CLASS TBrowse
   LOCAL aPairs := ::aPairs
RETURN IIf( ValType( nPair ) == "N" .AND. nPair >= 1 .AND. nPair <= Len( aPairs ) .AND. !Empty( aPairs[ nPair ] ), ;
            aPairs[ nPair ], aPairs[ 1 ] )

// The browse unstable after a move asked (hitTop and hitBottom cleared, unless lKeepHits: an assignment of rowPos or
// colPos); with lColumns, the columns shown laid out again for the cursor's column (the frame and the rows shown again
// when they change).
METHOD Moved( lColumns, lPan, lKeepHits ) CLASS TBrowse
   LOCAL aWas := ::aShown
   ::stable := .F.
   IF lKeepHits != .T.
      ::hitTop := ::hitBottom := .F.
   ENDIF
   IF lColumns == .T. .AND. !::lLayout
      ::LayColumns( lPan )
      IF !SameShown( aWas, ::aShown )
         ::lFrame := .T.
         AFill( ::aRows, ROW_FETCH )
      ENDIF
   ENDIF
RETURN NIL

// The moves asked: to the top or the bottom, then by rows (Clipper's): within the rows that hold data the cursor moves;
// past them the rows scroll by as many as asked (as many as there are beyond the edge), the cursor's row kept; when
// none are, the cursor goes to the last row (the first), and when it is there, hitBottom (hitTop) tells.
METHOD Settle() CLASS TBrowse
   LOCAL nMove := ::nMove, nTo, nSkipped, nFilled
   ::nMove := 0
   IF ::nGo == 1
      Eval( ::goTopBlock )
      ::nDataRow := ::nRowPosV := 1
      AFill( ::aRows, ROW_FETCH )
      ::nFilled := ::nRows
   ELSEIF ::nGo == 2
      Eval( ::goBottomBlock )
      ::nDataRow := 1
      ::nRowPosV := 1 - ::Skipped( 1 - ::nRows )
      AFill( ::aRows, ROW_FETCH )
      ::nFilled := ::nRows
   ENDIF
   ::nGo := 0
   IF nMove == 0
      RETURN NIL
   ENDIF
   ::FillAll()
   nTo := ::nRowPosV + nMove
   IF nTo > ::nFilled .AND. ::nFilled < ::nRows // the data may have grown: the rows past its end fetched again
      AFill( ::aRows, ROW_FETCH, ::nFilled + 1 )
      ::nFilled := ::nRows
      ::FillAll()
   ENDIF
   ::deHilite()
   IF nTo >= 1 .AND. nTo <= ::nFilled
      ::nRowPosV := nTo
   ELSEIF nMove > 0
      nFilled := ::nFilled
      ::nDataRow += ::Skipped( nFilled - ::nDataRow )
      nSkipped := ::Skipped( nMove )
      IF nSkipped <= 0
         ::hitBottom := ( ::nRowPosV >= nFilled )
         ::nRowPosV := nFilled
      ELSE
         ::Scrolled( nSkipped )
         ::nDataRow := nFilled
      ENDIF
   ELSE
      ::nDataRow += ::Skipped( 1 - ::nDataRow )
      nSkipped := ::Skipped( nMove )
      IF nSkipped >= 0
         ::hitTop := ( ::nRowPosV <= 1 )
         ::nRowPosV := 1
      ELSE
         ::Scrolled( nSkipped )
         ::nDataRow := 1
      ENDIF
   ENDIF
RETURN NIL

// The data rows scrolled by nRows (up when positive): the rows kept shown again, the others fetched.
METHOD Scrolled( nRows ) CLASS TBrowse
   LOCAL aRows := Array( ::nRows ), aCells := Array( ::nRows ), aRect := Array( ::nRows ), nFrom, i
   FOR i := 1 TO ::nRows
      nFrom := i + nRows
      IF nFrom >= 1 .AND. nFrom <= ::nRows .AND. ::aRows[ nFrom ] != ROW_FETCH .AND. ::aRows[ nFrom ] != ROW_EMPTY
         aRows[ i ] := ROW_DRAW
         aCells[ i ] := ::aCells[ nFrom ]
         aRect[ i ] := ::aRect[ nFrom ]
      ELSE
         aRows[ i ] := ROW_FETCH
         aRect[ i ] := Array( Len( ::aColumns ) )
      ENDIF
   NEXT
   ::aRows := aRows
   ::aCells := aCells
   ::aRect := aRect
   ::nFilled := ::nRows
RETURN NIL

// skipBlock run for nRows: the rows skipped (a number, 0 for another value).
METHOD Skipped( nRows ) CLASS TBrowse
   LOCAL nSkipped
   IF nRows == 0 .AND. ::stable
      RETURN 0
   ENDIF
   nSkipped := Eval( ::skipBlock, nRows )
RETURN IIf( ValType( nSkipped ) == "N", Int( nSkipped ), 0 )

// Row nRow fetched: the data source taken there, each column shown evaluated (a row past the data's end has none).
METHOD Fetch( nRow ) CLASS TBrowse
   LOCAL nWant := nRow - ::nDataRow, nSkipped, aCells, aShown, oColumn, xValue, aColors, i
   IF nRow > ::nFilled
      ::aRows[ nRow ] := ROW_EMPTY
      ::ShowRow( nRow )
      RETURN NIL
   ENDIF
   nSkipped := Eval( ::skipBlock, nWant )
   nSkipped := IIf( ValType( nSkipped ) == "N", Int( nSkipped ), 0 )
   ::nDataRow += nSkipped
   IF nSkipped != nWant
      ::nFilled := nRow - 1
      FOR i := nRow TO ::nRows
         ::aRows[ i ] := ROW_EMPTY
         ::ShowRow( i )
      NEXT
      RETURN NIL
   ENDIF
   aCells := Array( Len( ::aColumns ) )
   FOR i := 1 TO Len( ::aShown )
      aShown := ::aShown[ i ]
      oColumn := ::aColumns[ aShown[ SHOWN_COLUMN ] ]
      xValue := Eval( oColumn:block )
      aColors := IIf( ValType( oColumn:colorBlock ) == "B", Eval( oColumn:colorBlock, xValue ), NIL )
      IF ValType( aColors ) != "A"
         aColors := oColumn:defColor
      ENDIF
      aCells[ aShown[ SHOWN_COLUMN ] ] := CellOf( oColumn, xValue, ::aWidths[ aShown[ SHOWN_COLUMN ] ], aColors )
   NEXT
   ::aCells[ nRow ] := aCells
   ::aRows[ nRow ] := ROW_DRAW
   ::ShowRow( nRow )
RETURN NIL

// Every row fetched.
METHOD FillAll() CLASS TBrowse
   LOCAL i
   DO WHILE ( i := AScan( ::aRows, ROW_FETCH ) ) > 0
      ::Fetch( i )
   ENDDO
RETURN NIL

// The rectangle cleared, the border, the headings, the separator rows and the footings.
METHOD ShowFrame() CLASS TBrowse
   LOCAL aInside := ::aIn, cStandard := ::Pair( 1 ), nRow, nAt, aShown, oColumn, aLines, nColumn, i, k
   DispBegin()
   DispBox( aInside[ 1 ], aInside[ 2 ], aInside[ 3 ], aInside[ 4 ], Space( 9 ), cStandard )
   IF aInside[ 1 ] != ::nTopV
      DispBox( ::nTopV, ::nLeftV, ::nBottomV, ::nRightV, ::cBorder, cStandard )
   ENDIF
   FOR i := 1 TO Len( ::aShown )
      aShown := ::aShown[ i ]
      nColumn := aShown[ SHOWN_COLUMN ]
      oColumn := ::aColumns[ nColumn ]
      aLines := Lines( oColumn:heading )
      FOR k := 1 TO ::nHeadRows
         nAt := k - ( ::nHeadLines - Len( aLines ) )
         Show( aInside[ 1 ] + k - 1, aShown[ SHOWN_COL ], __ScreenPad( IIf( nAt >= 1, aLines[ nAt ], "" ), ;
               ::aWidths[ nColumn ] ), ::Pair( ColorOf( oColumn:defColor, 3 ) ), aInside[ 4 ] )
      NEXT
      aLines := Lines( oColumn:footing )
      FOR k := 1 TO ::nFootRows
         nRow := ::nFirst + ::nRows + IIf( ::lFootSep, 1, 0 ) + k - 1
         Show( nRow, aShown[ SHOWN_COL ], __ScreenPad( IIf( k <= Len( aLines ), aLines[ k ], "" ), ;
               ::aWidths[ nColumn ] ), ::Pair( ColorOf( oColumn:defColor, 4 ) ), aInside[ 4 ] )
      NEXT
   NEXT
   IF ::lHeadSep
      ::ShowSepRow( ::nFirst - 1, ::cHeadSep, .T. )
   ENDIF
   IF ::lFootSep
      ::ShowSepRow( ::nFirst + ::nRows, ::cFootSep, .F. )
   ENDIF
   DispEnd()
   ::lFrame := .F.
RETURN NIL

// A separator row: each column shown has the part from its column separator (the first one from the left edge) up to
// the next column's (the last one to the right edge), filled with the last character of its separator (its own, else
// the browse's; blank without one), the separator written from the column separator.
METHOD ShowSepRow( nRow, cSep, lHead ) CLASS TBrowse
   LOCAL aInside := ::aIn, cStandard := ::Pair( 1 ), aShown, cOwn, nFrom, nTo, i
   cSep := IIf( ValType( cSep ) $ "CM", cSep, "" )
   IF Empty( ::aShown )
      DispOutAt( nRow, aInside[ 2 ], Replicate( LastChar( cSep ), aInside[ 4 ] - aInside[ 2 ] + 1 ), cStandard )
      RETURN NIL
   ENDIF
   FOR i := 1 TO Len( ::aShown )
      aShown := ::aShown[ i ]
      cOwn := IIf( lHead, ::aColumns[ aShown[ SHOWN_COLUMN ] ]:headSep, ::aColumns[ aShown[ SHOWN_COLUMN ] ]:footSep )
      cOwn := IIf( ValType( cOwn ) $ "CM" .AND. !( cOwn == "" ), cOwn, cSep )
      nFrom := IIf( i == 1, aInside[ 2 ], SepOrCol( aShown ) )
      nTo := IIf( i == Len( ::aShown ), aInside[ 4 ], SepOrCol( ::aShown[ i + 1 ] ) - 1 )
      Show( nRow, nFrom, Replicate( LastChar( cOwn ), nTo - nFrom + 1 ), cStandard, aInside[ 4 ] )
      IF aShown[ SHOWN_SEP ] != NIL
         Show( nRow, aShown[ SHOWN_SEP ], cOwn, cStandard, aInside[ 4 ] )
      ENDIF
   NEXT
RETURN NIL

// Data row nRow shown: blanks, the column separators, the cells of the row's data (none past the data's end).
METHOD ShowRow( nRow ) CLASS TBrowse
   LOCAL aInside := ::aIn, cStandard := ::Pair( 1 ), nScreen := ::nFirst + nRow - 1, aShown, i
   DispBegin()
   DispOutAt( nScreen, aInside[ 2 ], Space( aInside[ 4 ] - aInside[ 2 ] + 1 ), cStandard )
   FOR i := 1 TO Len( ::aShown )
      aShown := ::aShown[ i ]
      IF aShown[ SHOWN_SEP ] != NIL
         Show( nScreen, aShown[ SHOWN_SEP ], ::SepOf( aShown[ SHOWN_COLUMN ] ), cStandard, aInside[ 4 ] )
      ENDIF
      IF ::aRows[ nRow ] != ROW_EMPTY
         ::ShowRowCell( nRow, aShown )
      ENDIF
   NEXT
   DispEnd()
   IF ::aRows[ nRow ] == ROW_DRAW
      ::aRows[ nRow ] := ROW_SHOWN
   ENDIF
RETURN NIL

// A cell of a data row, of the column shown aShown, in its unselected color.
METHOD ShowRowCell( nRow, aShown ) CLASS TBrowse
   LOCAL aCell
   IF ValType( ::aCells[ nRow ] ) == "A" .AND. ( aCell := ::aCells[ nRow ][ aShown[ SHOWN_COLUMN ] ] ) != NIL
      Show( ::nFirst + nRow - 1, aShown[ SHOWN_COL ] + aCell[ CELL_OFFSET ], aCell[ CELL_TEXT ], ;
            ::Pair( ColorOf( RectColors( ::aRect[ nRow ][ aShown[ SHOWN_COLUMN ] ], aCell[ CELL_COLORS ] ), 1 ) ), ;
            ::aIn[ 4 ] )
   ENDIF
RETURN NIL

// The cursor's cell shown in its selected color (lSelected .T.), its unselected one (.F.), or as it is (NIL); the
// cursor at its start.
METHOD ShowCell( nRow, lSelected ) CLASS TBrowse
   LOCAL aInside := ::aIn, aShown := ::ShownOf( ::nColPosV ), aCell
   IF aShown == NIL .OR. nRow < 1 .OR. nRow > ::nRows .OR. ::aRows[ nRow ] == ROW_FETCH .OR. ;
      ::aRows[ nRow ] == ROW_EMPTY .OR. ValType( ::aCells[ nRow ] ) != "A"
      RETURN NIL
   ENDIF
   aCell := ::aCells[ nRow ][ ::nColPosV ]
   IF aCell == NIL
      RETURN NIL
   ENDIF
   IF lSelected != NIL
      Show( ::nFirst + nRow - 1, aShown[ SHOWN_COL ] + aCell[ CELL_OFFSET ], aCell[ CELL_TEXT ], ;
            ::Pair( ColorOf( RectColors( ::aRect[ nRow ][ ::nColPosV ], aCell[ CELL_COLORS ] ), ;
                             IIf( lSelected, 2, 1 ) ) ), ;
            aInside[ 4 ] )
   ENDIF
   SetPos( ::nFirst + nRow - 1, aShown[ SHOWN_COL ] + aCell[ CELL_OFFSET ] )
RETURN NIL

// Whether two lists of columns shown are the same.
STATIC FUNCTION SameShown( aOne, aTwo )
   LOCAL i
   IF Len( aOne ) != Len( aTwo )
      RETURN .F.
   ENDIF
   FOR i := 1 TO Len( aOne )
      IF aOne[ i ][ SHOWN_COLUMN ] != aTwo[ i ][ SHOWN_COLUMN ] .OR. aOne[ i ][ SHOWN_COL ] != aTwo[ i ][ SHOWN_COL ]
         RETURN .F.
      ENDIF
   NEXT
RETURN .T.

// The column shown of number nColumn, NIL when it is not shown.
METHOD ShownOf( nColumn ) CLASS TBrowse
   LOCAL i := AScan( ::aShown, {| a | a[ SHOWN_COLUMN ] == nColumn } )
RETURN IIf( i > 0, ::aShown[ i ], NIL )

// The layout to be made again: rows and columns, the frame, every row fetched.
METHOD Reset() CLASS TBrowse
   ::lLayout := .T.
   ::stable := .F.
RETURN NIL

// A dictionary of styles: style nStyle (NIL past the dictionary), set to lSetting when one is given.
STATIC FUNCTION Styled( aStyles, nStyle, lSetting )
   IF ValType( nStyle ) != "N" .OR. nStyle < 1 .OR. nStyle > STYLES_MAX
      RETURN NIL
   ENDIF
   IF ValType( lSetting ) == "L"
      IF nStyle > Len( aStyles )
         ASize( aStyles, nStyle )
      ENDIF
      aStyles[ nStyle ] := lSetting
   ENDIF
RETURN IIf( nStyle <= Len( aStyles ), aStyles[ nStyle ], NIL )

// A column's width: its width when one is given, else the widest of its heading's and footing's lines and its value's
// text now.
STATIC FUNCTION ColumnWidth( oColumn )
   LOCAL nWidth := 0
   IF ValType( oColumn:width ) == "N"
      RETURN Max( 0, Int( oColumn:width ) )
   ENDIF
   AEval( Lines( oColumn:heading ), {| c | nWidth := Max( nWidth, __ScreenCells( c ) ) } )
   AEval( Lines( oColumn:footing ), {| c | nWidth := Max( nWidth, __ScreenCells( c ) ) } )
   IF ValType( oColumn:block ) == "B"
      nWidth := Max( nWidth, __ScreenCells( TextOf( oColumn, Eval( oColumn:block ) ) ) )
   ENDIF
RETURN nWidth

// A cell: the value's text cut to the column's width (in screen columns: __ScreenCells()), placed in it (a number on
// the right, a logical in the middle, the others on the left), and its colors.
STATIC FUNCTION CellOf( oColumn, xValue, nWidth, aColors )
   LOCAL cText := TextOf( oColumn, xValue ), nOffset := 0
   IF __ScreenCells( cText ) > nWidth
      cText := __ScreenLeft( cText, nWidth )
   ELSEIF ValType( xValue ) == "N"
      nOffset := nWidth - __ScreenCells( cText )
   ELSEIF ValType( xValue ) == "L"
      nOffset := Int( ( nWidth - __ScreenCells( cText ) ) / 2 )
   ENDIF
RETURN { cText, nOffset, aColors }

// A value's text in a column: by its picture, else as ? shows it (a logical T or F, NIL nothing).
STATIC FUNCTION TextOf( oColumn, xValue )
   DO CASE
   CASE ValType( oColumn:picture ) $ "CM" .AND. !Empty( oColumn:picture ) .AND. xValue != NIL
      RETURN Transform( xValue, oColumn:picture )
   CASE ValType( xValue ) $ "CM"
      RETURN xValue
   CASE ValType( xValue ) == "N"
      RETURN Str( xValue )
   CASE ValType( xValue ) == "D"
      RETURN DToC( xValue )
   CASE ValType( xValue ) == "L"
      RETURN IIf( xValue, "T", "F" )
   ENDCASE
RETURN ""

// A heading's or a footing's lines (";" between them); none for no text.
STATIC FUNCTION Lines( xText )
RETURN IIf( ValType( xText ) $ "CM" .AND. !( xText == "" ), __Split( xText, ";" ), {} )

// Color number nAt of a column's colors, the first pair when it has none there.
STATIC FUNCTION ColorOf( aColors, nAt )
RETURN IIf( ValType( aColors ) == "A" .AND. Len( aColors ) >= nAt .AND. ValType( aColors[ nAt ] ) == "N", ;
            aColors[ nAt ], 1 )

// A cell's colors, those colorRect() gave it first.
STATIC FUNCTION RectColors( aRect, aColors )
RETURN IIf( ValType( aRect ) == "A", aRect, aColors )

// Where a column shown starts on a separator row: at its column separator, else at its cells.
STATIC FUNCTION SepOrCol( aShown )
RETURN IIf( aShown[ SHOWN_SEP ] != NIL, aShown[ SHOWN_SEP ], aShown[ SHOWN_COL ] )

STATIC FUNCTION LastChar( cText )
RETURN IIf( cText == "", " ", CharRight( cText, 1 ) )

// cText shown at nRow, nCol in cColor, cut at the column nLast.
STATIC PROCEDURE Show( nRow, nCol, cText, cColor, nLast )
   IF nCol <= nLast
      DispOutAt( nRow, nCol, __ScreenLeft( cText, nLast - nCol + 1 ), cColor )
   ENDIF
RETURN

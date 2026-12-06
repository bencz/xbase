// dbEdit(), Browse() and Clipper 5.3's functions over a browse (TBCreate(), TBAddCol(), TBModal(), ...), written over
// TBrowse (docs/terminal.md#dbedit, #browse, #tbrowse), behaving as Clipper's, checked against CA-Clipper 5.3.
//
// dbEdit(), Browse() and TBModal() run one driver, Driven(), over a session (S_*): the TBrowse and the blocks that
// make each of them what it is: how a key is taken while the browse is shown, what is done before a key is waited for,
// how it is waited for, and a table of what each key does.
#include "box.ch"
#include "browsys.ch"
#include "button.ch"
#include "dbedit.ch"
#include "inkey.ch"
#include "set.ch"
#include "setcurs.ch"
#include "tbrowse.ch"

// A session: the TBrowse; the key to act on next (0: none); whether it ended; the blocks given the session: the key
// taken while the browse is shown (0: none), what is done before a key is waited for (.F.: the session starts over
// instead), the key waited for (0 after a SET KEY block: the session starts over); the key table, by key, of blocks
// given the session and the key, and the block for the keys it has not; the name and the line of the call of dbEdit()
// or Browse(), for SET KEY blocks. Then what one of them keeps: Browse()'s
// adding of a record; dbEdit()'s user function's block (NIL: none), whether it is called when the browse gets stable,
// whether it is called once more (after the rows were read again) before a key is waited for; TBModal()'s last key.
#define S_BROWSE 1
#define S_NEXT   2
#define S_ENDED  3
#define S_TAKE   4
#define S_READY  5
#define S_WAIT   6
#define S_KEYS   7
#define S_OTHER  8
#define S_CALLER 9
#define S_ADDING 10
#define S_USER   11
#define S_CALL   12
#define S_AGAIN  13
#define S_LAST   14
#define S_SIZE   14

// Browse()'s status, on the row above the browse, ending at its right edge (Clipper's layout): the deleted mark and a
// gap, then "Record " and what is there: the record's number of the table's count in a place this wide, then <bof>.
#define STATUS_WIDTH  41
#define STATUS_MARK   13
#define STATUS_NUMBER 16

// A new session over oBrowse with its blocks.
STATIC FUNCTION Session( oBrowse, bTake, bReady, bWait, hKeys, bOther )
   LOCAL s := Array( S_SIZE )
   s[ S_BROWSE ] := oBrowse
   s[ S_NEXT ] := 0
   s[ S_ENDED ] := .F.
   s[ S_TAKE ] := bTake
   s[ S_READY ] := bReady
   s[ S_WAIT ] := bWait
   s[ S_KEYS ] := hKeys
   s[ S_OTHER ] := bOther
RETURN s

// A session's run: until it ends, the key to act on (one left by an earlier key, one taken while the browse is shown,
// or, once the session is ready, one waited for) is acted on through the key table.
STATIC PROCEDURE Driven( s )
   LOCAL nKey
   DO WHILE !s[ S_ENDED ]
      nKey := s[ S_NEXT ]
      s[ S_NEXT ] := 0
      IF nKey == 0
         nKey := Eval( s[ S_TAKE ], s )
      ENDIF
      IF nKey == 0
         IF !Eval( s[ S_READY ], s ) .OR. ( nKey := Eval( s[ S_WAIT ], s ) ) == 0
            LOOP
         ENDIF
      ENDIF
      Eval( HGetDef( s[ S_KEYS ], nKey, s[ S_OTHER ] ), s, nKey )
   ENDDO
RETURN

// The key dbEdit() and Browse() wait for: a wait state's, whose SET KEY blocks run for the call of dbEdit() or
// Browse(), given "" for the variable; the current cell highlighted meanwhile when the browse does not do it.
STATIC FUNCTION WaitState( s )
   LOCAL oBrowse := s[ S_BROWSE ], nKey
   IF !oBrowse:autoLite
      oBrowse:hilite()
   ENDIF
   nKey := __WaitStateKey( s[ S_CALLER ], "", NIL, .T. )
   IF !oBrowse:autoLite
      oBrowse:deHilite()
   ENDIF
RETURN nKey

// The browse made stable a step at a time: stabilize() puts the cursor in the current cell even when it is stable.
STATIC FUNCTION Settled( oBrowse )
   DO WHILE !oBrowse:stabilize()
   ENDDO
RETURN oBrowse

// The browse shown a step at a time while no key is typed: the key typed (0 when it got stable); with lStepFirst the
// step comes before the look at the keyboard, else after it, also when a key came.
STATIC FUNCTION KeyWhileShown( oBrowse, lStepFirst )
   LOCAL nKey := 0, lStable := .F.
   DO WHILE !lStable .AND. nKey == 0
      IF lStepFirst
         lStable := oBrowse:stabilize()
         IF !lStable
            nKey := Inkey()
         ENDIF
      ELSE
         nKey := Inkey()
         lStable := oBrowse:stabilize()
      ENDIF
   ENDDO
RETURN nKey

// The rows read again from the data source, then the cursor taken up to the record nRecord (NIL: left where it is), no
// further than the first row. The walk row by row is the observed behavior: a record it does not meet (one the filter
// hides) leaves the cursor on the first row, hitTop set (Browse()'s <bof>).
STATIC PROCEDURE Refound( oBrowse, nRecord )
   Settled( oBrowse:refreshAll() )
   DO WHILE nRecord != NIL .AND. RecNo() != nRecord .AND. !oBrowse:hitTop
      Settled( oBrowse:up() )
   ENDDO
RETURN

// Browse( [nTop], [nLeft], [nBottom], [nRight] ): the work area's records shown and edited in a framed window (rows 1
// to MaxRow() of the screen unless the four corners are given), every field a column; the record's number, of how
// many, deleted or <bof>, on the window's first row. The keys of TBrowse move; Enter edits the cell (a GET; typing a
// character starts it with that one); Del deletes the record or recalls it; Down past the last record adds a new one,
// shown in the enhanced color, added once a cell of it is edited, which Up, PgUp, Ctrl+PgUp or Ctrl+PgDn leave (Ins
// changes the insert mode then); Esc ends it, the screen under the window put back. A wait state: SET KEY blocks run.
// .T.; .F. when no table is open.
FUNCTION Browse( nTop, nLeft, nBottom, nRight )
   LOCAL s, oBrowse, cUnder, nShape, i

   IF !Used()
      RETURN .F.
   ENDIF
   IF PCount() < 4
      nTop := 1
      nLeft := 0
      nBottom := MaxRow()
      nRight := MaxCol()
   ENDIF
   cUnder := SaveScreen( nTop, nLeft, nBottom, nRight )
   DispBox( nTop, nLeft, nBottom, nRight, B_DOUBLE_SINGLE )
   DispOutAt( nTop + 3, nLeft, "╞" )
   DispOutAt( nTop + 3, nRight, "╡" )
   DispOutAt( nTop + 1, nLeft + 1, Space( nRight - nLeft - 1 ) )
   oBrowse := TBrowseDB( nTop + 2, nLeft + 1, nBottom - 1, nRight - 1 )
   s := Session( oBrowse, {| x | KeyWhileShown( x[ S_BROWSE ], .T. ) }, {| x | BrowseReady( x ) }, ;
                 {| x | WaitState( x ) }, BrowseKeys(), {| x, nKey | BrowseOther( x, nKey ) } )
   s[ S_CALLER ] := { ProcName( 1 ), ProcLine( 1 ) }
   s[ S_ADDING ] := .F.
   oBrowse:headSep := " ═"
   oBrowse:skipBlock := {| n | __dbSkipRows( n, NIL, s[ S_ADDING ] ) }
   FOR i := 1 TO FCount()
      oBrowse:addColumn( TBColumnNew( FieldName( i ), FieldBlock( FieldName( i ) ) ) )
   NEXT
   IF Eof()
      dbGoTop()
   ENDIF
   nShape := SetCursor( SC_NONE )
   Settled( oBrowse )
   IF LastRec() == 0 // nothing to show: a record is added at once
      s[ S_NEXT ] := K_DOWN
   ENDIF
   Driven( s )
   SetCursor( nShape )
   RestScreen( nTop, nLeft, nBottom, nRight, cUnder )
RETURN .T.

// What each key does in Browse(); while a record is added, Down and PgDn stay on its row, and the keys that go up or to
// an end of the table stop the adding. A character typed edits the cell from it (BrowseOther()).
STATIC FUNCTION BrowseKeys()
   LOCAL bDown := {| s, nKey | IIf( s[ S_ADDING ], s[ S_BROWSE ]:hitBottom := .T., s[ S_BROWSE ]:applyKey( nKey ) ) }
   LOCAL bUp := {| s, nKey | IIf( s[ S_ADDING ], AddingStopped( s ), s[ S_BROWSE ]:applyKey( nKey ) ) }
   LOCAL bClick := {| s | TBMouse( s[ S_BROWSE ], MRow(), MCol() ) }
RETURN { K_DOWN => bDown, K_PGDN => bDown, ;
         K_UP => bUp, K_PGUP => bUp, K_CTRL_PGUP => bUp, K_CTRL_PGDN => bUp, ;
         K_INS => {| s | IIf( s[ S_ADDING ], InsertToggled(), NIL ) }, ;
         K_DEL => {|| IIf( NoRecord(), NIL, IIf( Deleted(), dbRecall(), dbDelete() ) ) }, ;
         K_ENTER => {| s | s[ S_NEXT ] := IIf( s[ S_ADDING ] .OR. !NoRecord(), EditedCell( s ), K_DOWN ) }, ;
         K_ESC => {| s | s[ S_ENDED ] := .T. }, ;
         K_LBUTTONDOWN => bClick, K_LDBLCLK => bClick, K_MOUSEMOVE => {|| NIL } }

// A key of Browse() that is not in the table: a character starts the editing of the cell with it; another key goes to
// the browse.
STATIC PROCEDURE BrowseOther( s, nKey )
   LOCAL cText := __KeyText( nKey )
   IF cText == ""
      s[ S_BROWSE ]:applyKey( nKey )
   ELSE
      __Keyboard( Chr( K_ENTER ) + cText )
   ENDIF
RETURN

// Browse() before it waits for a key, the browse stable: once the cursor went past the last record, a row to add one
// (AddingRow()); then the status shown.
STATIC FUNCTION BrowseReady( s )
   IF s[ S_BROWSE ]:hitBottom .AND. !( s[ S_ADDING ] .AND. NoRecord() )
      AddingRow( s )
   ENDIF
   StatusShown( s[ S_BROWSE ], s[ S_ADDING ] )
   Settled( s[ S_BROWSE ] )
RETURN .T.

// A row past the last record, for the record to add: the adding begins (the insert mode's cursor), or, the record
// added before being written, its row is read again first and the table taken to its last record. The browse moves
// down to the new row and shows it in the enhanced color. The steps' order is the observed behavior (the written row
// shown in the standard colors before the cursor leaves it).
STATIC PROCEDURE AddingRow( s )
   LOCAL oBrowse := s[ S_BROWSE ]
   IF s[ S_ADDING ]
      Settled( oBrowse:refreshCurrent() )
      dbGoBottom()
   ELSE
      s[ S_ADDING ] := .T.
      SetCursor( InsertShape() )
   ENDIF
   Settled( oBrowse:down() )
   AddingShown( oBrowse )
RETURN

// Whether no record is under the cursor: the table at the blank record after the last (the record to add; with every
// record hidden, also where Eof() is false).
STATIC FUNCTION NoRecord()
RETURN RecNo() > LastRec()

// The adding of records left: the rows read again in the order's sequence, the cursor hidden.
// Unlike dbEdit()'s Reshown(), no hidden record is passed over: one the filter hides sends the cursor to the top.
STATIC PROCEDURE AddingStopped( s )
   s[ S_ADDING ] := .F.
   Refound( s[ S_BROWSE ], IIf( NoRecord(), NIL, RecNo() ) )
   SetCursor( SC_NONE )
RETURN

// The current cell of Browse() edited (CellRead()); a new value written (CellWritten()), after which the rows are read
// again when the record's key in the controlling order changed, else the row, and the row being added shown so again.
// The key to act on next: after the row, by the key that ended the GET (a table; a character typed past the end goes
// right); none after the rows. The status is shown again (<bof> gone) before the GET starts: the observed behavior.
STATIC FUNCTION EditedCell( s )
   LOCAL oBrowse := s[ S_BROWSE ], lAdding := s[ S_ADDING ], oColumn, xValue, xKey, nKey
   LOCAL hAfter := { K_PGDN => IIf( lAdding, 0, K_DOWN ), K_PGUP => IIf( lAdding, 0, K_UP ), K_UP => K_UP, ;
                     K_DOWN => K_DOWN, K_ENTER => K_RIGHT }

   oBrowse:hitTop := .F.
   StatusShown( oBrowse, lAdding )
   oColumn := Settled( oBrowse ):getColumn( oBrowse:colPos )
   xKey := IndexValue()
   xValue := Eval( oColumn:block )
   IF CellRead( oBrowse, @xValue ) .AND. CellWritten( oColumn, xValue, lAdding ) .AND. xKey != NIL .AND. ;
      !( IndexValue() == xKey )
      Refound( oBrowse, RecNo() )
      RETURN 0
   ENDIF
   oBrowse:refreshCurrent()
   IF lAdding
      AddingShown( oBrowse )
   ENDIF
   nKey := LastKey()
RETURN HGetDef( hAfter, nKey, IIf( nKey >= K_SPACE .AND. nKey <= 255, K_RIGHT, 0 ) )

// xValue edited with a GET at the cursor in the browse's colors, the scoreboard off, Up and Down ending it, Ins
// turning the insert mode over; whether it changed.
STATIC FUNCTION CellRead( oBrowse, xValue )
   LOCAL oGet := GetNew( Row(), Col(), {| x | IIf( PCount() == 0, xValue, xValue := x ) }, "mGetVar", , ;
                         oBrowse:colorSpec )
RETURN Within( { { {|| Set( _SET_SCOREBOARD, .F. ) }, {| x | Set( _SET_SCOREBOARD, x ) } }, ;
                 { {|| Set( _SET_EXIT, .T. ) }, {| x | Set( _SET_EXIT, x ) } } }, ;
               {|| InsertRead( { oGet } ) } )

// The cell's new value written, to a record added first when the one being added is not yet; a record the controlling
// order's condition then leaves out sends the table to its first record. Whether the record is not the added one.
STATIC FUNCTION CellWritten( oColumn, xValue, lAdding )
   LOCAL cFor
   IF lAdding .AND. NoRecord()
      dbAppend()
   ENDIF
   Eval( oColumn:block, xValue )
   IF lAdding
      RETURN .F.
   ENDIF
   IF !Empty( cFor := ordFor( IndexOrd() ) ) .AND. !&( cFor )
      dbGoTop()
   ENDIF
RETURN .T.

// The row being added shown in the enhanced color.
STATIC PROCEDURE AddingShown( oBrowse )
   oBrowse:colorRect( { oBrowse:rowPos, 1, oBrowse:rowPos, oBrowse:colCount }, { 2, 2 } )
RETURN

// Browse()'s status: <Deleted>, "Record", the record's number of the table's count and <bof>; <new> at the end, for
// the record to add; <none> for an empty table, the deleted mark's place then left as it is.
STATIC PROCEDURE StatusShown( oBrowse, lAdding )
   LOCAL nAt := oBrowse:nRight - STATUS_WIDTH + 1, cText
   DO CASE
   CASE LastRec() == 0 .AND. !lAdding
      DispOutAt( oBrowse:nTop - 1, nAt + STATUS_MARK, PadR( "Record <none>", STATUS_WIDTH - STATUS_MARK ) )
      RETURN
   CASE NoRecord()
      cText := Space( STATUS_MARK ) + "Record " + PadL( "<new>", STATUS_WIDTH - STATUS_MARK - Len( "Record " ) )
   OTHERWISE
      cText := PadR( IIf( Deleted(), "<Deleted>", "" ), STATUS_MARK ) + "Record " + ;
               PadR( LTrim( Str( RecNo() ) ) + "/" + LTrim( Str( LastRec() ) ), STATUS_NUMBER ) + ;
               IIf( oBrowse:hitTop, "<bof>", "" )
   ENDCASE
   DispOutAt( oBrowse:nTop - 1, nAt, PadR( cText, STATUS_WIDTH ) )
RETURN

// dbEdit( [nTop], [nLeft], [nBottom], [nRight], [acColumns], [cUserFunction], [xPictures], [xHeadings], [xHeadSeps],
// [xColSeps], [xFootSeps], [xFootings] ): the work area's records in a browse, a row each, its columns acColumns'
// expressions (up to the first that is empty or no string; every field by default), headed by them (an alias's field on
// two lines) or by xHeadings; the pictures, the separators and the footings an array gives column by column, a string
// for every column. The keys of TBrowse's table move; without a user function Enter and Esc end it, with one (a
// function's name) every other key goes to it (DE_EXCEPT), and it is called when no key waits after a move (DE_IDLE,
// DE_HITTOP, DE_HITBOTTOM, DE_EMPTY): it gives back what to do (dbedit.ch). A key that waited while the browse was
// being shown goes to it unseen by SET KEY; one that came while dbEdit() waited runs its SET KEY block. .T.; .F. when
// no table is open or no column is given.
FUNCTION dbEdit( nTop, nLeft, nBottom, nRight, acColumns, cUserFunction, xPictures, xHeadings, xHeadSeps, xColSeps, ;
                 xFootSeps, xFootings )
   LOCAL aColumns := Columns( acColumns ), s, oBrowse, nShape, i

   IF !Used() .OR. Empty( aColumns )
      RETURN .F.
   ENDIF
   nTop := Between( nTop, 0, MaxRow(), 0 )
   nLeft := Between( nLeft, 0, MaxCol(), 0 )
   oBrowse := TBrowseDB( nTop, nLeft, Between( nBottom, nTop, MaxRow(), MaxRow() ), ;
                         Between( nRight, nLeft, MaxCol(), MaxCol() ) )
   oBrowse:headSep := IIf( ValType( xHeadSeps ) $ "CM", xHeadSeps, "═╤═" )
   oBrowse:colSep := IIf( ValType( xColSeps ) $ "CM", xColSeps, " │ " )
   oBrowse:footSep := IIf( ValType( xFootSeps ) $ "CM", xFootSeps, "" )
   oBrowse:autoLite := .F.
   FOR i := 1 TO Len( aColumns )
      oBrowse:addColumn( Column( aColumns[ i ], i, xPictures, xHeadings, xHeadSeps, xColSeps, xFootSeps, xFootings ) )
   NEXT
   s := Session( oBrowse, {| x | KeyWhileShown( x[ S_BROWSE ], .F. ) }, {| x | EditReady( x ) }, ;
                 {| x | WaitState( x ) }, { => }, {| x, nKey | EditKey( x, nKey ) } )
   s[ S_CALLER ] := { ProcName( 1 ), ProcLine( 1 ) }
   s[ S_USER ] := __UserFunction( cUserFunction, 2 )
   s[ S_CALL ] := .T.
   s[ S_AGAIN ] := .F.
   OffTheEnd()
   nShape := SetCursor( SC_NONE )
   Driven( s )
   SetCursor( nShape )
RETURN .T.

// A corner of dbEdit()'s window: x when it is a number from nLow up to nHigh, else nDefault.
STATIC FUNCTION Between( x, nLow, nHigh, nDefault )
RETURN IIf( ValType( x ) == "N" .AND. x >= nLow .AND. x <= nHigh, x, nDefault )

// dbEdit() before it waits for a key: the user function called when it is due; .F. when dbEdit() ended or is to be
// idle again first.
STATIC FUNCTION EditReady( s )
   IF s[ S_CALL ]
      s[ S_ENDED ] := !Answered( s, 0 )
      Settled( s[ S_BROWSE ] )
   ENDIF
   IF s[ S_ENDED ]
      RETURN .F.
   ENDIF
   IF s[ S_AGAIN ]
      s[ S_AGAIN ] := .F.
      s[ S_CALL ] := .T.
      RETURN .F.
   ENDIF
RETURN .T.

// A key of dbEdit(): the browse's own moves; Esc and the keys the browse has no block for go to the user function,
// which is then not called idle until another key.
STATIC PROCEDURE EditKey( s, nKey )
   s[ S_CALL ] := .T.
   IF nKey == K_ESC .OR. s[ S_BROWSE ]:applyKey( nKey ) == TBR_EXCEPTION
      s[ S_ENDED ] := !Answered( s, nKey )
      s[ S_CALL ] := .F.
   ENDIF
RETURN

// The columns' expressions: acColumns' strings up to the first that is empty or no string; every field's name without
// an array.
STATIC FUNCTION Columns( acColumns )
   LOCAL aColumns := {}, i
   IF ValType( acColumns ) == "A"
      FOR i := 1 TO Len( acColumns )
         IF !( ValType( acColumns[ i ] ) $ "CM" ) .OR. Empty( acColumns[ i ] )
            EXIT
         ENDIF
         AAdd( aColumns, acColumns[ i ] )
      NEXT
   ELSE
      FOR i := 1 TO FCount()
         AAdd( aColumns, FieldName( i ) )
      NEXT
   ENDIF
RETURN aColumns

// Column i of dbEdit(), of the expression cExpr: its heading, separators and footing from the arrays (their element
// i, a string) or the strings given; with a picture, its cells are the text the picture makes of the value; a memo's
// cells are "  <Memo>  ".
STATIC FUNCTION Column( cExpr, i, xPictures, xHeadings, xHeadSeps, xColSeps, xFootSeps, xFootings )
   LOCAL nArrow := At( "->", cExpr ), bRead := &( "{|| " + cExpr + " }" ), cPicture := Given( xPictures, i )
   LOCAL bValue := bRead, oColumn, xValue
   IF Type( cExpr ) == "M"
      bValue := {|| "  <Memo>  " }
   ELSEIF cPicture != NIL .AND. !Empty( cPicture )
      bValue := {|| Transform( Eval( bRead ), cPicture ) }
   ENDIF
   oColumn := TBColumnNew( IIf( nArrow > 0, Left( cExpr, nArrow + 1 ) + ";" + SubStr( cExpr, nArrow + 2 ), cExpr ), ;
                           bValue )
   IF ( xValue := Given( xHeadings, i ) ) != NIL
      oColumn:heading := xValue
   ENDIF
   IF ( xValue := Given( xFootings, i ) ) != NIL
      oColumn:footing := xValue
   ENDIF
   IF ValType( xHeadSeps ) == "A" .AND. ( xValue := Given( xHeadSeps, i ) ) != NIL
      oColumn:headSep := xValue
   ENDIF
   IF ValType( xColSeps ) == "A" .AND. ( xValue := Given( xColSeps, i ) ) != NIL
      oColumn:colSep := xValue
   ENDIF
   IF ValType( xFootSeps ) == "A" .AND. ( xValue := Given( xFootSeps, i ) ) != NIL
      oColumn:footSep := xValue
   ENDIF
RETURN oColumn

// A column's string from xGiven: its element i (an array), or itself (a string); NIL for none.
STATIC FUNCTION Given( xGiven, i )
   IF ValType( xGiven ) == "A"
      xGiven := IIf( i <= Len( xGiven ), xGiven[ i ], NIL )
   ENDIF
RETURN IIf( ValType( xGiven ) $ "CM", xGiven, NIL )

// dbEdit()'s user function given nKey (DE_EXCEPT) or the stable browse's state, and the current column, the table
// taken off its end first (OffTheEnd()); its answer followed: DE_ABORT ends dbEdit() where the table is; after
// DE_REFRESH, or when the record moved, the browse is shown again from a record it shows (Reshown()) and the function
// is to be called idle again; else the row is read again. Without a function, Enter and Esc end dbEdit(). Whether
// dbEdit() goes on.
STATIC FUNCTION Answered( s, nKey )
   LOCAL oBrowse := s[ S_BROWSE ], nMode := IIf( nKey != 0, DE_EXCEPT, BrowseState( oBrowse ) ), nAnswer, nRecord
   Settled( oBrowse )
   OffTheEnd()
   nRecord := RecNo()
   nAnswer := Answer( s, nMode, nKey )
   DO CASE
   CASE nAnswer == DE_ABORT
      RETURN .F.
   CASE nAnswer == DE_REFRESH .OR. RecNo() != nRecord
      Reshown( oBrowse )
      s[ S_AGAIN ] := .T.
   OTHERWISE
      oBrowse:refreshCurrent()
   ENDCASE
RETURN .T.

// The user function's answer in nMode: its number (DE_CONT for another value); without one DE_ABORT for Enter and
// Esc, else DE_CONT.
STATIC FUNCTION Answer( s, nMode, nKey )
   LOCAL xAnswer
   IF s[ S_USER ] == NIL
      RETURN IIf( nKey == K_ENTER .OR. nKey == K_ESC, DE_ABORT, DE_CONT )
   ENDIF
   xAnswer := Eval( s[ S_USER ], nMode, s[ S_BROWSE ]:colPos )
RETURN IIf( ValType( xAnswer ) == "N", xAnswer, DE_CONT )

// The record dbEdit() is on taken off the table's end: to the one before (none in an empty table; with every record
// hidden the table stays at its end, Eof() then false).
STATIC PROCEDURE OffTheEnd()
   IF Eof() .AND. LastRec() != 0
      dbSkip( -1 )
   ENDIF
RETURN

// The browse shown again from the record, or, when SET DELETED or the filter hides it or the table is at its end, from
// the next one it shows (off the end), the cursor on it.
STATIC PROCEDURE Reshown( oBrowse )
   IF !__dbShown()
      dbSkip()
      OffTheEnd()
   ENDIF
   Refound( oBrowse, RecNo() )
RETURN

// The mode a stable browse is in for dbEdit()'s user function: DE_EMPTY with no record under the cursor (the blank
// one after the last: an empty table, or every record hidden), DE_HITBOTTOM or DE_HITTOP after a move past an end,
// else DE_IDLE.
STATIC FUNCTION BrowseState( oBrowse )
   DO CASE
   CASE NoRecord()
      RETURN DE_EMPTY
   CASE oBrowse:hitBottom
      RETURN DE_HITBOTTOM
   CASE oBrowse:hitTop
      RETURN DE_HITTOP
   ENDCASE
RETURN DE_IDLE

// TBCreate( xOwner, nTop, nLeft, nBottom, nRight, [cColorSpec], [cBorder], [lAppend], [lUpdate] ): a browse of a table
// (xOwner its alias) or of an array's rows, and the information Clipper 5.3's functions over a browse keep with it
// (browsys.ch's TBR_* elements; the screen under it, kept for TBClose(), as Clipper's string: its four corners as
// characters, then the screen). The browse highlights nothing of its own and shows "─" under its headings and "│"
// between its columns; with lUpdate, a key with no block of its own edits the cell (TBEditCell(), in the browse's
// table only). An array's browse starts at its first row.
FUNCTION TBCreate( xOwner, nTop, nLeft, nBottom, nRight, cColorSpec, cBorder, lAppend, lUpdate )
   LOCAL aInfo := Array( TBR_ELEMENTS ), oBrowse := TBrowseNew( nTop, nLeft, nBottom, nRight )
   LOCAL lArray := ValType( xOwner ) == "A"

   aInfo[ TBR_BROWSE ] := oBrowse
   aInfo[ TBR_REFERENCE ] := xOwner
   aInfo[ TBR_POSITION ] := IIf( lArray, 1, NIL )
   aInfo[ TBR_FILTERBLOCK ] := {|| .T. }
   aInfo[ TBR_COLINFO ] := {}
   aInfo[ TBR_SAVESCREEN ] := Chr( oBrowse:nTop ) + Chr( oBrowse:nLeft ) + Chr( oBrowse:nBottom ) + ;
                              Chr( oBrowse:nRight ) + ;
                              SaveScreen( oBrowse:nTop, oBrowse:nLeft, oBrowse:nBottom, oBrowse:nRight )
   oBrowse:autoLite := .F.
   oBrowse:headSep := "─"
   oBrowse:colSep := "│"
   oBrowse:skipBlock := {| n | TBSkip( aInfo, n ) }
   oBrowse:goTopBlock := IIf( lArray, {|| aInfo[ TBR_POSITION ] := 1 }, {|| TBGoTop( aInfo ) } )
   oBrowse:goBottomBlock := IIf( lArray, {|| aInfo[ TBR_POSITION ] := Len( xOwner ) }, {|| TBGoBot( aInfo ) } )
   IF ValType( cColorSpec ) $ "CM"
      oBrowse:colorSpec := cColorSpec
   ENDIF
   IF ValType( cBorder ) $ "CM"
      oBrowse:border := cBorder
   ENDIF
   IF ValType( lAppend ) == "L"
      oBrowse:setStyle( TBR_APPEND, lAppend )
   ENDIF
   IF ValType( lUpdate ) == "L"
      oBrowse:setStyle( TBR_MODIFY, lUpdate )
      IF lUpdate
         oBrowse:setKey( 0, {| o, n | CellOf( o, n, xOwner ) } )
      ENDIF
   ENDIF
RETURN aInfo

// TBClose( aInfo ): the screen under the browse put back as it was when TBCreate() made it. NIL.
FUNCTION TBClose( aInfo )
   LOCAL cUnder := aInfo[ TBR_SAVESCREEN ]
   RestScreen( Asc( cUnder ), Asc( SubStr( cUnder, 2 ) ), Asc( SubStr( cUnder, 3 ) ), Asc( SubStr( cUnder, 4 ) ), ;
               SubStr( cUnder, 5 ) )
RETURN NIL

// TBDisplay( aInfo, [lAgain] ): the browse shown again (with lAgain .T. as it is, no row read) and made stable. aInfo.
FUNCTION TBDisplay( aInfo, lAgain )
   IF lAgain == .T.
      aInfo[ TBR_BROWSE ]:invalidate()
   ELSE
      aInfo[ TBR_BROWSE ]:refreshAll()
   ENDIF
   aInfo[ TBR_BROWSE ]:forceStable()
RETURN aInfo

// TBAddCol( aInfo, aColumn ): a column added after the others, from aColumn (browsys.ch's TBC_* elements; a shorter
// array is grown to them, NIL keeps a setting of the column's own): it reads and writes the table's field TBC_OWNERCOL
// names, or the array's row. aInfo.
FUNCTION TBAddCol( aInfo, aColumn )
RETURN NewColumn( aInfo, aColumn, Len( aInfo[ TBR_COLINFO ] ) + 1 )

// TBInsCol( aInfo, aColumn, nPos ): the column inserted at nPos, 1 to the number of columns (another position changes
// nothing). aInfo.
FUNCTION TBInsCol( aInfo, aColumn, nPos )
   IF ValType( nPos ) == "N" .AND. nPos >= 1 .AND. nPos <= Len( aInfo[ TBR_COLINFO ] )
      NewColumn( aInfo, aColumn, nPos )
   ENDIF
RETURN aInfo

// The column of aColumn made and put at nPos. The settings it may give, by the element that gives each.
STATIC FUNCTION NewColumn( aInfo, aColumn, nPos )
   LOCAL xOwner := aInfo[ TBR_REFERENCE ], aColumns := aInfo[ TBR_COLINFO ], oColumn, bData, i
   LOCAL aSettings := { { TBC_COLORBLOCK, {| o, x | o:colorBlock := x } }, { TBC_COLSEP, {| o, x | o:colSep := x } }, ;
                        { TBC_DEFCOLOR, {| o, x | o:defColor := x } }, { TBC_FOOTING, {| o, x | o:footing := x } }, ;
                        { TBC_FOOTSEP, {| o, x | o:footSep := x } }, { TBC_HEADSEP, {| o, x | o:headSep := x } }, ;
                        { TBC_WIDTH, {| o, x | o:width := x } }, { TBC_PICTURE, {| o, x | o:picture := x } }, ;
                        { TBC_PREBLOCK, {| o, x | o:preBlock := x } }, { TBC_POSTBLOCK, {| o, x | o:postBlock := x } } }
   IF Len( aColumn ) < TBC_ELEMENTS
      ASize( aColumn, TBC_ELEMENTS )
   ENDIF
   IF ValType( xOwner ) == "A"
      bData := {| x | IIf( x == NIL, xOwner[ aInfo[ TBR_POSITION ] ], xOwner[ aInfo[ TBR_POSITION ] ] := x ) }
   ELSE
      bData := FieldWBlock( aColumn[ TBC_OWNERCOL ], Select( xOwner ) )
   ENDIF
   oColumn := TBColumnNew( aColumn[ TBC_HEADING ], bData )
   FOR i := 1 TO Len( aSettings )
      IF aColumn[ aSettings[ i ][ 1 ] ] != NIL
         Eval( aSettings[ i ][ 2 ], oColumn, aColumn[ aSettings[ i ][ 1 ] ] )
      ENDIF
   NEXT
   IF ValType( aColumn[ TBC_CANWRITE ] ) == "L"
      oColumn:setStyle( TBC_READWRITE, aColumn[ TBC_CANWRITE ] )
   ENDIF
   AIns( ASize( aColumns, Len( aColumns ) + 1 ), nPos )
   aColumns[ nPos ] := aColumn[ TBC_OWNERCOL ]
   aInfo[ TBR_BROWSE ]:insColumn( nPos, oColumn )
RETURN aInfo

// TBDelCol( aInfo, nPos ): column nPos taken away, when the browse has it. aInfo.
FUNCTION TBDelCol( aInfo, nPos )
   LOCAL aColumns := aInfo[ TBR_COLINFO ]
   IF ValType( nPos ) == "N" .AND. nPos >= 1 .AND. nPos <= aInfo[ TBR_BROWSE ]:colCount
      aInfo[ TBR_BROWSE ]:delColumn( nPos )
      ASize( ADel( aColumns, nPos ), Len( aColumns ) - 1 )
   ENDIF
RETURN aInfo

// TBSBlock( aInfo, [bSeek] ), TBFBlock( aInfo, [bFilter] ), TBBBlock( aInfo, [bBottom] ): the block that goes to the
// table's first row (NIL: its first record), the one that tells whether a record is shown (all by default), the one
// that goes to its last row (NIL: its last record, or after the seek block the last one the filter shows), before the
// call; then the block given. Each is given aInfo.
FUNCTION TBSBlock( aInfo, bSeek )
RETURN Swapped( aInfo, TBR_SEEKBLOCK, bSeek )

FUNCTION TBFBlock( aInfo, bFilter )
RETURN Swapped( aInfo, TBR_FILTERBLOCK, bFilter )

FUNCTION TBBBlock( aInfo, bBottom )
RETURN Swapped( aInfo, TBR_BBLOCK, bBottom )

STATIC FUNCTION Swapped( aInfo, nElement, bBlock )
   LOCAL bWas := aInfo[ nElement ]
   IF ValType( bBlock ) == "B"
      aInfo[ nElement ] := bBlock
   ENDIF
RETURN bWas

// TBGoTop( aInfo ): the table to its first row: the seek block's, else its first record. aInfo.
FUNCTION TBGoTop( aInfo )
   IF aInfo[ TBR_SEEKBLOCK ] != NIL
      Eval( aInfo[ TBR_SEEKBLOCK ], aInfo )
   ELSE
      ( aInfo[ TBR_REFERENCE ] )->( dbGoTop() )
   ENDIF
RETURN aInfo

// TBGoBot( aInfo ): the table to its last row: the bottom block's; else after the seek block the last record from there
// on that the filter shows; else its last record. aInfo.
FUNCTION TBGoBot( aInfo )
   LOCAL cAlias := aInfo[ TBR_REFERENCE ]
   IF aInfo[ TBR_BBLOCK ] != NIL
      Eval( aInfo[ TBR_BBLOCK ], aInfo )
   ELSEIF aInfo[ TBR_SEEKBLOCK ] == NIL
      ( cAlias )->( dbGoBottom() )
   ELSE
      Eval( aInfo[ TBR_SEEKBLOCK ], aInfo )
      ( cAlias )->( __dbSkipRows( LastRec(), Shown( aInfo ) ) )
   ENDIF
RETURN aInfo

// TBSkip( aInfo, nRows ): the browse's rows skipped, as many as there are: an array's rows; the table's records the
// filter shows (the one past the last too while the browse adds rows). The rows skipped.
FUNCTION TBSkip( aInfo, nRows )
   LOCAL xOwner := aInfo[ TBR_REFERENCE ], oBrowse := aInfo[ TBR_BROWSE ], nWas, nSkipped
   IF ValType( xOwner ) == "A"
      nWas := aInfo[ TBR_POSITION ]
      aInfo[ TBR_POSITION ] := Max( 1, Min( Len( xOwner ), nWas + nRows ) )
      RETURN aInfo[ TBR_POSITION ] - nWas
   ENDIF
   nSkipped := ( xOwner )->( __dbSkipRows( nRows, Shown( aInfo ), oBrowse:setStyle( TBR_APPENDING ), ;
                                           oBrowse:goBottomBlock ) )
   aInfo[ TBR_POSITION ] := ( xOwner )->( RecNo() )
RETURN nSkipped

// Whether the record is shown, by the filter block of aInfo.
STATIC FUNCTION Shown( aInfo )
RETURN {|| Eval( aInfo[ TBR_FILTERBLOCK ], aInfo ) }

// TBModal( oBrowse ): the browse given the keys, its current cell highlighted, until one makes it lose the input focus
// (TBR_EXIT: Esc by default); once the browse that may add rows is at its last row, they are added to (a Down). The
// key that ended it.
FUNCTION TBModal( oBrowse )
   LOCAL s := Session( oBrowse, {| x | ModalTaken( x[ S_BROWSE ] ) }, {| x | ModalReady( x ) }, {|| Inkey( 0 ) }, ;
                       { => }, {| x, nKey | ModalKey( x, nKey ) } )
   LOCAL lAutoLite := oBrowse:autoLite, nShape := SetCursor( SC_NONE )
   oBrowse:autoLite := .T.
   Driven( s )
   oBrowse:autoLite := lAutoLite
   oBrowse:deHilite()
   SetCursor( nShape )
RETURN s[ S_LAST ]

// A key typed while TBModal()'s browse is shown (0 once it is stable): taken before each step, which it stops.
STATIC FUNCTION ModalTaken( oBrowse )
   LOCAL nKey
   DO WHILE ( nKey := Inkey() ) == 0 .AND. !oBrowse:stabilize()
   ENDDO
RETURN nKey

// TBModal() before it waits: at the last row of a browse that may add rows and does not yet, the adding begins with a
// Down instead.
STATIC FUNCTION ModalReady( s )
   LOCAL oBrowse := s[ S_BROWSE ]
   IF oBrowse:hitBottom .AND. oBrowse:setStyle( TBR_APPEND ) .AND. !oBrowse:setStyle( TBR_APPENDING )
      oBrowse:setStyle( TBR_APPENDING, .T. )
      s[ S_NEXT ] := K_DOWN
      RETURN .F.
   ENDIF
RETURN .T.

// A key of TBModal(): Ctrl+PgUp and Ctrl+PgDn stop the adding of rows; Up, PgUp and a click on another row's cell stop
// it and read the rows again; then the key goes to the browse, and TBR_EXIT ends TBModal().
STATIC PROCEDURE ModalKey( s, nKey )
   LOCAL oBrowse := s[ S_BROWSE ]
   IF oBrowse:setStyle( TBR_APPENDING )
      IF nKey == K_CTRL_PGDN .OR. nKey == K_CTRL_PGUP
         oBrowse:setStyle( TBR_APPENDING, .F. )
      ELSEIF nKey == K_UP .OR. nKey == K_PGUP .OR. ( nKey == K_LBUTTONDOWN .AND. oBrowse:mRowPos != oBrowse:rowPos ;
                                                    .AND. oBrowse:hitTest( MRow(), MCol() ) == HTCELL )
         oBrowse:setStyle( TBR_APPENDING, .F. )
         oBrowse:refreshAll()
      ENDIF
   ENDIF
   s[ S_LAST ] := nKey
   s[ S_ENDED ] := ( oBrowse:applyKey( nKey ) == TBR_EXIT )
RETURN

// TBEditCell( oBrowse, nKey ): the current cell edited with a GET, when the browse and its column may be changed and
// nKey is Enter or a character, which the GET takes first (Enter ends it at once); a record is added first, in the
// current work area, when it is past its end or the browse adds rows. The rows read again after it, and an Up, Down,
// PgUp or PgDn that ended it put in the keyboard. TBR_CONTINUE; TBR_EXCEPTION when the cell cannot be edited so.
FUNCTION TBEditCell( oBrowse, nKey )
RETURN CellOf( oBrowse, nKey, Alias() )

// TBEditCell()'s editing for a browse of xOwner: an alias, whose table gets the record added (when the browse is past
// its end or adds rows, as it was before the browse got stable); an array, none.
STATIC FUNCTION CellOf( oBrowse, nKey, xOwner )
   LOCAL oColumn := oBrowse:getColumn( oBrowse:colPos ), cFirst := IIf( nKey == K_ENTER, Chr( K_ENTER ), ;
                                                                         __KeyText( nKey ) )
   LOCAL lAdd

   IF cFirst == "" .OR. !oBrowse:setStyle( TBR_MODIFY ) .OR. !oColumn:setStyle( TBC_READWRITE )
      RETURN TBR_EXCEPTION
   ENDIF
   lAdd := ValType( xOwner ) $ "CM" .AND. !Empty( xOwner ) .AND. ;
           ( ( xOwner )->( Eof() ) .OR. oBrowse:setStyle( TBR_APPENDING ) )
   oBrowse:forceStable()
   IF lAdd
      ( xOwner )->( dbAppend() )
   ENDIF
   __Keyboard( cFirst )
   InsertRead( { CellGet( oBrowse, oColumn ) } )
   oBrowse:setStyle( TBR_APPENDING, .F. )
   oBrowse:invalidate()
   oBrowse:refreshAll():forceStable()
   IF AScan( { K_UP, K_DOWN, K_PGUP, K_PGDN }, LastKey() ) > 0
      __Keyboard( Chr( LastKey() ) )
   ENDIF
RETURN TBR_CONTINUE

// A GET of the current cell at the cursor: the column's block, heading, picture, preBlock and postBlock, the browse's
// colors.
STATIC FUNCTION CellGet( oBrowse, oColumn )
   LOCAL oGet := GetNew( Row(), Col(), oColumn:block, oColumn:heading, oColumn:picture, oBrowse:colorSpec )
   oGet:preBlock := oColumn:preBlock
   oGet:postBlock := oColumn:postBlock
RETURN oGet

// The GETs read with Ins turning the insert mode over, the cursor's shape showing it. ReadModal()'s result.
STATIC FUNCTION InsertRead( aGets )
RETURN Within( { { {|| SetKey( K_INS, {|| InsertToggled() } ) }, {| x | SetKey( K_INS, x ) } }, ;
                 { {|| SetCursor( InsertShape() ) }, {| x | SetCursor( x ) } } }, {|| ReadModal( aGets ) } )

// bWork run with settings changed, each put back after it in the reverse order: aChanges' pairs of a block that
// changes one and gives back what it was, and a block that puts that back. What bWork gives.
STATIC FUNCTION Within( aChanges, bWork )
   LOCAL aWas := Array( Len( aChanges ) ), xResult, i
   FOR i := 1 TO Len( aChanges )
      aWas[ i ] := Eval( aChanges[ i ][ 1 ] )
   NEXT
   xResult := Eval( bWork )
   FOR i := Len( aChanges ) TO 1 STEP -1
      Eval( aChanges[ i ][ 2 ], aWas[ i ] )
   NEXT
RETURN xResult

// The cursor's shape for the insert mode: insert or normal.
STATIC FUNCTION InsertShape()
RETURN IIf( ReadInsert(), SC_INSERT, SC_NORMAL )

// The insert mode turned over, the cursor's shape showing it.
STATIC PROCEDURE InsertToggled()
   ReadInsert( !ReadInsert() )
   SetCursor( InsertShape() )
RETURN

// The value of the controlling order's key for the record; NIL without an order.
STATIC FUNCTION IndexValue()
   LOCAL cKey := IndexKey()
RETURN IIf( Empty( cKey ), NIL, &( cKey ) )

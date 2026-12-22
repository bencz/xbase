// The GET system (docs/terminal.md#get-and-read): READ's full-screen editing of a list of Get objects (ReadModal()),
// its message row and menu, the standard reader and its keys, the readers of the GETs of controls and browses, the
// WHEN and VALID clauses, SET KEY inside a READ, accelerators and clicks that move to another GET, the scoreboard,
// @ ... GET's creation of Get objects and controls, and the functions over them. Clipper's rules, checked against
// CA-Clipper 5.3.
#include "button.ch"
#include "color.ch"
#include "getexit.ch"
#include "inkey.ch"
#include "language.ch"
#include "set.ch"
#include "setcurs.ch"
#include "tbrowse.ch"


// The scoreboard: the insert mode at its column, the messages (an invalid date, a value out of range) after it.
#define SCORE_ROW 0
#define SCORE_COL 60
#define MESSAGE_COL 64

// The state of the READ that runs, which an inner READ keeps aside: the active Get, whether CLEAR GETS ended it,
// whether a GET was changed, the function and line the READ was called from (for SET KEY blocks), the last direction
// of a move (a GET whose WHEN fails is passed over in it), the last GET read, and whether the moves since came past
// the first GET or the last one. The program's, as Clipper's are.
STATIC s_oActive, s_lKill := .F., s_lUpdated := .F., s_cProc := "", s_nLine := 0, s_nDirection := GE_DOWN
STATIC s_nLast := 1, s_lPastTop := .F., s_lPastBottom := .F.
// Where an accelerator or a click sends the READ (GE_SHORTCUT, GE_MOUSEHIT): the GET's position and where the click
// was on it (its hitTest(); HTNOWHERE for an accelerator), until its reader takes it; NIL while none does.
STATIC s_aJump
// s_aJump's elements.
#define JUMP_GET 1
#define JUMP_HIT 2
// SET FORMAT's block, which READ runs first; the length of the scoreboard's message shown (0: none).
STATIC s_bFormat, s_nMessage := 0
// The name of the variable of the MENU TO that runs (NIL: none, or a READ runs inside it), ReadVar()'s then.
STATIC s_cMenuVar
// The position of the GET read now, and the READ's message row: { .T., nRow, nLeft, nRight, cColor } (the first
// element .F. without one, as the reference's ShowGetMsg() takes it) with the screen it covered.
STATIC s_nPos := 0, s_aMsg, s_cMsgSaved

// GetList: the list @ ... GET adds to and READ reads, the program's PUBLIC one where no variable of that name is
// declared or created, as Clipper predefines it.
INIT PROCEDURE __GetListPublic()
   PUBLIC GetList := {}
RETURN

// ReadModal( aGetList, [nPos], [oMenu], [nMsgRow], [nMsgLeft], [nMsgRight], [cMsgColor] ): READ of the Get objects of
// aGetList, the one at nPos first (by default the first); whether a GET was changed. With the message row (its row and
// both columns numbers), each GET's message (its control's) shows there centered in cMsgColor while it is read, and
// the screen there comes back at the end; oMenu, a TopBarMenu, is the menu its accelerators and clicks reach. A reader
// is given the Get, aGetList, oMenu and the message row. The cursor ends at the start of the screen's last row but one.
FUNCTION ReadModal( aGetList, nPos, oMenu, nMsgRow, nMsgLeft, nMsgRight, cMsgColor )
   LOCAL aOuter, oGet, lUpdated, lMessages, cMsgSaved

   IF s_bFormat != NIL
      Eval( s_bFormat )
   ENDIF
   IF ValType( aGetList ) != "A" .OR. Empty( aGetList )
      SetPos( MaxRow() - 1, 0 )
      RETURN .F.
   ENDIF
   aOuter := { s_oActive, s_lKill, s_lUpdated, s_cProc, s_nLine, s_nDirection, s_nLast, s_lPastTop, s_lPastBottom, ;
               s_cMenuVar, s_aJump, s_nPos, s_aMsg, s_cMsgSaved }
   s_cMenuVar := NIL
   s_lKill := .F.
   s_lUpdated := .F.
   s_cProc := ProcName( 1 )
   s_nLine := ProcLine( 1 )
   s_nDirection := GE_DOWN
   s_aJump := NIL
   ShowScoreboard()
   nPos := IIf( ValType( nPos ) == "N" .AND. nPos >= 1 .AND. nPos <= Len( aGetList ), Int( nPos ), 1 )
   s_nLast := nPos
   s_lPastTop := s_lPastBottom := .F.
   lMessages := ValType( nMsgRow ) == "N" .AND. ValType( nMsgLeft ) == "N" .AND. ValType( nMsgRight ) == "N"
   s_aMsg := { lMessages, nMsgRow, nMsgLeft, nMsgRight, cMsgColor }
   s_cMsgSaved := NIL
   IF lMessages
      cMsgSaved := SaveScreen( nMsgRow, nMsgLeft, nMsgRow, nMsgRight )
      s_cMsgSaved := cMsgSaved
   ENDIF
   DO WHILE nPos != 0
      oGet := aGetList[ nPos ]
      s_oActive := oGet
      s_nPos := nPos
      IF lMessages
         ShowGetMessage( oGet, nMsgRow, nMsgLeft, nMsgRight, cMsgColor )
      ENDIF
      IF ValType( oGet:reader ) == "B"
         Eval( oGet:reader, oGet, aGetList, oMenu, nMsgRow, nMsgLeft, nMsgRight, cMsgColor )
      ELSE
         GetReader( oGet, aGetList, oMenu, nMsgRow, nMsgLeft, nMsgRight, cMsgColor )
      ENDIF
      nPos := Settle( aGetList, nPos )
   ENDDO
   IF lMessages
      RestScreen( nMsgRow, nMsgLeft, nMsgRow, nMsgRight, cMsgSaved )
   ENDIF
   s_aJump := aOuter[ 11 ]
   lUpdated := s_lUpdated
   s_oActive := aOuter[ 1 ]
   s_lKill := aOuter[ 2 ]
   s_lUpdated := IIf( aOuter[ 1 ] == NIL, lUpdated, aOuter[ 3 ] )
   s_cProc := aOuter[ 4 ]
   s_nLine := aOuter[ 5 ]
   s_nDirection := aOuter[ 6 ]
   s_nLast := aOuter[ 7 ]
   s_lPastTop := aOuter[ 8 ]
   s_lPastBottom := aOuter[ 9 ]
   s_cMenuVar := aOuter[ 10 ]
   s_nPos := aOuter[ 12 ]
   s_aMsg := aOuter[ 13 ]
   s_cMsgSaved := aOuter[ 14 ]
   SetPos( MaxRow() - 1, 0 )
RETURN lUpdated

// A GET's message (its control's, for a GET of a control or a browse) centered on the message row, in cMsgColor's
// first pair.
STATIC PROCEDURE ShowGetMessage( oGet, nMsgRow, nMsgLeft, nMsgRight, cMsgColor )
   LOCAL xMessage := IIf( ValType( oGet:control ) == "O", oGet:control:message, oGet:message )
   DispOutAt( nMsgRow, nMsgLeft, PadC( IIf( ValType( xMessage ) $ "CM", xMessage, "" ), nMsgRight - nMsgLeft + 1 ), ;
              IIf( ValType( cMsgColor ) $ "CM", cMsgColor, NIL ) )
RETURN

// The GET to read after aGetList[ nPos ] was left (0: the READ ends): the one before or after, the first or the last as
// its exit state says; one whose WHEN failed is passed over in the last direction. Past the first or the last GET the
// cursor goes back to the last GET read, unless ReadExit() (Up, Down) or Enter after the last ends the READ, as does
// coming past both ends with no GET read between (every WHEN failed).
STATIC FUNCTION Settle( aGetList, nPos )
   LOCAL nExit := aGetList[ nPos ]:exitState

   IF s_lKill .OR. nExit == GE_WRITE .OR. nExit == GE_ESCAPE
      RETURN 0
   ENDIF
   IF nExit == GE_SHORTCUT .OR. nExit == GE_MOUSEHIT
      s_nLast := nPos
      s_lPastTop := s_lPastBottom := .F.
      // A reader's own exit with no GET to go to ends the READ, as Clipper's.
      RETURN IIf( s_aJump == NIL, 0, s_aJump[ JUMP_GET ] )
   ENDIF
   s_aJump := NIL
   IF nExit == GE_WHEN
      nExit := s_nDirection
   ELSE
      s_nLast := nPos
      s_lPastTop := s_lPastBottom := .F.
   ENDIF
   SWITCH nExit
   CASE GE_UP
      nPos--
      EXIT
   CASE GE_TOP
      nPos := 1
      s_lPastTop := .T.
      nExit := GE_DOWN
      EXIT
   CASE GE_BOTTOM
      nPos := Len( aGetList )
      s_lPastBottom := .T.
      nExit := GE_UP
      EXIT
   OTHERWISE
      nPos++
   ENDSWITCH
   IF nPos < 1
      IF Set( _SET_EXIT ) .OR. s_lPastBottom
         RETURN 0
      ENDIF
      s_lPastTop := .T.
      nPos := s_nLast
      nExit := GE_DOWN
   ELSEIF nPos > Len( aGetList )
      IF Set( _SET_EXIT ) .OR. nExit == GE_ENTER .OR. s_lPastTop
         RETURN 0
      ENDIF
      s_lPastBottom := .T.
      nPos := s_nLast
      nExit := GE_UP
   ENDIF
   s_nDirection := nExit
RETURN nPos

// GetReader( oGet, [aGetList], [oMenu], [nMsgRow], [nMsgLeft], [nMsgRight], [cMsgColor] ): the standard READ of a GET:
// unless its WHEN fails, its keys applied until it is left, and left only when it passes its VALID. A GET with no
// editable position is left at once, unless its VALID failed: then its keys are read (Esc leaves it).
FUNCTION GetReader( oGet, aGetList, oMenu, nMsgRow, nMsgLeft, nMsgRight, cMsgColor )
   IF GetPreValidate( oGet )
      JumpHit()
      oGet:setFocus()
      Edit( oGet, {|| oGet:typeOut }, ;
            {|| GetApplyKey( oGet, Inkey( 0 ), aGetList, oMenu, nMsgRow, nMsgLeft, nMsgRight, cMsgColor ) }, ;
            {|| GetPostValidate( oGet ) } )
      oGet:killFocus()
   ENDIF
RETURN NIL

// GUIReader( oGet, [aGetList], [oMenu], [nMsgRow], [nMsgLeft], [nMsgRight], [cMsgColor] ): the READ of a control's GET:
// unless its WHEN fails, the control selects the variable's value and takes the focus (a click that chose the GET acts
// on it, as a click in the GET: ClickInRead()), its keys are applied (GUIApplyKey()) until it is left, and it is left
// only when it passes its VALID; the variable then takes the control's buffer, and the control loses the focus and
// ends its part (ReadEnded(): a drop-down list closes).
FUNCTION GUIReader( oGet, aGetList, oMenu, nMsgRow, nMsgLeft, nMsgRight, cMsgColor )
   LOCAL oControl := oGet:control, nHit
   IF ! GUIPreValidate( oGet, oControl ) .OR. ValType( oControl ) != "O"
      RETURN NIL
   ENDIF
   nHit := JumpHit()
   oControl:select( oGet:varGet() )
   oControl:setFocus()
   IF nHit != HTNOWHERE
      oControl:ClickInRead( nHit )
   ENDIF
   Edit( oGet, {|| oControl:typeOut }, ;
         {|| GUIApplyKey( oGet, oControl, aGetList, Inkey( 0 ), oMenu, nMsgRow, nMsgLeft, nMsgRight, cMsgColor ) }, ;
         {|| GUIPostValidate( oGet, oControl ) } )
   oGet:varPut( oControl:buffer )
   oControl:killFocus()
   oControl:ReadEnded()
RETURN NIL

// TBReader( oGet, [aGetList], [oMenu], [nMsgRow], [nMsgLeft], [nMsgRight], [cMsgColor] ): the READ of a browse's GET
// (@ ... GET ... TBROWSE): unless its WHEN fails, the browse highlights its cell (the cursor hidden; a click that chose
// the GET moves to the cell clicked), its keys are applied (BrowseKey()) until it is left, and it is left only when it
// passes its VALID.
FUNCTION TBReader( oGet, aGetList, oMenu, nMsgRow, nMsgLeft, nMsgRight, cMsgColor )
   LOCAL oBrowse := oGet:control, nCursor, lAutoLite
   IF ! GUIPreValidate( oGet, oBrowse ) .OR. ValType( oBrowse ) != "O"
      RETURN NIL
   ENDIF
   nCursor := SetCursor( SC_NONE )
   lAutoLite := oBrowse:autoLite
   oBrowse:autoLite := .T.
   oBrowse:hilite()
   IF JumpHit() == HTCELL
      TBMouse( oBrowse, MRow(), MCol() )
   ENDIF
   Edit( oGet, NIL, {|| BrowseKey( oGet, oBrowse, aGetList, oMenu, nMsgRow, nMsgLeft, nMsgRight, cMsgColor ) }, ;
         {|| GUIPostValidate( oGet, oBrowse ) } )
   oBrowse:autoLite := lAutoLite
   oBrowse:deHilite()
   SetCursor( nCursor )
RETURN NIL

// What every reader does with a GET it edits: its keys applied (bKey, a key each time) until it is left or CLEAR GETS
// ends the READ, and left only when it passes bValid; a GET with nothing to edit at first (bEmpty) is left at once,
// unless bValid fails.
STATIC PROCEDURE Edit( oGet, bEmpty, bKey, bValid )
   LOCAL lFirst := .T.
   DO WHILE oGet:exitState == GE_NOEXIT .AND. ! s_lKill
      IF lFirst .AND. bEmpty != NIL .AND. Eval( bEmpty )
         oGet:exitState := GE_ENTER
      ENDIF
      lFirst := .F.
      DO WHILE oGet:exitState == GE_NOEXIT .AND. ! s_lKill
         Eval( bKey )
      ENDDO
      IF ! Eval( bValid )
         oGet:exitState := GE_NOEXIT
      ENDIF
   ENDDO
RETURN

// A browse's next key, taken once the browse is stable or as it comes: the browse applies it (TBR_EXIT leaves the GET
// as Esc does); one it has no block for goes to TBApplyKey().
STATIC PROCEDURE BrowseKey( oGet, oBrowse, aGetList, oMenu, nMsgRow, nMsgLeft, nMsgRight, cMsgColor )
   LOCAL nKey := 0, nDone
   DO WHILE ! oBrowse:stabilize() .AND. nKey == 0
      nKey := Inkey()
   ENDDO
   IF nKey == 0
      nKey := Inkey( 0 )
   ENDIF
   nDone := oBrowse:applyKey( nKey )
   IF nDone == TBR_EXIT
      oGet:exitState := GE_ESCAPE
   ELSEIF nDone == TBR_EXCEPTION
      TBApplyKey( oGet, oBrowse, aGetList, nKey, oMenu, nMsgRow, nMsgLeft, nMsgRight, cMsgColor )
   ENDIF
RETURN

// GetApplyKey( oGet, nKey, [aGetList], [oMenu], [nMsgRow], [nMsgLeft], [nMsgRight], [cMsgColor] ): a key in a GET: what
// every reader does first (KeyFirst()), the keys that leave the GET (Esc giving the variable its value back), a click
// (in the GET, the cursor moved there), then the editing keys of READ and a character typed (inserted or over the one
// there as ReadInsert() says; past the last position the GET is left, but with SET CONFIRM ON).
FUNCTION GetApplyKey( oGet, nKey, aGetList, oMenu, nMsgRow, nMsgLeft, nMsgRight, cMsgColor )
   LOCAL cChar

   ClearMessage()
   IF ( nKey := KeyFirst( oGet, nKey, aGetList, oMenu, nMsgRow, nMsgLeft, nMsgRight, cMsgColor ) ) == NIL .OR. ;
      Leaving( oGet, nKey, .T., .T. ) .OR. ;
      Clicked( oGet, nKey, oGet, {| nHit | IIf( nHit == HTCLIENT, CursorTo( oGet, MCol() ), NIL ) }, aGetList, ;
               oMenu, nMsgRow, nMsgLeft, nMsgRight, cMsgColor )
      RETURN NIL
   ENDIF
   DO CASE
   CASE nKey == K_INS
      Set( _SET_INSERT, ! Set( _SET_INSERT ) )
      ShowScoreboard()
   CASE nKey == K_CTRL_U
      oGet:undo()
   CASE nKey == K_HOME
      oGet:home()
   CASE nKey == K_END
      oGet:end()
   CASE nKey == K_RIGHT
      oGet:right()
   CASE nKey == K_LEFT
      oGet:left()
   CASE nKey == K_CTRL_RIGHT
      oGet:wordRight()
   CASE nKey == K_CTRL_LEFT
      oGet:wordLeft()
   CASE nKey == K_BS
      oGet:backSpace()
   CASE nKey == K_DEL
      oGet:delete()
   CASE nKey == K_CTRL_T
      oGet:delWordRight()
   CASE nKey == K_CTRL_Y
      oGet:delEnd()
   CASE nKey == K_CTRL_BS
      oGet:delWordLeft()
   OTHERWISE
      cChar := __KeyText( nKey )
      IF ! cChar == ""
         IF oGet:type == "N" .AND. cChar $ ".,"
            oGet:toDecPos()
         ELSE
            IF Set( _SET_INSERT )
               oGet:insert( cChar )
            ELSE
               oGet:overStrike( cChar )
            ENDIF
            IF oGet:typeOut
               IF Set( _SET_BELL )
                  QQOut( Chr( 7 ) )
               ENDIF
               IF ! Set( _SET_CONFIRM )
                  oGet:exitState := GE_ENTER
               ENDIF
            ENDIF
         ENDIF
      ENDIF
   ENDCASE
RETURN NIL

// GUIApplyKey( oGet, oControl, aGetList, nKey, [oMenu], [nMsgRow], [nMsgLeft], [nMsgRight], [cMsgColor] ): a key in a
// control's GET: what every reader does first (KeyFirst()), then the control's own keys (KeyInRead()), the keys that
// leave the GET (Esc gives nothing back), a click (on the control it acts there: ClickInRead()).
FUNCTION GUIApplyKey( oGet, oControl, aGetList, nKey, oMenu, nMsgRow, nMsgLeft, nMsgRight, cMsgColor )
   IF ( nKey := KeyFirst( oGet, nKey, aGetList, oMenu, nMsgRow, nMsgLeft, nMsgRight, cMsgColor ) ) != NIL .AND. ;
      nKey != 0 .AND. ! oControl:KeyInRead( nKey ) .AND. ! Leaving( oGet, nKey, .F., .T. )
      Clicked( oGet, nKey, oControl, {| nHit | oControl:ClickInRead( nHit ) }, aGetList, oMenu, nMsgRow, nMsgLeft, ;
               nMsgRight, cMsgColor )
   ENDIF
RETURN NIL

// TBApplyKey( oGet, oBrowse, aGetList, nKey, [oMenu], [nMsgRow], [nMsgLeft], [nMsgRight], [cMsgColor] ): a key a
// browse's GET has no block for: what every reader does first (KeyFirst()), Tab, Shift+Tab, Enter, Esc and Ctrl+W
// leaving the GET, a click outside the browse.
FUNCTION TBApplyKey( oGet, oBrowse, aGetList, nKey, oMenu, nMsgRow, nMsgLeft, nMsgRight, cMsgColor )
   IF ( nKey := KeyFirst( oGet, nKey, aGetList, oMenu, nMsgRow, nMsgLeft, nMsgRight, cMsgColor ) ) != NIL .AND. ;
      ! Leaving( oGet, nKey, .F., .F. )
      Clicked( oGet, nKey, oBrowse, NIL, aGetList, oMenu, nMsgRow, nMsgLeft, nMsgRight, cMsgColor )
   ENDIF
RETURN NIL

// What every reader does first with a key: its SET KEY block runs (GetDoSetKey(); NIL: nothing else to do); Alt with
// another GET's caption's accelerator leaves the GET for it (GE_SHORTCUT); else one of oMenu's accelerators runs the
// menu from that item, one of its shortcuts runs the item (the key is then 0). The key that is left.
STATIC FUNCTION KeyFirst( oGet, nKey, aGetList, oMenu, nMsgRow, nMsgLeft, nMsgRight, cMsgColor )
   LOCAL bKey := SetKey( nKey ), nItem
   IF bKey != NIL
      GetDoSetKey( bKey, oGet )
      RETURN NIL
   ENDIF
   IF ValType( aGetList ) == "A" .AND. Accelerated( aGetList, oGet, nKey )
      oGet:exitState := GE_SHORTCUT
   ELSEIF ValType( oMenu ) == "O"
      IF ( nItem := oMenu:getAccel( nKey ) ) != 0
         MenuModal( oMenu, nItem, nMsgRow, nMsgLeft, nMsgRight, cMsgColor )
         RETURN 0
      ELSEIF IsShortcut( oMenu, nKey )
         RETURN 0
      ENDIF
   ENDIF
RETURN nKey

// Whether the key leaves the GET, and its exit state set: Shift+Tab and Tab, Enter, Esc (with SET ESCAPE ON; with lUndo
// the variable given its value back), Ctrl+W; with lMoves also Up and Down, PgUp and PgDn, Ctrl+Home.
STATIC FUNCTION Leaving( oGet, nKey, lUndo, lMoves )
   DO CASE
   CASE nKey == K_SH_TAB .OR. ( lMoves .AND. nKey == K_UP )
      oGet:exitState := GE_UP
   CASE nKey == K_TAB .OR. ( lMoves .AND. nKey == K_DOWN )
      oGet:exitState := GE_DOWN
   CASE nKey == K_ENTER
      oGet:exitState := GE_ENTER
   CASE nKey == K_ESC
      IF Set( _SET_ESCAPE )
         IF lUndo
            oGet:undo()
         ENDIF
         oGet:exitState := GE_ESCAPE
      ENDIF
   CASE nKey == K_CTRL_W .OR. ( lMoves .AND. ( nKey == K_PGUP .OR. nKey == K_PGDN ) )
      oGet:exitState := GE_WRITE
   CASE lMoves .AND. nKey == K_CTRL_HOME
      oGet:exitState := GE_TOP
   OTHERWISE
      RETURN .F.
   ENDCASE
RETURN .T.

// Whether the key is a left click, and what it does: on the menu's bar it runs the menu; else where it is on oAt (the
// GET, its control, its browse): nowhere on it, another GET there that may be edited is jumped to (GE_MOUSEHIT); then
// bAt is given where it was (HTNOWHERE after the menu or outside).
STATIC FUNCTION Clicked( oGet, nKey, oAt, bAt, aGetList, oMenu, nMsgRow, nMsgLeft, nMsgRight, cMsgColor )
   LOCAL nHit := HTNOWHERE, nRow := MRow(), nCol := MCol(), nItem
   IF nKey != K_LBUTTONDOWN .AND. nKey != K_LDBLCLK
      RETURN .F.
   ENDIF
   IF ValType( oMenu ) == "O" .AND. oMenu:ClassName() == "TOPBARMENU" .AND. ;
      ( nItem := oMenu:hitTest( nRow, nCol ) ) != 0
      MenuModal( oMenu, nItem, nMsgRow, nMsgLeft, nMsgRight, cMsgColor )
   ELSEIF ( nHit := oAt:hitTest( nRow, nCol ) ) == HTNOWHERE
      oGet:exitState := IIf( ValType( aGetList ) == "A" .AND. Jumped( ClickJump( aGetList, nRow, nCol ) ), ;
                             GE_MOUSEHIT, GE_NOEXIT )
   ENDIF
   IF bAt != NIL
      Eval( bAt, nHit )
   ENDIF
RETURN .T.

// Where a position is on a GET (its hitTest()); NIL when it is not on it.
STATIC FUNCTION WhereOn( oGet, nRow, nCol )
   LOCAL nHit := oGet:hitTest( nRow, nCol )
RETURN IIf( nHit == HTNOWHERE, NIL, nHit )

// A GET's cursor moved to the screen column nCol, as far as its positions go.
STATIC PROCEDURE CursorTo( oGet, nCol )
   LOCAL nWas
   DO WHILE oGet:col + oGet:pos - 1 > nCol
      nWas := oGet:pos
      oGet:left()
      IF oGet:pos == nWas
         EXIT
      ENDIF
   ENDDO
   DO WHILE oGet:col + oGet:pos - 1 < nCol
      nWas := oGet:pos
      oGet:right()
      IF oGet:pos == nWas
         EXIT
      ENDIF
   ENDDO
RETURN

// Whether an Alt key is the accelerator of another GET's caption (a control's caption for a GET of a control), the
// first after oGet, the GET read, and round (every GET of the list from the first when oGet is none of them), which
// is then jumped to.
STATIC FUNCTION Accelerated( aGetList, oGet, nKey )
RETURN Jumped( AcceleratorJump( aGetList, oGet, nKey ) )

// The jump an Alt key's accelerator makes from oGet (Accelerated()): { nGet, HTNOWHERE }, NIL for none.
STATIC FUNCTION AcceleratorJump( aGetList, oGet, nKey )
   LOCAL cKey := __AltKeyChar( nKey ), nAt := AScan( aGetList, {| o | o == oGet } )
   IF cKey == ""
      RETURN NIL
   ENDIF
RETURN JumpTarget( aGetList, nAt + 1, Len( aGetList ) - IIf( nAt == 0, 0, 1 ), ;
                   {| o | IIf( __CaptionKey( CaptionOf( o ) ) == cKey, HTNOWHERE, NIL ) } )

// The jump a left click at a screen position makes (Clicked()): { nGet, nHit }, NIL for none.
STATIC FUNCTION ClickJump( aGetList, nRow, nCol )
RETURN JumpTarget( aGetList, 1, Len( aGetList ), {| o | WhereOn( o, nRow, nCol ) } )

// Accelerator( aGetList, nKey, [aMsg] ) (the reference's; Clipper 5.3's GET system keeps it to itself): the position of
// the GET of aGetList an Alt key's accelerator sends the READ to from the GET read (GetActive(); without one, from the
// first), by READ's rule; 0 for none, for a key that is no accelerator and for a list that is not an array of GETs.
FUNCTION Accelerator( aGetList, nKey )
   LOCAL aJump := IIf( IsGetList( aGetList ), AcceleratorJump( aGetList, s_oActive, nKey ), NIL )
RETURN IIf( aJump == NIL, 0, aJump[ JUMP_GET ] )

// HitTest( aGetList, nRow, nCol, [aMsg] ) (the reference's; Clipper 5.3's keeps it to itself): the position of the GET
// of aGetList a left click at the screen position sends the READ to, by READ's rule (the first GET there, whose WHEN
// lets it be edited); 0 for none.
FUNCTION HitTest( aGetList, nRow, nCol )
   LOCAL aJump := IIf( IsGetList( aGetList ) .AND. ValType( nRow ) == "N" .AND. ValType( nCol ) == "N", ;
                       ClickJump( aGetList, nRow, nCol ), NIL )
RETURN IIf( aJump == NIL, 0, aJump[ JUMP_GET ] )

// Whether a value is a list of GETs: an array, not empty, of Get objects (of a class that inherits Get too).
STATIC FUNCTION IsGetList( xList )
RETURN ValType( xList ) == "A" .AND. ! Empty( xList ) .AND. ;
       AScan( xList, {| o | ! ObjIsKindOf( o, "GET" ) } ) == 0

// A GET's caption, its control's for a GET of a control ("" for none).
STATIC FUNCTION CaptionOf( oGet )
   LOCAL xCaption := IIf( IsControl( oGet:control ), oGet:control:caption, oGet:caption )
RETURN IIf( ValType( xCaption ) $ "CM", xCaption, "" )

// The GET of aGetList to jump to: of nCount GETs from the one at nFirst round, the first bWhere places (it gives where
// on the GET, NIL for none), when its WHEN lets it be edited: { nGet, nHit }; NIL for none.
STATIC FUNCTION JumpTarget( aGetList, nFirst, nCount, bWhere )
   LOCAL nAt, nHit, i
   FOR i := 0 TO nCount - 1
      nAt := ( nFirst + i - 1 ) % Len( aGetList ) + 1
      IF ( nHit := Eval( bWhere, aGetList[ nAt ] ) ) != NIL
         RETURN IIf( WhenPassed( aGetList[ nAt ] ), { nAt, nHit }, NIL )
      ENDIF
   NEXT
RETURN NIL

// Whether there is a jump (JumpTarget()'s): it is kept for Settle() and the GET's reader.
STATIC FUNCTION Jumped( aJump )
   IF aJump == NIL
      RETURN .F.
   ENDIF
   s_aJump := aJump
RETURN .T.

// Where the click that sent the READ to the GET read was on it (HTNOWHERE: none), taken.
STATIC FUNCTION JumpHit()
   LOCAL nHit := IIf( s_aJump == NIL, HTNOWHERE, s_aJump[ JUMP_HIT ] )
   s_aJump := NIL
RETURN nHit

// Whether a GET's WHEN lets it be edited, by its reader's rule (a control's or a browse's GET, a GET's).
STATIC FUNCTION WhenPassed( oGet )
RETURN IIf( ValType( oGet:control ) == "O", GUIPreValidate( oGet, oGet:control ), GetPreValidate( oGet ) )

// Whether a GET's control is one (a check box, a list box, a push button, a radio group), not a browse nor none.
STATIC FUNCTION IsControl( xControl )
RETURN ValType( xControl ) == "O" .AND. ! xControl:ClassName() == "TBROWSE"

// GUIPreValidate( oGet, oControl ): GetPreValidate()'s rule for a control's GET or a browse's: the control (not a
// browse) shown again after the WHEN.
FUNCTION GUIPreValidate( oGet, oControl )
RETURN WhenRun( oGet, IIf( IsControl( oControl ), oControl, NIL ) )

// GUIPostValidate( oGet, oControl ): whether a control's GET (or a browse's) may be left: the control's buffer goes to
// the variable when it differs (Updated() then .T.); its VALID (the Get given) does not return .F., after which the
// control selects the variable's value again. Left with Esc, or ended by CLEAR GETS, it may.
FUNCTION GUIPostValidate( oGet, oControl )
   LOCAL lValid := .T., lControl := IsControl( oControl ), xBuffer

   IF oGet:exitState == GE_ESCAPE
      RETURN .T.
   ENDIF
   IF lControl
      xBuffer := oControl:buffer
      IF ! ( ValType( xBuffer ) == ValType( oGet:varGet() ) .AND. xBuffer == oGet:varGet() )
         oGet:varPut( xBuffer )
         s_lUpdated := .T.
      ENDIF
   ENDIF
   IF oGet:postBlock != NIL
      lValid := Passed( Eval( oGet:postBlock, oGet ) )
      SetPos( oGet:row, oGet:col )
      ShowScoreboard()
      IF lControl
         oControl:select( oGet:varGet() )
      ENDIF
      IF s_lKill
         oGet:exitState := GE_ESCAPE
         lValid := .T.
      ENDIF
   ENDIF
RETURN lValid

// GetPreValidate( oGet ): whether the GET may be edited: its WHEN (the Get given) does not return .F., and CLEAR GETS
// did not end the READ (exit state GE_ESCAPE; GE_WHEN when the WHEN failed).
FUNCTION GetPreValidate( oGet )
RETURN WhenRun( oGet, oGet )

// The WHEN of a GET run (the Get given), then oShown (the Get, its control; NIL: nothing) shown again and the
// scoreboard; whether it may be edited (exit state GE_NOEXIT, else GE_WHEN, or GE_ESCAPE after CLEAR GETS).
STATIC FUNCTION WhenRun( oGet, oShown )
   LOCAL lWhen := .T.

   oGet:exitState := GE_NOEXIT
   IF oGet:preBlock != NIL
      lWhen := Passed( Eval( oGet:preBlock, oGet ) )
      IF oShown != NIL
         oShown:display()
      ENDIF
      ShowScoreboard()
   ENDIF
   IF s_lKill
      lWhen := .F.
      oGet:exitState := GE_ESCAPE
   ELSEIF ! lWhen
      oGet:exitState := GE_WHEN
   ENDIF
RETURN lWhen

// GetPostValidate( oGet ): whether the GET may be left: a date is a date; a changed buffer goes to the variable
// (Updated() then .T.); its VALID (the Get given) does not return .F.; the buffer then comes from the variable again,
// the cursor at its start. Left with Esc, or ended by CLEAR GETS (exit state GE_ESCAPE), it may.
FUNCTION GetPostValidate( oGet )
   LOCAL lValid := .T.

   IF oGet:exitState == GE_ESCAPE
      RETURN .T.
   ENDIF
   IF oGet:badDate
      oGet:home()
      ShowMessage( __LanguageCurrent()[ LANG_BAD_DATE ] )
      RETURN .F.
   ENDIF
   IF oGet:changed
      oGet:assign()
      s_lUpdated := .T.
   ENDIF
   IF oGet:postBlock != NIL
      lValid := Passed( Eval( oGet:postBlock, oGet ) )
      ShowScoreboard()
      IF s_lKill
         oGet:exitState := GE_ESCAPE
         lValid := .T.
      ENDIF
   ENDIF
   oGet:reset()
RETURN lValid

// Whether a WHEN's or a VALID's result lets the GET be: anything but .F.
STATIC FUNCTION Passed( xResult )
RETURN ValType( xResult ) != "L" .OR. xResult

// GetDoSetKey( bKey, oGet ): a SET KEY's block run during a READ, with the name and the line of the READ's caller and
// ReadVar(): a changed buffer goes to the variable first, and the buffer comes from it again after.
FUNCTION GetDoSetKey( bKey, oGet )
   IF oGet:changed
      oGet:assign()
      s_lUpdated := .T.
   ENDIF
   Eval( bKey, s_cProc, s_nLine, ReadVar() )
   ShowScoreboard()
   oGet:updateBuffer()
   IF s_lKill
      oGet:exitState := GE_ESCAPE
   ENDIF
RETURN NIL

// GetActive( [oGet] ): the Get the READ edits now (NIL outside a READ); with oGet, that one becomes it.
FUNCTION GetActive( oGet )
   IF PCount() > 0
      s_oActive := oGet
   ENDIF
RETURN s_oActive

// ReadVar(): the name of the active Get's variable in upper case, with its subscripts ("AITEMS[2][1]"); "" outside a
// READ.
FUNCTION ReadVar()
   LOCAL cName

   IF s_cMenuVar != NIL
      RETURN s_cMenuVar
   ENDIF
   IF s_oActive == NIL .OR. !( ValType( s_oActive:name ) $ "CM" )
      RETURN ""
   ENDIF
   cName := Upper( s_oActive:name )
   IF ValType( s_oActive:subscript ) == "A"
      AEval( s_oActive:subscript, {| n | cName += "[" + LTrim( Str( n ) ) + "]" } )
   ENDIF
RETURN cName

// __MenuVar( [cName] ) (MENU TO): the name of the variable of the MENU TO that runs, before the call; then cName (NIL:
// none).
FUNCTION __MenuVar( cName )
   LOCAL cWas := s_cMenuVar
   s_cMenuVar := cName
RETURN cWas

// Updated(): whether the last READ changed a GET (assigned from what was typed).
FUNCTION Updated()
RETURN s_lUpdated

// ReadKey(): dBASE's code of the key that ended the last READ, from LastKey(): Up 4, Down 5, PgUp 6, PgDn 7, Esc 12,
// Ctrl+W 14, Enter or a character typed past the end 15, Ctrl+PgUp 34, Ctrl+PgDn 35, another key 0; 256 more when
// Updated() (but for another key).
FUNCTION ReadKey()
   LOCAL nKey := LastKey(), nCode
   DO CASE
   CASE nKey == K_UP
      nCode := 4
   CASE nKey == K_DOWN
      nCode := 5
   CASE nKey == K_PGUP
      nCode := 6
   CASE nKey == K_PGDN
      nCode := 7
   CASE nKey == K_ESC
      nCode := 12
   CASE nKey == K_CTRL_W
      nCode := 14
   CASE nKey == K_CTRL_PGUP
      nCode := 34
   CASE nKey == K_CTRL_PGDN
      nCode := 35
   CASE nKey == K_ENTER .OR. nKey >= K_SPACE
      nCode := 15
   OTHERWISE
      RETURN 0
   ENDCASE
RETURN nCode + IIf( s_lUpdated, 256, 0 )

// ReadUpdated( [lUpdated] ), ReadKill( [lKill] ): Updated()'s flag, and whether the READ that runs is to end (CLEAR
// GETS sets it), before the call; then lUpdated, lKill.
FUNCTION ReadUpdated( lUpdated )
   LOCAL lWas := s_lUpdated
   IF ValType( lUpdated ) == "L"
      s_lUpdated := lUpdated
   ENDIF
RETURN lWas

FUNCTION ReadKill( lKill )
   LOCAL lWas := s_lKill
   IF ValType( lKill ) == "L"
      s_lKill := lKill
   ENDIF
RETURN lWas

// ReadExit( [lExit] ), ReadInsert( [lInsert] ): Set( _SET_EXIT ) (Up and Down end a READ past its first and last GET)
// and Set( _SET_INSERT ) (the insert mode).
FUNCTION ReadExit( lExit )
RETURN IIf( ValType( lExit ) == "L", Set( _SET_EXIT, lExit ), Set( _SET_EXIT ) )

FUNCTION ReadInsert( lInsert )
RETURN IIf( ValType( lInsert ) == "L", Set( _SET_INSERT, lInsert ), Set( _SET_INSERT ) )

// ReadFormat( [bFormat] ), __SetFormat( [bFormat] ) (SET FORMAT TO): the block READ runs first (NIL: none), before
// the call; then bFormat (__SetFormat() without it: none).
FUNCTION ReadFormat( bFormat )
   LOCAL bWas := s_bFormat
   IF ValType( bFormat ) == "B"
      s_bFormat := bFormat
   ENDIF
RETURN bWas

FUNCTION __SetFormat( bFormat )
   s_bFormat := IIf( ValType( bFormat ) == "B", bFormat, NIL )
RETURN NIL

// RangeCheck( oGet, xValue, xLower, xUpper ) (RANGE): whether the GET's variable is within the bounds (unchanged, it
// is); else the scoreboard shows the range.
FUNCTION RangeCheck( oGet, xValue, xLower, xUpper )
   LOCAL xNow := oGet:varGet()

   IF ! oGet:changed .OR. ( xNow >= xLower .AND. xNow <= xUpper )
      RETURN .T.
   ENDIF
   ShowMessage( __LanguageCurrent()[ LANG_RANGE ] + LTrim( Transform( xLower, "" ) ) + ;
      __LanguageCurrent()[ LANG_RANGE_TO ] + LTrim( Transform( xUpper, "" ) ) )
RETURN .F.

// __GetVar( bBlock, cName, [cPicture], [bValid], [bWhen] ) (@ ... GET): a Get of the variable bBlock reads and assigns,
// at the cursor; with SET DELIMITERS ON, between the delimiters (shown in the standard color, the Get one column
// further); its caption's accelerator in the standard pair bright while the colors are the defaults, as Clipper's.
// __GetArray( bBase, cName, aSubscripts, ... ): the same for an element of the array bBase gives, at the subscripts as
// they were then.
FUNCTION __GetVar( bBlock, cName, cPicture, bValid, bWhen )
RETURN MakeGet( bBlock, cName, NIL, cPicture, bValid, bWhen )

FUNCTION __GetArray( bBase, cName, aSubscripts, cPicture, bValid, bWhen )
RETURN MakeGet( bBase, cName, aSubscripts, cPicture, bValid, bWhen )

STATIC FUNCTION MakeGet( bBlock, cName, aSubscripts, cPicture, bValid, bWhen )
   LOCAL oGet, nRow := Row(), nCol := Col(), cDelimiters, nWidth

   IF Set( _SET_DELIMITERS )
      cDelimiters := Set( _SET_DELIMCHARS )
      DispOutAt( nRow, nCol, CharLeft( cDelimiters, 1 ), __ColorPair( CLR_STANDARD ) )
      nCol := Col()
   ENDIF
   oGet := GetNew( nRow, nCol, bBlock, cName, cPicture )
   IF IsDefColor()
      oGet:colorSpec := SetClrPair( oGet:colorSpec, 4, StrTran( __ColorPair( CLR_STANDARD ), "/", "+/", 1, 1 ) )
   ENDIF
   oGet:subscript := aSubscripts
   oGet:postBlock := bValid
   oGet:preBlock := bWhen
   oGet:type := ValType( oGet:varGet() )
   IF cDelimiters != NIL
      oGet:display()
      nWidth := Col() - nCol
      DispOutAt( nRow, nCol + nWidth, CharSubStr( cDelimiters, 2, 1 ), __ColorPair( CLR_STANDARD ) )
   ENDIF
RETURN oGet

// __GetControl( bBlock, cName, [bValid], [bWhen] ) (@ ... GET ... CHECKBOX, LISTBOX, PUSHBUTTON, RADIOGROUP, TBROWSE):
// the Get of the variable bBlock reads and assigns, at the cursor, for a control: not shown (its control shows).
FUNCTION __GetControl( bBlock, cName, bValid, bWhen )
   LOCAL oGet := GetNew( Row(), Col(), bBlock, cName )
   oGet:postBlock := bValid
   oGet:preBlock := bWhen
   oGet:type := ValType( oGet:varGet() )
RETURN oGet

// __CapLength( cCaption ): the columns a caption's text takes (without the "&" of its accelerator); @ ... GET ...
// CAPTION gives it the caption's text as written, quotes and all, as Clipper's.
FUNCTION __CapLength( cCaption )
RETURN IIf( ValType( cCaption ) $ "CM", __ScreenCells( __CaptionText( cCaption ) ), 0 )

// _CheckBox_( xValue, [cCaption], [cMessage], [cColor], [bFocus], [bState], [cStyle], [aBitmaps] ) (@ ... GET ...
// CHECKBOX): a check box at the cursor, checked as xValue says (another value than a logical checks it).
FUNCTION _CheckBox_( xValue, cCaption, cMessage, cColor, bFocus, bState, cStyle, aBitmaps )
   LOCAL oControl := CheckBox( Row(), Col(), cCaption )
   oControl:select( xValue )
   Given( oControl, cMessage, cColor, bFocus, bState, cStyle )
   IF aBitmaps != NIL
      oControl:bitmaps := aBitmaps
   ENDIF
RETURN oControl

// _PushButt_( [cCaption], [cMessage], [cColor], [bFocus], [bState], [cStyle], [nSizeX], [nSizeY], [nCapXOff],
// [nCapYOff], [cBitmap], [nBmpXOff], [nBmpYOff] ) (@ ... GET ... PUSHBUTTON): a push button at the cursor; the sizes,
// the offsets and the bitmap are kept (a graphic mode's).
FUNCTION _PushButt_( cCaption, cMessage, cColor, bFocus, bState, cStyle, nSizeX, nSizeY, nCapXOff, nCapYOff, ;
                     cBitmap, nBmpXOff, nBmpYOff )
   LOCAL oControl := PushButton( Row(), Col(), cCaption )
   Given( oControl, cMessage, cColor, bFocus, bState, cStyle )
   oControl:sizeX := IIf( ValType( nSizeX ) == "N", nSizeX, oControl:sizeX )
   oControl:sizeY := IIf( ValType( nSizeY ) == "N", nSizeY, oControl:sizeY )
   oControl:capXOff := IIf( ValType( nCapXOff ) == "N", nCapXOff, oControl:capXOff )
   oControl:capYOff := IIf( ValType( nCapYOff ) == "N", nCapYOff, oControl:capYOff )
   oControl:bitmap := IIf( ValType( cBitmap ) $ "CM", cBitmap, oControl:bitmap )
   oControl:bmpXOff := IIf( ValType( nBmpXOff ) == "N", nBmpXOff, oControl:bmpXOff )
   oControl:bmpYOff := IIf( ValType( nBmpYOff ) == "N", nBmpYOff, oControl:bmpYOff )
RETURN oControl

// _ListBox_( nTop, nLeft, nBottom, nRight, xValue, aItems, [cCaption], [cMessage], [cColor], [bFocus], [bState],
// [lDropDown], [lScrollBar], [cBitmap] ) (@ ... GET ... LISTBOX): a list box of aItems (each a text, or an array of a
// text and a datum), its caption ending two columns left of it, with a vertical scroll bar on its right side when
// lScrollBar; xValue selected.
FUNCTION _ListBox_( nTop, nLeft, nBottom, nRight, xValue, aItems, cCaption, cMessage, cColor, bFocus, bState, ;
                    lDropDown, lScrollBar, cBitmap )
   LOCAL oControl := ListBox( nTop, nLeft, nBottom, nRight, lDropDown ), xItem
   IF lScrollBar == .T.
      oControl:vScroll := ScrollBar( nTop + IIf( lDropDown == .T., 2, 1 ), nBottom - 1, nRight )
   ENDIF
   FOR EACH xItem IN IIf( ValType( aItems ) == "A", aItems, {} )
      IF ValType( xItem ) == "A"
         oControl:addItem( xItem[ 1 ], IIf( Len( xItem ) >= 2, xItem[ 2 ], NIL ) )
      ELSE
         oControl:addItem( xItem )
      ENDIF
   NEXT
   IF ValType( cCaption ) $ "CM"
      oControl:caption := cCaption
      oControl:capCol := nLeft - __CapLength( cCaption )
   ENDIF
   oControl:select( xValue )
   Given( oControl, cMessage, cColor, bFocus, bState )
   IF ValType( cBitmap ) $ "CM"
      oControl:bitmap := cBitmap
   ENDIF
RETURN oControl

// _RadioGrp_( nTop, nLeft, nBottom, nRight, xValue, aButtons, [cCaption], [cMessage], [cColor], [bFocus], [cStyle] )
// (@ ... GET ... RADIOGROUP): a radio group of the buttons, xValue selected; the style is not used, as Clipper's.
FUNCTION _RadioGrp_( nTop, nLeft, nBottom, nRight, xValue, aButtons, cCaption, cMessage, cColor, bFocus )
   LOCAL oControl := RadioGroup( nTop, nLeft, nBottom, nRight )
   IF ValType( aButtons ) == "A"
      AEval( aButtons, {| o | oControl:addItem( o ) } )
   ENDIF
   IF ValType( cCaption ) $ "CM"
      oControl:caption := cCaption
   ENDIF
   oControl:select( xValue )
   Given( oControl, cMessage, cColor, bFocus )
RETURN oControl

// The clauses of a control's GET that were given, once the control selected the variable's value (as Clipper's: they
// do not show until the control does): its message, colors, focus and state blocks, style.
STATIC PROCEDURE Given( oControl, cMessage, cColor, bFocus, bState, cStyle )
   IF cMessage != NIL
      oControl:message := cMessage
   ENDIF
   IF cColor != NIL
      oControl:colorSpec := cColor
   ENDIF
   IF bFocus != NIL
      oControl:fBlock := bFocus
   ENDIF
   IF bState != NIL
      oControl:sBlock := bState
   ENDIF
   IF cStyle != NIL
      oControl:style := cStyle
   ENDIF
RETURN

// The scoreboard's insert mode ("Ins", or blanks), with SET SCOREBOARD ON; the cursor stays.
STATIC PROCEDURE ShowScoreboard()
   __Scoreboard( IIf( Set( _SET_INSERT ), __LanguageCurrent()[ LANG_INSERT ], Space( 3 ) ) )
RETURN

// A message of the scoreboard, with SET SCOREBOARD ON, shown until the next key (ClearMessage()); the cursor stays.
STATIC PROCEDURE ShowMessage( cMessage )
   ClearMessage()
   IF __Scoreboard( cMessage, MESSAGE_COL )
      s_nMessage := __ScreenCells( cMessage )
   ENDIF
RETURN

STATIC PROCEDURE ClearMessage()
   IF s_nMessage > 0
      __Scoreboard( Space( s_nMessage ), MESSAGE_COL )
      s_nMessage := 0
   ENDIF
RETURN

// __Scoreboard( cText, [nCol], [lMove] ): with SET SCOREBOARD ON, cText shown on the scoreboard's row at column nCol
// (by default the insert mode's place), the cursor kept (after the text with lMove); whether it shows (READ's
// scoreboard, MemoEdit()'s).
FUNCTION __Scoreboard( cText, nCol, lMove )
   LOCAL nRow := Row(), nWas := Col()
   IF !Set( _SET_SCOREBOARD )
      RETURN .F.
   ENDIF
   DispOutAt( SCORE_ROW, IIf( ValType( nCol ) == "N", nCol, SCORE_COL ), cText )
   IF lMove != .T.
      SetPos( nRow, nWas )
   ENDIF
RETURN .T.

// ReadStats( nItem, [xNew] ) (the reference's): the state of the READ that runs, by the reference's numbers: 1
// whether a GET was changed, 2 SET FORMAT's block, 3 whether CLEAR GETS ended it, 4 and 5 whether the moves came past
// the first GET and the last one, 6 the last move's direction (an exit state), 7 the last GET read, 8 the active Get,
// 9 ReadVar(), 10 and 11 the function and line READ was called from, 12 the GET an accelerator or a click sends it to
// (0: none) and 13 where the click was on it, 14 the position of the GET read now, 15 the screen under the message
// row. xNew, of the item's type, sets 1 to 5, 10 and 11 (the reference's sets any item to any value; the READ's own
// positions and moves are not set from outside here, so that it cannot be sent to a GET that is not there). NIL outside
// a READ, and for 16 and 17 (the reference's menu id and saved cursor, which xbase's READ keeps no copy of).
FUNCTION ReadStats( nItem, xNew )
   LOCAL xWas
   IF s_oActive == NIL .OR. ValType( nItem ) != "N"
      RETURN NIL
   ENDIF
   SWITCH nItem
   CASE 1 ; xWas := s_lUpdated ; EXIT
   CASE 2 ; xWas := s_bFormat ; EXIT
   CASE 3 ; xWas := s_lKill ; EXIT
   CASE 4 ; xWas := s_lPastTop ; EXIT
   CASE 5 ; xWas := s_lPastBottom ; EXIT
   CASE 6 ; xWas := s_nDirection ; EXIT
   CASE 7 ; xWas := s_nLast ; EXIT
   CASE 8 ; xWas := s_oActive ; EXIT
   CASE 9 ; xWas := ReadVar() ; EXIT
   CASE 10 ; xWas := s_cProc ; EXIT
   CASE 11 ; xWas := s_nLine ; EXIT
   CASE 12 ; xWas := IIf( s_aJump == NIL, 0, s_aJump[ JUMP_GET ] ) ; EXIT
   CASE 13 ; xWas := IIf( s_aJump == NIL, 0, s_aJump[ JUMP_HIT ] ) ; EXIT
   CASE 14 ; xWas := s_nPos ; EXIT
   CASE 15 ; xWas := s_cMsgSaved ; EXIT
   ENDSWITCH
   IF PCount() > 1
      DO CASE
      CASE ValType( xNew ) == "L" .AND. nItem == 1
         s_lUpdated := xNew
      CASE ( xNew == NIL .OR. ValType( xNew ) == "B" ) .AND. nItem == 2
         s_bFormat := xNew
      CASE ValType( xNew ) == "L" .AND. nItem == 3
         s_lKill := xNew
      CASE ValType( xNew ) == "L" .AND. nItem == 4
         s_lPastTop := xNew
      CASE ValType( xNew ) == "L" .AND. nItem == 5
         s_lPastBottom := xNew
      CASE ValType( xNew ) $ "CM" .AND. nItem == 10
         s_cProc := xNew
      CASE ValType( xNew ) == "N" .AND. nItem == 11
         s_nLine := xNew
      ENDCASE
   ENDIF
RETURN xWas

// ShowGetMsg( [oGet], [aMsg] ) (the reference's): in a READ, oGet's message (the active GET's without it) centered on
// the message row of aMsg ({ lShown, nRow, nLeft, nRight, cColor }; the READ's without it), when the row is shown, the
// cursor where it is; NIL.
PROCEDURE ShowGetMsg( oGet, aMsg )
   LOCAL nRow := Row(), nCol := Col()
   IF s_oActive == NIL
      RETURN
   ENDIF
   IF ValType( aMsg ) != "A"
      aMsg := s_aMsg
   ENDIF
   IF ValType( oGet ) != "O"
      oGet := s_oActive
   ENDIF
   IF oGet != NIL .AND. ValType( aMsg ) == "A" .AND. Len( aMsg ) >= 5 .AND. aMsg[ 1 ] == .T.
      ShowGetMessage( oGet, aMsg[ 2 ], aMsg[ 3 ], aMsg[ 4 ], aMsg[ 5 ] )
   ENDIF
   SetPos( nRow, nCol )
RETURN

// EraseGetMsg( [oGet], [aMsg] ) (the reference's): the message row of aMsg (the READ's without it) as it was before
// the READ showed messages there, the cursor where it is; NIL. Outside a READ with messages nothing changes.
PROCEDURE EraseGetMsg( oGet, aMsg )
   LOCAL nRow := Row(), nCol := Col()
   IF ValType( aMsg ) != "A"
      aMsg := s_aMsg
   ENDIF
   IF s_cMsgSaved != NIL .AND. ValType( aMsg ) == "A" .AND. Len( aMsg ) >= 4 .AND. aMsg[ 1 ] == .T.
      RestScreen( aMsg[ 2 ], aMsg[ 3 ], aMsg[ 2 ], aMsg[ 4 ], s_cMsgSaved )
   ENDIF
   SetPos( nRow, nCol )
RETURN

// ShowMsg( aMsg, lMode ) (the reference's): .F., as the reference's gives (its menus show their messages themselves).
FUNCTION ShowMsg( aMsg, lMode )
RETURN .F.

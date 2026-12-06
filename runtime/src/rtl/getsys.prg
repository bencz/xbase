// The GET system (docs/terminal.md#get-and-read): READ's full-screen editing of a list of Get objects (ReadModal()),
// the standard reader and its keys, the WHEN and VALID clauses, SET KEY inside a READ, the scoreboard, @ ... GET's
// creation of Get objects, and the functions over them. Clipper's rules, checked against CA-Clipper 5.3.
#include "color.ch"
#include "getexit.ch"
#include "inkey.ch"
#include "language.ch"
#include "set.ch"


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
// SET FORMAT's block, which READ runs first; the length of the scoreboard's message shown (0: none).
STATIC s_bFormat, s_nMessage := 0
// The name of the variable of the MENU TO that runs (NIL: none, or a READ runs inside it), ReadVar()'s then.
STATIC s_cMenuVar

// GetList: the list @ ... GET adds to and READ reads, the program's PUBLIC one where no variable of that name is
// declared or created, as Clipper predefines it.
INIT PROCEDURE __GetListPublic()
   PUBLIC GetList := {}
RETURN

// ReadModal( aGetList, [nPos] ): READ of the Get objects of aGetList, the one at nPos first (by default the first);
// whether a GET was changed. The cursor ends at the start of the screen's last row but one.
FUNCTION ReadModal( aGetList, nPos )
   LOCAL aOuter, oGet, lUpdated

   IF s_bFormat != NIL
      Eval( s_bFormat )
   ENDIF
   IF ValType( aGetList ) != "A" .OR. Empty( aGetList )
      SetPos( MaxRow() - 1, 0 )
      RETURN .F.
   ENDIF
   aOuter := { s_oActive, s_lKill, s_lUpdated, s_cProc, s_nLine, s_nDirection, s_nLast, s_lPastTop, s_lPastBottom, ;
               s_cMenuVar }
   s_cMenuVar := NIL
   s_lKill := .F.
   s_lUpdated := .F.
   s_cProc := ProcName( 1 )
   s_nLine := ProcLine( 1 )
   s_nDirection := GE_DOWN
   ShowScoreboard()
   nPos := IIf( ValType( nPos ) == "N" .AND. nPos >= 1 .AND. nPos <= Len( aGetList ), Int( nPos ), 1 )
   s_nLast := nPos
   s_lPastTop := s_lPastBottom := .F.
   DO WHILE nPos != 0
      oGet := aGetList[ nPos ]
      s_oActive := oGet
      IF ValType( oGet:reader ) == "B"
         Eval( oGet:reader, oGet )
      ELSE
         GetReader( oGet )
      ENDIF
      nPos := Settle( aGetList, nPos )
   ENDDO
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
   SetPos( MaxRow() - 1, 0 )
RETURN lUpdated

// The GET to read after aGetList[ nPos ] was left (0: the READ ends): the one before or after, the first or the last as
// its exit state says; one whose WHEN failed is passed over in the last direction. Past the first or the last GET the
// cursor goes back to the last GET read, unless ReadExit() (Up, Down) or Enter after the last ends the READ, as does
// coming past both ends with no GET read between (every WHEN failed).
STATIC FUNCTION Settle( aGetList, nPos )
   LOCAL nExit := aGetList[ nPos ]:exitState

   IF s_lKill .OR. nExit == GE_WRITE .OR. nExit == GE_ESCAPE
      RETURN 0
   ENDIF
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

// GetReader( oGet ): the standard READ of a GET: unless its WHEN fails, its keys applied until it is left, and left
// only when it passes its VALID. A GET with no editable position is left at once, unless its VALID failed: then its
// keys are read (Esc leaves it).
FUNCTION GetReader( oGet )
   LOCAL lFirst := .T.
   IF GetPreValidate( oGet )
      oGet:setFocus()
      DO WHILE oGet:exitState == GE_NOEXIT
         IF lFirst .AND. oGet:typeOut
            oGet:exitState := GE_ENTER // no editable position
         ENDIF
         lFirst := .F.
         DO WHILE oGet:exitState == GE_NOEXIT
            GetApplyKey( oGet, Inkey( 0 ) )
         ENDDO
         IF ! GetPostValidate( oGet )
            oGet:exitState := GE_NOEXIT
         ENDIF
      ENDDO
      oGet:killFocus()
   ENDIF
RETURN NIL

// GetApplyKey( oGet, nKey ): a key in a GET: a SET KEY's block runs (GetDoSetKey()); the moves and the editing keys
// of READ; a character typed (inserted or over the one there as ReadInsert() says; past the last position the GET is
// left, but with SET CONFIRM ON).
FUNCTION GetApplyKey( oGet, nKey )
   LOCAL bKey, cChar

   ClearMessage()
   IF ( bKey := SetKey( nKey ) ) != NIL
      GetDoSetKey( bKey, oGet )
      RETURN NIL
   ENDIF
   DO CASE
   CASE nKey == K_UP .OR. nKey == K_SH_TAB
      oGet:exitState := GE_UP
   CASE nKey == K_DOWN .OR. nKey == K_TAB
      oGet:exitState := GE_DOWN
   CASE nKey == K_ENTER
      oGet:exitState := GE_ENTER
   CASE nKey == K_ESC
      IF Set( _SET_ESCAPE )
         oGet:undo()
         oGet:exitState := GE_ESCAPE
      ENDIF
   CASE nKey == K_PGUP .OR. nKey == K_PGDN .OR. nKey == K_CTRL_W
      oGet:exitState := GE_WRITE
   CASE nKey == K_CTRL_HOME
      oGet:exitState := GE_TOP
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

// GetPreValidate( oGet ): whether the GET may be edited: its WHEN (the Get given) does not return .F., and CLEAR GETS
// did not end the READ (exit state GE_ESCAPE; GE_WHEN when the WHEN failed).
FUNCTION GetPreValidate( oGet )
   LOCAL lWhen := .T.

   oGet:exitState := GE_NOEXIT
   IF oGet:preBlock != NIL
      lWhen := Passed( Eval( oGet:preBlock, oGet ) )
      oGet:display()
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
// further). __GetArray( bBase, cName, aSubscripts, ... ): the same for an element of the array bBase gives, at the
// subscripts as they were then.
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

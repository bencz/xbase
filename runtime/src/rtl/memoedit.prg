// MemoEdit() (docs/terminal.md#memoedit): a text edited, or browsed, in a window of the screen, as Clipper's, checked
// against CA-Clipper 5.3. The text is a list of lines, each one ended by a hard return (CR LF) or a soft one (the
// byte 141 and LF), which word wrap puts where a line passes the line length.
#include "inkey.ch"
#include "language.ch"
#include "memoedit.ch"
#include "set.ch"
#include "terminal.ch"

// A line: its text (its characters; tabs shown as blanks to the next stop) and whether a soft return ends it.
#define LINE_TEXT 1
#define LINE_SOFT 2
// The editor's state.
#define ED_LINES 1    // the lines
#define ED_ROW 2      // the cursor's line
#define ED_COL 3      // the cursor's column in its line, from 0 (past the line's end too)
#define ED_TOP 4      // the line shown on the window's first row
#define ED_LEFT 5     // the column shown on the window's first column
#define ED_WINDOW 6   // { top, left, bottom, right }
#define ED_LENGTH 7   // the line length
#define ED_TAB 8      // the tab size
#define ED_EDIT 9     // whether the text may change
#define ED_WRAP 10    // word wrap
#define ED_SCROLL 11  // scroll mode: Up and Down move the text, the cursor's row kept
#define ED_CHANGED 12 // whether the text changed
#define ED_UDF 13     // the user function's block (NIL: none)
#define ED_SIZE 13
// The actions of the keys whose codes Clipper gives to two keys (End and Ctrl+F are 6): told apart by where the key
// came from (__KeyKind()); numbers no key has.
#define DO_SAVE 5001       // Ctrl+W
#define DO_WINDOW_END 5002 // Ctrl+End
#define DO_HOME 5003       // Home
#define DO_WORD_LEFT 5004  // Ctrl+Left, Ctrl+A
#define DO_END 5005        // End
#define DO_WORD_RIGHT 5006 // Ctrl+Right, Ctrl+F
#define DO_REFORM 5007     // Ctrl+B
// The soft return.
#define SOFT_CR Chr( 141 ) + Chr( 10 )
#define HARD_CR Chr( 13 ) + Chr( 10 )

// MemoEdit( [cString], [nTop], [nLeft], [nBottom], [nRight], [lEditMode], [cUserFunction], [nLineLength],
// [nTabSize], [nTextBufferRow], [nTextBufferColumn], [nWindowRow], [nWindowColumn] ): the text, edited in the window
// (by default the whole screen) until Ctrl+W, which gives it back (its lines wrapped: soft returns where they were
// cut), or Esc, which gives cString back (after a question on the scoreboard when the text changed). With lEditMode
// .F. the text is only browsed (Up and Down move it) and cString comes back. The user function (a function's name)
// is called as Clipper's: ME_INIT until it gives 0, ME_UNKEY or ME_UNKEYX for a key MemoEdit() leaves to it, ME_IDLE
// when no key waits; a cUserFunction .F. shows the text and gives it back at once. A wait state: SET KEY blocks run.
FUNCTION MemoEdit( cString, nTop, nLeft, nBottom, nRight, lEditMode, xUser, nLineLength, nTabSize, nTextRow, nTextCol, ;
                   nWindowRow, nWindowCol )
   LOCAL e := Array( ED_SIZE ), nKey, nAction, nRequest, cResult, cText

   cString := IIf( ValType( cString ) $ "CM", cString, "" )
   nTop := IIf( ValType( nTop ) == "N", nTop, 0 )
   nLeft := IIf( ValType( nLeft ) == "N", nLeft, 0 )
   nBottom := IIf( ValType( nBottom ) == "N", nBottom, MaxRow() )
   nRight := IIf( ValType( nRight ) == "N", nRight, MaxCol() )
   e[ ED_WINDOW ] := { nTop, nLeft, nBottom, nRight }
   e[ ED_EDIT ] := IIf( ValType( lEditMode ) == "L", lEditMode, .T. )
   e[ ED_LENGTH ] := Max( 0, IIf( ValType( nLineLength ) == "N", Int( nLineLength ), nRight - nLeft ) ) // 0: no cut
   e[ ED_TAB ] := Max( 1, IIf( ValType( nTabSize ) == "N", Int( nTabSize ), 4 ) )
   e[ ED_WRAP ] := .T.
   e[ ED_SCROLL ] := !e[ ED_EDIT ]
   e[ ED_CHANGED ] := .F.
   IF ValType( xUser ) $ "CM" .AND. !Empty( xUser )
      e[ ED_UDF ] := &( "{| n, r, c | " + AllTrim( xUser ) + "( n, r, c ) }" )
   ENDIF
   e[ ED_LINES ] := Loaded( cString, e[ ED_LENGTH ], e[ ED_TAB ], .T. )
   e[ ED_ROW ] := Max( 1, Min( IIf( ValType( nTextRow ) == "N", Int( nTextRow ), 1 ), Len( e[ ED_LINES ] ) ) )
   e[ ED_COL ] := Max( 0, IIf( ValType( nTextCol ) == "N", Int( nTextCol ), 0 ) )
   e[ ED_TOP ] := Max( 1, e[ ED_ROW ] - Max( 0, IIf( ValType( nWindowRow ) == "N", Int( nWindowRow ), 0 ) ) )
   e[ ED_LEFT ] := Max( 0, e[ ED_COL ] - Max( 0, IIf( ValType( nWindowCol ) == "N", Int( nWindowCol ), e[ ED_COL ] ) ) )

   IF ValType( xUser ) == "L" .AND. !xUser // shown only: the cursor after the window's last row
      Show( e )
      SetPos( nBottom, nRight + 1 )
      RETURN cString
   ENDIF
   IF e[ ED_UDF ] != NIL
      DO WHILE ( nRequest := UserCall( e, ME_INIT ) ) != ME_DEFAULT
         Requested( e, nRequest, 0, "", cString )
      ENDDO
      IF !e[ ED_WRAP ] // word wrap turned off: the paragraphs not cut
         e[ ED_LINES ] := Loaded( Joined( e ), e[ ED_LENGTH ], e[ ED_TAB ], .F. )
         e[ ED_ROW ] := Min( e[ ED_ROW ], Len( e[ ED_LINES ] ) )
      ENDIF
   ENDIF
   Scoreboard()
   DO WHILE cResult == NIL
      Visible( e )
      Show( e )
      IF e[ ED_UDF ] != NIL .AND. NextKey() == 0
         UserCall( e, ME_IDLE )
         Show( e )
      ENDIF
      nKey := __WaitStateKey( 1 )
      nAction := Action( nKey, __KeyKind() )
      cText := __KeyText( nKey ) // once: it takes the bytes of a UTF-8 character that follow from the queue
      IF e[ ED_UDF ] != NIL .AND. Configurable( nAction, cText )
         nRequest := UserCall( e, IIf( e[ ED_CHANGED ], ME_UNKEYX, ME_UNKEY ) )
         IF nRequest != ME_DEFAULT
            cResult := Requested( e, nRequest, nKey, cText, cString )
            LOOP
         ENDIF
      ENDIF
      cResult := Applied( e, nAction, cText, cString )
   ENDDO
RETURN cResult

// The lines of a text: its paragraphs (between hard returns; its soft returns dropped), with lWrap cut into lines of
// nLength columns at most, as MemoLine() cuts them with word wrap.
STATIC FUNCTION Loaded( cText, nLength, nTab, lWrap )
   LOCAL aLines := {}, aParts := __Split( SoftDropped( cText ), HARD_CR ), aCut, i, k
   FOR i := 1 TO Len( aParts )
      aCut := IIf( lWrap, Wrapped( aParts[ i ], nLength, nTab ), { aParts[ i ] } )
      FOR k := 1 TO Len( aCut )
         AAdd( aLines, { aCut[ k ], k < Len( aCut ) } )
      NEXT
   NEXT
RETURN aLines

// A text without its soft returns: Chr( 141 ) and LF where the 141 is a character of its own, not the last byte of a
// UTF-8 character (Í, č end with that byte).
STATIC FUNCTION SoftDropped( cText )
   LOCAL cOut := "", nAt, nLead
   IF !( SOFT_CR $ cText )
      RETURN cText
   ENDIF
   DO WHILE ( nAt := At( SOFT_CR, cText ) ) > 0
      nLead := nAt - 1 // a UTF-8 character's lead byte before it whose bytes reach the 141
      DO WHILE nLead > 0 .AND. nAt - nLead <= 3 .AND. Asc( SubStr( cText, nLead, 1 ) ) >= 0x80 .AND. ;
               Asc( SubStr( cText, nLead, 1 ) ) < 0xC0
         nLead--
      ENDDO
      IF Set( _SET_CODEPAGE ) == "UTF8" .AND. nLead > 0 .AND. ;
         nAt - nLead < LeadBytes( Asc( SubStr( cText, nLead, 1 ) ) )
         cOut += Left( cText, nAt + 1 ) // part of a character: kept
      ELSE
         cOut += Left( cText, nAt - 1 )
      ENDIF
      cText := SubStr( cText, nAt + 2 )
   ENDDO
RETURN cOut + cText

// The bytes of the UTF-8 character a lead byte starts (1 for a byte that starts none).
STATIC FUNCTION LeadBytes( nByte )
RETURN IIf( nByte >= 0xF0 .AND. nByte <= 0xF4, 4, IIf( nByte >= 0xE0, IIf( nByte < 0xF0, 3, 1 ), ;
            IIf( nByte >= 0xC2, 2, 1 ) ) )

// A line's tabs as blanks up to the next stop.
STATIC FUNCTION Expanded( cLine, nTab )
   LOCAL cOut := "", nAt
   DO WHILE ( nAt := At( Chr( 9 ), cLine ) ) > 0
      cOut += Left( cLine, nAt - 1 )
      cOut += Space( nTab - CharLen( cOut ) % nTab )
      cLine := SubStr( cLine, nAt + 1 )
   ENDDO
RETURN cOut + cLine

// A paragraph cut into lines of nLength columns at most (Clipper's word wrap, a tab taking the columns to the next
// stop, a wide character two): a line ends after its last blank before the character that would pass the length (a
// blank that passes it ends the line itself), or before that character when the line has no blank; at least one line.
// Each line is looked for in the next nLength + 1 characters only, so the paragraph is gone through once.
STATIC FUNCTION Wrapped( cText, nLength, nTab )
   LOCAL aLines := {}, nFrom := 1, nMost := ( nLength + 1 ) * 4, cPart, nBlank, nCut, nCol, nChars, c, i
   DO WHILE nLength > 0
      cPart := CharLeft( SubStr( cText, nFrom, nMost ), nLength + 1 ) // the next characters (UTF-8: 4 bytes at most)
      IF Width( cPart, nTab ) <= nLength .AND. nFrom + Len( cPart ) > Len( cText )
         EXIT
      ENDIF
      nBlank := nCut := nCol := 0
      nChars := CharLen( cPart )
      FOR i := 1 TO nChars
         c := CharSubStr( cPart, i, 1 )
         nCol += Advance( c, nCol, nTab )
         IF nCol > nLength
            nCut := IIf( Blank( c ), i, IIf( nBlank > 0, nBlank, i - 1 ) )
            EXIT
         ENDIF
         IF nCol > 1 .AND. Blank( c )
            nBlank := i
         ENDIF
      NEXT
      IF nCut == 0 // the characters fit: the rest of the paragraph is one line
         EXIT
      ENDIF
      cPart := CharLeft( cPart, Max( 1, nCut ) )
      AAdd( aLines, cPart )
      nFrom += Len( cPart )
   ENDDO
   AAdd( aLines, SubStr( cText, nFrom ) )
RETURN aLines

// The columns character c takes at column nCol: a tab to the next stop, a wide character two (__ScreenCells()).
STATIC FUNCTION Advance( c, nCol, nTab )
RETURN IIf( c == Chr( 9 ), nTab - nCol % nTab, IIf( Asc( c ) < 128, 1, __ScreenCells( c ) ) )

STATIC FUNCTION Blank( c )
RETURN c == " " .OR. c == Chr( 9 )

// The columns a line takes.
STATIC FUNCTION Width( cLine, nTab )
   LOCAL nCol := 0, nChars, i
   IF !( Chr( 9 ) $ cLine ) .AND. CharLen( cLine ) == Len( cLine ) // bytes that are characters of one column each
      RETURN Len( cLine )
   ENDIF
   nChars := CharLen( cLine )
   FOR i := 1 TO nChars
      nCol += Advance( CharSubStr( cLine, i, 1 ), nCol, nTab )
   NEXT
RETURN nCol

// The position (from 1) of the line's character column nCol stands on (in a tab or a wide character, its); past the
// line's end, the position after its last character.
STATIC FUNCTION PosOf( cLine, nCol, nTab )
   LOCAL nAt := 0, nChars := CharLen( cLine ), i
   IF !( Chr( 9 ) $ cLine ) .AND. nChars == Len( cLine )
      RETURN Min( nCol, nChars ) + 1
   ENDIF
   FOR i := 1 TO nChars
      nAt += Advance( CharSubStr( cLine, i, 1 ), nAt, nTab )
      IF nAt > nCol
         RETURN i
      ENDIF
   NEXT
RETURN nChars + 1

// The column the line's character nPos starts at (past the last one, the line's width).
STATIC FUNCTION ColOf( cLine, nPos, nTab )
RETURN Width( CharLeft( cLine, nPos - 1 ), nTab )

// The text the lines hold: each one ended by its return, the last one by none.
STATIC FUNCTION Joined( e )
   LOCAL cText := "", aLines := e[ ED_LINES ], i
   FOR i := 1 TO Len( aLines )
      cText += aLines[ i ][ LINE_TEXT ]
      IF i < Len( aLines )
         cText += IIf( aLines[ i ][ LINE_SOFT ], SOFT_CR, HARD_CR )
      ENDIF
   NEXT
RETURN cText

// The user function called in mode nMode with the cursor's line and column; its number (ME_DEFAULT for another value).
STATIC FUNCTION UserCall( e, nMode )
   LOCAL xResult := Eval( e[ ED_UDF ], nMode, e[ ED_ROW ], e[ ED_COL ] )
RETURN IIf( ValType( xResult ) == "N", Int( xResult ), ME_DEFAULT )

// The keys the user function is asked about: those MemoEdit() does not move or type with.
STATIC FUNCTION Configurable( nAction, cText )
RETURN AScan( { K_CTRL_Y, K_CTRL_T, DO_REFORM, K_INS, DO_SAVE, K_ESC }, nAction ) > 0 .OR. ;
       ( !Moving( nAction ) .AND. cText == "" .AND. AScan( { K_ENTER, K_TAB, K_BS, K_DEL }, nAction ) == 0 )

STATIC FUNCTION Moving( nAction )
RETURN AScan( { K_UP, K_DOWN, K_LEFT, K_RIGHT, DO_WORD_LEFT, DO_WORD_RIGHT, DO_HOME, DO_END, K_CTRL_HOME, ;
                DO_WINDOW_END, K_PGUP, K_PGDN, K_CTRL_PGUP, K_CTRL_PGDN }, nAction ) > 0

// The action of key nKey that came as __KeyKind() tells (inkey.ch's codes, or a DO_* one for a code two keys share;
// Ctrl+V, Ctrl+E, Ctrl+X, Ctrl+S and Ctrl+D have the codes of Ins and the arrows).
STATIC FUNCTION Action( nKey, nKind )
   DO CASE
   CASE nKey == K_CTRL_W   // and Ctrl+End
      RETURN IIf( nKind == TERM_KEY_TYPED, DO_SAVE, DO_WINDOW_END )
   CASE nKey == K_HOME     // and Ctrl+A
      RETURN IIf( nKind == TERM_KEY_TYPED, DO_WORD_LEFT, DO_HOME )
   CASE nKey == K_END      // and Ctrl+F
      RETURN IIf( nKind == TERM_KEY_TYPED, DO_WORD_RIGHT, DO_END )
   CASE nKey == K_CTRL_B   // and Ctrl+Right
      RETURN IIf( nKind == TERM_KEY_TYPED, DO_REFORM, DO_WORD_RIGHT )
   CASE nKey == K_CTRL_LEFT
      RETURN DO_WORD_LEFT
   ENDCASE
RETURN nKey

// What the user function asked: a key's action (1 to 31), the key passed over, taken as text, a mode toggled, a move.
// The text given back when it ends the editing.
STATIC FUNCTION Requested( e, nRequest, nKey, cText, cString )
   DO CASE
   CASE nRequest >= 1 .AND. nRequest <= 31 // a control key's action
      RETURN Applied( e, Action( nRequest, TERM_KEY_TYPED ), "", cString )
   CASE nRequest == ME_DATA .AND. e[ ED_EDIT ] .AND. nKey >= 1 .AND. nKey <= 255 // the key's character as text
      Typed( e, IIf( cText == "", Chr( nKey ), cText ) )
   CASE nRequest == ME_TOGGLEWRAP
      e[ ED_WRAP ] := !e[ ED_WRAP ]
   CASE nRequest == ME_TOGGLESCROLL
      e[ ED_SCROLL ] := !e[ ED_SCROLL ]
   CASE nRequest == ME_WORDRIGHT
      Applied( e, DO_WORD_RIGHT, "", cString )
   CASE nRequest == ME_BOTTOMRIGHT
      Applied( e, DO_WINDOW_END, "", cString )
   ENDCASE
RETURN NIL

// Action nAction of a key that types cText: the text given back when it ends the editing (cString with Esc, else the
// lines' text), else NIL.
STATIC FUNCTION Applied( e, nAction, cText, cString )
   LOCAL aLines := e[ ED_LINES ], nRows := e[ ED_WINDOW ][ 3 ] - e[ ED_WINDOW ][ 1 ] + 1
   LOCAL cLine := aLines[ e[ ED_ROW ] ][ LINE_TEXT ], nAt
   DO CASE
   CASE nAction == DO_SAVE
      RETURN IIf( e[ ED_EDIT ], Joined( e ), cString )
   CASE nAction == K_ESC
      RETURN IIf( Abandoned( e ), cString, NIL )
   CASE nAction == K_UP
      IF e[ ED_SCROLL ]
         e[ ED_TOP ] := Max( 1, e[ ED_TOP ] - 1 )
      ENDIF
      e[ ED_ROW ] := Max( 1, e[ ED_ROW ] - 1 )
   CASE nAction == K_DOWN
      IF e[ ED_SCROLL ]
         e[ ED_TOP ] := Min( Max( 1, Len( aLines ) - nRows + 1 ), e[ ED_TOP ] + 1 )
      ENDIF
      e[ ED_ROW ] := Min( Len( aLines ), e[ ED_ROW ] + 1 )
   CASE nAction == K_LEFT
      e[ ED_COL ] := Max( 0, e[ ED_COL ] - 1 )
   CASE nAction == K_RIGHT // up to the line length, never back
      e[ ED_COL ] := Max( e[ ED_COL ], Min( Farthest( e ), e[ ED_COL ] + 1 ) )
   CASE nAction == DO_WORD_LEFT
      WordLeft( e )
   CASE nAction == DO_WORD_RIGHT
      WordRight( e )
   CASE nAction == DO_HOME
      e[ ED_COL ] := 0
   CASE nAction == DO_END
      e[ ED_COL ] := Min( Width( cLine, e[ ED_TAB ] ), Farthest( e ) )
   CASE nAction == K_CTRL_HOME
      e[ ED_ROW ] := e[ ED_TOP ]
      e[ ED_COL ] := 0
   CASE nAction == DO_WINDOW_END
      e[ ED_ROW ] := Min( Len( aLines ), e[ ED_TOP ] + nRows - 1 )
      e[ ED_COL ] := Width( aLines[ e[ ED_ROW ] ][ LINE_TEXT ], e[ ED_TAB ] )
   CASE nAction == K_PGUP .OR. nAction == K_PGDN
      Paged( e, IIf( nAction == K_PGUP, -1, 1 ) * Max( 1, nRows - 1 ) )
   CASE nAction == K_CTRL_PGUP
      e[ ED_ROW ] := e[ ED_TOP ] := 1
      e[ ED_COL ] := 0
   CASE nAction == K_CTRL_PGDN
      e[ ED_ROW ] := Len( aLines )
      e[ ED_COL ] := Width( ATail( aLines )[ LINE_TEXT ], e[ ED_TAB ] )
      e[ ED_TOP ] := Max( 1, Len( aLines ) - nRows + 1 )
   CASE nAction == K_INS
      Set( _SET_INSERT, !Set( _SET_INSERT ) )
      Scoreboard()
   CASE !e[ ED_EDIT ]
      // browsing: nothing changes the text
   CASE nAction == K_ENTER
      Entered( e )
   CASE nAction == K_BS
      IF e[ ED_COL ] > 0
         nAt := PosOf( cLine, e[ ED_COL ] - 1, e[ ED_TAB ] )
         IF nAt <= CharLen( cLine )
            e[ ED_COL ] := ColOf( cLine, nAt, e[ ED_TAB ] )
            Changed( e, CharLeft( cLine, nAt - 1 ) + CharSubStr( cLine, nAt + 1 ) )
         ELSE
            e[ ED_COL ]--
         ENDIF
      ENDIF
   CASE nAction == K_DEL
      nAt := PosOf( cLine, e[ ED_COL ], e[ ED_TAB ] )
      IF nAt <= CharLen( cLine )
         e[ ED_COL ] := ColOf( cLine, nAt, e[ ED_TAB ] )
         Changed( e, CharLeft( cLine, nAt - 1 ) + CharSubStr( cLine, nAt + 1 ) )
      ELSEIF e[ ED_ROW ] < Len( aLines )
         Changed( e, Reaching( cLine, e[ ED_COL ], e[ ED_TAB ] ) + aLines[ e[ ED_ROW ] + 1 ][ LINE_TEXT ] )
         aLines[ e[ ED_ROW ] ][ LINE_SOFT ] := aLines[ e[ ED_ROW ] + 1 ][ LINE_SOFT ]
         ADel( aLines, e[ ED_ROW ] + 1 )
         ASize( aLines, Len( aLines ) - 1 )
         Reformed( e )
      ENDIF
   CASE nAction == K_CTRL_Y // the line and its return (the last line has none: it is emptied)
      IF e[ ED_ROW ] < Len( aLines )
         ADel( aLines, e[ ED_ROW ] )
         ASize( aLines, Len( aLines ) - 1 )
      ELSE
         ATail( aLines )[ LINE_TEXT ] := ""
      ENDIF
      e[ ED_CHANGED ] := .T.
   CASE nAction == K_CTRL_T
      WordDeleted( e )
   CASE nAction == DO_REFORM
      Reformed( e )
   CASE nAction == K_TAB
      IF Set( _SET_INSERT )
         Typed( e, Space( e[ ED_TAB ] - e[ ED_COL ] % e[ ED_TAB ] ) )
      ELSE
         nAt := e[ ED_COL ] + e[ ED_TAB ] - e[ ED_COL ] % e[ ED_TAB ]
         e[ ED_COL ] := Max( e[ ED_COL ], Min( Farthest( e ), nAt ) )
      ENDIF
   CASE !( cText == "" )
      Typed( e, cText )
   ENDCASE
RETURN NIL

// Esc: whether the editing ends; when the text changed, the scoreboard (with SET SCOREBOARD ON) asks first, and only
// the language's yes ends it (the cursor then after the insert mode's mark there, as Clipper's leaves it).
STATIC FUNCTION Abandoned( e )
   LOCAL aTexts := __LanguageCurrent(), lYes
   IF !e[ ED_CHANGED ] .OR. !__Scoreboard( aTexts[ LANG_MEMO_ABORT ], NIL, .T. ) // the cursor after the question
      RETURN .T.
   ENDIF
   lYes := Upper( __KeyText( Inkey( 0 ) ) ) == Upper( aTexts[ LANG_YES ] )
   __Scoreboard( Space( __ScreenCells( aTexts[ LANG_MEMO_ABORT ] ) ) )
   __Scoreboard( IIf( Set( _SET_INSERT ), aTexts[ LANG_MEMO_INSERT ], "" ), NIL, lYes )
RETURN lYes

// The scoreboard's insert mode: the language's mark, or blanks.
STATIC PROCEDURE Scoreboard()
   LOCAL cMark := __LanguageCurrent()[ LANG_MEMO_INSERT ]
   __Scoreboard( IIf( Set( _SET_INSERT ), cMark, Space( __ScreenCells( cMark ) ) ) )
RETURN

// cText typed at the cursor, inserted or over what is there (blanks up to the cursor when it is past the line's end);
// the line wrapped when it passes the line length.
STATIC PROCEDURE Typed( e, cText )
   LOCAL cLine := Reaching( e[ ED_LINES ][ e[ ED_ROW ] ][ LINE_TEXT ], e[ ED_COL ], e[ ED_TAB ] )
   LOCAL nAt := PosOf( cLine, e[ ED_COL ], e[ ED_TAB ] )
   IF Set( _SET_INSERT )
      cLine := CharLeft( cLine, nAt - 1 ) + cText + CharSubStr( cLine, nAt )
   ELSE
      cLine := CharLeft( cLine, nAt - 1 ) + cText + CharSubStr( cLine, nAt + CharLen( cText ) )
   ENDIF
   Changed( e, cLine )
   e[ ED_COL ] := ColOf( cLine, nAt + CharLen( cText ), e[ ED_TAB ] )
   IF e[ ED_WRAP ]
      Overflowed( e, e[ ED_ROW ] )
   ENDIF
RETURN

// Line nAt cut where it passes the line length (word wrap): its rest goes to the start of the next line when a soft
// return ends it (which is cut in turn), else to a new line; the cursor follows its character.
STATIC PROCEDURE Overflowed( e, nAt )
   LOCAL aLines := e[ ED_LINES ], aCut, cRest, nPos
   DO WHILE e[ ED_LENGTH ] > 0 .AND. nAt <= Len( aLines ) .AND. ;
            Width( aLines[ nAt ][ LINE_TEXT ], e[ ED_TAB ] ) > e[ ED_LENGTH ]
      aCut := Wrapped( aLines[ nAt ][ LINE_TEXT ], e[ ED_LENGTH ], e[ ED_TAB ] )
      cRest := CharSubStr( aLines[ nAt ][ LINE_TEXT ], CharLen( aCut[ 1 ] ) + 1 )
      nPos := PosOf( aLines[ nAt ][ LINE_TEXT ], e[ ED_COL ], e[ ED_TAB ] )
      aLines[ nAt ][ LINE_TEXT ] := aCut[ 1 ]
      IF aLines[ nAt ][ LINE_SOFT ] .AND. nAt < Len( aLines )
         aLines[ nAt + 1 ][ LINE_TEXT ] := cRest + aLines[ nAt + 1 ][ LINE_TEXT ]
      ELSE
         AAdd( aLines, NIL )
         AIns( aLines, nAt + 1 )
         aLines[ nAt + 1 ] := { cRest, aLines[ nAt ][ LINE_SOFT ] }
         aLines[ nAt ][ LINE_SOFT ] := .T.
      ENDIF
      IF e[ ED_ROW ] == nAt .AND. nPos > CharLen( aCut[ 1 ] ) + 1
         e[ ED_COL ] := ColOf( cRest, nPos - CharLen( aCut[ 1 ] ), e[ ED_TAB ] )
         e[ ED_ROW ]++
      ENDIF
      nAt++
   ENDDO
RETURN

// Enter: in insert mode the line split at the cursor (its start ended by a hard return); else the cursor to the start
// of the next line, a new one after the last.
STATIC PROCEDURE Entered( e )
   LOCAL aLines := e[ ED_LINES ], cLine := aLines[ e[ ED_ROW ] ][ LINE_TEXT ]
   LOCAL nAt := PosOf( cLine, e[ ED_COL ], e[ ED_TAB ] )
   IF Set( _SET_INSERT ) .OR. e[ ED_ROW ] == Len( aLines )
      AAdd( aLines, NIL )
      AIns( aLines, e[ ED_ROW ] + 1 )
      IF Set( _SET_INSERT )
         aLines[ e[ ED_ROW ] + 1 ] := { CharSubStr( cLine, nAt ), aLines[ e[ ED_ROW ] ][ LINE_SOFT ] }
         aLines[ e[ ED_ROW ] ][ LINE_TEXT ] := CharLeft( cLine, nAt - 1 )
      ELSE
         aLines[ e[ ED_ROW ] + 1 ] := { "", .F. }
      ENDIF
      aLines[ e[ ED_ROW ] ][ LINE_SOFT ] := .F.
      e[ ED_CHANGED ] := .T.
   ENDIF
   e[ ED_ROW ]++
   e[ ED_COL ] := 0
RETURN

// The paragraph from the cursor's line (up to a hard return) cut into lines again (Ctrl+B); the cursor stays on its
// character.
STATIC PROCEDURE Reformed( e )
   LOCAL aLines := e[ ED_LINES ], nAt := e[ ED_ROW ], cText := "", lSoft, aCut, i
   LOCAL nOffset := PosOf( aLines[ nAt ][ LINE_TEXT ], e[ ED_COL ], e[ ED_TAB ] ) - 1
   DO WHILE .T.
      cText += aLines[ nAt ][ LINE_TEXT ]
      lSoft := aLines[ nAt ][ LINE_SOFT ] .AND. nAt < Len( aLines )
      ADel( aLines, nAt )
      ASize( aLines, Len( aLines ) - 1 )
      IF !lSoft
         EXIT
      ENDIF
   ENDDO
   aCut := Wrapped( cText, e[ ED_LENGTH ], e[ ED_TAB ] )
   FOR i := Len( aCut ) TO 1 STEP -1
      AAdd( aLines, NIL )
      AIns( aLines, nAt )
      aLines[ nAt ] := { aCut[ i ], i < Len( aCut ) }
   NEXT
   i := 1
   DO WHILE i < Len( aCut ) .AND. nOffset >= CharLen( aCut[ i ] )
      nOffset -= CharLen( aCut[ i ] )
      i++
   ENDDO
   e[ ED_ROW ] := nAt + i - 1
   e[ ED_COL ] := ColOf( aCut[ i ], nOffset + 1, e[ ED_TAB ] )
   e[ ED_CHANGED ] := .T.
RETURN

// Ctrl+T: the rest of the word at the cursor deleted (from a blank, the blanks and the word after them).
STATIC PROCEDURE WordDeleted( e )
   LOCAL cLine := e[ ED_LINES ][ e[ ED_ROW ] ][ LINE_TEXT ], nAt := PosOf( cLine, e[ ED_COL ], e[ ED_TAB ] )
   LOCAL nEnd := nAt
   DO WHILE nEnd <= CharLen( cLine ) .AND. Blank( CharSubStr( cLine, nEnd, 1 ) )
      nEnd++
   ENDDO
   DO WHILE nEnd <= CharLen( cLine ) .AND. !( Blank( CharSubStr( cLine, nEnd, 1 ) ) )
      nEnd++
   ENDDO
   IF nEnd > nAt
      Changed( e, CharLeft( cLine, nAt - 1 ) + CharSubStr( cLine, nEnd ) )
   ENDIF
RETURN

// Ctrl+Left: the start of the word before the cursor (on the line before at a line's start).
STATIC PROCEDURE WordLeft( e )
   LOCAL cLine := e[ ED_LINES ][ e[ ED_ROW ] ][ LINE_TEXT ], nAt := PosOf( cLine, e[ ED_COL ], e[ ED_TAB ] ) - 1
   IF nAt == 0 .AND. e[ ED_ROW ] > 1
      e[ ED_ROW ]--
      e[ ED_COL ] := Width( e[ ED_LINES ][ e[ ED_ROW ] ][ LINE_TEXT ], e[ ED_TAB ] )
      RETURN
   ENDIF
   DO WHILE nAt > 0 .AND. Blank( CharSubStr( cLine, nAt, 1 ) )
      nAt--
   ENDDO
   DO WHILE nAt > 0 .AND. !( Blank( CharSubStr( cLine, nAt, 1 ) ) )
      nAt--
   ENDDO
   e[ ED_COL ] := ColOf( cLine, nAt + 1, e[ ED_TAB ] )
RETURN

// Ctrl+Right: the start of the next word (of the next line past the line's last one).
STATIC PROCEDURE WordRight( e )
   LOCAL cLine := e[ ED_LINES ][ e[ ED_ROW ] ][ LINE_TEXT ], nAt := PosOf( cLine, e[ ED_COL ], e[ ED_TAB ] )
   LOCAL nLen := CharLen( cLine )
   DO WHILE nAt <= nLen .AND. !( Blank( CharSubStr( cLine, nAt, 1 ) ) )
      nAt++
   ENDDO
   DO WHILE nAt <= nLen .AND. Blank( CharSubStr( cLine, nAt, 1 ) )
      nAt++
   ENDDO
   IF nAt > nLen .AND. e[ ED_ROW ] < Len( e[ ED_LINES ] )
      e[ ED_ROW ]++
      e[ ED_COL ] := 0
   ELSE
      e[ ED_COL ] := ColOf( cLine, Min( nAt, nLen + 1 ), e[ ED_TAB ] )
   ENDIF
RETURN

// PgUp, PgDn: the window and the cursor moved by nRows lines.
STATIC PROCEDURE Paged( e, nRows )
   LOCAL nLines := Len( e[ ED_LINES ] ), nShown := e[ ED_WINDOW ][ 3 ] - e[ ED_WINDOW ][ 1 ] + 1
   e[ ED_TOP ] := Max( 1, Min( e[ ED_TOP ] + nRows, nLines - nShown + 1 ) )
   e[ ED_ROW ] := Max( 1, Min( e[ ED_ROW ] + nRows, nLines ) )
RETURN

// The farthest column the cursor moves to: the line length (with word wrap off too, as Clipper's).
STATIC FUNCTION Farthest( e )
RETURN Max( 1, e[ ED_LENGTH ] )

// A line with blanks after it up to column nCol.
STATIC FUNCTION Reaching( cLine, nCol, nTab )
RETURN cLine + Space( Max( 0, nCol - Width( cLine, nTab ) ) )

// The cursor's line given a new text; the text changed.
STATIC PROCEDURE Changed( e, cLine )
   e[ ED_LINES ][ e[ ED_ROW ] ][ LINE_TEXT ] := cLine
   e[ ED_CHANGED ] := .T.
RETURN

// The window moved so that the cursor stands in it.
STATIC PROCEDURE Visible( e )
   LOCAL aWindow := e[ ED_WINDOW ], nRows := aWindow[ 3 ] - aWindow[ 1 ] + 1, nCols := aWindow[ 4 ] - aWindow[ 2 ] + 1
   e[ ED_TOP ] := Min( Max( e[ ED_TOP ], e[ ED_ROW ] - nRows + 1 ), e[ ED_ROW ] )
   e[ ED_LEFT ] := Min( Max( e[ ED_LEFT ], e[ ED_COL ] - nCols + 1 ), e[ ED_COL ] )
RETURN

// The lines in the window, in the standard color; the cursor at its place.
STATIC PROCEDURE Show( e )
   LOCAL aWindow := e[ ED_WINDOW ], nCols := aWindow[ 4 ] - aWindow[ 2 ] + 1, cStandard := __ColorPair( 1 ), cLine, r
   DispBegin()
   FOR r := aWindow[ 1 ] TO aWindow[ 3 ]
      cLine := IIf( e[ ED_TOP ] + r - aWindow[ 1 ] <= Len( e[ ED_LINES ] ), ;
                    e[ ED_LINES ][ e[ ED_TOP ] + r - aWindow[ 1 ] ][ LINE_TEXT ], "" )
      cLine := __ScreenLeft( CharSubStr( Expanded( cLine, e[ ED_TAB ] ), e[ ED_LEFT ] + 1 ), nCols )
      DispOutAt( r, aWindow[ 2 ], cLine + Space( nCols - __ScreenCells( cLine ) ), cStandard )
   NEXT
   DispEnd()
   SetPos( aWindow[ 1 ] + e[ ED_ROW ] - e[ ED_TOP ], aWindow[ 2 ] + e[ ED_COL ] - e[ ED_LEFT ] )
RETURN

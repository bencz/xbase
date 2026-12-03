// Alert() (docs/terminal.md#alert): a message in a box in the middle of the screen and options to choose from, as
// Clipper's, checked against CA-Clipper 5.3, without its limits: every option shows (Clipper's four at most, and none
// when they are wider than its box), on as many rows as they take within the screen, and a word wider than the box is
// cut.
#include "box.ch"
#include "inkey.ch"

// The widest the box's inside is (Clipper's box is 60 columns at most), and the colors of the box and of the selected
// option when Alert() is given none.
#define INSIDE_MAX 58
#define BOX_COLOR "W+/R"
#define SELECTED_COLOR "W+/B"

// The option's text, its position in the array given, where it shows, and the columns it takes in its row.
#define OPT_TEXT 1
#define OPT_INDEX 2
#define OPT_ROW 3
#define OPT_COL 4
#define OPT_WIDTH 5
// An option's blanks in its row (one on either side, two after it), and the blanks before a row's first option.
#define OPT_BLANKS 4
#define ROW_LEAD 2

// Alert( cMessage, [aOptions], [cColor] ): the message (a ";" starts a line) and the options (by default "Ok") in a
// box, until one is chosen: Enter or Space chooses the selected one, Left and Shift+Tab, Right and Tab select another
// (round), a key that types an option's first character (in any case) chooses the first such option. The option's
// position in aOptions; 0 with Esc; NIL when cMessage is no text or empty. The keys typed before are dropped
// (__KeyboardTyped()), and SET KEY blocks do not run. The box shows in cColor (its first pair; by default W+/R), the
// selected option in that pair turned over (by default W+/B). The screen, the cursor and its shape come back as they
// were.
FUNCTION Alert( xMessage, aOptions, cColor )
   LOCAL aLines, aShown := {}, aRows, cBox := BOX_COLOR, cSelected := SELECTED_COLOR
   LOCAL nInside, nWidth, nHeight, nTop, nLeft, nBottom, nRight, cScreen, nCursor, nRow, nCol
   LOCAL nSel := 1, nKey, nChoice, cText, cInverse, i

   IF !( ValType( xMessage ) $ "CM" ) .OR. xMessage == ""
      RETURN NIL
   ENDIF
   IF ValType( aOptions ) == "A"
      FOR i := 1 TO Len( aOptions )
         IF ValType( aOptions[ i ] ) $ "CM"
            AAdd( aShown, { aOptions[ i ], i, 0, 0, 0 } )
         ENDIF
      NEXT
   ENDIF
   IF Empty( aShown )
      AAdd( aShown, { "Ok", 1, 0, 0, 0 } )
   ENDIF
   cInverse := __ColorInverse( cColor )
   IF !( cInverse == "" )
      cBox := cColor
      cSelected := cInverse
   ENDIF

   nInside := Max( 1, Min( INSIDE_MAX, MaxCol() - 1 ) )
   aLines := __Split( xMessage, ";" )
   nWidth := 0
   AEval( aLines, {| c | nWidth := Max( nWidth, __ScreenCells( c ) ) } )
   nWidth := Min( nWidth + IIf( Len( aLines ) == 1, 6, 2 ), nInside )
   aLines := Wrapped( aLines, Max( 1, nInside - 1 ) )
   IF Len( aLines ) > MaxRow() - 3 // a row left for the options
      ASize( aLines, Max( 0, MaxRow() - 3 ) )
   ENDIF
   aRows := OptionRows( aShown, Max( 1, MaxCol() - 1 ), Max( 1, MaxRow() - 2 - Len( aLines ) ) )
   AEval( aRows, {| a | nWidth := Max( nWidth, a[ 2 ] ) } )
   nHeight := Len( aLines ) + 3 + Len( aRows )
   nTop := Max( 0, Int( ( MaxRow() + 1 - nHeight ) / 2 ) )
   nLeft := Max( 0, Int( ( MaxCol() + 1 - nWidth - 2 ) / 2 ) )
   nBottom := nTop + nHeight - 1
   nRight := nLeft + nWidth + 1
   Place( aShown, aRows, nTop + Len( aLines ) + 2, nLeft + 1, nWidth )

   nRow := Row()
   nCol := Col()
   cScreen := SaveScreen( nTop, nLeft, nBottom, nRight )
   nCursor := SetCursor( 0 )
   DispBegin()
   DispBox( nTop, nLeft, nBottom, nRight, B_SINGLE + " ", cBox )
   FOR i := 1 TO Len( aLines )
      DispOutAt( nTop + i, nLeft + 1 + Int( ( nWidth - __ScreenCells( aLines[ i ] ) + 1 ) / 2 ), aLines[ i ], cBox )
   NEXT
   FOR i := 1 TO Len( aShown )
      ShowOption( aShown[ i ], IIf( i == nSel, cSelected, cBox ) )
   NEXT
   DispEnd()

   __KeyboardTyped()
   DO WHILE nChoice == NIL
      nKey := Inkey( 0 )
      DO CASE
      CASE nKey == K_ENTER .OR. nKey == K_SPACE
         nChoice := aShown[ nSel ][ OPT_INDEX ]
      CASE nKey == K_ESC
         nChoice := 0
      CASE nKey == K_LEFT .OR. nKey == K_SH_TAB .OR. nKey == K_RIGHT .OR. nKey == K_TAB
         ShowOption( aShown[ nSel ], cBox )
         nSel := IIf( nKey == K_LEFT .OR. nKey == K_SH_TAB, nSel - 1, nSel + 1 )
         nSel := IIf( nSel < 1, Len( aShown ), IIf( nSel > Len( aShown ), 1, nSel ) )
         ShowOption( aShown[ nSel ], cSelected )
      OTHERWISE
         cText := Upper( __KeyText( nKey ) )
         IF !( cText == "" )
            i := AScan( aShown, {| a | Upper( CharLeft( a[ OPT_TEXT ], 1 ) ) == cText } )
            IF i > 0
               nChoice := aShown[ i ][ OPT_INDEX ]
            ENDIF
         ENDIF
      ENDCASE
   ENDDO

   RestScreen( nTop, nLeft, nBottom, nRight, cScreen )
   SetCursor( nCursor )
   SetPos( nRow, nCol )
RETURN nChoice

// The message's lines (their widths in screen columns: __ScreenCells()), each one wider than nMost columns cut at its
// last blank within them (the blank kept at the end of the first part), or after them when they hold no blank.
STATIC FUNCTION Wrapped( aLines, nMost )
   LOCAL aWrapped := {}, cLine, cPart, nCut, i
   FOR i := 1 TO Len( aLines )
      cLine := aLines[ i ]
      DO WHILE __ScreenCells( cLine ) > nMost
         cPart := __ScreenLeft( cLine, nMost )
         cPart := IIf( cPart == "", CharLeft( cLine, 1 ), cPart ) // a character wider than the box
         nCut := RAt( " ", cPart )
         nCut := IIf( nCut == 0, Len( cPart ), nCut )
         AAdd( aWrapped, Left( cLine, nCut ) )
         cLine := SubStr( cLine, nCut + 1 )
      ENDDO
      AAdd( aWrapped, cLine )
   NEXT
RETURN aWrapped

// The rows of options: { first option, width }, as many options in a row as fit nInside columns, nMostRows rows at
// most (the options past them left out); an option wider than a row alone cut; each option's width set.
STATIC FUNCTION OptionRows( aOptions, nInside, nMostRows )
   LOCAL aRows := {}, nLongest := Max( 0, nInside - ROW_LEAD - OPT_BLANKS ), i
   FOR i := 1 TO Len( aOptions )
      aOptions[ i ][ OPT_TEXT ] := __ScreenLeft( aOptions[ i ][ OPT_TEXT ], nLongest )
      aOptions[ i ][ OPT_WIDTH ] := __ScreenCells( aOptions[ i ][ OPT_TEXT ] ) + OPT_BLANKS
      IF Empty( aRows ) .OR. ATail( aRows )[ 2 ] + aOptions[ i ][ OPT_WIDTH ] > nInside
         IF Len( aRows ) == nMostRows
            ASize( aOptions, i - 1 )
            EXIT
         ENDIF
         AAdd( aRows, { i, ROW_LEAD } )
      ENDIF
      ATail( aRows )[ 2 ] += aOptions[ i ][ OPT_WIDTH ]
   NEXT
RETURN aRows

// Each option's row and column: the rows from nRow down, each one in the middle of the nWidth columns from nCol.
STATIC PROCEDURE Place( aOptions, aRows, nRow, nCol, nWidth )
   LOCAL nAt, nLast, r, i
   FOR r := 1 TO Len( aRows )
      nAt := nCol + Int( ( nWidth - aRows[ r ][ 2 ] ) / 2 ) + ROW_LEAD
      nLast := IIf( r == Len( aRows ), Len( aOptions ), aRows[ r + 1 ][ 1 ] - 1 )
      FOR i := aRows[ r ][ 1 ] TO nLast
         aOptions[ i ][ OPT_ROW ] := nRow + r - 1
         aOptions[ i ][ OPT_COL ] := nAt
         nAt += aOptions[ i ][ OPT_WIDTH ]
      NEXT
   NEXT
RETURN

STATIC PROCEDURE ShowOption( aOption, cColor )
   DispOutAt( aOption[ OPT_ROW ], aOption[ OPT_COL ], " " + aOption[ OPT_TEXT ] + " ", cColor )
RETURN

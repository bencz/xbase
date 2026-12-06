// @ ... PROMPT and MENU TO (docs/terminal.md#prompt-and-menu-to): a menu of prompts on the screen, one of which is
// chosen, as Clipper's, checked against CA-Clipper 5.3.
#include "color.ch"
#include "inkey.ch"
#include "set.ch"

// The prompt's row, column, text and message.
#define PROMPT_ROW 1
#define PROMPT_COL 2
#define PROMPT_TEXT 3
#define PROMPT_MESSAGE 4

// The prompts @ ... PROMPT gave since the last MENU TO, which takes them: the program's, as Clipper's are.
STATIC s_aPrompts := {}

// __AtPrompt( nRow, nCol, cPrompt, [cMessage] ) (@ ... PROMPT): the prompt shown in the standard color, the cursor
// after it, and kept for the next MENU TO with its message.
FUNCTION __AtPrompt( nRow, nCol, xPrompt, xMessage )
   LOCAL cPrompt := IIf( ValType( xPrompt ) $ "CM", xPrompt, Transform( xPrompt, "" ) )
   DispOutAt( nRow, nCol, cPrompt, __ColorPair( CLR_STANDARD ) )
   AAdd( s_aPrompts, { nRow, nCol, cPrompt, IIf( ValType( xMessage ) $ "CM", xMessage, NIL ) } )
RETURN .F.

// __MenuTo( bVar, cName ) (MENU TO): the prompts given since the last MENU TO, one of them chosen: the one bVar's
// variable names first (the first when it is no number or does not exist, the last past it), shown in the enhanced
// color (the standard one with SET INTENSITY OFF, the cursor then showing at its start), its message on SET MESSAGE's
// row (centered with SET MESSAGE ... CENTER), the message before blanked. Up and Left, Down and Right move to the one
// before or after (round with SET WRAP ON), Home and End to the first and the last; Enter, PgUp and PgDn choose the one
// shown, a key that types the first character of a prompt (past its blanks, in any case) chooses the first such prompt,
// Esc gives 0. A wait state: the variable holds the selected prompt's number while SET KEY blocks run, given its name
// (ReadVar() is it too, and stays after the menu when it was "" before), and the prompt it names after a block is
// selected (one out of range brought within them); a block may show a menu of its own. The prompt chosen stays shown in
// the enhanced color, its message too; the cursor ends at the start of the screen's last row but one. Its number; 0
// when no prompt was given.
FUNCTION __MenuTo( bVar, cName )
   LOCAL aPrompts := s_aPrompts, nChoice, nAt, nKey, nCursor, cOuter, cText, lBright, aMessage := { "", 0, 0 }, i
   LOCAL bFollow, lOuter

   s_aPrompts := {}
   IF Empty( aPrompts )
      RETURN 0
   ENDIF
   nAt := Within( VarValue( bVar ), Len( aPrompts ), 1 )
   lBright := Set( _SET_INTENSITY )
   nCursor := SetCursor()
   IF lBright
      SetCursor( 0 )
   ENDIF
   lOuter := !( ReadVar() == "" )
   cOuter := __MenuVar( Upper( cName ) )
   Highlight( aPrompts[ nAt ], lBright, aMessage )
   // After a SET KEY block: the prompt the variable names now (the block may have changed it).
   bFollow := {|| nAt := Choose( aPrompts, nAt, Within( VarValue( bVar ), Len( aPrompts ), nAt ), lBright, aMessage ), ;
                  VarAssign( bVar, nAt ) }
   DO WHILE nChoice == NIL
      VarAssign( bVar, nAt )
      SetPos( aPrompts[ nAt ][ PROMPT_ROW ], aPrompts[ nAt ][ PROMPT_COL ] )
      nKey := __WaitStateKey( 1, Upper( cName ), bFollow )
      i := nAt
      DO CASE
      CASE nKey == K_UP .OR. nKey == K_LEFT
         i := IIf( nAt > 1, nAt - 1, IIf( Set( _SET_WRAP ), Len( aPrompts ), nAt ) )
      CASE nKey == K_DOWN .OR. nKey == K_RIGHT
         i := IIf( nAt < Len( aPrompts ), nAt + 1, IIf( Set( _SET_WRAP ), 1, nAt ) )
      CASE nKey == K_HOME
         i := 1
      CASE nKey == K_END
         i := Len( aPrompts )
      CASE nKey == K_ENTER .OR. nKey == K_PGUP .OR. nKey == K_PGDN
         nChoice := nAt
      CASE nKey == K_ESC
         nChoice := 0
      OTHERWISE
         cText := Upper( __KeyText( nKey ) )
         IF !( cText == "" )
            i := AScan( aPrompts, {| a | Upper( CharLeft( LTrim( a[ PROMPT_TEXT ] ), 1 ) ) == cText } )
            IF i > 0
               nChoice := i
            ELSE
               i := nAt
            ENDIF
         ENDIF
      ENDCASE
      nAt := Choose( aPrompts, nAt, i, lBright, aMessage )
   ENDDO
   IF lOuter
      __MenuVar( cOuter )
   ENDIF
   SetCursor( nCursor )
   SetPos( MaxRow() - 1, 0 )
RETURN nChoice

// The prompt nTo selected in place of nFrom (shown again in the standard color); nTo.
STATIC FUNCTION Choose( aPrompts, nFrom, nTo, lBright, aMessage )
   IF nTo != nFrom
      DispOutAt( aPrompts[ nFrom ][ PROMPT_ROW ], aPrompts[ nFrom ][ PROMPT_COL ], aPrompts[ nFrom ][ PROMPT_TEXT ], ;
                 __ColorPair( CLR_STANDARD ) )
      Highlight( aPrompts[ nTo ], lBright, aMessage )
   ENDIF
RETURN nTo

// A value as a prompt's number: within 1 and nLast; nDefault when it is no number.
STATIC FUNCTION Within( xValue, nLast, nDefault )
RETURN IIf( ValType( xValue ) == "N", Max( 1, Min( Int( xValue ), nLast ) ), nDefault )

// The value of the menu's variable, NIL when it does not exist; the number given to it, when it exists.
STATIC FUNCTION VarValue( bVar )
   LOCAL xValue
   Trapped( {|| xValue := Eval( bVar ) } )
RETURN xValue

STATIC PROCEDURE VarAssign( bVar, nAt )
   Trapped( {|| Eval( bVar, nAt ) } )
RETURN

// bAction run, an error it raises ending it (the variable does not exist).
STATIC PROCEDURE Trapped( bAction )
   LOCAL bError := ErrorBlock( {| oError | Break( oError ) } )
   BEGIN SEQUENCE
      Eval( bAction )
   END SEQUENCE
   ErrorBlock( bError )
RETURN

// The prompt in the enhanced color (the standard one when lBright is .F.), and its message on SET MESSAGE's row in
// place of the one shown before (aMessage: its text, row and column), which is blanked.
STATIC PROCEDURE Highlight( aPrompt, lBright, aMessage )
   LOCAL nRow := Set( _SET_MESSAGE ), cMessage := aPrompt[ PROMPT_MESSAGE ], nCol
   DispOutAt( aPrompt[ PROMPT_ROW ], aPrompt[ PROMPT_COL ], aPrompt[ PROMPT_TEXT ], ;
              __ColorPair( IIf( lBright, CLR_ENHANCED, CLR_STANDARD ) ) )
   IF nRow <= 0
      RETURN
   ENDIF
   IF !( aMessage[ 1 ] == "" )
      DispOutAt( aMessage[ 2 ], aMessage[ 3 ], Space( __ScreenCells( aMessage[ 1 ] ) ), __ColorPair( CLR_STANDARD ) )
      aMessage[ 1 ] := ""
   ENDIF
   IF cMessage != NIL
      nCol := IIf( Set( _SET_MCENTER ), Max( 0, Int( ( MaxCol() - __ScreenCells( cMessage ) ) / 2 ) ), 0 )
      cMessage := __ScreenLeft( cMessage, MaxCol() + 1 - nCol )
      DispOutAt( nRow, nCol, cMessage, __ColorPair( CLR_STANDARD ) )
      aMessage[ 1 ] := cMessage
      aMessage[ 2 ] := nRow
      aMessage[ 3 ] := nCol
   ENDIF
RETURN

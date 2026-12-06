// The keyboard's wait states and the blocks of keys (docs/terminal.md#keys-and-events), over Inkey() and the queue's
// primitives (rtl/keyboard.c).
#include "inkey.ch"
#include "set.ch"
#include "language.ch"

// SetKey()'s blocks by key code, the program's (every thread shares them): a code SetKey() gave NIL stays, so that F1
// runs Help no more.
STATIC s_hKeys := { => }
// The text the last ACCEPT or INPUT took (__AcceptStr()).
STATIC s_cAccepted := ""

// SetKey( nKey, [bAction] ): the block a wait state runs for the key, before the call (NIL for none); then, when
// bAction is given as a block or NIL, that one. While the program never set F1's, F1 runs a function Help() the
// program has, with the wait state's three arguments.
FUNCTION SetKey( nKey, bAction )
   LOCAL bWas

   IF ValType( nKey ) != "N"
      RETURN NIL
   ENDIF
   nKey := Int( nKey )
   bWas := KeyBlock( nKey )
   IF PCount() > 1 .AND. ( bAction == NIL .OR. ValType( bAction ) == "B" )
      s_hKeys[ nKey ] := bAction
      DO CASE
      CASE nKey == K_ALT_C
         __CancelKey( bAction != NIL )
      CASE nKey == K_WINDOW_CLOSE
         __CloseKey( bAction != NIL )
      ENDCASE
   ENDIF
RETURN bWas

STATIC FUNCTION KeyBlock( nKey )
   IF HHasKey( s_hKeys, nKey )
      RETURN s_hKeys[ nKey ]
   ENDIF
   IF nKey == K_F1 .AND. Type( "HELP()" ) == "UI"
      RETURN &( "{| cProc, nLine, cVar | Help( cProc, nLine, cVar ) }" )
   ENDIF
RETURN NIL

// __WaitStateKey( xCaller, [cVar], [bAfter], [lOnce] ): the next key of a wait state, Inkey( 0 )'s; a key that has a
// block (SetKey()) runs it with the name and the line of the wait state's caller (xCaller levels above this function's
// caller, or an array of the name and the line) and cVar (the variable the wait state assigns, "" by default), then
// bAfter (the wait state takes what the block changed), and the wait goes on; with lOnce, 0 comes back after the block
// instead (the wait state shows itself again before it waits). LastKey() is the key either way.
FUNCTION __WaitStateKey( xCaller, cVar, bAfter, lOnce )
   LOCAL nKey, bAction

   DO WHILE .T.
      nKey := Inkey( 0 )
      bAction := KeyBlock( nKey )
      IF bAction == NIL
         RETURN nKey
      ENDIF
      IF ValType( xCaller ) == "A"
         Eval( bAction, xCaller[ 1 ], xCaller[ 2 ], IIf( cVar == NIL, "", cVar ) )
      ELSE
         Eval( bAction, ProcName( xCaller + 1 ), ProcLine( xCaller + 1 ), IIf( cVar == NIL, "", cVar ) )
      ENDIF
      IF bAfter != NIL
         Eval( bAfter )
      ENDIF
      IF lOnce == .T.
         RETURN 0
      ENDIF
   ENDDO
RETURN 0

// __UserFunction( xName, nArgs ): the block through which a wait state (AChoice(), dbEdit(), MemoEdit()) calls its user
// function, a function's name, with nArgs arguments; NIL when xName is no name.
FUNCTION __UserFunction( xName, nArgs )
   LOCAL cArgs := "", i
   IF !( ValType( xName ) $ "CM" ) .OR. Empty( xName )
      RETURN NIL
   ENDIF
   FOR i := 1 TO nArgs
      cArgs += IIf( i == 1, "x", ", x" ) + LTrim( Str( i ) )
   NEXT
RETURN &( "{|" + cArgs + "| " + AllTrim( xName ) + "( " + cArgs + " ) }" )

// __KeyText( nKey ): the character a key types, with the bytes that follow it in the queue when it starts a UTF-8
// character (SET CODEPAGE UTF8): "" for a key that types none (a control character's, a code past 255, a function
// key's). The wait states' (WAIT, ACCEPT, READ).
FUNCTION __KeyText( nKey )
   LOCAL cText, nMore

   IF nKey < 32 .OR. nKey > 255
      RETURN ""
   ENDIF
   cText := Chr( nKey )
   IF nKey >= 0xC2 .AND. nKey <= 0xF4 .AND. Set( _SET_CODEPAGE ) == "UTF8"
      nMore := IIf( nKey >= 0xF0, 3, IIf( nKey >= 0xE0, 2, 1 ) )
      DO WHILE nMore > 0 .AND. NextKey() >= 0x80 .AND. NextKey() <= 0xBF
         cText += Chr( Inkey() )
         nMore--
      ENDDO
   ENDIF
RETURN cText

// __Wait( [xPrompt] ) (WAIT): a new line and the prompt (by default the language's "Press any key to continue..."),
// then the next key, a function key passed over: the character it types (shown), Chr( 0 ) for another key.
FUNCTION __Wait( xPrompt )
   LOCAL nKey, cText

   QOut( IIf( PCount() == 0 .OR. xPrompt == NIL, __LanguageCurrent()[ LANG_WAIT ], xPrompt ) )
   DO WHILE .T.
      nKey := __WaitStateKey( 1 )
      IF nKey >= 0 .AND. nKey != K_RESIZE
         EXIT
      ENDIF
   ENDDO
   cText := __KeyText( nKey )
   IF cText == ""
      RETURN Chr( 0 )
   ENDIF
   QQOut( cText )
RETURN cText

// __Accept( [xPrompt] ) (ACCEPT, INPUT): a new line and the prompt, then the text typed (each character shown) until
// Enter, which goes back to the line's start; Backspace (and Left) takes back the last character (with the marks after
// it), its echo one Chr( 8 ) (the console's backspace blanks it on the screen); other keys count for nothing.
FUNCTION __Accept( xPrompt )
   LOCAL nKey, cText := "", cChar, nLen

   IF PCount() == 0 .OR. xPrompt == NIL
      QOut()
   ELSE
      QOut( xPrompt )
   ENDIF
   DO WHILE ( nKey := __WaitStateKey( 1 ) ) != K_ENTER
      IF nKey == K_BS .OR. nKey == K_LEFT
         IF ! cText == ""
            DO WHILE ! cText == "" // the last character, with the marks after it (of no width)
               nLen := Len( cText ) // in UTF-8, back to the byte the character starts with
               DO WHILE nLen > 1 .AND. Set( _SET_CODEPAGE ) == "UTF8" .AND. ;
                     Asc( SubStr( cText, nLen, 1 ) ) >= 0x80 .AND. Asc( SubStr( cText, nLen, 1 ) ) <= 0xBF
                  nLen--
               ENDDO
               cChar := SubStr( cText, nLen )
               cText := Left( cText, nLen - 1 )
               IF __ScreenCells( cChar ) > 0
                  EXIT
               ENDIF
            ENDDO
            QQOut( Chr( 8 ) ) // the console's backspace blanks the character it goes back to
         ENDIF
      ELSEIF ! ( cChar := __KeyText( nKey ) ) == ""
         cText += cChar
         QQOut( cChar )
      ENDIF
   ENDDO
   QQOut( Chr( 13 ) )
   s_cAccepted := cText
RETURN cText

// __AcceptStr(): the text the last ACCEPT or INPUT took.
FUNCTION __AcceptStr()
RETURN s_cAccepted

// __SetFunction( nFunction, [cText] ) (SET FUNCTION): function key nFunction (1 to 10 F1 to F10, 11 to 20 with Shift,
// 21 to 30 with Ctrl, 31 to 40 with Alt) types cText in a wait state (a SetKey() block that puts it in the queue, as
// KEYBOARD does); without cText, it does nothing more.
FUNCTION __SetFunction( nFunction, cText )
   LOCAL nKey

   IF ValType( nFunction ) == "N" .AND. Int( nFunction ) >= 1 .AND. Int( nFunction ) <= 40
      nKey := IIf( Int( nFunction ) == 1, K_F1, 1 - Int( nFunction ) )
      SetKey( nKey, IIf( ValType( cText ) $ "CM", {|| __Keyboard( cText ) }, NIL ) )
   ENDIF
RETURN NIL

// FKLabel( nFunction ): the name of function key nFunction, "F" and its number (1 to 40), as dBASE's; "" for another
// value.
FUNCTION FKLabel( nFunction )
RETURN IIf( ValType( nFunction ) == "N" .AND. nFunction > 0 .AND. nFunction <= FKMax(), ;
            "F" + LTrim( Str( nFunction ) ), "" )

// FKMax(): the number of function keys FKLabel() names, 40, as dBASE's.
FUNCTION FKMax()
RETURN 40

// SetTypeahead( [nSize] ): Set( _SET_TYPEAHEAD ) before the call; then nSize, when given, sets it.
FUNCTION SetTypeahead( nSize )
RETURN IIf( PCount() > 0, Set( _SET_TYPEAHEAD, nSize ), Set( _SET_TYPEAHEAD ) )

// Tone( nFrequency, [nDuration] ): the program waits nDuration ticks of 1/18.2 seconds (at least one), as long as
// Clipper's tone sounds; no sound is made (a terminal has no tone of a frequency).
FUNCTION Tone( nFrequency, nDuration )
   LOCAL nTicks := IIf( ValType( nDuration ) == "N" .AND. nDuration > 1, nDuration, 1 )
   TaskDelay( Int( nTicks * 1000 / 18.2 ) ):Wait()
RETURN NIL

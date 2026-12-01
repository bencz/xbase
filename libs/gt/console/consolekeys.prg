// ConsoleKeys: the Windows console's input events (ConsoleDevice:Read()) as the bytes a terminal of xterm's kind sends
// for them, which the runtime's decoder makes keys and mouse events of (docs/terminal.md#the-console-driver), so that
// both drivers' keys are the decoder's: the keys of their own as CSI sequences with a modifier parameter (1 + Shift 1,
// Alt 2, Ctrl 4), Enter, Tab, Escape, Backspace and a key typed with Ctrl or Alt as CSI-u (no Escape alone to wait
// after; a letter or a digit by its key, whatever the keyboard's layout types with it), any other character as its
// UTF-8 bytes, the mouse as SGR reports.
#include "terminal.ch"
#include "console.ch"

#define CSI ( Chr( 27 ) + "[" )

CLASS ConsoleKeys
   EXPORTED:
   METHOD New( oText ) CONSTRUCTOR
   METHOD Bytes( aEvent )
   HIDDEN:
   VAR oText
   VAR hFinals   // a key's final byte after CSI 1 ; m
   VAR hTildes   // a key's number before ~
   VAR hCodes    // a key's code before u
   VAR hKeypad   // the keypad's keys a character's code is typed with, Alt held (NumLock off)
   VAR nButtons INIT 0 // the mouse's buttons down after the last event
   METHOD Key( aEvent )
   METHOD Mouse( aEvent )
ENDCLASS

METHOD New( oText ) CLASS ConsoleKeys
   ::oText := oText
   ::hFinals := { CONSOLE_VK_UP => "A", CONSOLE_VK_DOWN => "B", CONSOLE_VK_RIGHT => "C", CONSOLE_VK_LEFT => "D", ;
                  CONSOLE_VK_HOME => "H", CONSOLE_VK_END => "F", CONSOLE_VK_F1 => "P", CONSOLE_VK_F1 + 1 => "Q", ;
                  CONSOLE_VK_F1 + 2 => "R", CONSOLE_VK_F1 + 3 => "S" }
   ::hTildes := { CONSOLE_VK_INSERT => 2, CONSOLE_VK_DELETE => 3, CONSOLE_VK_PRIOR => 5, CONSOLE_VK_NEXT => 6, ;
                  CONSOLE_VK_F1 + 4 => 15, CONSOLE_VK_F1 + 5 => 17, CONSOLE_VK_F1 + 6 => 18, CONSOLE_VK_F1 + 7 => 19, ;
                  CONSOLE_VK_F1 + 8 => 20, CONSOLE_VK_F1 + 9 => 21, CONSOLE_VK_F1 + 10 => 23, CONSOLE_VK_F12 => 24 }
   ::hCodes := { CONSOLE_VK_RETURN => 13, CONSOLE_VK_TAB => 9, CONSOLE_VK_ESCAPE => 27, CONSOLE_VK_BACK => 127 }
   ::hKeypad := { CONSOLE_VK_INSERT => .T., CONSOLE_VK_END => .T., CONSOLE_VK_DOWN => .T., CONSOLE_VK_NEXT => .T., ;
                  CONSOLE_VK_LEFT => .T., CONSOLE_VK_CLEAR => .T., CONSOLE_VK_RIGHT => .T., CONSOLE_VK_HOME => .T., ;
                  CONSOLE_VK_UP => .T., CONSOLE_VK_PRIOR => .T. }
RETURN Self

// An event's bytes ("" for one that makes no key: a modifier alone, the buffer's size).
METHOD Bytes( aEvent ) CLASS ConsoleKeys
   DO CASE
   CASE aEvent[ TERM_EVENT_KIND ] == TERM_CONSOLE_KEY
      RETURN Replicate( ::Key( aEvent ), aEvent[ TERM_EVENT_REPEAT ] )
   CASE aEvent[ TERM_EVENT_KIND ] == TERM_CONSOLE_MOUSE
      RETURN ::Mouse( aEvent )
   ENDCASE
RETURN ""

// A key: by its virtual key code when it has a sequence of its own, else by the character it types. A character
// typed with AltGr (Right Alt and Left Ctrl, as the console reports it) is the character alone. The keypad's keys
// with Alt alone type a character's code (the character comes when Alt is let go): none of their own.
METHOD Key( aEvent ) CLASS ConsoleKeys
   LOCAL nKey := aEvent[ TERM_EVENT_KEY ], nChar := aEvent[ TERM_EVENT_CHAR ], nState := aEvent[ TERM_EVENT_STATE ]
   LOCAL lShift, lAlt, lCtrl, cMods

   IF nChar >= 32 .AND. BitAnd( nState, CONSOLE_RIGHT_ALT ) != 0 .AND. BitAnd( nState, CONSOLE_LEFT_CTRL ) != 0
      nState := BitAnd( nState, BitNot( CONSOLE_RIGHT_ALT + CONSOLE_LEFT_CTRL ) )
   ENDIF
   lShift := BitAnd( nState, CONSOLE_SHIFT ) != 0
   lAlt := BitAnd( nState, CONSOLE_RIGHT_ALT + CONSOLE_LEFT_ALT ) != 0
   lCtrl := BitAnd( nState, CONSOLE_RIGHT_CTRL + CONSOLE_LEFT_CTRL ) != 0
   cMods := LTrim( Str( 1 + IIf( lShift, 1, 0 ) + IIf( lAlt, 2, 0 ) + IIf( lCtrl, 4, 0 ) ) )
   DO CASE
   CASE lAlt .AND. ! lCtrl .AND. nKey $ ::hKeypad .AND. BitAnd( nState, CONSOLE_ENHANCED ) == 0
      RETURN ""
   CASE nKey $ ::hFinals
      RETURN CSI + "1;" + cMods + ::hFinals[ nKey ]
   CASE nKey $ ::hTildes
      RETURN CSI + LTrim( Str( ::hTildes[ nKey ] ) ) + ";" + cMods + "~"
   CASE nKey $ ::hCodes
      RETURN CSI + LTrim( Str( ::hCodes[ nKey ] ) ) + ";" + cMods + "u"
   CASE ( lAlt .OR. lCtrl ) .AND. nKey >= Asc( "A" ) .AND. nKey <= Asc( "Z" ) // a letter, by its key
      RETURN CSI + LTrim( Str( nKey + 32 ) ) + ";" + cMods + "u"
   CASE lAlt .AND. nKey >= Asc( "0" ) .AND. nKey <= Asc( "9" ) // a digit, by its key
      RETURN CSI + LTrim( Str( nKey ) ) + ";" + cMods + "u"
   CASE nChar == 0
      RETURN "" // a modifier, a lock, a key that types nothing
   CASE nChar < 32 .OR. lAlt .OR. lCtrl
      RETURN CSI + LTrim( Str( nChar ) ) + ";" + cMods + "u"
   ENDCASE
RETURN ::oText:Utf8( nChar )

// The mouse: the wheel's turn, each button pressed or let go since the last event, else a move (a drag with a button
// down); SGR's form, the cell from 1.
METHOD Mouse( aEvent ) CLASS ConsoleKeys
   LOCAL nButtons := BitAnd( aEvent[ TERM_EVENT_BUTTONS ], 7 ), cAt, cOut := "", aButton, lWas, lIs, nHeld := 3
   LOCAL aButtons := { { CONSOLE_MOUSE_LEFT, 0 }, { CONSOLE_MOUSE_MIDDLE, 1 }, { CONSOLE_MOUSE_RIGHT, 2 } }

   cAt := ";" + LTrim( Str( aEvent[ TERM_EVENT_COL ] + 1 ) ) + ";" + LTrim( Str( aEvent[ TERM_EVENT_ROW ] + 1 ) )
   IF BitAnd( aEvent[ TERM_EVENT_FLAGS ], CONSOLE_MOUSE_WHEEL ) != 0 // the turn's sign in the buttons' high word
      RETURN CSI + "<" + IIf( aEvent[ TERM_EVENT_BUTTONS ] > 0, "64", "65" ) + cAt + "M"
   ENDIF
   FOR EACH aButton IN aButtons
      lWas := BitAnd( ::nButtons, aButton[ 1 ] ) != 0
      lIs := BitAnd( nButtons, aButton[ 1 ] ) != 0
      IF lIs .AND. nHeld == 3
         nHeld := aButton[ 2 ]
      ENDIF
      IF lWas != lIs
         cOut += CSI + "<" + LTrim( Str( aButton[ 2 ] ) ) + cAt + IIf( lIs, "M", "m" )
      ENDIF
   NEXT
   ::nButtons := nButtons
   IF cOut == "" .AND. BitAnd( aEvent[ TERM_EVENT_FLAGS ], CONSOLE_MOUSE_MOVED ) != 0
      cOut := CSI + "<" + LTrim( Str( 32 + nHeld ) ) + cAt + "M"
   ENDIF
RETURN cOut

// The Windows console's input events as ConsoleKeys translates them, on any platform (the events made here, as
// ConsoleDevice:Read() gives them): the bytes shown with Escape as "^[" and a byte past ASCII in hex. Characters as
// typed (with Shift, with AltGr: Right Alt and Left Ctrl), a key repeated, one past U+FFFF; the keys of their own with
// modifiers (CSI 1 ; m final, CSI n ; m ~), the keypad's with Alt typing a character's code none (the character then
// as typed); Enter, Escape, Shift+Tab, Ctrl and Alt with letters and Alt with digits as CSI-u, by their keys whatever
// the layout types; a modifier alone none; the mouse's buttons pressed and let go, a drag, a move, the wheel both ways
// (SGR); a size event none.
#include "terminal.ch"

PROCEDURE Main()
   LOCAL oKeys := ConsoleKeys():New( CellText():New() )

   Show( oKeys, "a", Key( 0x41, Asc( "a" ), 0 ) )
   Show( oKeys, "Shift+A", Key( 0x41, Asc( "A" ), 0x10 ) )
   Show( oKeys, "AltGr+Q (@)", Key( 0x51, Asc( "@" ), 0x09 ) )
   Show( oKeys, "e acute", Key( 0xDE, 0xE9, 0 ) )
   Show( oKeys, "z three times", Key( 0x5A, Asc( "z" ), 0, 3 ) )
   Show( oKeys, "U+1F600", Key( 0, 0x1F600, 0 ) )
   Show( oKeys, "Up", Key( 0x26, 0, 0 ) )
   Show( oKeys, "Ctrl+Right", Key( 0x27, 0, 0x08 ) )
   Show( oKeys, "Alt+Home", Key( 0x24, 0, 0x0102 ) )
   Show( oKeys, "Alt+keypad 7", Key( 0x24, 0, 0x02 ) )
   Show( oKeys, "Alt+keypad char", { TERM_CONSOLE_KEY, 0, 0xE9, 0, 1, 0, 0, 0, 0 } )
   Show( oKeys, "Shift+F1", Key( 0x70, 0, 0x10 ) )
   Show( oKeys, "Shift+F5", Key( 0x74, 0, 0x10 ) )
   Show( oKeys, "Ctrl+F12", Key( 0x7B, 0, 0x04 ) )
   Show( oKeys, "Del", Key( 0x2E, 0, 0 ) )
   Show( oKeys, "PgDn", Key( 0x22, 0, 0 ) )
   Show( oKeys, "Enter", Key( 0x0D, 13, 0 ) )
   Show( oKeys, "Escape", Key( 0x1B, 27, 0 ) )
   Show( oKeys, "Shift+Tab", Key( 0x09, 9, 0x10 ) )
   Show( oKeys, "Backspace", Key( 0x08, 8, 0 ) )
   Show( oKeys, "Ctrl+C", Key( 0x43, 3, 0x08 ) )
   Show( oKeys, "Alt+X", Key( 0x58, Asc( "x" ), 0x02 ) )
   Show( oKeys, "Alt+5", Key( 0x35, Asc( "5" ), 0x02 ) )
   Show( oKeys, "Alt+F (Cyrillic)", Key( 0x46, 0x0444, 0x02 ) )
   Show( oKeys, "Alt+1 (AZERTY)", Key( 0x31, Asc( "&" ), 0x02 ) )
   Show( oKeys, "Ctrl+Alt+A", Key( 0x41, 0, 0x0A ) )
   Show( oKeys, "Ctrl+5", Key( 0x35, 0, 0x08 ) )
   Show( oKeys, "Shift alone", Key( 0x10, 0, 0x10 ) )
   Show( oKeys, "left pressed", Mouse( 2, 5, 0x0001, 0 ) )
   Show( oKeys, "dragged", Mouse( 3, 6, 0x0001, 0x0001 ) )
   Show( oKeys, "left let go", Mouse( 3, 6, 0, 0 ) )
   Show( oKeys, "moved", Mouse( 4, 7, 0, 0x0001 ) )
   Show( oKeys, "right pressed", Mouse( 4, 7, 0x0002, 0 ) )
   Show( oKeys, "right let go", Mouse( 4, 7, 0, 0 ) )
   Show( oKeys, "wheel up", Mouse( 0, 0, 0x00780000, 0x0004 ) )
   Show( oKeys, "wheel down", Mouse( 0, 0, -0x00780000, 0x0004 ) )
   Show( oKeys, "size", { TERM_CONSOLE_SIZE, 0, 0, 0, 0, 0, 0, 0, 0 } )
RETURN

STATIC FUNCTION Key( nKey, nChar, nState, nRepeat )
RETURN { TERM_CONSOLE_KEY, nKey, nChar, nState, IIf( nRepeat == NIL, 1, nRepeat ), 0, 0, 0, 0 }

STATIC FUNCTION Mouse( nRow, nCol, nButtons, nFlags )
RETURN { TERM_CONSOLE_MOUSE, 0, 0, 0, 0, nRow, nCol, nButtons, nFlags }

STATIC PROCEDURE Show( oKeys, cWhat, aEvent )
   LOCAL cBytes := oKeys:Bytes( aEvent ), cShown := "", n, c

   FOR n := 1 TO Len( cBytes )
      c := SubStr( cBytes, n, 1 )
      cShown += IIf( c == Chr( 27 ), "^[", IIf( Asc( c ) > 127, "<" + Hex( Asc( c ) ) + ">", c ) )
   NEXT
   ? PadR( cWhat, 16 ), cShown
RETURN

STATIC FUNCTION Hex( n )
RETURN SubStr( "0123456789ABCDEF", Int( n / 16 ) + 1, 1 ) + SubStr( "0123456789ABCDEF", n % 16 + 1, 1 )

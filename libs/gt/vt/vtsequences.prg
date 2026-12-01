// VtSequences: the bytes the VT driver sends a terminal of xterm's kind (ECMA-48 with xterm's private modes, which the
// Linux console has too): the modes of the whole terminal, the title, cursor moves, Clipper's colors as SGR, clearing
// and scrolling the screen, the cursor's shapes and visibility, and the pictures DOS showed for the control
// characters (docs/terminal.md#the-vt-driver).
#include "vt.ch"

CLASS VtSequences
   EXPORTED:
   // The modes of the whole terminal: no wrap at the right edge; the mouse's buttons, drags and moves reported in
   // SGR's form; pasted text bracketed. Their leaving also gives back the colors, the cursor's shape and the cursor.
   VAR cFullEnter
   VAR cFullLeave
   // The terminal's title kept (xterm's title stack) before the program's own is shown, and given back at the end.
   VAR cTitlePush
   VAR cTitlePop
   // The colors back to the terminal's own; then the screen cleared, the cursor at the top left.
   VAR cReset
   VAR cClear
   METHOD New() CONSTRUCTOR
   METHOD EndText( nMode, lTitled )
   METHOD Title( cTitle )
   METHOD MoveTo( nRow, nCol )
   METHOD Color( nAttr, lBlink )
   METHOD Scroll( nBy )
   METHOD Shape( nShape )
   METHOD CursorOn( lOn )
   METHOD Plain( cCell )
   METHOD Glyph( cCell )
   METHOD Utf8( nCode )
   HIDDEN:
   VAR aControls
   VAR cDel
   VAR cC1
ENDCLASS

// The pictures DOS shows for the control characters (CP437's glyphs), by code; 0x7F's is the house, and the C1
// controls (U+0080 to U+009F, which a terminal would obey) show as U+FFFD.
#define GLYPH_DEL 0x2302
#define GLYPH_C1  0xFFFD
// The first byte of a C1 control's UTF-8 form.
#define C1_LEAD   0xC2

METHOD New() CLASS VtSequences
   LOCAL aCodes := { 0x0020, 0x263A, 0x263B, 0x2665, 0x2666, 0x2663, 0x2660, 0x2022, 0x25D8, 0x25CB, 0x25D9, ;
                     0x2642, 0x2640, 0x266A, 0x266B, 0x263C, 0x25BA, 0x25C4, 0x2195, 0x203C, 0x00B6, 0x00A7, ;
                     0x25AC, 0x21A8, 0x2191, 0x2193, 0x2192, 0x2190, 0x221F, 0x2194, 0x25B2, 0x25BC }, n

   ::cFullEnter := VT_CSI + "?7l" + VT_CSI + "?1000h" + VT_CSI + "?1002h" + VT_CSI + "?1003h" + VT_CSI + "?1006h" + ;
                   VT_CSI + "?2004h"
   ::cFullLeave := VT_CSI + "0m" + VT_CSI + "?2004l" + VT_CSI + "?1006l" + VT_CSI + "?1003l" + VT_CSI + "?1002l" + ;
                   VT_CSI + "?1000l" + VT_CSI + "?7h" + VT_CSI + "0 q" + VT_CSI + "?25h"
   ::cTitlePush := VT_CSI + "22;2t"
   ::cTitlePop := VT_CSI + "23;2t"
   ::cReset := VT_CSI + "0m"
   ::cClear := ::cReset + VT_CSI + "H" + VT_CSI + "2J"
   ::aControls := Array( Len( aCodes ) )
   FOR n := 1 TO Len( aCodes )
      ::aControls[ n ] := ::Utf8( aCodes[ n ] )
   NEXT
   ::cDel := ::Utf8( GLYPH_DEL )
   ::cC1 := ::Utf8( GLYPH_C1 )
RETURN Self

// What puts the terminal back at the end of the program, by its mode (VT_LINES, VT_FULL) and whether a title was
// shown; while the program is stopped the title stays. NIL: nothing.
METHOD EndText( nMode, lTitled ) CLASS VtSequences
   IF nMode == VT_FULL
      RETURN ::cFullLeave + IIf( lTitled, ::cTitlePop, "" )
   ENDIF
RETURN IIf( lTitled, ::cTitlePop, NIL )

// The title as xterm's (OSC 2): UTF-8 without control characters.
METHOD Title( cTitle ) CLASS VtSequences
RETURN Chr( 27 ) + "]2;" + cTitle + Chr( 7 )

// The cursor to a cell (rows and columns from 0).
METHOD MoveTo( nRow, nCol ) CLASS VtSequences
RETURN VT_CSI + LTrim( Str( nRow + 1 ) ) + ";" + LTrim( Str( nCol + 1 ) ) + "H"

// Clipper's attribute (the foreground in the low four bits, 8 bright; the background in the high four) as SGR:
// the ANSI colors' numbers (Clipper's N, B, G, BG, R, RB, GR, W are 0, 4, 2, 6, 1, 5, 3, 7), bright as 90 to 97 and
// 100 to 107; with lBlink a background's high bit blinks (SGR 5) over the dark color.
METHOD Color( nAttr, lBlink ) CLASS VtSequences
   STATIC s_aAnsi := { 0, 4, 2, 6, 1, 5, 3, 7 }
   LOCAL nFore := BitAnd( nAttr, 15 ), nBack := BitAnd( BitShr( nAttr, 4 ), 15 ), lBlinking

   lBlinking := lBlink .AND. BitAnd( nBack, 8 ) != 0
   IF lBlinking
      nBack := BitAnd( nBack, 7 )
   ENDIF
RETURN VT_CSI + "0;" + LTrim( Str( IIf( BitAnd( nFore, 8 ) != 0, 90, 30 ) + s_aAnsi[ BitAnd( nFore, 7 ) + 1 ] ) ) + ;
   ";" + LTrim( Str( IIf( BitAnd( nBack, 8 ) != 0, 100, 40 ) + s_aAnsi[ BitAnd( nBack, 7 ) + 1 ] ) ) + ;
   IIf( lBlinking, ";5m", "m" )

// The whole screen scrolled up by nBy rows (down when negative), as the terminal's own: rows deleted (DL) or inserted
// (IL) at the top, which every terminal of xterm's kind and the Linux console have.
METHOD Scroll( nBy ) CLASS VtSequences
RETURN ::cReset + VT_CSI + "H" + VT_CSI + LTrim( Str( Abs( nBy ) ) ) + IIf( nBy > 0, "M", "L" )

// DECSCUSR's shape for SetCursor()'s (1 normal: an underline; 2 insert, 3 and 4 special: a block).
METHOD Shape( nShape ) CLASS VtSequences
RETURN VT_CSI + IIf( nShape == 1, "4", "2" ) + " q"

// The cursor shown or hidden.
METHOD CursorOn( lOn ) CLASS VtSequences
RETURN VT_CSI + IIf( lOn, "?25h", "?25l" )

// Whether a cell's text shows as it is: no control character (C0, DEL, C1), whose picture Glyph() gives.
METHOD Plain( cCell ) CLASS VtSequences
   LOCAL nFirst := Asc( cCell )
RETURN nFirst >= 32 .AND. nFirst != 127 .AND. nFirst != C1_LEAD

// A cell's text (its character in UTF-8, the mark after it, as TerminalDriver:Changes() gives it) as the terminal
// shows it: a control character as its picture, Chr( 0 ) as a blank.
METHOD Glyph( cCell ) CLASS VtSequences
   LOCAL nFirst := Asc( cCell )

   DO CASE
   CASE nFirst < 32
      RETURN ::aControls[ nFirst + 1 ] + SubStr( cCell, 2 )
   CASE nFirst == 127
      RETURN ::cDel + SubStr( cCell, 2 )
   CASE nFirst == C1_LEAD .AND. Len( cCell ) >= 2 .AND. Asc( SubStr( cCell, 2, 1 ) ) <= 0x9F
      RETURN ::cC1 + SubStr( cCell, 3 )
   ENDCASE
RETURN cCell

// A code point's UTF-8 bytes (up to U+FFFF), whatever SET CODEPAGE says: the terminal reads UTF-8 (the runtime's
// conversions go to and from the program's codepage).
METHOD Utf8( nCode ) CLASS VtSequences
   DO CASE
   CASE nCode < 0x80
      RETURN Chr( nCode )
   CASE nCode < 0x800
      RETURN Chr( 0xC0 + BitShr( nCode, 6 ) ) + Chr( 0x80 + BitAnd( nCode, 0x3F ) )
   ENDCASE
RETURN Chr( 0xE0 + BitShr( nCode, 12 ) ) + Chr( 0x80 + BitAnd( BitShr( nCode, 6 ), 0x3F ) ) + ;
   Chr( 0x80 + BitAnd( nCode, 0x3F ) )

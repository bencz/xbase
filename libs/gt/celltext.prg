// CellText: a cell's text as a terminal or a console shows it, which the gt library's drivers share: the pictures DOS
// showed for the control characters (CP437's glyphs) instead of the characters a device would obey.

// The pictures DOS shows for the control characters by code (0x00 a blank); 0x7F's is the house, and the C1 controls
// (U+0080 to U+009F) show as U+FFFD.
#define GLYPH_DEL 0x2302
#define GLYPH_C1  0xFFFD
// The first byte of a C1 control's UTF-8 form.
#define C1_LEAD   0xC2

CLASS CellText
   EXPORTED:
   METHOD New() CONSTRUCTOR
   METHOD Shown( cCell )
   METHOD Utf8( nCode )
   HIDDEN:
   METHOD Plain( cCell )
   METHOD Glyph( cCell )
   VAR aControls
   VAR cDel
   VAR cC1
ENDCLASS

METHOD New() CLASS CellText
   LOCAL aCodes := { 0x0020, 0x263A, 0x263B, 0x2665, 0x2666, 0x2663, 0x2660, 0x2022, 0x25D8, 0x25CB, 0x25D9, ;
                     0x2642, 0x2640, 0x266A, 0x266B, 0x263C, 0x25BA, 0x25C4, 0x2195, 0x203C, 0x00B6, 0x00A7, ;
                     0x25AC, 0x21A8, 0x2191, 0x2193, 0x2192, 0x2190, 0x221F, 0x2194, 0x25B2, 0x25BC }, n

   ::aControls := Array( Len( aCodes ) )
   FOR n := 1 TO Len( aCodes )
      ::aControls[ n ] := ::Utf8( aCodes[ n ] )
   NEXT
   ::cDel := ::Utf8( GLYPH_DEL )
   ::cC1 := ::Utf8( GLYPH_C1 )
RETURN Self

// Whether a cell's text shows as it is: no control character (C0, DEL, C1), whose picture Glyph() gives.
METHOD Plain( cCell ) CLASS CellText
   LOCAL nFirst := Asc( cCell )
RETURN nFirst >= 32 .AND. nFirst != 127 .AND. nFirst != C1_LEAD

// A cell's text (its character in UTF-8, the mark after it, as TerminalDriver:Changes() gives it) as it shows: a
// control character as its picture, Chr( 0 ) as a blank.
METHOD Glyph( cCell ) CLASS CellText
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

// A cell's text as it shows: itself when Plain(), else its Glyph().
METHOD Shown( cCell ) CLASS CellText
RETURN IIf( ::Plain( cCell ), cCell, ::Glyph( cCell ) )

// A code point's UTF-8 bytes, whatever SET CODEPAGE says: the devices read and write UTF-8 (the runtime's conversions
// go to and from the program's codepage).
METHOD Utf8( nCode ) CLASS CellText
   DO CASE
   CASE nCode < 0x80
      RETURN Chr( nCode )
   CASE nCode < 0x800
      RETURN Chr( 0xC0 + BitShr( nCode, 6 ) ) + Chr( 0x80 + BitAnd( nCode, 0x3F ) )
   CASE nCode < 0x10000
      RETURN Chr( 0xE0 + BitShr( nCode, 12 ) ) + Chr( 0x80 + BitAnd( BitShr( nCode, 6 ), 0x3F ) ) + ;
         Chr( 0x80 + BitAnd( nCode, 0x3F ) )
   ENDCASE
RETURN Chr( 0xF0 + BitShr( nCode, 18 ) ) + Chr( 0x80 + BitAnd( BitShr( nCode, 12 ), 0x3F ) ) + ;
   Chr( 0x80 + BitAnd( BitShr( nCode, 6 ), 0x3F ) ) + Chr( 0x80 + BitAnd( nCode, 0x3F ) )

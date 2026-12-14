// JSON written and read back gives the same values: 40,000 doubles over the whole range of exponents (the shortest
// text reads back to the same double, and is no longer than 17 digits), integers at the limits of 64 bits signed and
// unsigned, every Unicode character in a string and every one of the Basic Multilingual Plane as a \u escape, every
// byte, large arrays and hashes (keys in their order), deep nesting, and objects of the Person class; under SET
// CODEPAGE CP850 strings convert to UTF-8 and back, a character the codepage has not becoming "?" as CPConvert()
// makes it.
PROCEDURE Main()
   LOCAL i, x, y, c, cAll, cEsc, a, h, nBad := 0, nLong := 0, nSame := 0
   FOR i := 1 TO 40000
      x := ( ( i * 7919 ) % 104729 + i / 7 ) * 10 ^ ( ( i % 617 ) - 320 )
      IF i % 3 == 0
         x := -x
      ENDIF
      c := JsonEncode( x )
      y := JsonDecode( c )
      IF ValType( y ) != "N" .OR. !( y == x ) .OR. !( JsonEncode( y ) == c )
         nBad++
      ENDIF
      IF Len( StrTran( StrTran( StrTran( Left( c, At( "e", c + "e" ) - 1 ), "-", "" ), ".", "" ), "0", "" ) ) > 17
         nLong++
      ENDIF
   NEXT
   ? "doubles:", nBad, nLong
   FOR EACH x IN { 0, 1, -1, 9223372036854775807, -9223372036854775807 - 1, 18446744073709551615U, 2 ^ 64, -2 ^ 63, ;
                   0.5, 1 / 3, 2 ^ -1074, 2 ^ 1023 * 1.9999999999999998, 1.1, 100, TenTo15(), 4503599627370497 * 1.0 }
      y := JsonDecode( JsonEncode( x ) )
      ? JsonEncode( x ), y == x, ValType( y )
   NEXT

   cAll := ""
   cEsc := '"'
   FOR i := 1 TO 0x10FFFF
      IF i < 0xD800 .OR. i > 0xDFFF
         cAll += CharChr( i )
         IF i <= 0xFFFF
            cEsc += "\u" + NumToHex( i )
         ENDIF
      ENDIF
   NEXT
   cEsc += '"'
   ? "characters:", Len( cAll ), JsonDecode( JsonEncode( cAll ) ) == cAll, Len( JsonEncode( cAll ) ) - Len( cAll )
   ? "escapes:", JsonDecode( cEsc ) == Left( cAll, At( CharChr( 0x10000 ), cAll ) - 1 )
   c := ""
   FOR i := 0 TO 255
      c += Chr( i )
   NEXT
   x := JsonDecode( JsonEncode( c ) )
   ? "bytes:", Left( x, 128 ) == Left( c, 128 ), CharLen( x ), CharAsc( SubStr( x, 129 ) ), Len( x )

   a := Array( 100000 )
   h := { => }
   FOR i := 1 TO Len( a )
      a[ i ] := IIF( i % 2 == 0, i * 3, "s" + LTrim( Str( i ) ) )
      h[ "k" + LTrim( Str( 100001 - i ) ) ] := { i, i / 4 }
   NEXT
   c := JsonEncode( { "a" => a, "h" => h } )
   x := JsonDecode( c )
   FOR i := 1 TO Len( a )
      IF !( x[ "a" ][ i ] == a[ i ] ) .OR. !( HKeyAt( x[ "h" ], i ) == HKeyAt( h, i ) ) .OR. ;
         !( HValueAt( x[ "h" ], i )[ 2 ] == i / 4 )
         nSame++
      ENDIF
   NEXT
   ? "large:", Len( c ), Len( x[ "a" ] ), Len( x[ "h" ] ), nSame, JsonEncode( x ) == c, ;
      JsonEncode( JsonDecode( JsonEncode( x, .T. ) ) ) == c
   x := {}
   y := x
   FOR i := 1 TO 511
      AAdd( y, { i } )
      y := ATail( y )
   NEXT
   c := JsonEncode( x )
   ? "deep:", Len( c ), JsonEncode( JsonDecode( c ) ) == c, JsonEncode( JsonDecode( JsonEncode( x, .T. ) ) ) == c

   x := Person():New()
   x:name := "Zé"
   x:born := SToD( "20011231" )
   x:tags := { 1, { "k" => "v" } }
   y := JsonDecode( JsonEncode( x ), Person():New() )
   ? "object:", JsonEncode( y ) == JsonEncode( x ), y:name, y:born, y:tags[ 2 ][ "k" ]

   SET CODEPAGE TO CP850
   c := Chr( 135 ) + Chr( 130 ) + "x" + Chr( 0xD5 )
   x := JsonEncode( c )
   ? "cp850:", Len( x ), x == CPConvert( '"' + c + '"', "CP850", "UTF8" ), JsonDecode( x ) == c
   x := JsonDecode( '"ç€😀\u00e9"' )
   ? "cp850 read:", Len( x ), x == CPConvert( "ç€😀é", "UTF8", "CP850" ), Asc( x ), SubStr( x, 2, 2 )
   SET CODEPAGE TO UTF8
RETURN

STATIC FUNCTION TenTo15()
RETURN 10 ^ 15

/* Four hexadecimal digits of n. */
STATIC FUNCTION NumToHex( n )
   LOCAL c := "", k
   FOR k := 1 TO 4
      c := SubStr( "0123456789ABCDEF", n % 16 + 1, 1 ) + c
      n := Int( n / 16 )
   NEXT
RETURN c

CLASS Person
   VAR name
   VAR born INIT CToD( "" )
   VAR tags
ENDCLASS

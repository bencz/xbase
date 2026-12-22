// JsonDecode(): every kind of value, numbers (integers of 64 bits, signed then unsigned, past them doubles; fractions
// and exponents as doubles with the decimals they show), strings with every escape, surrogate pairs and surrogates
// alone (U+FFFD), UTF-8 kept as it is, objects as hashes in the text's order, blanks of every kind, a byte order mark,
// nesting of 512 levels; and each error of strict RFC 8259 text with its byte, line and column: trailing commas,
// comments, single quotes, leading zeros, a bare point, control characters, bad escapes, bytes that are no UTF-8,
// duplicate keys, numbers past the doubles, text after the value, nesting past 512 levels (also 100000 of them, without
// a stack overflow), the arguments, and the handler's value as the result.
PROCEDURE Main()
   LOCAL x, c, h, i
   ? Show( "null" ), Show( "true" ), Show( "false" ), Show( " 0 " ), Show( "-0" ), Show( "42" ), Show( "-17" )
   ? Show( "9223372036854775807" ), Show( "-9223372036854775808" ), Show( "9223372036854775808" ), ;
      Show( "18446744073709551615" ), Show( "18446744073709551616" ), Show( "-9223372036854775809" )
   ? Show( "1.5" ), Show( "0.1" ), Show( "-2.50" ), Show( "3.0" ), Show( "1e3" ), Show( "1E+3" ), Show( "1.5e-3" ), ;
      Show( "12.5e1" ), Show( "-0.0" ), Show( "0e-5" )
   ? Show( "1e308" ), Show( "1.7976931348623157e308" ), Show( "5e-324" ), Show( "1e-400" ), ;
      Show( "123456789012345678901234567890" ), Show( "0.30000000000000004" ), Show( "100000000000000000000.0" )
   x := JsonDecode( "1.25" )
   ? x, Str( x, 10, 4 ), x * 2, JsonDecode( "1e2" ) + 1, JsonDecode( "2.5e-1" ), JsonDecode( "0.000001" ) * 1000000
   ? JsonDecode( "7" ), JsonDecode( "-7.50" ), JsonDecode( "12.5e1" ), JsonDecode( "1.5e-3" ), JsonDecode( "0e-5" ), ;
      JsonDecode( "123456789012" ), JsonDecode( "18446744073709551615" ), JsonDecode( "1e20" )
   ? Show( '""' ), Show( '"abc"' ), Show( '"a\"b\\c\/d"' ), Show( '"\b\f\n\r\t"' ), Show( '"\u0041\u00e7\u20AC"' )
   ? Show( '"\ud83d\ude00"' ), Show( '"\uD83D"' ), Show( '"\uDE00x"' ), Show( '"\ud83d\u0041"' ), Show( '"\u0000"' )
   ? Show( '"ação €😀"' ), Show( '"' + Chr( 127 ) + '"' ), Len( JsonDecode( '"\u0000\u0001"' ) )
   ? Show( "[]" ), Show( "{}" ), Show( "[ 1 , [ 2 , [ ] ] , { } ]" ), Show( ' { "b" : 1 , "a" : [ true ] } ' )
   ? Show( Chr( 9 ) + Chr( 10 ) + Chr( 13 ) + " [1," + Chr( 10 ) + "2]" + Chr( 13 ) + Chr( 10 ) )
   ? Show( Chr( 0xEF ) + Chr( 0xBB ) + Chr( 0xBF ) + "[1]" )
   h := JsonDecode( '{"z":1,"y":{"x":[1,2,{"w":null}]},"":"empty","Z":2}' )
   ? ValType( h ), Len( h ), HKeys( h )[ 1 ], HKeys( h )[ 2 ], HKeys( h )[ 4 ], h[ "y" ][ "x" ][ 3 ][ "w" ], h[ "" ], ;
      h[ "Z" ]
   c := ""
   FOR i := 1 TO 512
      c := "[" + c + "]"
   NEXT
   x := JsonDecode( c )
   FOR i := 1 TO 511
      x := x[ 1 ]
   NEXT
   ? "512 levels:", Len( x ), JsonEncode( JsonDecode( c ) ) == c

   ErrorBlock( {| e | QOut( "error:", e:subSystem, e:genCode, e:subCode, e:description, e:operation ), Break( e ) } )
   FOR EACH c IN { "", " ", "[1,]", '{"a":1,}', "[1 2]", '{"a" 1}', '{"a":1 "b":2}', "{1:2}", ;
                   "// c" + Chr( 10 ) + "1", ;
                   "/* c */ 1", "'a'", "01", "-", "-01", "1.", ".5", "1.e3", "1e", "1e+", "+1", "0x10", "NaN", ;
                   "Infinity", "-Infinity", "tru", "nul", "True", "[", "[1", '{"a":', '{"a"', '"abc', ;
                   '"a' + Chr( 10 ) + 'b"', '"a' + Chr( 0 ) + '"', '"\x"', '"\u12"', '"\u12G4"', '"\', ;
                   '"' + Chr( 0xFF ) + '"', '"' + Chr( 0xC3 ) + '"', '"' + Chr( 0xC0 ) + Chr( 0x80 ) + '"', ;
                   '"' + Chr( 0xED ) + Chr( 0xA0 ) + Chr( 0x80 ) + '"', ;
                   '"' + Chr( 0xF4 ) + Chr( 0x90 ) + Chr( 0x80 ) + Chr( 0x80 ) + '"', '{"a":1,"a":2}', ;
                   '{"a":{"b":1,"b":2}}', "1e400", "-1e400", "1 2", "[] x", ;
                   "{} {}", '[1]' + Chr( 0 ), Chr( 0xEF ) + Chr( 0xBB ) + "1", "[" + Chr( 10 ) + " 1," + Chr( 10 ) + ;
                   " ]", Replicate( "[", 513 ) + Replicate( "]", 513 ), Replicate( "[", 100000 ), ;
                   Replicate( '{"a":', 600 ) }
      BEGIN SEQUENCE
         ? "result:", JsonEncode( JsonDecode( c ) )
      END SEQUENCE
   NEXT
   FOR EACH c IN { {|| JsonDecode() }, {|| JsonDecode( 1 ) }, {|| JsonDecode( "1", "x" ) }, {|| JsonDecode( "1", 2 ) } }
      BEGIN SEQUENCE
         ? "result:", Eval( c )
      END SEQUENCE
   NEXT
   ErrorBlock( {| e | "substituted" } )
   ? JsonDecode( "[1,]" ), JsonDecode( "{" ), JsonDecode( 5 )
RETURN

/* The value read: its type, then as JsonEncode() writes it. */
STATIC FUNCTION Show( cText )
   LOCAL x := JsonDecode( cText )
RETURN ValType( x ) + ":" + JsonEncode( x )

// Unsigned integers (docs/runtime.md, Unsigned integers) as values: literals (decimal, hexadecimal, u), ValType() and
// ClassName(), how ?, Str(), StrZero() and Transform() show them (SET FIXED too), UInt64() and Int64() and their
// errors, the number functions that keep them (Abs, Int, Round, Floor, Ceiling, Max, Min) and the others, the bit
// operators and functions (an unsigned operand keeps its bits, >> is logical), hash keys (5U is 5), ASort() and
// AScan(), SWITCH, FOR, ++ and --, macros, Empty(), dates, a numeric field (its exact digits, read back as a number
// of its width is) and a .mem file (a number there is a double).
PROCEDURE Main()
   LOCAL u := 18446744073709551615U, v := 5U, i, a, h, n, d, cFile

   ? "literals:", u, v, 0xFFFFFFFFFFFFFFFFU == u, 0x10u, 9223372036854775808U, 0U
   ? "types:", ValType( u ), u:ClassName(), ValType( 0U ), Type( "u" ), Type( "1U" )
   ? "show:", Str( u ), "|" + Str( v ) + "|", Str( v, 3 ), Str( u, 25, 2 ), StrZero( v, 4 ), Str( u, 5 )
   ? "transform:", Transform( u, "99999999999999999999" ), Transform( v, "@B 9999" ), Transform( 12345U, "999,999" )
   SET FIXED ON
   ? "fixed:", v, Transform( v, "" )
   SET FIXED OFF
   ? "convert:", UInt64( -1 ) == u, Int64( u ), UInt64( 2.9 ), UInt64( -1.5 ) == u, Int64( 3U ), UInt64( 7 ), ;
     Int64( 9223372036854775808U ), UInt64( 18446744073709549568 )
   Try( {|| UInt64( "1" ) } )
   Try( {|| UInt64( 18446744073709551616 ) } )
   Try( {|| Int64( 9223372036854775808.0 ) } )
   Try( {|| &( "UInt64()" ) } )
   ? "functions:", Abs( u ), Int( u ), Round( v, 2 ), Round( u, 0 ) == u, Floor( v ), Ceiling( v ), ;
     Max( u, 18446744073709551614U ), Min( u, 18446744073709551614U ), Max( -1, 0U ), Min( -1, 0U ), Sign( v )
   ? "functions:", Sqrt( 16U ), Mod( 7U, 3 ), Round( 1234U, -2 ), Str( Val( "18446744073709551615" ), 25 )
   ? "bits:", u & 0xFFU, BitAnd( u, 255 ), u >> 60, BitShr( u, 60 ), -1 >> 60, 1U << 63, ~v, BitNot( v ), ;
     u ^^ 1, BitXor( 1, 3U ), ValType( u & 1 ) + IIf( IsUnsigned( u & 1 ), "u", "" ), ;
     IIf( IsUnsigned( 3 << 1U ), "u", "i" )
   i := 0U
   i--
   ? "step:", i, ++i, i++, i
   a := { 3U, 1, u, 2.5, 18446744073709551614U, -7 }
   ASort( a )
   ? "sort:"
   AEval( a, {| x | QQOut( "", x ) } )
   ? "scan:", AScan( a, 3 ), AScan( a, 18446744073709551614U ), AScan( a, 1U )
   h := { 5 => "five", u => "max", 9223372036854775808.0 => "two63" }
   ? "hash:", h[ 5U ], h[ u ], h[ 9223372036854775808U ], 5U $ h, 6U $ h, Len( h )
   h[ 5U ] := "five again"
   ? "hash:", h[ 5 ], Len( h )
   SWITCH v
   CASE 4
      ? "switch: four"
   CASE 5U
      ? "switch: five"
   ENDSWITCH
   Try( {|| SwitchOn( u ) } )
   ? "for:"
   FOR i := 1U TO 3U
      ?? "", i
   NEXT
   FOR i := 18446744073709551613U TO 18446744073709551614U
      ?? "", i
   NEXT
   FOR i := 3U TO 1U STEP -1
      ?? "", i
   NEXT
   PRIVATE pu := u
   n := "pu"
   ? "macro:", &( "7U + 1U" ), &( "0xFFFFFFFFFFFFFFFFU" ), &( "18446744073709551615u" ) == u, &( n ) == u, ;
     ValType( &( "1U" ) ), Type( "18446744073709551616U" )
   ? "empty:", Empty( 0U ), Empty( v ), Empty( u )
   d := SToD( "20240101" )
   ? "dates:", d + 31U, d - 1U
   ? "array index:", { "a", "b", "c" }[ 2U ], SubStr( "abcdef", 3U, 2U ), Space( 3U ) + "|"
   cFile := "unsigned_values"
   dbCreate( cFile, { { "N", "N", 20, 0 } } )
   USE ( cFile ) NEW
   APPEND BLANK
   FIELD->N := 12345678901234567890U
   ? "field:", FIELD->N, IsUnsigned( FIELD->N )
   CLOSE
   ?? "", "12345678901234567890" $ MemoRead( cFile + ".dbf" )
   FErase( cFile + ".dbf" )
   PRIVATE pn := 4096U
   SAVE ALL LIKE pn TO ( cFile )
   pn := NIL
   RESTORE FROM ( cFile ) ADDITIVE
   ? "mem:", pn, IsUnsigned( pn )
   FErase( cFile + ".mem" )
   More()
RETURN

// Max() and Min() of integers past 2^53 compared exactly, compiled (inline) as by a macro; a variable that turns from an
// integer into an unsigned one in a loop; a NaN against an unsigned one; LOCALs declared AS UNSIGNED; the order of a
// hash's keys of each kind of number; a bit function of a double and an unsigned one.
STATIC PROCEDURE More()
   LOCAL s := 0, i, nNaN := 10 ^ 400 - 10 ^ 400, h, aKeys
   LOCAL t AS UNSIGNED := 0U, w AS UNSIGNED
   ? "max:", Max( 9007199254740992, 9007199254740993 ), &( "Max( 9007199254740992, 9007199254740993 )" ), ;
     Min( 9007199254740993, 9007199254740992 ), &( "Min( 9007199254740993, 9007199254740992 )" )
   FOR i := 1 TO 3
      s := s + 1U
   NEXT
   ?? " loop:", s, IsUnsigned( s )
   FOR i := 1 TO 2
      s += 18446744073709551615U
   NEXT
   ?? "", s
   ? "nan:", 5U < nNaN, 5U > nNaN, 5U = nNaN, 5U != nNaN, nNaN < 5U
   FOR i := 1 TO 4
      t += 5U
   NEXT
   w := t * 2
   ?? " as unsigned:", t, w, IsUnsigned( w )
   h := { 3 => "c", 18446744073709551615U => "max", 1.5 => "d", -1 => "neg", 2U => "b" }
   HSort( h )
   aKeys := HKeys( h )
   ? "hash order:"
   AEval( aKeys, {| k | QQOut( "", k ) } )
   ? "bits:", BitAnd( 2.5, 3U ), IsUnsigned( BitAnd( 2.5, 3U ) ), BitShl( 1, 63 ), BitShl( 1U, 63 )
RETURN

STATIC FUNCTION SwitchOn( x )
   SWITCH x
   CASE 1
      RETURN 1
   ENDSWITCH
RETURN 0

STATIC PROCEDURE Try( bCall )
   LOCAL e
   BEGIN SEQUENCE WITH {| oErr | Break( oErr ) }
      ? "  no error:", Eval( bCall )
   RECOVER USING e
      ? " ", e:genCode, e:subCode, e:operation, e:description
   END SEQUENCE
RETURN

// Unsigned: 0 times it, less 1, wraps.
STATIC FUNCTION IsUnsigned( x )
RETURN ValType( x ) == "N" .AND. x * 0 - 1 > 0

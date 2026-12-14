// JsonEncode(): every kind of value, numbers in their shortest form that reads back (integers exact, the unsigned 64
// bits, doubles with a point or an exponent always), every escape of a string, UTF-8 as it is and a byte that is no
// UTF-8 as U+FFFD, dates, hashes with string, number and date keys, nested and empty containers, the pretty form, and
// each error: a codeblock, a function reference, a pointer, an infinity and a NaN, a date past 9999, a value inside
// itself (array, hash, object), nesting past 512 levels, a wrong second argument, a number or date key whose name a
// string key of the hash has too, and the handler's value as the result.
PROCEDURE Main()
   LOCAL x, a, h, i, n
   ? JsonEncode( NIL ), JsonEncode(), JsonEncode( .T. ), JsonEncode( .F. )
   ? JsonEncode( 0 ), JsonEncode( -1 ), JsonEncode( 42 ), JsonEncode( 9223372036854775807 ), ;
      JsonEncode( -9223372036854775807 - 1 )
   ? JsonEncode( 0U ), JsonEncode( 18446744073709551615U ), JsonEncode( UInt64( -2 ) )
   ? JsonEncode( 0.1 ), JsonEncode( 1.5 ), JsonEncode( 123456.789 ), JsonEncode( 0.1 + 0.2 ), JsonEncode( 1 / 3 )
   ? JsonEncode( 2 / 3 ), JsonEncode( 100.25 ), JsonEncode( -2.5 ), JsonEncode( 3.0 ), JsonEncode( 10 / 4 )
   x := 0.0
   ? JsonEncode( x ), JsonEncode( -x ), JsonEncode( 2 ^ 53 ), JsonEncode( 2 ^ 53 + 2 ), JsonEncode( 2 ^ 63 )
   ? JsonEncode( 10 ^ 20 ), JsonEncode( 10 ^ 21 ), JsonEncode( 10 ^ 22 ), JsonEncode( 10 ^ 300 ), ;
      JsonEncode( 10 ^ -300 )
   ? JsonEncode( 10 ^ -6 ), JsonEncode( 10 ^ -7 ), JsonEncode( 1.5 * 10 ^ -7 ), JsonEncode( 2 ^ -1074 ), ;
      JsonEncode( 2 ^ -1022 )
   ? JsonEncode( ( 2 - 2 ^ -52 ) * 2 ^ 1023 ), JsonEncode( 2 ^ 1023 ), JsonEncode( Tiny() ), JsonEncode( Pi() )
   ? JsonEncode( 1 / 10 ^ 5 ), JsonEncode( 123456789012345678 * 1.0 ), JsonEncode( 0.000123 ), ;
      JsonEncode( TenToMinus5() )
   ? JsonEncode( "" ), JsonEncode( "abc" ), JsonEncode( 'say "hi"' ), JsonEncode( "back\slash" ), JsonEncode( "a/b" )
   ? JsonEncode( Chr( 8 ) + Chr( 12 ) + Chr( 10 ) + Chr( 13 ) + Chr( 9 ) ), ;
      JsonEncode( Chr( 0 ) + Chr( 1 ) + Chr( 31 ) )
   ? JsonEncode( Chr( 127 ) ), JsonEncode( "ação €" ), JsonEncode( "😀" ), JsonEncode( "a" + Chr( 255 ) + "b" ), ;
      JsonEncode( Chr( 0xC3 ) ), JsonEncode( Chr( 0xED ) + Chr( 0xA0 ) + Chr( 0x80 ) ), JsonEncode( "�" )
   ? JsonEncode( SToD( "20240229" ) ), JsonEncode( SToD( "00010101" ) ), JsonEncode( CToD( "" ) ), ;
      JsonEncode( { SToD( "99991231" ) } )
   ? JsonEncode( {} ), JsonEncode( { => } ), JsonEncode( { 1, "a", .T., NIL, { 2, { 3 } }, { "k" => { } } } )
   ? JsonEncode( { "b" => 1, "a" => 2, "c" => { "x" => NIL } } )
   ? JsonEncode( { 1 => "one", 2.5 => "x", -3 => "m", SToD( "20240101" ) => "d", CToD( "" ) => "e" } )
   h := { "a" => 1, "b" => 2, "c" => 3 }
   HDel( h, "b" )
   ? JsonEncode( h ), JsonEncode( Array( 3 ) ), JsonEncode( AFill( Array( 3 ), 7 ) ), JsonEncode( { .T., .F. } )
   ? JsonEncode( { "list" => { 1, 2 }, "empty" => {}, "none" => { => }, "deep" => { "k" => { 1 } } }, .T. )
   ? JsonEncode( {}, .T. ), JsonEncode( 5, .T. ), JsonEncode( { 1 }, .F. ), JsonEncode( { 1 }, NIL )
   a := { 1 }
   ? JsonEncode( { a, a, { "same" => a } } )
   n := {}
   FOR i := 1 TO 511
      n := { n }
   NEXT
   ? Len( JsonEncode( n ) )

   ErrorBlock( {| e | QOut( "error:", e:subSystem, e:genCode, e:subCode, e:description, e:operation, ;
      ValType( e:args ) ), Break( e ) } )
   a := { 1 }
   AAdd( a, a )
   h := { "k" => 1 }
   h[ "self" ] := { h }
   x := Node():New()
   x:next := Node():New()
   x:next:next := x
   FOR EACH i IN { {|| JsonEncode( {|| 1 } ) }, {|| JsonEncode( { 1, { "b" => {|| 2 } } } ) }, ;
                   {|| JsonEncode( @Main() ) }, {|| JsonEncode( Log( 0 ) ) }, {|| JsonEncode( { ASin( 2 ) } ) }, ;
                   {|| JsonEncode( { Log( 0 ) => 1 } ) }, {|| JsonEncode( SToD( "99991231" ) + 1 ) }, ;
                   {|| JsonEncode( a ) }, {|| JsonEncode( h ) }, {|| JsonEncode( x ) }, {|| JsonEncode( { n } ) }, ;
                   {|| JsonEncode( 1, "yes" ) }, {|| JsonEncode( 1, 1 ) }, ;
                   {|| JsonEncode( { 1 => "a", "2" => "b", 2.5 => "c", "2.50" => "d" } ) }, ;
                   {|| JsonEncode( { 1 => "a", "1" => "b" } ) }, {|| JsonEncode( { "2.5" => 1, 2.5 => 2 } ) }, ;
                   {|| JsonEncode( { CToD( "" ) => 1, "" => 2 } ) }, ;
                   {|| JsonEncode( { SToD( "20240101" ) => 1, "2024-01-01" => 2 } ) } }
      BEGIN SEQUENCE
         ? "result:", Eval( i )
      END SEQUENCE
   NEXT
   ErrorBlock( {| e | "substituted " + e:description } )
   ? JsonEncode( {|| 1 } )
   ? JsonEncode( { 1, { 2, {|| 3 } } } )
RETURN

STATIC FUNCTION Tiny()
RETURN 2 ^ -1073 + 2 ^ -1074

STATIC FUNCTION TenToMinus5()
RETURN 0.00001

CLASS Node
   VAR next
   VAR value INIT 1
ENDCLASS

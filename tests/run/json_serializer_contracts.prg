// JsonSerializer's contracts: properties (an EXPORTED ACCESS written by its value, read through its ASSIGN, read only
// without one, attributes on the ACCESS, a property over an inherited variable, order: variables by slot, then
// properties); a STATIC CLASS a member's type names made when reading (in ARRAY OF and alternatives too); converters of
// an object held by an untyped member and of Deserialize's object target, which write a non-hash (the round trip keeps
// the object); contracts kept by the options across calls (the same converter object each time; the options change no
// more once used, so a new policy takes new options); JSONPath of keys that are no words; objects of the runtime's own
// classes (a C structure's, an Error) with no JSON form; INTEGER and UNSIGNED members at their limits and beyond 2^53
// without a digit lost, only from numbers written as integers ("-0" too, not 2.0 nor 1e2), beyond them a mismatch;
// negative zero, kept by a DOUBLE from "-0"; an attribute's codeblock that reads a file STATIC.
#include "json.ch"
#include "reflect.ch"

STATIC s_nLimit := 3

CLASS Account
   EXPORTED:
   VAR Id INIT 1
   ATTRIBUTE JsonName( "who" )
   ACCESS Owner INLINE ::cOwner
   ASSIGN Owner( c ) INLINE ::cOwner := Upper( c )
   ACCESS Balance AS NUMERIC INLINE ::nCents / 100
   ATTRIBUTE JsonIgnore()
   ACCESS Hidden INLINE "never"
   ATTRIBUTE JsonRequired()
   ACCESS Code AS INTEGER INLINE ::nCode
   ASSIGN Code( n ) INLINE ::nCode := n
   ACCESS Pair( n ) INLINE n
   VAR Tail INIT "t"
   HIDDEN:
   VAR cOwner INIT "ana"
   VAR nCents INIT 1250
   VAR nCode INIT 7
ENDCLASS

CLASS Savings INHERIT Account
   EXPORTED:
   ACCESS Id INLINE 99
ENDCLASS

STATIC CLASS Part
   EXPORTED:
   VAR Code AS CHARACTER
ENDCLASS

CLASS Order
   EXPORTED:
   VAR Main AS CLASS Part
   VAR Parts AS ARRAY OF CLASS Part
   VAR Either AS NUMERIC|CLASS Part
ENDCLASS

CLASS Point
   EXPORTED:
   ATTRIBUTE JsonIgnore()
   VAR Made INIT 0
   VAR x INIT 0
   VAR y INIT 0
ENDCLASS

ATTRIBUTE JsonConverter( "PairConverter" )
CLASS Pair
   EXPORTED:
   VAR a INIT 0
   VAR b INIT 0
ENDCLASS

CLASS Holder
   EXPORTED:
   VAR Spot
   VAR Couple
ENDCLASS

// Writes a point as "x,y" and reads it back.
CLASS PointConverter
   EXPORTED:
   VAR Writes INIT 0
   METHOD Write( o, oOptions )
   METHOD Read( x, cType, oOptions )
ENDCLASS

METHOD Write( o, oOptions ) CLASS PointConverter
   ::Writes++
RETURN LTrim( Str( o:x ) ) + "," + LTrim( Str( o:y ) )

METHOD Read( x, cType, oOptions ) CLASS PointConverter
   LOCAL o := Point(), aParts := x:Split( "," )
   o:Made := cType
   o:x := Val( aParts[ 1 ] )
   o:y := Val( aParts[ 2 ] )
RETURN o

// Writes a pair as [a, b, n], n the count of its writes: one object per options and class, kept with the contract.
CLASS PairConverter
   EXPORTED:
   VAR Calls INIT 0
   METHOD Write( o, oOptions ) INLINE ::Calls++, { o:a, o:b, ::Calls }
   METHOD Read( x, cType, oOptions )
ENDCLASS

METHOD Read( x, cType, oOptions ) CLASS PairConverter
   LOCAL o := Pair()
   o:a := x[ 1 ]
   o:b := x[ 2 ]
RETURN o

CLASS Numbers
   EXPORTED:
   VAR Signed AS INTEGER
   VAR Plain AS UNSIGNED
   VAR Real AS DOUBLE
   VAR Any AS NUMERIC
ENDCLASS

CLASS Odd
   EXPORTED:
   VAR Map AS HASH
   VAR Kid AS CLASS Odd
ENDCLASS

STRUCTURE CPoint
   x AS INT32
   y AS INT32
ENDSTRUCTURE

CLASS Checked
   EXPORTED:
   ATTRIBUTE Check( {| n | n <= s_nLimit } )
   VAR Value INIT 2
ENDCLASS

PROCEDURE Main()
   LOCAL oS := JsonSerializer(), oOpt := JsonSerializerOptions(), o, x, oConverter, oHolder, oPoint

   ? "properties:"
   o := Account()
   ? oS:Serialize( o )
   o := oS:Deserialize( '{"Id":5,"who":"bea","Balance":99,"Hidden":"h","Code":3,"Pair":1,"Tail":"u"}', "Account" )
   ? o:Id, o:Owner, o:Balance, o:Code, o:Tail
   Try( {|| oS:Deserialize( '{"Id":5}', "Account" ) } )
   ? oS:Serialize( Savings() )
   o := oS:Deserialize( '{"Id":5,"who":"eva","Code":4}', "Savings" )
   ? o:Id, o:Owner, o:Code
   oOpt:PropertyNamingPolicy := JSON_NAMING_CAMEL
   ? oS:Serialize( Account(), oOpt )

   ? "a STATIC CLASS of the member's module:"
   o := oS:Deserialize( '{"Main":{"Code":"m"},"Parts":[{"Code":"a"},{"Code":"b"}],"Either":{"Code":"e"}}', "Order" )
   ? o:Main:ClassName(), o:Main:Code, Len( o:Parts ), o:Parts[ 2 ]:Code, o:Either:Code, oS:Serialize( o )
   Try( {|| oS:Deserialize( '{"Code":"x"}', "Part" ) } )
   Try( {|| oS:Deserialize( '{"Code":"x"}', "CLASS Part" ) } )

   ? "converters of held objects:"
   oConverter := PointConverter()
   oOpt := JsonSerializerOptions():AddConverter( "Point", oConverter )
   oHolder := Holder()
   oHolder:Spot := Point()
   oHolder:Spot:x := 1
   oHolder:Spot:y := 2
   oHolder:Couple := Pair()
   oHolder:Couple:a := 3
   oHolder:Couple:b := 4
   x := oS:Serialize( oHolder, oOpt )
   ? x
   o := Holder()
   o:Spot := Point()
   o:Couple := Pair()
   o := oS:Deserialize( x, o, oOpt )
   ? o:Spot:ClassName(), o:Spot:x, o:Spot:y, o:Spot:Made, o:Couple:ClassName(), o:Couple:a, o:Couple:b
   oPoint := oS:Deserialize( '"5,6"', Point(), oOpt )
   ? oPoint:ClassName(), oPoint:x, oPoint:y, oPoint:Made
   o := oS:Deserialize( '[7,8]', Pair() )
   ? o:ClassName(), o:a, o:b
   o := Holder()
   o:Spot := Point()
   o := oS:Deserialize( '{"Spot":"9,9"}', o )
   ? ValType( o:Spot ), o:Spot

   ? "contracts kept by the options:"
   oOpt := JsonSerializerOptions()
   ? oS:Serialize( Pair(), oOpt ), oS:Serialize( Pair(), oOpt ), oS:Serialize( Account(), oOpt )
   Try( {|| oOpt:PropertyNamingPolicy := JSON_NAMING_UPPER } ) // used: they change no more
   ? oS:Serialize( Account(), oOpt )
   oOpt := JsonSerializerOptions()
   oOpt:PropertyNamingPolicy := JSON_NAMING_UPPER
   ? oS:Serialize( Account(), oOpt )
   oOpt := JsonSerializerOptions()
   oOpt:PropertyNamingPolicy := {| c | "_" + c }
   ? oS:Serialize( Point(), oOpt )
   oOpt := JsonSerializerOptions()
   oOpt:PropertyNamingPolicy := {| c | "-" + c }
   ? oS:Serialize( Point(), oOpt )
   ? oS:Serialize( Pair(), oOpt ), oS:Serialize( { Pair(), Pair() }, oOpt )
   ? oS:Serialize( Pair(), JsonSerializerOptions() ), oS:Serialize( Pair(), JsonSerializerOptions() )
   ? oConverter:Writes, ;
     oS:Serialize( { Point(), Point() }, JsonSerializerOptions():AddConverter( "POINT", oConverter ) )
   ? oConverter:Writes

   ? "paths:"
   oOpt := JsonSerializerOptions()
   oOpt:UnmappedMemberHandling := JSON_UNMAPPED_DISALLOW
   Try( {|| oS:Deserialize( '{"Kid":{"a.b":1}}', "Odd", oOpt ) } )
   Try( {|| oS:Deserialize( '{"Kid":{"":1}}', "Odd", oOpt ) } )
   Try( {|| oS:Deserialize( '{"Kid":{"_ok9":1}}', "Odd", oOpt ) } )
   Try( {|| oS:Deserialize( '{"Kid":{"Kid":{"Map":1}}}', "Odd" ) } )
   Try( {|| oS:Serialize( { "a.b" => { "two words" => { 'say "hi"' => { "x_1" => { "1st" => {| | 1 } } } } } } ) } )

   ? "runtime classes:"
   Try( {|| oS:Serialize( CPoint() ) } )
   Try( {|| oS:Serialize( { "e" => ErrorNew() } ) } )
   Try( {|| oS:Deserialize( '{}', ErrorNew() ) } )
   oOpt := JsonSerializerOptions():AddConverter( "CPOINT", PointConverter() )
   ? oS:Serialize( { CPoint() }, oOpt )

   ? "numbers:"
   FOR EACH x IN { '{"Signed":9223372036854775807,"Plain":18446744073709551615}', ;
                   '{"Signed":-9223372036854775808,"Plain":0}', ;
                   '{"Signed":9007199254740993,"Plain":9223372036854775808}', ;
                   '{"Signed":-0,"Plain":-0,"Real":-0.0,"Any":-0.0}' }
      o := oS:Deserialize( x, "Numbers" )
      ? oS:Serialize( o ), Str( o:Signed, 21 ), Str( o:Plain, 21 )
   NEXT
   FOR EACH x IN { '{"Signed":9223372036854775808}', '{"Signed":-9223372036854775809}', ;
                   '{"Signed":1e19}', '{"Signed":9007199254740992.0}', '{"Signed":9007199254740994.0}', ;
                   '{"Signed":-9007199254740994.0}', '{"Signed":2.5}', '{"Plain":18446744073709551616}', ;
                   '{"Plain":-1}', '{"Plain":3.0}', '{"Plain":1e16}', '{"Signed":9007199254740993.0}', ;
                   '{"Signed":2.0000000000000001}', '{"Signed":4503599627370496.5}', '{"Signed":2.0}', ;
                   '{"Signed":1e2}', '{"Signed":-0.0}', '{"Signed":-0e0}', '{"Plain":-0.0}', '{"Plain":0e0}' }
      Try( {|| QOut( oS:Serialize( oS:Deserialize( x, "Numbers" ) ) ) } )
   NEXT
   ? oS:Serialize( -0.0 ), oS:Serialize( { -0.0, 0.0, -0 } ), oS:Serialize( oS:Deserialize( "-0.0", "DOUBLE" ) )
   ? "-0 read:", oS:Serialize( { oS:Deserialize( "-0", "DOUBLE" ), oS:Deserialize( "-0", "NUMERIC" ), ;
     oS:Deserialize( "-0", "INTEGER" ), oS:Deserialize( "-0", "UNSIGNED" ), oS:Deserialize( "[-0]", NIL ), ;
     oS:Deserialize( "0", "DOUBLE" ), oS:Deserialize( "-0e0", "DOUBLE" ) } ), JsonEncode( JsonDecode( "[-0]" ) )
   ? "alternatives:", oS:Serialize( { oS:Deserialize( "2.0", "INTEGER|DOUBLE" ), ;
     oS:Deserialize( "2", "INTEGER|DOUBLE" ), ;
     oS:Deserialize( "-0", "INTEGER|DOUBLE" ), oS:Deserialize( "2.5", "UNSIGNED|CHARACTER|DOUBLE" ) } )
   Try( {|| oS:Deserialize( "2.0", "INTEGER|CHARACTER" ) } )
   oOpt := JsonSerializerOptions()
   oOpt:NumberHandling := JSON_NUMBERS_READ_STRING
   ? "strings:", oS:Serialize( { oS:Deserialize( '"-0"', "INTEGER", oOpt ), oS:Deserialize( '"-0"', "DOUBLE", oOpt ), ;
     oS:Deserialize( '"12"', "UNSIGNED", oOpt ), oS:Deserialize( '"2.0"', "DOUBLE", oOpt ) } )
   Try( {|| oS:Deserialize( '"2.0"', "INTEGER", oOpt ) } )
   Try( {|| oS:Deserialize( '"1e2"', "UNSIGNED", oOpt ) } )

   ? "an attribute's codeblock:"
   x := ObjAttributes( Checked(), "Value" )[ 1 ]
   ? x[ ATTRIBUTE_NAME ], Eval( x[ ATTRIBUTE_ARGS ][ 1 ], 3 ), Eval( x[ ATTRIBUTE_ARGS ][ 1 ], 4 )
   s_nLimit := 10
   ? Eval( x[ ATTRIBUTE_ARGS ][ 1 ], 4 ), oS:Serialize( Checked() )
RETURN

STATIC PROCEDURE Try( bWork )
   LOCAL e
   TRY
      ? "no error:", ValType( Eval( bWork ) )
   CATCH e
      ? e:subSystem, LTrim( Str( e:subCode ) ), LTrim( Str( e:genCode ) ), e:operation, "|", e:description
   END
RETURN

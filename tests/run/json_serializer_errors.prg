// JsonSerializer's errors (json.ch: subcodes 9065 and 9066), each caught with its subsystem, subcode, generic code,
// operation and description (the path of the value at hand at its end): values JSON has no form for, values that
// contain themselves (an array, a hash, an object, through another object), MaxDepth both ways, a missing
// JsonRequired member, an unmapped key with JSON_UNMAPPED_DISALLOW, every type mismatch, a date that is no date, a
// class that cannot be made, bad attributes (JsonName, JsonIgnore, JsonConverter, two members of one JSON name), bad
// options of every kind, bad arguments, a function reference that gives no object, the text's own errors
// (JsonDecode's); an error handler that substitutes a value (the method's result); and a converter's own error.
#include "json.ch"

CLASS Item
   EXPORTED:
   ATTRIBUTE JsonRequired()
   VAR Id AS INTEGER
   VAR Count AS UNSIGNED
   VAR Ratio AS DOUBLE
   VAR Name AS CHARACTER
   VAR Flag AS LOGICAL
   VAR Day AS DATE
   VAR Child AS CLASS Item
   VAR Kids AS ARRAY OF CLASS Item
   VAR Map AS HASH
   VAR Either AS NUMERIC|CHARACTER
   VAR Rule AS CODEBLOCK
   VAR Lost AS CLASS NoSuchClass
ENDCLASS

CLASS BadName
   EXPORTED:
   ATTRIBUTE JsonName( 5 )
   VAR x
ENDCLASS

CLASS BadIgnore
   EXPORTED:
   ATTRIBUTE JsonIgnore( 9 )
   VAR x
ENDCLASS

CLASS BadConverter
   EXPORTED:
   ATTRIBUTE JsonConverter( "NoSuchConverter" )
   VAR x
ENDCLASS

CLASS TwoNames
   EXPORTED:
   ATTRIBUTE JsonName( "y" )
   VAR x
   VAR y
ENDCLASS

CLASS Node
   EXPORTED:
   VAR Next
ENDCLASS

CLASS Failing
   EXPORTED:
   METHOD Write( x, oOptions ) INLINE x / "a"
   METHOD Read( x, cType, oOptions ) INLINE x
ENDCLASS

FUNCTION NoObject()
RETURN 5

PROCEDURE Main()
   LOCAL oS := JsonSerializer(), oOpt, a, h, n, m, b, x
   LOCAL fnNoObject := @NoObject()

   ? "serialize:"
   Try( {|| oS:Serialize( {| | 1 } ) } )
   Try( {|| oS:Serialize( { 1, { "k" => @NoObject() } } ) } )
   a := { 1 }
   AAdd( a, a )
   Try( {|| oS:Serialize( a ) } )
   h := { "a" => 1 }
   h[ "self" ] := { h }
   Try( {|| oS:Serialize( h ) } )
   n := Node()
   m := Node()
   n:Next := { m }
   m:Next := { "back" => n }
   Try( {|| oS:Serialize( n ) } )
   oOpt := JsonSerializerOptions()
   oOpt:MaxDepth := 2
   Try( {|| oS:Serialize( { { { 1 } } }, oOpt ) } )
   Try( {|| oS:Serialize( BadName() ) } )
   Try( {|| oS:Serialize( BadIgnore() ) } )
   Try( {|| oS:Serialize( BadConverter() ) } )
   Try( {|| oS:Serialize( TwoNames() ) } )
   Try( {|| oS:Serialize( { "x" => Node():New() }, JsonSerializerOptions():AddConverter( "NODE", Failing() ) ) } )

   ? "options:"
   FOR EACH b IN { {| o | o:PropertyNamingPolicy := 99 }, {| o | o:PropertyNamingPolicy := {| c | 1 } }, ;
                   {| o | o:DefaultIgnoreCondition := JSON_IGNORE_ALWAYS }, {| o | o:DefaultIgnoreCondition := "x" }, ;
                   {| o | o:NumberHandling := 4 }, {| o | o:NumberHandling := NIL }, ;
                   {| o | o:UnmappedMemberHandling := 2 }, {| o | o:MaxDepth := 0 }, {| o | o:MaxDepth := "1" }, ;
                   {| o | o:Converters := {} }, {| o | o:WriteIndented := 1 }, ;
                   {| o | o:PropertyNameCaseInsensitive := NIL } }
      oOpt := JsonSerializerOptions()
      Eval( b, oOpt )
      Try( {|| oS:Serialize( Node(), oOpt ) } )
   NEXT
   Try( {|| oS:Serialize( 1, "options" ) } )
   Try( {|| oS:Serialize( 1, ErrorNew() ) } )
   Try( {|| JsonSerializerOptions():AddConverter( 1, Failing() ) } )
   Try( {|| JsonSerializerOptions():AddConverter( "X", "converter" ) } )

   ? "deserialize:"
   Try( {|| oS:Deserialize( '{"Count":1}', "Item" ) } )
   oOpt := JsonSerializerOptions()
   oOpt:UnmappedMemberHandling := JSON_UNMAPPED_DISALLOW
   Try( {|| oS:Deserialize( '{"Id":1,"Child":{"Id":2,"Extra":0}}', "Item", oOpt ) } )
   oOpt := JsonSerializerOptions()
   oOpt:MaxDepth := 2
   Try( {|| oS:Deserialize( '{"Id":1,"Child":{"Id":2,"Kids":[]}}', "Item", oOpt ) } )
   FOR EACH x IN { '{"Id":1.5}', '{"Id":"1"}', '{"Id":true}', '{"Count":-2}', '{"Count":0.5}', '{"Ratio":"x"}', ;
                   '{"Name":1}', '{"Name":[]}', '{"Flag":0}', '{"Day":20240101}', '{"Day":"2024-13-01"}', ;
                   '{"Day":"01/02/2024"}', '{"Child":[]}', '{"Child":1}', '{"Kids":{}}', '{"Kids":[1]}', ;
                   '{"Kids":[{"Id":1},{"Id":2,"Kids":[{"Name":false}]}]}', '{"Map":[]}', '{"Either":{}}', ;
                   '{"Rule":"x"}', '{"Lost":{}}' }
      Try( {|| oS:Deserialize( IIF( Left( x, 6 ) == '{"Id":', x, '{"Id":0,' + SubStr( x, 2 ) ), "Item" ) } )
   NEXT
   Try( {|| oS:Deserialize( '[1]', "Item" ) } )
   Try( {|| oS:Deserialize( '{}', "NoSuchClass" ) } )
   Try( {|| oS:Deserialize( '{}', "IShapeless" ) } )
   Try( {|| oS:Deserialize( '[1,"a"]', "ARRAY OF INTEGER" ) } )
   Try( {|| oS:Deserialize( '1', Node() ) } )
   Try( {|| oS:Deserialize( '{}', fnNoObject ) } )
   Try( {|| oS:Deserialize( 1, "Item" ) } )
   Try( {|| oS:Deserialize( '{}', 5 ) } )
   Try( {|| oS:Deserialize( '{"Id":', "Item" ) } )
   Try( {|| oS:Deserialize( '{"x":1}', BadName() ) } )

   ? "substituted:"
   b := ErrorBlock( {| e | IIF( e:subCode == JSON_ERROR_SERIALIZE, "[none]", -1 ) } )
   ? oS:Serialize( a ), oS:Deserialize( '{"Count":1}', "Item" )
   ErrorBlock( b )
RETURN

STATIC PROCEDURE Try( bWork )
   LOCAL e
   TRY
      ? "no error:", ValType( Eval( bWork ) )
   CATCH e
      ? e:subSystem, LTrim( Str( e:subCode ) ), LTrim( Str( e:genCode ) ), e:operation, "|", e:description
   END
RETURN

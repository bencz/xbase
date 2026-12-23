// JSON through HttpJson (docs/libraries.md#xbws), the one place xbws chooses its serializer: every value written as
// JsonSerializer writes it (JsonName, JsonIgnore, an ACCESS property, the declared names), an object anywhere inside
// (the object itself, an array or a hash of them, one deep in hashes and arrays) by the serializer, a plain value in
// one walk (__JsonEncodePlain()) with the serializer's text (keys that are numbers and dates, dates) and its MaxDepth
// (64 levels written, 65 a 500); a request's Json() of a class's name, of a type's form and into an object, the
// client's errors (400: a JsonRequired member missing, JSON of another type than the target's, text that is no JSON)
// and the program's (500, reported: a class that does not exist, a bad attribute, a declared type JSON has no value
// of, a converter's own error, its own JsonDecode() of bad text, a Break() value); the client's Json() of a target,
// and its error.
#include "json.ch"

CLASS Pet
   EXPORTED:
   ATTRIBUTE JsonName( "name" ), JsonRequired()
   VAR Name AS CHARACTER INIT ""
   VAR Age AS INTEGER INIT 0
   ATTRIBUTE JsonIgnore()
   VAR Secret INIT "s3"
   ACCESS Label INLINE ::Name + "/" + LTrim( Str( ::Age ) )
   METHOD Init( cName, nAge )
ENDCLASS

METHOD Init( cName, nAge ) CLASS Pet
   IF cName != NIL
      ::Name := cName
      ::Age := nAge
   ENDIF
RETURN Self

// A member whose JSON name is no name: the program's error.
CLASS BadName
   EXPORTED:
   ATTRIBUTE JsonName( 1 )
   VAR Name
ENDCLASS

// A member of a type JSON has no value of: the declaration's mistake.
CLASS Ruled
   EXPORTED:
   VAR Rule AS CODEBLOCK
ENDCLASS

// A converter that fails with an error of its own, its own JsonDecode() of text that is no JSON, or a Break() value.
CLASS Failing
   EXPORTED:
   METHOD Write( x, oOptions ) INLINE x
   METHOD Read( x, cType, oOptions ) INLINE IIF( x == "break", Break( "no" ), ;
                                                 IIF( x == "decode", JsonDecode( "{" ), 1 + "x" ) )
ENDCLASS

CLASS Converted
   EXPORTED:
   ATTRIBUTE JsonConverter( "Failing" )
   VAR Value
ENDCLASS

PROCEDURE Main()
   LOCAL oApp := WebApplication():New(), oClient := HttpClient():New(), cBase, oResp, oPet, oErr, aReports := {}
   oApp:OnError( {| xError | AAdd( aReports, Reported( xError ) ) } )
   oApp:Get( "/pet", {|| Pet():New( "Rex", 3 ) } )
   oApp:Get( "/pets", {|| { Pet():New( "Rex", 3 ), Pet():New( "Tom", 5 ) } } )
   oApp:Get( "/keyed", {|| { "top" => Pet():New( "Rex", 3 ), "n" => 1 } } )
   oApp:Get( "/deep", {|| { "n" => 1, "pets" => { Pet():New( "Rex", 3 ) } } } )
   oApp:Get( "/plain", {|| { "a" => { 1, 2.5, "x" }, "b" => .T., "c" => NIL } } )
   oApp:Get( "/keys", {|| { 1 => SToD( "20240229" ), 2.5 => SToD( "" ), SToD( "20000101" ) => "d" } } )
   oApp:Get( "/nested", {| oCtx | Nested( Val( oCtx:Request():Query( "n" ) ) ) } )
   oApp:Post( "/pet", {| oCtx | Described( oCtx:Request():Json( "Pet" ) ) } )
   oApp:Post( "/pets", {| oCtx | Described( oCtx:Request():Json( "ARRAY OF CLASS Pet" ) ) } )
   oApp:Post( "/into", {| oCtx | Described( oCtx:Request():Json( oPet := Pet():New( "Old", 9 ) ) ) + ;
                                 IIF( oPet:Name == "Fido", " filled", " other" ) } )
   oApp:Post( "/raw", {| oCtx | Described( oCtx:Request():Json() ) } )
   oApp:Post( "/as", {| oCtx | Described( oCtx:Request():Json( oCtx:Request():Query( "t" ) ) ) } )
   ? "start", oApp:Start( "http://127.0.0.1:0" )
   cBase := "http://127.0.0.1:" + LTrim( Str( oApp:Port() ) )

   ? "-- written"
   oResp := oClient:Get( cBase + "/pet" )
   ? oResp:StatusCode(), oResp:Header( "Content-Type" ), oResp:Body()
   ? oClient:Get( cBase + "/pets" ):Body()
   ? oClient:Get( cBase + "/keyed" ):Body()
   ? oClient:Get( cBase + "/deep" ):Body()
   ? oClient:Get( cBase + "/plain" ):Body()
   ? oClient:Get( cBase + "/keys" ):Body(), oClient:Get( cBase + "/keys" ):Body() == ;
     JsonSerializer():Serialize( { 1 => SToD( "20240229" ), 2.5 => SToD( "" ), SToD( "20000101" ) => "d" } )
   oResp := oClient:Get( cBase + "/nested?n=64" )
   ? "64 levels:", oResp:StatusCode(), Len( oResp:Body() ), oResp:Body() == JsonSerializer():Serialize( Nested( 64 ) )
   ? "65 levels:", oClient:Get( cBase + "/nested?n=65" ):StatusCode()

   ? "-- read by the server"
   ? Posted( oClient, cBase + "/pet", '{"name":"Fido","Age":4,"Secret":"no"}' )
   ? Posted( oClient, cBase + "/pets", '[{"name":"A","Age":1},{"name":"B"}]' )
   ? Posted( oClient, cBase + "/into", '{"name":"Fido"}' )
   ? Posted( oClient, cBase + "/raw", '{"name":"Fido"}' )
   ? Posted( oClient, cBase + "/pet", '{"Age":4}' )
   ? Posted( oClient, cBase + "/pet", '{"name":"Fido","Age":"four"}' )
   ? Posted( oClient, cBase + "/pets", '{"name":"A"}' )
   ? Posted( oClient, cBase + "/pet", '{"name":' )
   ? Posted( oClient, cBase + "/pet", '[1e999]' )

   ? "-- the program's errors: 500, reported"
   ? Posted( oClient, cBase + "/as?t=NoSuchClass", '{}' )
   ? Posted( oClient, cBase + "/as?t=BadName", '{"Name":"x"}' )
   ? Posted( oClient, cBase + "/as?t=Converted", '{"Value":"error"}' )
   ? Posted( oClient, cBase + "/as?t=Converted", '{"Value":"break"}' )
   ? Posted( oClient, cBase + "/as?t=Converted", '{"Value":"decode"}' )
   ? Posted( oClient, cBase + "/as?t=Ruled", '{"Rule":"x"}' )
   AEval( aReports, {| c | QOut( "  reported:", c ) } )

   ? "-- read by the client"
   oPet := oClient:Get( cBase + "/pet" ):Json( "Pet" )
   ? oPet:ClassName(), oPet:Name, oPet:Age, oPet:Secret
   oPet := oClient:Get( cBase + "/pets" ):Json( "ARRAY OF CLASS Pet" )
   ? Len( oPet ), oPet[ 2 ]:ClassName(), oPet[ 2 ]:Name, oPet[ 2 ]:Age
   ? ValType( oClient:Get( cBase + "/pet" ):Json() ), oClient:Get( cBase + "/pet" ):Json()[ "Label" ]
   TRY
      oClient:Get( cBase + "/plain" ):Json( "Pet" )
   CATCH oErr
      ? "not a Pet:", oErr:SubSystem, oErr:SubCode
   END
   ? "stop", oApp:Stop( 3000 )
RETURN

// Arrays nested n levels deep: { { ... { } ... } }.
STATIC FUNCTION Nested( n )
   LOCAL aTop := {}, a := aTop, i
   FOR i := 2 TO n
      AAdd( a, {} )
      a := a[ 1 ]
   NEXT
RETURN aTop

// A report: the error's subsystem, code and description, or the Break() value's type.
STATIC FUNCTION Reported( xError )
   IF ValType( xError ) == "O" .AND. xError:ClassName() == "ERROR"
      RETURN xError:subSystem + "/" + LTrim( Str( xError:subCode ) ) + " " + xError:description
   ENDIF
RETURN "a Break() value of type " + ValType( xError )

// What the handler got: its type and, for objects, their class and fields.
STATIC FUNCTION Described( xValue )
   LOCAL cText := ValType( xValue ), x
   IF ValType( xValue ) == "O"
      cText += " " + xValue:ClassName() + " " + xValue:Name + " " + LTrim( Str( xValue:Age ) ) + " " + xValue:Secret
   ELSEIF ValType( xValue ) == "A"
      FOR EACH x IN xValue
         cText += " [" + Described( x ) + "]"
      NEXT
   ELSEIF ValType( xValue ) == "H"
      cText += " " + JsonEncode( xValue )
   ENDIF
RETURN cText

STATIC FUNCTION Posted( oClient, cUrl, cJson )
   LOCAL oResp := oClient:Post( cUrl, cJson, "application/json" )
RETURN LTrim( Str( oResp:StatusCode() ) ) + " " + oResp:Body()

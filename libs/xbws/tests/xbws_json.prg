// JSON through HttpJson (docs/libraries.md#xbws), the one place xbws chooses its serializer: an object a handler
// returns, and an array or a hash with an object among its own elements, written by JsonSerializer (JsonName,
// JsonIgnore, an ACCESS property, the declared names); a plain hash, and an object deeper inside one, by JsonEncode
// (its EXPORTED variables); a request's Json() of a class's name, of a type's form and into an object, a JsonRequired
// member missing (400), JSON of another type than the target's (400), text that is no JSON (400); the client's Json()
// of a target, and its error.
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

PROCEDURE Main()
   LOCAL oApp := WebApplication():New(), oClient := HttpClient():New(), cBase, oResp, oPet, oErr
   oApp:Get( "/pet", {|| Pet():New( "Rex", 3 ) } )
   oApp:Get( "/pets", {|| { Pet():New( "Rex", 3 ), Pet():New( "Tom", 5 ) } } )
   oApp:Get( "/keyed", {|| { "top" => Pet():New( "Rex", 3 ), "n" => 1 } } )
   oApp:Get( "/deep", {|| { "n" => 1, "pets" => { Pet():New( "Rex", 3 ) } } } )
   oApp:Get( "/plain", {|| { "a" => { 1, 2.5, "x" }, "b" => .T., "c" => NIL } } )
   oApp:Post( "/pet", {| oCtx | Described( oCtx:Request():Json( "Pet" ) ) } )
   oApp:Post( "/pets", {| oCtx | Described( oCtx:Request():Json( "ARRAY OF CLASS Pet" ) ) } )
   oApp:Post( "/into", {| oCtx | Described( oCtx:Request():Json( oPet := Pet():New( "Old", 9 ) ) ) + ;
                                 IIF( oPet:Name == "Fido", " filled", " other" ) } )
   oApp:Post( "/raw", {| oCtx | Described( oCtx:Request():Json() ) } )
   ? "start", oApp:Start( "http://127.0.0.1:0" )
   cBase := "http://127.0.0.1:" + LTrim( Str( oApp:Port() ) )

   ? "-- written"
   oResp := oClient:Get( cBase + "/pet" )
   ? oResp:StatusCode(), oResp:Header( "Content-Type" ), oResp:Body()
   ? oClient:Get( cBase + "/pets" ):Body()
   ? oClient:Get( cBase + "/keyed" ):Body()
   ? oClient:Get( cBase + "/deep" ):Body()
   ? oClient:Get( cBase + "/plain" ):Body()

   ? "-- read by the server"
   ? Posted( oClient, cBase + "/pet", '{"name":"Fido","Age":4,"Secret":"no"}' )
   ? Posted( oClient, cBase + "/pets", '[{"name":"A","Age":1},{"name":"B"}]' )
   ? Posted( oClient, cBase + "/into", '{"name":"Fido"}' )
   ? Posted( oClient, cBase + "/raw", '{"name":"Fido"}' )
   ? Posted( oClient, cBase + "/pet", '{"Age":4}' )
   ? Posted( oClient, cBase + "/pet", '{"name":"Fido","Age":"four"}' )
   ? Posted( oClient, cBase + "/pets", '{"name":"A"}' )
   ? Posted( oClient, cBase + "/pet", '{"name":' )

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

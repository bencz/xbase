// The JSON serializer (docs/json.md#jsonserializer), modeled on .NET's System.Text.Json: JsonSerializer():Serialize(
// xValue, [oOptions] ) gives the JSON text of a value, its objects written through their classes' reflection
// (ObjVars(), ObjMethods(), ObjAttributes()); JsonSerializer():Deserialize( cJson, xTarget, [oOptions] ) gives the
// value of a text, with objects of the classes the members' AS types name made for its JSON objects. The text is
// JsonEncode()'s and JsonDecode()'s: a value becomes the hashes, arrays and scalars JsonEncode() writes, and what
// JsonDecode() reads becomes objects.
#include "error.ch"
#include "json.ch"
#include "reflect.ch"

// What the serializer does with a member of a class's contract: an instance variable, or a property (an ACCESS).
#define M_JSON       1  // its JSON name
#define M_NAME       2  // its message (upper case)
#define M_SLOT       3  // a variable's slot among the object's variables; 0 for a property, read by its message
#define M_TYPE       4  // its AS type's form, NIL without one
#define M_IGNORE     5  // its JsonIgnore's JSON_IGNORE_*, NIL without one (the options' DefaultIgnoreCondition)
#define M_REQUIRED   6  // JsonRequired
#define M_CONVERTER  7  // its JsonConverter's object, or NIL
#define M_WRITE      8  // how it is read into: WRITE_*
#define M_LEN        8

// A class's contract.
#define C_MEMBERS    1  // its members: the variables in the order of their slots, then the properties
#define C_BYNAME     2  // each member by its JSON name
#define C_BYUPPER    3  // each member by its JSON name in upper case (PropertyNameCaseInsensitive)
#define C_CONVERTER  4  // the class's JsonConverter's object, or NIL
#define C_LEN        4

#define WRITE_NONE    0  // a READONLY variable, or a property no message from outside assigns: read only
#define WRITE_MESSAGE 1  // an EXPORTED variable or a property: assigned through its message, as from outside the class
#define WRITE_SLOT    2  // JsonInclude: assigned in its slot, whatever its scope and READONLY

// The options a call is given none of, as .NET's JsonSerializerOptions.Default: made once, so that the contracts they
// keep serve every call.
STATIC s_oDefaults
// What only this module holds: JsonSerializerOptions:Use() gives what a call reads of its options to the code that
// passes it, the serializer's own (a class elsewhere, whatever its name, has no way to it).
STATIC s_aKey := {}
// The class number (ObjClassNumber()) of JsonSerializerOptions, once known: a call's options are of this class, not of
// another of its name.
STATIC s_nOptions

// The options, as .NET's: each may be set until a call first uses them; from then on they change no more (an
// assignment, or AddConverter, is an error), so that the calls and threads that share them, and the contracts they
// keep, see the same options.
FINAL CLASS JsonSerializerOptions
   EXPORTED:
   // JSON_NAMING_*, or a codeblock given a member's name as declared that returns its JSON name.
   ACCESS PropertyNamingPolicy INLINE ::xNaming
   ASSIGN PropertyNamingPolicy( x ) INLINE IIF( ::Changes( "PROPERTYNAMINGPOLICY", x ), ::xNaming := x, x )
   ACCESS DefaultIgnoreCondition INLINE ::nIgnore
   ASSIGN DefaultIgnoreCondition( x ) INLINE IIF( ::Changes( "DEFAULTIGNORECONDITION", x ), ::nIgnore := x, x )
   ACCESS WriteIndented INLINE ::lIndented
   ASSIGN WriteIndented( x ) INLINE IIF( ::Changes( "WRITEINDENTED", x ), ::lIndented := x, x )
   ACCESS PropertyNameCaseInsensitive INLINE ::lCaseInsensitive
   ASSIGN PropertyNameCaseInsensitive( x ) INLINE ;
      IIF( ::Changes( "PROPERTYNAMECASEINSENSITIVE", x ), ::lCaseInsensitive := x, x )
   ACCESS NumberHandling INLINE ::nNumbers
   ASSIGN NumberHandling( x ) INLINE IIF( ::Changes( "NUMBERHANDLING", x ), ::nNumbers := x, x )
   ACCESS UnmappedMemberHandling INLINE ::nUnmapped
   ASSIGN UnmappedMemberHandling( x ) INLINE IIF( ::Changes( "UNMAPPEDMEMBERHANDLING", x ), ::nUnmapped := x, x )
   // Arrays, hashes and objects nested deeper are an error.
   ACCESS MaxDepth INLINE ::nMaxDepth
   ASSIGN MaxDepth( x ) INLINE IIF( ::Changes( "MAXDEPTH", x ), ::nMaxDepth := x, x )
   // The converters by class: a class's name in upper case (an object's ClassName(), or a type's: DATE, NUMERIC, ...);
   // once the options are used, a copy of them.
   ACCESS Converters INLINE IIF( ::oUse == NIL, ::hConverters, HClone( ::oUse:Converters ) )
   ASSIGN Converters( x ) INLINE IIF( ::Changes( "CONVERTERS", x ), ::hConverters := x, x )
   METHOD AddConverter( cClass, oConverter )
   METHOD ConverterFor( cClass ) INLINE HGetDef( IIF( ::oUse == NIL, ::hConverters, ::oUse:Converters ), ;
                                                 Upper( cClass ), NIL )
   METHOD Use( aKey )
   HIDDEN:
   VAR xNaming INIT JSON_NAMING_DECLARED
   VAR nIgnore INIT JSON_IGNORE_NEVER
   VAR lIndented INIT .F.
   VAR lCaseInsensitive INIT .F.
   VAR nNumbers INIT JSON_NUMBERS_STRICT
   VAR nUnmapped INIT JSON_UNMAPPED_SKIP
   VAR nMaxDepth INIT 64
   VAR hConverters INIT { => }
   VAR oUse // what the calls read, once the options are used (JsonUse)
   // The lock of the options' first use and of the contracts kept: one, which every options object shares (an INIT
   // value made once for the class), held only while the options are first used and while a contract is kept.
   VAR oLock INIT Mutex()
   METHOD Changes( cOption, xValue )
ENDCLASS

METHOD AddConverter( cClass, oConverter ) CLASS JsonSerializerOptions
   IF ValType( cClass ) != "C" .OR. ValType( oConverter ) != "O"
      RETURN ArgumentError( "JSONSERIALIZEROPTIONS:ADDCONVERTER", { cClass, oConverter } )
   ENDIF
   IF ::Changes( "ADDCONVERTER", oConverter )
      ::hConverters[ Upper( cClass ) ] := oConverter
   ENDIF
RETURN Self

// Whether an option may still change (the options were not used yet): .T., else the error of changing them, .F.
METHOD Changes( cOption, xValue ) CLASS JsonSerializerOptions
   LOCAL oError
   IF ::oUse == NIL
      RETURN .T.
   ENDIF
   oError := ErrorNew()
   oError:severity := ES_ERROR
   oError:genCode := EG_READONLY
   oError:subSystem := "BASE"
   oError:description := "The options were used: they change no more"
   oError:operation := "JSONSERIALIZEROPTIONS:" + IIF( cOption == "ADDCONVERTER", "", "_" ) + cOption
   oError:args := { xValue }
   oError:canSubstitute := .T.
   Eval( ErrorBlock(), oError )
RETURN .F.

// What a call reads of the options (a JsonUse), given the serializer's key: made the first time, when the options are
// checked (a description of what is wrong instead, the options left unused) and used from then on.
METHOD Use( aKey ) CLASS JsonSerializerOptions
   LOCAL oUse := ::oUse, cWrong
   IF ValType( aKey ) != "A" .OR. ! aKey == s_aKey
      RETURN ArgumentError( "JSONSERIALIZEROPTIONS:USE", { aKey } )
   ENDIF
   IF oUse == NIL
      ::oLock:Lock()
      oUse := ::oUse
      IF oUse == NIL
         DO CASE
         CASE ValType( ::nMaxDepth ) != "N" .OR. ::nMaxDepth < 1
            cWrong := "Argument error: MaxDepth is no number above 0"
         CASE ValType( ::nIgnore ) != "N" .OR. ( ::nIgnore != JSON_IGNORE_NEVER .AND. ;
              ::nIgnore != JSON_IGNORE_WHEN_NULL .AND. ::nIgnore != JSON_IGNORE_WHEN_DEFAULT )
            cWrong := "Argument error: DefaultIgnoreCondition is no JSON_IGNORE_NEVER, _WHEN_NULL or _WHEN_DEFAULT"
         CASE ValType( ::nNumbers ) != "N" .OR. ;
              BitAnd( ::nNumbers, JSON_NUMBERS_READ_STRING + JSON_NUMBERS_WRITE_STRING ) != ::nNumbers
            cWrong := "Argument error: NumberHandling is no sum of JSON_NUMBERS_* flags"
         CASE ValType( ::nUnmapped ) != "N" .OR. ;
              ( ::nUnmapped != JSON_UNMAPPED_SKIP .AND. ::nUnmapped != JSON_UNMAPPED_DISALLOW )
            cWrong := "Argument error: UnmappedMemberHandling is no JSON_UNMAPPED_*"
         CASE ValType( ::hConverters ) != "H"
            cWrong := "Argument error: Converters is no hash"
         CASE ValType( ::lIndented ) != "L" .OR. ValType( ::lCaseInsensitive ) != "L"
            cWrong := "Argument error: WriteIndented and PropertyNameCaseInsensitive are logicals"
         CASE ValType( ::xNaming ) != "B" .AND. ( ValType( ::xNaming ) != "N" .OR. ;
              ::xNaming < JSON_NAMING_DECLARED .OR. ::xNaming > JSON_NAMING_UPPER .OR. ::xNaming != Int( ::xNaming ) )
            cWrong := "PropertyNamingPolicy is no JSON_NAMING_* nor a codeblock"
         OTHERWISE
            oUse := JsonUse()
            oUse:Naming := ::xNaming
            oUse:Ignore := ::nIgnore
            oUse:Indented := ::lIndented
            oUse:CaseInsensitive := ::lCaseInsensitive
            oUse:Numbers := ::nNumbers
            oUse:Unmapped := ::nUnmapped
            oUse:MaxDepth := ::nMaxDepth
            oUse:Converters := HClone( ::hConverters )
            oUse:Lock := ::oLock
            ::oUse := oUse
         ENDCASE
      ENDIF
      ::oLock:Unlock()
   ENDIF
RETURN IIF( cWrong == NIL, oUse, cWrong )

// What the calls read of one options object, taken at its first use and never changed after, but for the contracts
// kept, which only grow: a contract is complete before it is kept, and the first one kept for a class is the one every
// call uses (one converter object per class and member, as .NET's).
STATIC CLASS JsonUse
   EXPORTED:
   VAR Naming
   VAR Ignore
   VAR Indented
   VAR CaseInsensitive
   VAR Numbers
   VAR Unmapped
   VAR MaxDepth
   VAR Converters
   VAR Contracts INIT { => } // by class (ObjClassNumber())
   VAR Lock                  // the options' lock, held while a contract is kept
ENDCLASS

CLASS JsonSerializer
   EXPORTED:
   METHOD Serialize( xValue, oOptions )
   METHOD Deserialize( cJson, xTarget, oOptions )
ENDCLASS

METHOD Serialize( xValue, oOptions ) CLASS JsonSerializer
   LOCAL oWriter := JsonWriter():New( oOptions, JSON_ERROR_SERIALIZE, "JSONSERIALIZER:SERIALIZE", ;
                                      { xValue, oOptions } )
RETURN oWriter:Run( {|| JsonEncode( oWriter:Value( xValue ), oWriter:oUse:Indented ) } )

// xTarget: an object, filled; a class's name, or a type's reflection form ("ARRAY OF CLASS Person"); a function
// reference whose call gives the object to fill; NIL: the value as JsonDecode() gives it.
METHOD Deserialize( cJson, xTarget, oOptions ) CLASS JsonSerializer
   LOCAL oReader := JsonReader():New( oOptions, JSON_ERROR_DESERIALIZE, "JSONSERIALIZER:DESERIALIZE", ;
                                      { cJson, xTarget, oOptions } )
RETURN oReader:Run( {|| oReader:Root( cJson, xTarget ) } )

// What writing and reading share: the options, the containers being gone through (for cycles and MaxDepth) and the
// path to the value at hand (for the errors).
STATIC CLASS JsonWalk
   EXPORTED:
   VAR oOptions       // the options given (converters are passed them)
   VAR oUse           // what the call reads of them (JsonUse), taken once
   VAR lConverters INIT .F.
   VAR aOpen INIT {}
   VAR aPath INIT {}  // each part a member's JSON name, or an element's position from 0
   VAR nSubCode
   VAR cOperation
   VAR aArgs
   VAR aAbort INIT { NIL } // what Fail breaks with once the error block returned a value, which the call gives
   METHOD New( oOptions, nSubCode, cOperation, aArgs )
   METHOD Run( bWork )
   METHOD Fail( nGenCode, cDescription )
   METHOD Path()
   METHOD Enter( xValue )
   METHOD Leave() INLINE ASize( ::aOpen, Len( ::aOpen ) - 1 )
   METHOD Into( xPart ) INLINE AAdd( ::aPath, xPart )
   METHOD Out() INLINE ASize( ::aPath, Len( ::aPath ) - 1 )
   METHOD Contract( oObject )
   METHOD Member( aContract, aDetails, cClass )
   METHOD Named( cDeclared )
   METHOD Converter( cClass, cWhere )
   METHOD ConverterFor( cClass ) INLINE HGetDef( ::oUse:Converters, Upper( cClass ), NIL ) // the options' converter
ENDCLASS

METHOD New( oOptions, nSubCode, cOperation, aArgs ) CLASS JsonWalk
   ::nSubCode := nSubCode
   ::cOperation := cOperation
   ::aArgs := aArgs
   IF oOptions == NIL
      IF s_oDefaults == NIL
         s_oDefaults := JsonSerializerOptions()
      ENDIF
      oOptions := s_oDefaults
   ENDIF
   ::oOptions := oOptions
RETURN Self

// bWork's value; when an error's handler returns a value instead, that value.
METHOD Run( bWork ) CLASS JsonWalk
   LOCAL xResult, xBreak, lAborted := .F., xUse
   BEGIN SEQUENCE
      IF ValType( ::oOptions ) != "O" .OR. ObjClassNumber( ::oOptions ) != OptionsClass()
         ::Fail( EG_ARG, "Argument error: the options are no JsonSerializerOptions" )
      ENDIF
      xUse := ::oOptions:Use( s_aKey )
      IF ValType( xUse ) == "C"
         ::Fail( EG_ARG, xUse )
      ENDIF
      ::oUse := xUse
      ::lConverters := ! Empty( xUse:Converters )
      xResult := Eval( bWork )
   RECOVER USING xBreak
      IF ValType( xBreak ) != "A" .OR. ! xBreak == ::aAbort
         Break( xBreak )
      ENDIF
      lAborted := .T.
   END SEQUENCE
RETURN IIF( lAborted, ::aAbort[ 1 ], xResult )

METHOD Fail( nGenCode, cDescription ) CLASS JsonWalk
   LOCAL oError := ErrorNew()
   oError:severity := ES_ERROR
   oError:genCode := nGenCode
   oError:subSystem := "BASE"
   oError:subCode := ::nSubCode
   oError:description := cDescription + " at " + ::Path()
   oError:operation := ::cOperation
   oError:args := ::aArgs
   oError:canSubstitute := .T.
   ::aAbort[ 1 ] := Eval( ErrorBlock(), oError )
   Break( ::aAbort )
RETURN NIL

// The path as JSONPath writes it: $ for the whole value, .name for a member whose name is a word (letters, digits and
// "_", not first a digit), ["name"] for another (the name as a JSON string), [n] for an element (from 0).
METHOD Path() CLASS JsonWalk
   LOCAL cPath := "$", xPart
   FOR EACH xPart IN ::aPath
      DO CASE
      CASE ValType( xPart ) == "N"
         cPath += "[" + LTrim( Str( xPart ) ) + "]"
      CASE IsWord( xPart )
         cPath += "." + xPart
      OTHERWISE
         cPath += "[" + JsonEncode( xPart ) + "]"
      ENDCASE
   NEXT
RETURN cPath

// xValue, an array, a hash or an object, is gone through now: one level more (MaxDepth), and not one of those it is
// inside (a value that contains itself).
METHOD Enter( xValue ) CLASS JsonWalk
   LOCAL xOpen, cType := ValType( xValue )
   IF Len( ::aOpen ) >= ::oUse:MaxDepth
      ::Fail( EG_LIMIT, "Nesting deeper than " + LTrim( Str( ::oUse:MaxDepth ) ) + " levels (MaxDepth)" )
   ENDIF
   FOR EACH xOpen IN ::aOpen
      IF ValType( xOpen ) == cType .AND. IIF( cType == "O", __ValueEqual( xOpen, xValue ), xOpen == xValue )
         ::Fail( EG_ARG, "A value contains itself: JSON has no form for it" )
      ENDIF
   NEXT
   AAdd( ::aOpen, xValue )
RETURN NIL

// The contract of an object's class, made the first time the options meet the class (and kept with them): its
// instance variables EXPORTED or marked JsonInclude in the order of their slots (the class's own variables, then the
// inherited ones), then its properties (EXPORTED ACCESS methods without parameters) in the order ObjMethods() gives
// them; but those marked JsonIgnore() (JSON_IGNORE_ALWAYS), each with its attributes' rules. A property hides a
// variable of its name. An object of the runtime's own classes (an error, a thread, a C structure's) has none.
METHOD Contract( oObject ) CLASS JsonWalk
   LOCAL nClass := ObjClassNumber( oObject ), cClass := oObject:ClassName(), aContract, aDetails, aAttribute
   LOCAL aProperties := {}, hProperties := { => }, aKept
   IF nClass == 0
      ::Fail( EG_ARG, "JSON has no form for an object of the runtime's class " + cClass )
   ENDIF
   aContract := HGetDef( ::oUse:Contracts, nClass, NIL )
   IF aContract != NIL
      RETURN aContract
   ENDIF
   aContract := Array( C_LEN )
   aContract[ C_MEMBERS ] := {}
   aContract[ C_BYNAME ] := { => }
   aContract[ C_BYUPPER ] := { => }
   FOR EACH aAttribute IN ObjAttributes( oObject )
      IF Upper( aAttribute[ ATTRIBUTE_NAME ] ) == "JSONCONVERTER"
         aContract[ C_CONVERTER ] := ::Converter( Argument( aAttribute ), cClass )
      ENDIF
   NEXT
   FOR EACH aDetails IN ObjMethods( oObject, .T. )
      IF aDetails[ MEMBER_KIND ] == MEMBER_ACCESS .AND. Empty( aDetails[ MEMBER_PARAMS ] )
         AAdd( aProperties, aDetails )
         hProperties[ aDetails[ MEMBER_NAME ] ] := .T.
      ENDIF
   NEXT
   FOR EACH aDetails IN ASort( ObjVars( oObject, .T., .T. ), , , ;
                               {| a1, a2 | a1[ MEMBER_SLOT ] < a2[ MEMBER_SLOT ] } )
      IF aDetails[ MEMBER_KIND ] == MEMBER_VARIABLE .AND. ! HHasKey( hProperties, aDetails[ MEMBER_NAME ] )
         ::Member( aContract, aDetails, cClass )
      ENDIF
   NEXT
   FOR EACH aDetails IN aProperties
      ::Member( aContract, aDetails, cClass )
   NEXT
   ::oUse:Lock:Lock()
   aKept := HGetDef( ::oUse:Contracts, nClass, NIL )
   IF aKept == NIL
      ::oUse:Contracts[ nClass ] := aContract
   ELSE
      aContract := aKept
   ENDIF
   ::oUse:Lock:Unlock()
RETURN aContract

// The member of a contract that a variable's or a property's details (reflect.ch) make, added to it: none for a
// variable neither EXPORTED nor marked JsonInclude, nor for one marked JsonIgnore() (JSON_IGNORE_ALWAYS).
METHOD Member( aContract, aDetails, cClass ) CLASS JsonWalk
   LOCAL cWhere := cClass + ":" + aDetails[ MEMBER_DECLARED ], hAttributes := { => }, aAttribute, aMember, xArg
   LOCAL lProperty := aDetails[ MEMBER_KIND ] == MEMBER_ACCESS, lInclude
   FOR EACH aAttribute IN aDetails[ MEMBER_ATTRIBUTES ]
      hAttributes[ Upper( aAttribute[ ATTRIBUTE_NAME ] ) ] := aAttribute
   NEXT
   lInclude := ! lProperty .AND. HHasKey( hAttributes, "JSONINCLUDE" )
   IF aDetails[ MEMBER_SCOPE ] != MEMBER_EXPORTED .AND. ! lInclude
      RETURN NIL
   ENDIF
   aMember := Array( M_LEN )
   IF HHasKey( hAttributes, "JSONIGNORE" )
      xArg := Argument( hAttributes[ "JSONIGNORE" ] )
      aMember[ M_IGNORE ] := IIF( xArg == NIL, JSON_IGNORE_ALWAYS, xArg )
      IF ValType( aMember[ M_IGNORE ] ) != "N" .OR. aMember[ M_IGNORE ] < JSON_IGNORE_NEVER .OR. ;
         aMember[ M_IGNORE ] > JSON_IGNORE_WHEN_DEFAULT
         ::Fail( EG_ARG, "JsonIgnore of " + cWhere + " takes a JSON_IGNORE_* condition" )
      ENDIF
      IF aMember[ M_IGNORE ] == JSON_IGNORE_ALWAYS
         RETURN NIL
      ENDIF
   ENDIF
   IF HHasKey( hAttributes, "JSONNAME" )
      aMember[ M_JSON ] := Argument( hAttributes[ "JSONNAME" ] )
      IF ValType( aMember[ M_JSON ] ) != "C" .OR. Empty( aMember[ M_JSON ] )
         ::Fail( EG_ARG, "JsonName of " + cWhere + " takes a name" )
      ENDIF
   ELSE
      aMember[ M_JSON ] := ::Named( aDetails[ MEMBER_DECLARED ] )
   ENDIF
   IF HHasKey( aContract[ C_BYNAME ], aMember[ M_JSON ] )
      ::Fail( EG_ARG, "Two members of class " + cClass + " have the JSON name " + aMember[ M_JSON ] )
   ENDIF
   aMember[ M_NAME ] := aDetails[ MEMBER_NAME ]
   aMember[ M_SLOT ] := aDetails[ MEMBER_SLOT ]
   aMember[ M_TYPE ] := aDetails[ MEMBER_TYPE ]
   aMember[ M_REQUIRED ] := HHasKey( hAttributes, "JSONREQUIRED" )
   IF HHasKey( hAttributes, "JSONCONVERTER" )
      aMember[ M_CONVERTER ] := ::Converter( Argument( hAttributes[ "JSONCONVERTER" ] ), cWhere )
   ENDIF
   DO CASE
   CASE lInclude
      aMember[ M_WRITE ] := WRITE_SLOT
   CASE aDetails[ MEMBER_READONLY ]
      aMember[ M_WRITE ] := WRITE_NONE
   OTHERWISE
      aMember[ M_WRITE ] := WRITE_MESSAGE
   ENDCASE
   AAdd( aContract[ C_MEMBERS ], aMember )
   aContract[ C_BYNAME ][ aMember[ M_JSON ] ] := aMember
   aContract[ C_BYUPPER ][ Upper( aMember[ M_JSON ] ) ] := aMember
RETURN NIL

// The JSON name of a member declared as cDeclared, by the options' PropertyNamingPolicy.
METHOD Named( cDeclared ) CLASS JsonWalk
   LOCAL xPolicy := ::oUse:Naming, cName
   DO CASE
   CASE ValType( xPolicy ) == "B"
      cName := Eval( xPolicy, cDeclared )
      IF ValType( cName ) != "C" .OR. Empty( cName )
         ::Fail( EG_ARG, "PropertyNamingPolicy gave no name for " + cDeclared )
      ENDIF
      RETURN cName
   CASE xPolicy == JSON_NAMING_DECLARED
      RETURN cDeclared
   CASE xPolicy == JSON_NAMING_CAMEL
      RETURN CamelCase( cDeclared )
   CASE xPolicy == JSON_NAMING_PASCAL
      RETURN Upper( Left( cDeclared, 1 ) ) + SubStr( cDeclared, 2 )
   CASE xPolicy == JSON_NAMING_SNAKE
      RETURN Lower( Words( cDeclared, "_" ) )
   CASE xPolicy == JSON_NAMING_KEBAB
      RETURN Lower( Words( cDeclared, "-" ) )
   CASE xPolicy == JSON_NAMING_LOWER
      RETURN Lower( cDeclared )
   ENDCASE
RETURN Upper( cDeclared ) // JSON_NAMING_UPPER

// A new object of converter class cClass (JsonConverter( cClass ) of cWhere).
METHOD Converter( cClass, cWhere ) CLASS JsonWalk
   LOCAL oConverter := IIF( ValType( cClass ) == "C", ObjFromClass( cClass ), NIL )
   IF oConverter == NIL
      ::Fail( EG_ARG, "JsonConverter of " + cWhere + " names no class that makes objects" )
   ENDIF
RETURN oConverter

// Writing: a value as the value JsonEncode() writes for it.
STATIC CLASS JsonWriter INHERIT JsonWalk
   EXPORTED:
   METHOD Value( xValue, lConverted )
   METHOD Object( oObject, lConverted )
   METHOD Converted( oConverter, xValue )
ENDCLASS

// lConverted: xValue is what a converter gave, which no converter of its class (the options' or its class's) converts
// again, so that a converter may return the value it was given to have it written as without converters.
METHOD Value( xValue, lConverted ) CLASS JsonWriter
   LOCAL cType := ValType( xValue ), oConverter, xOut, nAt, xKey
   IF lConverted != .T. .AND. ::lConverters .AND. ;
      ( oConverter := ::ConverterFor( xValue:ClassName() ) ) != NIL
      RETURN ::Converted( oConverter, xValue )
   ENDIF
   DO CASE
   CASE cType == "O"
      RETURN ::Object( xValue, lConverted == .T. )
   CASE cType == "A"
      ::Enter( xValue )
      xOut := Array( Len( xValue ) )
      FOR nAt := 1 TO Len( xValue )
         ::Into( nAt - 1 )
         xOut[ nAt ] := ::Value( xValue[ nAt ] )
         ::Out()
      NEXT
      ::Leave()
      RETURN xOut
   CASE cType == "H"
      ::Enter( xValue )
      xOut := { => }
      FOR nAt := 1 TO Len( xValue )
         xKey := HKeyAt( xValue, nAt )
         ::Into( IIF( ValType( xKey ) == "C", xKey, JsonEncode( xKey ) ) )
         xOut[ xKey ] := ::Value( HValueAt( xValue, nAt ) )
         ::Out()
      NEXT
      ::Leave()
      RETURN xOut
   CASE cType == "N"
      RETURN IIF( BitAnd( ::oUse:Numbers, JSON_NUMBERS_WRITE_STRING ) != 0, JsonEncode( xValue ), xValue )
   CASE cType $ "CLDU"
      RETURN xValue
   ENDCASE
   ::Fail( EG_ARG, "JSON has no form for a value of class " + xValue:ClassName() )
RETURN NIL

METHOD Object( oObject, lConverted ) CLASS JsonWriter
   LOCAL aContract := ::Contract( oObject ), aMember, hOut := { => }, xValue, nIgnore
   IF ! lConverted .AND. aContract[ C_CONVERTER ] != NIL
      RETURN ::Converted( aContract[ C_CONVERTER ], oObject )
   ENDIF
   ::Enter( oObject )
   FOR EACH aMember IN aContract[ C_MEMBERS ]
      xValue := IIF( aMember[ M_SLOT ] > 0, __ObjGetSlot( oObject, aMember[ M_SLOT ] ), ;
                     ObjSend( oObject, aMember[ M_NAME ] ) )
      nIgnore := IIF( aMember[ M_IGNORE ] == NIL, ::oUse:Ignore, aMember[ M_IGNORE ] )
      IF ( nIgnore == JSON_IGNORE_WHEN_NULL .AND. xValue == NIL ) .OR. ;
         ( nIgnore == JSON_IGNORE_WHEN_DEFAULT .AND. IsDefault( xValue ) )
         LOOP
      ENDIF
      ::Into( aMember[ M_JSON ] )
      hOut[ aMember[ M_JSON ] ] := IIF( aMember[ M_CONVERTER ] == NIL, ::Value( xValue ), ;
                                        ::Converted( aMember[ M_CONVERTER ], xValue ) )
      ::Out()
   NEXT
   ::Leave()
RETURN hOut

// What a converter's Write( xValue, oOptions ) gives, written as any value.
METHOD Converted( oConverter, xValue ) CLASS JsonWriter
RETURN ::Value( oConverter:Write( xValue, ::oOptions ), .T. )

// Reading: what __JsonRead() gives (JsonDecode()'s values, "-0" a negative zero) as the value of a type. A member's
// type (oOwner's member xMember: a variable's MEMBER_SLOT, a property's name) names the classes its module knows (a
// STATIC CLASS too), which ObjFromClass() makes.
STATIC CLASS JsonReader INHERIT JsonWalk
   EXPORTED:
   METHOD Root( cJson, xTarget )
   METHOD Typed( xJson, cType, oOwner, xMember )
   METHOD Number( xJson, cName, cType )
   METHOD Instance( cClass, xJson, oOwner, xMember )
   METHOD Update( oObject, xJson, lStrict )
   METHOD Fill( oObject, xJson )
   METHOD Mismatch( cType, xJson )
ENDCLASS

METHOD Root( cJson, xTarget ) CLASS JsonReader
   LOCAL xJson, cTarget := ValType( xTarget )
   IF ValType( cJson ) != "C" .OR. ! cTarget $ "OCSU"
      ::Fail( EG_ARG, "Argument error: a JSON text and a target (an object, a class's name or a type, a function " + ;
                      "reference, or NIL)" )
   ENDIF
   xJson := __JsonRead( cJson )
   DO CASE
   CASE cTarget == "C"
      RETURN ::Typed( xJson, xTarget )
   CASE cTarget == "S"
      xTarget := Eval( xTarget )
      IF ValType( xTarget ) != "O"
         ::Fail( EG_ARG, "Argument error: the function reference gave no object" )
      ENDIF
   CASE cTarget == "U"
      RETURN xJson
   ENDCASE
RETURN ::Update( xTarget, xJson, .T. )

// xJson as a value of type cType (a reflection form: NIL or "" for any value). null is NIL, but for a DATE the empty
// date, which JsonEncode() writes as null.
METHOD Typed( xJson, cType, oOwner, xMember ) CLASS JsonReader
   LOCAL cAlternative, aParts, cKind, cName, cRest, nAt, oConverter, dDate
   IF Empty( cType )
      RETURN xJson
   ENDIF
   IF "|" $ cType
      IF xJson == NIL
         RETURN NIL
      ENDIF
      FOR EACH cAlternative IN cType:Split( "|" )
         IF Accepts( xJson, cAlternative )
            RETURN ::Typed( xJson, cAlternative, oOwner, xMember )
         ENDIF
      NEXT
      RETURN ::Mismatch( cType, xJson )
   ENDIF
   aParts := TypeParts( cType )
   cKind := aParts[ 1 ]
   cName := aParts[ 2 ]
   cRest := aParts[ 3 ]
   IF xJson == NIL
      RETURN IIF( cName == "DATE", SToD( "" ), NIL )
   ENDIF
   IF ::lConverters .AND. ( oConverter := ::ConverterFor( IIF( cName == "CLASS", cRest, cName ) ) ) != NIL
      RETURN oConverter:Read( xJson, cType, ::oOptions )
   ENDIF
   DO CASE
   CASE cName == "CLASS"
      RETURN ::Instance( cRest, xJson, oOwner, xMember )
   CASE cKind == "" // a declaration's mistake, not the text's
      ::Fail( EG_ARG, "JSON has no value of type " + cType )
   CASE cKind == "N" // a string too, with JSON_NUMBERS_READ_STRING
      RETURN ::Number( xJson, cName, cType )
   CASE cKind != "*" .AND. cKind != ValType( xJson )
      RETURN ::Mismatch( cType, xJson )
   CASE cName == "ARRAY" .AND. Upper( Left( cRest, 3 ) ) == "OF "
      ::Enter( xJson )
      FOR nAt := 1 TO Len( xJson )
         ::Into( nAt - 1 )
         xJson[ nAt ] := ::Typed( xJson[ nAt ], SubStr( cRest, 4 ), oOwner, xMember )
         ::Out()
      NEXT
      ::Leave()
   CASE cName == "DATE"
      dDate := __JsonDate( xJson )
      IF dDate == NIL
         ::Fail( EG_DATATYPE, "A date takes a date as YYYY-MM-DD" )
      ENDIF
      RETURN dDate
   ENDCASE
RETURN xJson

// xJson as a number of type cName (NUMERIC, INTEGER, DOUBLE or UNSIGNED): with JSON_NUMBERS_READ_STRING, a string
// holding a JSON number is that number. As .NET reads them, an INTEGER or UNSIGNED one is a number written as an
// integer (no point, no exponent: 2.0 and 1e2 are none), within its range; a DOUBLE one any number, as a double ("-0"
// too, its sign kept); a NUMERIC one any number (__JsonNumber, over what __JsonRead read).
METHOD Number( xJson, cName, cType ) CLASS JsonReader
   LOCAL xNumber
   IF ValType( xJson ) == "C" .AND. BitAnd( ::oUse:Numbers, JSON_NUMBERS_READ_STRING ) != 0
      TRY
         xNumber := __JsonRead( xJson )
      CATCH
         xNumber := NIL
      END
      IF ValType( xNumber ) == "N"
         xJson := xNumber
      ENDIF
   ENDIF
   xNumber := __JsonNumber( xJson, cName )
RETURN IIF( xNumber == NIL, ::Mismatch( cType, xJson ), xNumber )

// A new object of class cClass (as oOwner's member xMember names it, when given) read from the JSON value xJson: its
// class's converter's (any JSON value), or filled from a JSON object.
METHOD Instance( cClass, xJson, oOwner, xMember ) CLASS JsonReader
   LOCAL oObject := IIF( oOwner == NIL, ObjFromClass( cClass ), ObjFromClass( cClass, oOwner, xMember ) ), aContract
   IF oObject == NIL
      ::Fail( EG_ARG, "No class " + cClass + " makes objects to read a JSON value into" )
   ENDIF
   aContract := ::Contract( oObject )
   IF aContract[ C_CONVERTER ] != NIL
      RETURN aContract[ C_CONVERTER ]:Read( xJson, "CLASS " + cClass, ::oOptions )
   ENDIF
   IF ValType( xJson ) != "H"
      RETURN ::Mismatch( "CLASS " + cClass, xJson )
   ENDIF
RETURN ::Fill( oObject, xJson )

// xJson read into the object oObject holds already: the value its class's converter reads (the options', else its
// class's JsonConverter), else the object filled from a JSON object. Another JSON value is the error with lStrict,
// else the value itself (an untyped member takes it).
METHOD Update( oObject, xJson, lStrict ) CLASS JsonReader
   LOCAL oConverter, aContract
   IF ::lConverters .AND. ( oConverter := ::ConverterFor( oObject:ClassName() ) ) != NIL
      RETURN oConverter:Read( xJson, "CLASS " + oObject:ClassName(), ::oOptions )
   ENDIF
   aContract := ::Contract( oObject )
   IF aContract[ C_CONVERTER ] != NIL
      RETURN aContract[ C_CONVERTER ]:Read( xJson, "CLASS " + oObject:ClassName(), ::oOptions )
   ENDIF
   IF ValType( xJson ) != "H" .AND. ! lStrict
      RETURN xJson
   ENDIF
RETURN ::Fill( oObject, xJson )

// The members of oObject from the keys of the JSON object xJson, each as its type, its converter or, untyped, what
// the member holds says: an object takes the JSON value into it (Update), a date a date.
METHOD Fill( oObject, xJson ) CLASS JsonReader
   LOCAL aContract, nAt, cKey, aMember, xValue, xNow, hSeen := { => }
   IF ValType( xJson ) != "H"
      RETURN ::Mismatch( "CLASS " + oObject:ClassName(), xJson )
   ENDIF
   aContract := ::Contract( oObject )
   ::Enter( xJson )
   FOR nAt := 1 TO Len( xJson )
      cKey := HKeyAt( xJson, nAt )
      ::Into( cKey )
      aMember := HGetDef( aContract[ C_BYNAME ], cKey, NIL )
      IF aMember == NIL .AND. ::oUse:CaseInsensitive
         aMember := HGetDef( aContract[ C_BYUPPER ], Upper( cKey ), NIL )
      ENDIF
      DO CASE
      CASE aMember == NIL
         IF ::oUse:Unmapped == JSON_UNMAPPED_DISALLOW
            ::Fail( EG_DATATYPE, "Class " + oObject:ClassName() + " has no member for this key" )
         ENDIF
      CASE aMember[ M_WRITE ] == WRITE_NONE
         hSeen[ aMember[ M_NAME ] ] := .T.
      OTHERWISE
         hSeen[ aMember[ M_NAME ] ] := .T.
         xValue := HValueAt( xJson, nAt )
         DO CASE
         CASE aMember[ M_CONVERTER ] != NIL
            xValue := aMember[ M_CONVERTER ]:Read( xValue, aMember[ M_TYPE ], ::oOptions )
         CASE ! Empty( aMember[ M_TYPE ] )
            xValue := ::Typed( xValue, aMember[ M_TYPE ], oObject, ;
                               IIF( aMember[ M_SLOT ] > 0, aMember[ M_SLOT ], aMember[ M_NAME ] ) )
         OTHERWISE
            xNow := IIF( aMember[ M_SLOT ] > 0, __ObjGetSlot( oObject, aMember[ M_SLOT ] ), ;
                         ObjSend( oObject, aMember[ M_NAME ] ) )
            IF ValType( xNow ) == "O"
               xValue := ::Update( xNow, xValue, .F. )
            ELSEIF ValType( xNow ) == "D" .AND. ( xValue == NIL .OR. ValType( xValue ) == "C" )
               xValue := ::Typed( xValue, "DATE" )
            ENDIF
         ENDCASE
         IF aMember[ M_WRITE ] == WRITE_MESSAGE
            ObjSend( oObject, "_" + aMember[ M_NAME ], xValue )
         ELSE
            __ObjSetSlot( oObject, aMember[ M_SLOT ], xValue )
         ENDIF
      ENDCASE
      ::Out()
   NEXT
   FOR EACH aMember IN aContract[ C_MEMBERS ]
      IF aMember[ M_REQUIRED ] .AND. ! HHasKey( hSeen, aMember[ M_NAME ] )
         ::Fail( EG_DATATYPE, "The JSON object lacks " + aMember[ M_JSON ] + ", which class " + ;
                              oObject:ClassName() + " requires (JsonRequired)" )
      ENDIF
   NEXT
   ::Leave()
RETURN oObject

METHOD Mismatch( cType, xJson ) CLASS JsonReader
   ::Fail( EG_DATATYPE, "Expected " + cType + ", found " + JsonKind( xJson ) )
RETURN NIL

// The first argument of an attribute, or NIL.
STATIC FUNCTION Argument( aAttribute )
RETURN IIF( Empty( aAttribute[ ATTRIBUTE_ARGS ] ), NIL, aAttribute[ ATTRIBUTE_ARGS ][ 1 ] )

// What kind of JSON value JsonDecode() gave xJson from.
STATIC FUNCTION JsonKind( xJson )
   LOCAL nAt := At( ValType( xJson ), "UCNLAH" )
   LOCAL cKind := { "null", "a string", "a number", "a logical", "an array", "an object" }[ Max( nAt, 1 ) ]
RETURN IIF( nAt == 3 .OR. nAt == 4, cKind + " (" + JsonEncode( xJson ) + ")", cKind )

// One type of a reflection form (no alternatives) as { cKind, cName, cRest }: its name in upper case, what follows it
// ("OF type" of an ARRAY, a CLASS's class name) and the ValType() of the JSON value it reads ("*" any, "" none: JSON
// has no such value), from the ValType() of the values the type holds (__TypeLetters(): a date is read from a string,
// an object from a JSON object). Any name that is no type's is a class's: "Person" is CLASS Person.
STATIC FUNCTION TypeParts( cType )
   LOCAL nAt, cName, cRest := "", cLetters
   cType := AllTrim( cType )
   nAt := At( " ", cType )
   cName := Upper( IIF( nAt > 0, Left( cType, nAt - 1 ), cType ) )
   IF nAt > 0
      cRest := AllTrim( SubStr( cType, nAt + 1 ) )
   ENDIF
   cLetters := __TypeLetters( cName )
   IF cLetters == NIL
      RETURN { "H", "CLASS", cType }
   ENDIF
   IF Empty( cLetters )
      RETURN { "*", cName, cRest }
   ENDIF
   nAt := At( Left( cLetters, 1 ), "NCDLAHO" )
RETURN { IIF( nAt == 0, "", SubStr( "NCCLAHH", nAt, 1 ) ), cName, cRest }

// Whether the type cType (one alternative) takes the JSON value xJson: a value of the kind it reads, and a number
// that a numeric type takes (__JsonNumber).
STATIC FUNCTION Accepts( xJson, cType )
   LOCAL aParts := TypeParts( cType )
   IF aParts[ 1 ] == "N" .AND. ValType( xJson ) == "N"
      RETURN __JsonNumber( xJson, aParts[ 2 ] ) != NIL
   ENDIF
RETURN aParts[ 1 ] == "*" .OR. aParts[ 1 ] == ValType( xJson )

// Whether a value is its type's default: NIL, .F., 0, "" or the empty date (JSON_IGNORE_WHEN_DEFAULT).
STATIC FUNCTION IsDefault( xValue )
   LOCAL cType := ValType( xValue )
RETURN cType == "U" .OR. ( cType $ "LNCD" .AND. Empty( xValue ) .AND. ( cType != "C" .OR. Len( xValue ) == 0 ) )

// Whether a name is a word JSONPath writes after a dot: letters, digits and "_", the first no digit.
STATIC FUNCTION IsWord( cName )
   LOCAL nAt, c
   IF Empty( cName ) .OR. IsDigit( cName )
      RETURN .F.
   ENDIF
   FOR nAt := 1 TO Len( cName )
      c := SubStr( cName, nAt, 1 )
      IF ! ( IsAlpha( c ) .OR. IsDigit( c ) .OR. c == "_" )
         RETURN .F.
      ENDIF
   NEXT
RETURN .T.

// .NET's camel case: the first letter in lower case, and the upper-case letters that follow it but the last one before
// a lower-case letter (FirstName firstName, URLPath urlPath, ID id).
STATIC FUNCTION CamelCase( cName )
   LOCAL nAt, nLen := Len( cName )
   FOR nAt := 1 TO nLen
      IF nAt == 2 .AND. ! IsUpper( SubStr( cName, nAt, 1 ) )
         EXIT
      ENDIF
      IF nAt > 1 .AND. nAt < nLen .AND. ! IsUpper( SubStr( cName, nAt + 1, 1 ) )
         EXIT
      ENDIF
      cName := Left( cName, nAt - 1 ) + Lower( SubStr( cName, nAt, 1 ) ) + SubStr( cName, nAt + 1 )
   NEXT
RETURN cName

// The words of a name joined by cSeparator: a word starts at an upper-case letter after a lower-case letter or a
// digit, or after another upper-case letter when a lower-case letter follows it (FirstName First Name, URLPath URL
// Path); a "_" or "-" in the name separates words too.
STATIC FUNCTION Words( cName, cSeparator )
   LOCAL cOut := "", nAt, c, cBefore := "", cAfter
   FOR nAt := 1 TO Len( cName )
      c := SubStr( cName, nAt, 1 )
      cAfter := SubStr( cName, nAt + 1, 1 )
      IF c $ "_-"
         c := cSeparator
      ELSEIF IsUpper( c ) .AND. ! Empty( cOut ) .AND. Right( cOut, 1 ) != cSeparator .AND. ;
             ( IsLower( cBefore ) .OR. IsDigit( cBefore ) .OR. ( IsUpper( cBefore ) .AND. IsLower( cAfter ) ) )
         cOut += cSeparator
      ENDIF
      cOut += c
      cBefore := c
   NEXT
RETURN cOut

// The argument error of a method (BASE/0, the message as the operation), substituted by the handler's value.
// The class number of JsonSerializerOptions (s_nOptions): every thread that finds it first stores the same number.
STATIC FUNCTION OptionsClass()
   IF s_nOptions == NIL
      s_nOptions := ObjClassNumber( JsonSerializerOptions() )
   ENDIF
RETURN s_nOptions

STATIC FUNCTION ArgumentError( cOperation, aArgs )
   LOCAL oError := ErrorNew()
   oError:severity := ES_ERROR
   oError:genCode := EG_ARG
   oError:subSystem := "BASE"
   oError:description := "Argument error"
   oError:operation := cOperation
   oError:args := aArgs
   oError:canSubstitute := .T.
RETURN Eval( ErrorBlock(), oError )

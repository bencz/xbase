// JsonSerializerOptions, as .NET's: set until a call first uses them, then fixed (an assignment or AddConverter is
// BASE/39 and changes nothing; Converters gives a copy; a converter given the options cannot change them, nor the
// default options' a call given none uses); options holding a wrong value stay unused, so fixed they serve; only the
// class itself is options (a program class of its name is not; Use() without the serializer's key is BASE/0). One
// options object and the default options shared by threads and tasks: the same text everywhere, one converter object
// per class and member (the first contract kept wins). An ACCESS that returns its own object is a value that contains
// itself; one that raises lets its own error through, as .NET lets a getter's exception through.
#include "json.ch"

STATIC s_oMade

CLASS Item
   EXPORTED:
   VAR Id INIT 1
   ATTRIBUTE JsonConverter( "Tagger" )
   VAR Tag INIT "t"
ENDCLASS

// A converter that numbers its objects (s_oMade): what it writes tells which object wrote it.
CLASS Tagger
   EXPORTED:
   VAR nId
   METHOD Write( x, oOptions ) INLINE IIF( ::nId == NIL, ::nId := s_oMade:Add( 1 ), NIL ), x + LTrim( Str( ::nId ) )
   METHOD Read( x, cType, oOptions ) INLINE x
ENDCLASS

// A converter that tries to change the options it is given.
CLASS Meddler
   EXPORTED:
   METHOD Write( x, oOptions )
   METHOD Read( x, cType, oOptions ) INLINE x
ENDCLASS

METHOD Write( x, oOptions ) CLASS Meddler
   Try( {|| oOptions:MaxDepth := 1 } )
   Try( {|| oOptions:AddConverter( "ITEM", Self ) } )
RETURN x

CLASS Meddled
   EXPORTED:
   ATTRIBUTE JsonConverter( "Meddler" )
   VAR v INIT 5
ENDCLASS

CLASS Looped
   EXPORTED:
   VAR n INIT 1
   ACCESS Me INLINE Self
ENDCLASS

CLASS Failing
   EXPORTED:
   VAR n INIT 1
   ACCESS Broken INLINE ::n / "x"
ENDCLASS

CLASS JsonSerializerOptions2 // another class, whatever its name: no options
   EXPORTED:
   VAR MaxDepth INIT 64
ENDCLASS

PROCEDURE Main()
   LOCAL oS := JsonSerializer(), oOpt := JsonSerializerOptions(), h, a, t, x, c
   s_oMade := AtomicInt()

   ? "fixed after use:"
   oOpt:WriteIndented := .F.
   oOpt:AddConverter( "DATE", Meddler() )
   ? oS:Serialize( Item(), oOpt )
   Try( {|| oOpt:PropertyNamingPolicy := JSON_NAMING_CAMEL } )
   Try( {|| oOpt:DefaultIgnoreCondition := JSON_IGNORE_WHEN_NULL } )
   Try( {|| oOpt:WriteIndented := .T. } )
   Try( {|| oOpt:PropertyNameCaseInsensitive := .T. } )
   Try( {|| oOpt:NumberHandling := JSON_NUMBERS_WRITE_STRING } )
   Try( {|| oOpt:UnmappedMemberHandling := JSON_UNMAPPED_DISALLOW } )
   Try( {|| oOpt:MaxDepth := 2 } )
   Try( {|| oOpt:Converters := { => } } )
   Try( {|| oOpt:AddConverter( "ITEM", Tagger() ) } )
   h := oOpt:Converters
   h[ "ITEM" ] := Tagger()
   ? oOpt:PropertyNamingPolicy, oOpt:WriteIndented, oOpt:MaxDepth, Len( oOpt:Converters ), ;
     oOpt:ConverterFor( "item" ), ValType( oOpt:ConverterFor( "date" ) )
   ? oS:Serialize( Item(), oOpt ), oS:Serialize( { Date() - Date() }, oOpt )

   ? "a converter given the options:"
   ? oS:Serialize( { "d" => SToD( "20240102" ) }, oOpt )
   oOpt := JsonSerializerOptions():AddConverter( "ITEM", Meddler() )
   ? oS:Serialize( Item(), oOpt ), oOpt:MaxDepth
   ? oS:Serialize( { Item() } ) // the default options
   ? oS:Serialize( Meddled() ), oS:Serialize( { { { 1 } } } ) // its converter is given the default options: fixed
   x := ObjFromClass( "Meddler" )
   ? oS:Serialize( { "w" => x:Write( 1, JsonSerializerOptions() ) } )

   ? "wrong options stay unused:"
   oOpt := JsonSerializerOptions()
   oOpt:MaxDepth := 0
   Try( {|| oS:Serialize( 1, oOpt ) } )
   oOpt:MaxDepth := 5
   ? oS:Serialize( { 1 }, oOpt )
   oOpt := JsonSerializerOptions()
   oOpt:PropertyNamingPolicy := 99
   Try( {|| oS:Serialize( Item(), oOpt ) } )
   oOpt:PropertyNamingPolicy := 2.5
   Try( {|| oS:Serialize( Item(), oOpt ) } )
   oOpt:PropertyNamingPolicy := JSON_NAMING_UPPER
   ? oS:Serialize( Item(), oOpt )

   ? "only the class itself:"
   Try( {|| oS:Serialize( 1, JsonSerializerOptions2() ) } )
   Try( {|| JsonSerializerOptions():Use( {} ) } )
   Try( {|| JsonSerializerOptions():Use() } )

   ? "shared by threads and tasks:"
   s_oMade:Value := 0
   oOpt := JsonSerializerOptions()
   a := {}
   FOR x := 1 TO 4
      AAdd( a, ThreadStart( {|| Texts( oS, oOpt ) } ) )
   NEXT
   c := Texts( oS, oOpt )
   FOR EACH t IN a
      ? t:Join() == c
   NEXT
   a := {}
   FOR x := 1 TO 4
      AAdd( a, TaskRun( {|| Texts( oS, oOpt ) } ) )
   NEXT
   TaskWhenAll( a ):Wait()
   FOR EACH t IN a
      ? t:Result == c
   NEXT
   ? c, s_oMade:Value
   a := {}
   FOR x := 1 TO 4
      AAdd( a, ThreadStart( {|| Texts( oS ) } ) )
   NEXT
   c := Texts( oS )
   FOR EACH t IN a
      ? t:Join() == c
   NEXT
   ? c, s_oMade:Value

   ? "properties that fail:"
   Try( {|| oS:Serialize( Looped() ) } )
   Try( {|| oS:Serialize( { "a" => { Failing() } } ) } )
RETURN

// The texts of many objects and values, in one string.
STATIC FUNCTION Texts( oS, oOpt )
   LOCAL c := "", n
   FOR n := 1 TO 50
      c := oS:Serialize( Item(), oOpt ) + oS:Serialize( { n % 3, Item() }, oOpt ) + ;
           oS:Serialize( oS:Deserialize( '{"Id":7,"Tag":"x"}', "Item", oOpt ), oOpt )
   NEXT
RETURN c

STATIC PROCEDURE Try( bWork )
   LOCAL e
   TRY
      ? "no error:", ValType( Eval( bWork ) )
   CATCH e
      ? e:subSystem, LTrim( Str( e:subCode ) ), LTrim( Str( e:genCode ) ), e:operation, "|", e:description
   END
RETURN

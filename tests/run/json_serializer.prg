// JsonSerializer (json.ch): values and objects to JSON and back through the classes' reflection. Scalars, arrays and
// hashes as JsonEncode writes them; objects by their contracts (EXPORTED variables, own then inherited, JsonInclude,
// JsonIgnore with and without a condition, JsonName, JsonRequired satisfied, READONLY written but not read); every
// naming policy (also a codeblock) on names of several shapes; the ignore conditions; WriteIndented; case-insensitive
// matching (an exact key first); number handling both ways; MaxDepth at its limit; converters from the options (by
// class, by type), on a member and on a class, and their precedence; reading by AS types (CLASS, ARRAY OF CLASS
// nested, DATE with null and "", INTEGER, UNSIGNED, DOUBLE, alternatives, untyped members holding an object or a date);
// targets (a class's name in any letter case, a type form, an existing object, a function reference, NIL); a class's
// ASSIGN run while reading; the same value twice (not a cycle); and unicode text, emoji included, both ways.
#include "json.ch"

CLASS Entity
   EXPORTED:
   ATTRIBUTE JsonName( "id" ), JsonRequired()
   VAR nId AS INTEGER INIT 0
ENDCLASS

CLASS Address
   EXPORTED:
   VAR Street AS CHARACTER INIT ""
   VAR City
ENDCLASS

CLASS Line
   EXPORTED:
   VAR Product AS CHARACTER
   VAR Qty AS INTEGER INIT 1
   VAR Price AS NUMERIC INIT 0
ENDCLASS

CLASS Person INHERIT Entity
   EXPORTED:
   VAR FirstName AS CHARACTER
   VAR Born AS DATE
   VAR Active AS LOGICAL INIT .T.
   VAR Home AS CLASS Address
   VAR Lines AS ARRAY OF CLASS Line INIT {}
   VAR Grid AS ARRAY OF ARRAY OF CLASS Line INIT {}
   VAR Tags
   VAR Count AS UNSIGNED INIT 0
   VAR Ratio AS DOUBLE INIT 0.0
   VAR Either AS NUMERIC|CHARACTER
   VAR Stamp INIT "ro" READONLY
   ATTRIBUTE JsonIgnore()
   VAR Cache INIT "cache"
   ATTRIBUTE JsonIgnore( JSON_IGNORE_WHEN_NULL )
   VAR Note
   ATTRIBUTE JsonIgnore( JSON_IGNORE_NEVER )
   VAR Always
   HIDDEN:
   ATTRIBUTE JsonInclude()
   VAR Secret INIT "hidden" READONLY
   VAR NotShown INIT "never"
   EXPORTED:
   METHOD GetSecret() INLINE ::Secret
ENDCLASS

CLASS Names
   EXPORTED:
   VAR cFirstName INIT 1
   VAR URLPath INIT 2
   VAR ID INIT 3
   VAR x2Value INIT 4
   VAR already_snake INIT 5
   VAR lower INIT 6
ENDCLASS

CLASS Defaults
   EXPORTED:
   VAR xNil
   VAR lFalse INIT .F.
   VAR nZero INIT 0
   VAR cEmpty INIT ""
   VAR dEmpty INIT SToD( "" )
   VAR cSpace INIT " "
   VAR aEmpty INIT {}
   VAR nOne INIT 1
ENDCLASS

CLASS Holder
   EXPORTED:
   VAR Inner
   VAR When
   VAR Plain
ENDCLASS

CLASS GuardedBase
   EXPORTED:
   VAR Name
   VAR Value
ENDCLASS

CLASS Guarded INHERIT GuardedBase // its ASSIGN takes the base's variable Name: reading runs it
   EXPORTED:
   ATTRIBUTE JsonIgnore()
   VAR cLog INIT ""
   ASSIGN Name( c ) INLINE ::cLog += "[" + c + "]"
ENDCLASS

CLASS Upper2
   EXPORTED:
   METHOD Write( x, oOptions ) INLINE IIF( ValType( x ) == "C", Upper( x ), x )
   METHOD Read( x, cType, oOptions ) INLINE IIF( ValType( x ) == "C", Lower( x ) + "/" + IIF( cType == NIL, "", ;
      cType ), x )
ENDCLASS

CLASS Passthrough // the value as given: written as without converters
   EXPORTED:
   METHOD Write( x, oOptions ) INLINE x
   METHOD Read( x, cType, oOptions ) INLINE x
ENDCLASS

CLASS CompactDate
   EXPORTED:
   METHOD Write( d, oOptions ) INLINE DToS( d )
   METHOD Read( x, cType, oOptions ) INLINE SToD( x )
ENDCLASS

CLASS MoneyText
   EXPORTED:
   METHOD Write( m, oOptions ) INLINE LTrim( Str( m:Amount, 10, 2 ) ) + " " + m:Currency
   METHOD Read( x, cType, oOptions ) INLINE Money():Make( Val( x ), SubStr( x, At( " ", x ) + 1 ) )
ENDCLASS

CLASS MoneyPair
   EXPORTED:
   METHOD Write( m, oOptions ) INLINE { m:Amount, m:Currency }
   METHOD Read( x, cType, oOptions ) INLINE Money():Make( x[ 1 ], x[ 2 ] )
ENDCLASS

ATTRIBUTE JsonConverter( "MoneyText" )
CLASS Money
   EXPORTED:
   VAR Amount INIT 0
   VAR Currency INIT "EUR"
   METHOD Make( n, c ) INLINE ( ::Amount := n, ::Currency := c, Self )
ENDCLASS

CLASS Invoice
   EXPORTED:
   VAR Total AS CLASS Money
   ATTRIBUTE JsonConverter( "MoneyPair" )
   VAR Paid AS CLASS Money
   ATTRIBUTE JsonConverter( "Upper2" )
   VAR Code
   VAR Due AS DATE
   VAR Items AS ARRAY OF CLASS Money INIT {}
ENDCLASS

CLASS Numer
   EXPORTED:
   VAR v
ENDCLASS

CLASS Node
   EXPORTED:
   VAR Next
ENDCLASS

FUNCTION NewHolder()
   LOCAL o := Holder()
   o:Inner := Address()
   o:When := SToD( "" )
RETURN o

PROCEDURE Main()
   LOCAL oS := JsonSerializer(), o, c, p, oOpt, l, a, h, n, e

   ? "scalars:", oS:Serialize( NIL ), oS:Serialize( .T. ), oS:Serialize( 12 ), oS:Serialize( -0.5 ), ;
      oS:Serialize( 1.0 ), oS:Serialize( "a" + Chr( 34 ) + "b" ), oS:Serialize( SToD( "20240229" ) ), ;
      oS:Serialize( SToD( "" ) )
   ? "containers:", oS:Serialize( {} ), oS:Serialize( { => } ), oS:Serialize( { 1, { "k" => { NIL, .F. } } } )
   ? "same twice:", oS:Serialize( { a := { 1 }, a } ), oS:Serialize( { "x" => ( h := { "k" => 1 } ), "y" => h } )

   o := Person()
   o:nId := 7
   o:FirstName := "Ana"
   o:Born := SToD( "19900102" )
   o:Home := Address()
   o:Home:Street := "Main St"
   o:Home:City := "Lisbon"
   l := Line()
   l:Product := "Pen"
   l:Price := 1.5
   AAdd( o:Lines, l )
   AAdd( o:Grid, { l, Line() } )
   o:Tags := { "a", 1, .F., NIL, { "k" => SToD( "20200101" ) } }
   o:Count := 3
   o:Ratio := 0.25
   o:Either := "text"
   c := oS:Serialize( o )
   ? c
   p := oS:Deserialize( c, "Person" )
   ? p:ClassName(), p:nId, p:FirstName, p:Born, p:Active, p:Home:ClassName(), p:Home:Street, p:Home:City
   ? Len( p:Lines ), p:Lines[ 1 ]:ClassName(), p:Lines[ 1 ]:Product, p:Lines[ 1 ]:Qty, p:Lines[ 1 ]:Price
   ? Len( p:Grid ), Len( p:Grid[ 1 ] ), p:Grid[ 1 ][ 2 ]:ClassName(), p:Grid[ 1 ][ 2 ]:Qty
   ? ValType( p:Tags[ 5 ] ), p:Tags[ 5 ][ "k" ], p:Count, p:Ratio, p:Either, p:Stamp, p:Cache, p:Note, p:GetSecret()
   ? "round trip:", oS:Serialize( p ) == c
   o:Note := "noted"
   ? oS:Serialize( o ) == c, At( '"Note":"noted"', oS:Serialize( o ) ) > 0
   p := oS:Deserialize( '{"id":1,"Stamp":"changed","Secret":"set","Cache":"no","NotShown":"no"}', "person" )
   ? "readonly/include:", p:Stamp, p:GetSecret(), p:Cache

   ? "naming:"
   oOpt := JsonSerializerOptions()
   FOR EACH n IN { JSON_NAMING_DECLARED, JSON_NAMING_CAMEL, JSON_NAMING_PASCAL, JSON_NAMING_SNAKE, JSON_NAMING_KEBAB, ;
                   JSON_NAMING_LOWER, JSON_NAMING_UPPER, {| cName | "_" + cName } }
      oOpt := JsonSerializerOptions() // options change no more once used: new ones for each policy
      oOpt:PropertyNamingPolicy := n
      c := oS:Serialize( Names(), oOpt )
      ? c, oS:Serialize( oS:Deserialize( c, "Names", oOpt ), oOpt ) == c
   NEXT
   oOpt := JsonSerializerOptions()
   oOpt:PropertyNamingPolicy := JSON_NAMING_SNAKE
   ? oS:Serialize( o, oOpt ) // JsonName stays as written

   ? "ignore:"
   oOpt := JsonSerializerOptions()
   ? oS:Serialize( Defaults(), oOpt )
   oOpt := JsonSerializerOptions()
   oOpt:DefaultIgnoreCondition := JSON_IGNORE_WHEN_NULL
   ? oS:Serialize( Defaults(), oOpt )
   oOpt := JsonSerializerOptions()
   oOpt:DefaultIgnoreCondition := JSON_IGNORE_WHEN_DEFAULT
   ? oS:Serialize( Defaults(), oOpt )
   ? oS:Serialize( Person(), oOpt ) // Always is written whatever the default says

   ? "indented:"
   oOpt := JsonSerializerOptions()
   oOpt:WriteIndented := .T.
   ? oS:Serialize( { "a" => { 1, Address() } }, oOpt )

   ? "case:"
   oOpt := JsonSerializerOptions()
   p := oS:Deserialize( '{"id":3,"ID":4,"firstname":"Q","FirstName":"Exact"}', "Person", oOpt )
   ? p:nId, p:FirstName
   oOpt := JsonSerializerOptions()
   oOpt:PropertyNameCaseInsensitive := .T.
   p := oS:Deserialize( '{"ID":4,"firstname":"Q"}', "Person", oOpt )
   ? p:nId, p:FirstName
   p := oS:Deserialize( '{"id":5,"FIRSTNAME":"first","FirstName":"Exact"}', "Person", oOpt )
   ? p:nId, p:FirstName

   ? "numbers:"
   oOpt := JsonSerializerOptions()
   oOpt:NumberHandling := JSON_NUMBERS_WRITE_STRING
   ? oS:Serialize( { 1, 2.5, -3, 10 ^ 20, "7" }, oOpt )
   oOpt := JsonSerializerOptions()
   oOpt:NumberHandling := JSON_NUMBERS_READ_STRING
   p := oS:Deserialize( '{"id":"12","Ratio":"0.5","Count":"9","Either":"3","Lines":[{"Qty":"2","Price":"-1.25"}]}', ;
                        "Person", oOpt )
   ? p:nId, p:Ratio, p:Count, p:Either, p:Lines[ 1 ]:Qty, p:Lines[ 1 ]:Price
   p := oS:Deserialize( '{"id":1,"FirstName":"12"}', "Person", oOpt )
   ? p:FirstName, ValType( p:FirstName )
   p := oS:Deserialize( '{"id":2,"Ratio":1,"Count":4}', "Person" )
   ? p:nId, p:Ratio, p:Count
   // INTEGER members take numbers written as integers only, as .NET's Int32 and Int64 do: 2.0 is a mismatch
   TRY
      oS:Deserialize( '{"id":2.0,"Ratio":1,"Count":4.0}', "Person" )
   CATCH e
      ? e:subCode, e:description
   END

   ? "depth:"
   oOpt := JsonSerializerOptions()
   oOpt:MaxDepth := 3
   n := Node()
   n:Next := { { 1 } }
   ? oS:Serialize( n, oOpt ), Len( oS:Deserialize( '[[[1]]]', "ARRAY OF ARRAY OF ARRAY OF INTEGER", oOpt ) )

   ? "converters:"
   o := Invoice()
   o:Total := Money():Make( 9.5, "USD" )
   o:Paid := Money():Make( 2, "GBP" )
   o:Code := "ab"
   o:Due := SToD( "20240105" )
   o:Items := { Money():Make( 1, "EUR" ), Money():Make( 3, "CHF" ) }
   c := oS:Serialize( o )
   ? c
   p := oS:Deserialize( c, "Invoice" )
   ? p:Total:ClassName(), p:Total:Amount, p:Total:Currency, p:Paid:Amount, p:Paid:Currency, p:Code, p:Due, ;
      p:Items[ 2 ]:Currency
   oOpt := JsonSerializerOptions():AddConverter( "date", CompactDate() ):AddConverter( "MONEY", MoneyPair() )
   c := oS:Serialize( o, oOpt )
   ? c
   p := oS:Deserialize( c, "Invoice", oOpt )
   ? p:Total:Amount, p:Total:Currency, p:Due, p:Items[ 1 ]:Currency
   ? oS:Serialize( { SToD( "20000101" ), NIL, "x" }, oOpt ), oS:Deserialize( '"20221231"', "DATE", oOpt )
   oOpt := JsonSerializerOptions():AddConverter( "CHARACTER", Upper2() )
   ? oS:Serialize( { "abc", { "k" => "v" } }, oOpt ), oS:Deserialize( '["ABC"]', "ARRAY OF CHARACTER", oOpt )[ 1 ]
   oOpt := JsonSerializerOptions():AddConverter( "Address", Passthrough() ):AddConverter( "Money", Passthrough() )
   ? oS:Serialize( { Address(), Money():Make( 4, "JPY" ), { Address() } }, oOpt )
   ? oS:Serialize( o, oOpt ) // the member's converter, then the options', then the class's

   ? "targets:"
   a := oS:Deserialize( '[{"Product":"A","Qty":2},{"Product":"B"},null]', "ARRAY OF CLASS Line" )
   ? Len( a ), a[ 1 ]:Qty, a[ 2 ]:Qty, a[ 2 ]:Product, a[ 3 ]
   a := oS:Deserialize( '[{"v":1}]', "ARRAY OF Numer" ) // a class's name alone, part of a type's name
   ? a[ 1 ]:ClassName(), a[ 1 ]:v, oS:Deserialize( '{"v":2}', "numer" ):v
   a := oS:Deserialize( '[1,2,null]', "ARRAY OF INTEGER|CHARACTER" ) // (ARRAY OF INTEGER)|CHARACTER, as declared
   ? a[ 1 ], a[ 2 ], a[ 3 ], oS:Deserialize( '"x"', "ARRAY OF INTEGER|CHARACTER" )
   TRY
      oS:Deserialize( '[1,2.0,null]', "ARRAY OF INTEGER|CHARACTER" )
   CATCH e
      ? e:subCode, e:description
   END
   a := oS:Deserialize( '[1,"x",null,{"k":[1]}]', "ARRAY OF ANY" )
   ? a[ 1 ], a[ 2 ], a[ 3 ], a[ 4 ][ "k" ][ 1 ]
   ? oS:Deserialize( '"2024-03-01"', "DATE" ), oS:Deserialize( 'null', "DATE" ), oS:Deserialize( '""', "DATE" ), ;
      ValType( oS:Deserialize( 'null', "DATE" ) ), oS:Deserialize( '5', "integer" ), ;
      oS:Deserialize( '{"a":1}', NIL )[ "a" ]
   p := NewHolder()
   ? oS:Deserialize( '{"Inner":{"City":"Porto"},"When":"2001-02-03","Plain":{"z":1}}', p ) == p, ;
      p:Inner:ClassName(), p:Inner:City, p:When, ValType( p:Plain )
   p := oS:Deserialize( '{"Inner":{"City":"Faro"},"When":null}', @NewHolder() )
   ? p:Inner:City, Empty( p:When ), ValType( p:When )
   p := oS:Deserialize( '{"Name":"a","Value":1,"Unknown":2}', Guarded() )
   ? p:cLog, p:Value, p:Name
   ? oS:Deserialize( '{"Name":"b","cLog":"no"}', p ):cLog, oS:Serialize( p )

   ? "unicode:"
   c := oS:Serialize( { "ação", "日本語", "😀 ok", "tab" + Chr( 9 ) + "nl" + Chr( 10 ) + "q" + Chr( 34 ) + "\" } )
   ? c
   a := oS:Deserialize( c, "ARRAY OF CHARACTER" )
   ? a[ 1 ], a[ 2 ], a[ 3 ], Len( a[ 4 ] ), oS:Serialize( a ) == c
   ? oS:Deserialize( '"\u00e7\ud83d\ude00"', "CHARACTER" ) // escapes, a surrogate pair
RETURN

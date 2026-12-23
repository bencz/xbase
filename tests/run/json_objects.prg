// Objects and JSON through their classes' reflection: JsonEncode() writes an object's EXPORTED instance variables
// under their names as declared (its own and inherited ones, in its class's order; not HIDDEN, PROTECTED or class
// variables, nor ACCESS methods),
// nested objects, arrays of objects, objects of the runtime's classes (an Error); JsonDecode( cJson, oObject ) fills
// the variables an assignment from outside reaches (names in any letter case; READONLY, HIDDEN, PROTECTED and unknown
// keys left alone), a variable holding an object from a JSON object into that object, a date variable from
// "YYYY-MM-DD", "" or null; and the errors: a JSON value that is no object, a date variable given other text, a value
// a runtime class's variable refuses, a C structure written or filled, a target that is no object. A query row's
// columns of any names; a hash written while destructors that change it are due (each key once).
// __JsonEncodePlain( x, nMaxDepth ): the text JsonSerializer():Serialize() gives for values without an object (keys
// that are numbers and dates, dates, nesting at the serializer's MaxDepth), NIL for an object at any depth, nesting
// past nMaxDepth (or 512), a value that contains itself, a codeblock; nMaxDepth that is not a number from 1.
STATIC s_hBig // the hash written while the destructors of Garbage objects change it

PROCEDURE Main()
   LOCAL o := Person():New( "Ana", 31 ), p, e, c
   o:address:city := "Lisboa"
   o:born := SToD( "19930415" )
   o:tags := { "a", "b" }
   ? JsonEncode( o )
   ? JsonEncode( { o, Person():New( "Rui", 40 ) } )
   ? JsonEncode( Employee():New( "Eva", 28 ), .T. )
   e := ErrorNew()
   e:subSystem := "TEST"
   e:subCode := 7
   e:description := "described"
   ? JsonEncode( e )
   ? JsonEncode( Blank():New() ), JsonEncode( { "o" => Blank():New() } )

   c := JsonEncode( o )
   p := JsonDecode( c, Person():New() )
   ? p:ClassName(), p:name, p:age, p:address:city, p:born, ValType( p:born ), Len( p:tags ), p:Hidden(), ;
      JsonEncode( p ) == c
   p := Person():New( "x", 1 )
   ? JsonDecode( '{"NAME":"Upper","Age":7,"unknown":1,"secret":"no","shown":"no","id":99,"count":5}', p ) == p, ;
      p:name, p:age, p:Hidden(), p:id, Person():count
   ? JsonDecode( '{"born":"","address":null}', p ):born, ValType( p:born ), ValType( p:address )
   p:born := SToD( "20000101" )
   ? JsonDecode( '{"born":null,"tags":{"k":1}}', p ):born, ValType( p:born ), ValType( p:tags )
   p := Employee():New()
   JsonDecode( '{"name":"Inherited","boss":{"name":"Chief","age":60,"boss":1},"extra":{"name":"Top"},"salary":1.5}', p )
   ? p:name, p:boss:name, p:boss:age, ValType( p:boss ), ValType( p:extra ), p:extra[ "name" ], p:salary
   e := ErrorNew()
   JsonDecode( '{"subcode":12,"description":"from json","cargo":[1,2],"args":"ignored"}', e )
   ? e:subCode, e:description, Len( e:cargo ), ValType( e:args )
   Rows()
   Destructors()
   Plain()

   ErrorBlock( {| x | QOut( "error:", x:genCode, x:subCode, x:description, x:operation ), Break( x ) } )
   FOR EACH c IN { {|| JsonDecode( "[1]", Person():New() ) }, {|| JsonDecode( "1", Person():New() ) }, ;
                   {|| JsonDecode( '{"born":"2024-02-30"}', Person():New() ) }, ;
                   {|| JsonDecode( '{"born":"20240101"}', Person():New() ) }, ;
                   {|| JsonDecode( '{"subcode":"x"}', ErrorNew() ) }, {|| JsonDecode( '{"a":1}', { => } ) }, ;
                   {|| JsonEncode( { JPoint() } ) }, {|| JsonDecode( '{"x":1}', JPoint() ) } }
      BEGIN SEQUENCE
         ? "result:", JsonEncode( Eval( c ) )
      END SEQUENCE
   NEXT
RETURN

// The values __JsonEncodePlain() writes in one walk, as JsonSerializer does (its default MaxDepth, 64), and those it
// leaves to the serializer (NIL).
STATIC PROCEDURE Plain()
   LOCAL nMax := JsonSerializerOptions():MaxDepth, aSelf := { 1 }, x, e, c
   LOCAL aPlain := { NIL, 1, -2.5, "x" + Chr( 10 ) + '"', .T., SToD( "20240229" ), SToD( "" ), {}, { => }, ;
                     { 1 => "one", 2.5 => "half", SToD( "20000101" ) => "date", "s" => { 1, { "b" => .F. } } }, ;
                     { { 1 }, { 1 } }, Nested( nMax ) }
   AAdd( aSelf, aSelf )
   ? "MaxDepth:", nMax
   FOR EACH x IN aPlain
      c := __JsonEncodePlain( x, nMax )
      ? "  plain:", IIF( Len( c ) > 70, Left( c, 3 ) + "... " + LTrim( Str( Len( c ) ) ), c ), ;
        c == JsonSerializer():Serialize( x ), c == JsonEncode( x )
   NEXT
   ? "  past the serializer's limit:", __JsonEncodePlain( Nested( nMax + 1 ), nMax ), Serialized( Nested( nMax + 1 ) )
   ? "  without nMaxDepth:", Len( __JsonEncodePlain( Nested( 512 ) ) ), __JsonEncodePlain( Nested( 513 ) )
   FOR EACH x IN { Blank():New(), { 1, Blank():New() }, { "a" => { "b" => { 1, { "c" => Blank():New() } } } }, ;
                   ErrorNew(), aSelf, {|| 1 }, { "k" => @Plain() } }
      ? "  not plain:", __JsonEncodePlain( x, nMax ), Serialized( x )
   NEXT
   FOR EACH x IN { "64", 0, -1 }
      TRY
         __JsonEncodePlain( 1, x )
         ? "  nMaxDepth", x, "taken"
      CATCH e
         ? "  nMaxDepth", x, e:subSystem, e:subCode, e:genCode, e:operation
      END
   NEXT
RETURN

// Arrays nested n levels deep: { { ... { } ... } }.
STATIC FUNCTION Nested( n )
   LOCAL aTop := {}, a := aTop, i
   FOR i := 2 TO n
      AAdd( a, {} )
      a := a[ 1 ]
   NEXT
RETURN aTop

// What JsonSerializer():Serialize() gives: its text's start, or its error's code and description's start.
STATIC FUNCTION Serialized( x )
   LOCAL c, e
   TRY
      c := Left( JsonSerializer():Serialize( x ), 30 )
   CATCH e
      c := LTrim( Str( e:subCode ) ) + "/" + LTrim( Str( e:genCode ) ) + " " + Left( e:description, 30 )
   END
RETURN c

// A query's row: its columns, whatever names they have, are its variables (ObjVars()) and its JSON object's names.
STATIC PROCEDURE Rows()
   LOCAL oRow := __RowNew( __RowTemplate( { "_ID", "1ST", "NAME" } ), { 1, 2, "x" } ), a := ObjVars( oRow )
   ? Len( a ), a[ 1 ], a[ 2 ], a[ 3 ], JsonEncode( oRow )
RETURN

// Writing a hash of many keys while collections run destructors that change it: none runs while it is written, so
// the text holds each key once and reads back.
STATIC PROCEDURE Destructors()
   LOCAL n, cText
   s_hBig := { => }
   FOR n := 1 TO 200000
      s_hBig[ n ] := n
   NEXT
   FOR n := 1 TO 20000
      Garbage():New()
   NEXT
   cText := JsonEncode( s_hBig )
   ? "destructors", Len( JsonDecode( cText ) ), Len( s_hBig )
RETURN

CLASS Garbage
   METHOD New() INLINE Self
   DESTRUCTOR Gone
ENDCLASS

METHOD Gone() CLASS Garbage
   HDel( s_hBig, 1 )
   s_hBig[ 1 ] := "again"
RETURN NIL

CLASS Address
   VAR city INIT ""
ENDCLASS

CLASS Person
   VAR name
   VAR age INIT 0
   VAR address
   VAR born INIT CToD( "" )
   VAR tags INIT {}
   VAR id INIT 1 READONLY
   CLASSVAR count INIT 0
   METHOD New( cName, nAge )
   METHOD Hidden() INLINE ::secret
   ACCESS shown INLINE "computed"
   HIDDEN:
   VAR secret INIT "hidden"
   PROTECTED:
   VAR inner INIT "protected"
ENDCLASS

METHOD New( cName, nAge ) CLASS Person
   ::name := cName
   ::age := IIF( nAge == NIL, 0, nAge )
   ::address := Address():New()
RETURN Self

CLASS Employee INHERIT Person
   VAR salary INIT 1000
   VAR boss
   VAR extra
   METHOD New( cName, nAge )
ENDCLASS

METHOD New( cName, nAge ) CLASS Employee
   ::Person:New( cName, nAge )
   ::boss := Person():New( "Boss", 50 )
RETURN Self

CLASS Blank
ENDCLASS

STRUCTURE JPoint
   x AS INT32
   y AS INT32
ENDSTRUCTURE

// Objects and JSON through their classes' reflection: JsonEncode() writes an object's EXPORTED instance variables
// under their names as declared (its own and inherited ones, in its class's order; not HIDDEN, PROTECTED or class
// variables, nor ACCESS methods),
// nested objects, arrays of objects, objects of the runtime's classes (an Error); JsonDecode( cJson, oObject ) fills
// the variables an assignment from outside reaches (names in any letter case; READONLY, HIDDEN, PROTECTED and unknown
// keys left alone), a variable holding an object from a JSON object into that object, a date variable from
// "YYYY-MM-DD", "" or null; and the errors: a JSON value that is no object, a date variable given other text, a value
// a runtime class's variable refuses, a C structure written or filled, a target that is no object. A query row's
// columns of any names; a hash written while destructors that change it are due (each key once). __JsonPlain():
// .T. for values without an object, .F. for an object at any depth, a value that contains itself and nesting past
// 512 levels; a codeblock is plain (JsonEncode refuses it itself); its argument left out is NIL.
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

// Which values JsonEncode writes as JsonSerializer would: those without an object, cycle or excess nesting.
STATIC PROCEDURE Plain()
   LOCAL aSelf := { 1 }, hSelf := { "a" => 1 }, aDeep := {}, aNear := {}, a, n, aTwice := { 1 }
   AAdd( aSelf, aSelf )
   hSelf[ "me" ] := { hSelf }
   a := aDeep
   FOR n := 1 TO 600
      AAdd( a, {} )
      a := a[ 1 ]
   NEXT
   a := aNear
   FOR n := 1 TO 500
      AAdd( a, {} )
      a := a[ 1 ]
   NEXT
   ? "plain:", __JsonPlain( NIL ), __JsonPlain( 1 ), __JsonPlain( "x" ), __JsonPlain( Date() ), __JsonPlain(), ;
     __JsonPlain( {} ), __JsonPlain( { => } ), __JsonPlain( { "a" => { 1, { "b" => .T. } }, "c" => "d" } ), ;
     __JsonPlain( { aTwice, aTwice } ), __JsonPlain( aNear ), __JsonPlain( {|| 1 } )
   ? "not plain:", __JsonPlain( Blank():New() ), __JsonPlain( { 1, Blank():New() } ), ;
     __JsonPlain( { "a" => { "b" => { 1, 2, { "c" => Blank():New() } } } } ), __JsonPlain( ErrorNew() ), ;
     __JsonPlain( aSelf ), __JsonPlain( hSelf ), __JsonPlain( aDeep )
RETURN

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

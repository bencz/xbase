// Reflection on members: names kept as declared while messages stay upper case (a variable reached in any letter
// case, ObjVars() unchanged); ObjVars( o, .T. ) and ObjMethods( o, .T. ) details (reflect.ch: the message, the name
// as declared, the AS type's form, the attributes, the scope, READONLY, the declaring class, the slot, a method's
// parameters, the kind), lAll for every scope; the type forms (each name in upper case, synonyms as CHARACTER, BLOCK
// and ANY, CLASS name as written, ARRAY OF type nested, alternatives, TYPE name); inherited members; class variables; a
// runtime class (Error); ObjFromClass() (any letter case; NIL for an unknown class, an interface, a STATIC CLASS);
// __ObjGetSlot()/__ObjSetSlot() (an EXPORTED variable read, assigned when not READONLY; a HIDDEN one, or a READONLY
// one assigned, refused without JsonInclude, reflection_classes.prg); and the argument errors.
#include "reflect.ch"

INTERFACE IShape
   METHOD Area()
ENDINTERFACE

CLASS Shape
   EXPORTED:
   VAR cName AS STRING INIT "shape"
   VAR nSides AS INTEGER INIT 0 READONLY
   CLASSVAR nMade AS NUMERIC INIT 0
   METHOD Describe( cPrefix AS CHARACTER, nWidth ) AS STRING
   PROTECTED:
   VAR nCode AS USUAL INIT 7
ENDCLASS

METHOD Describe( cPrefix, nWidth ) CLASS Shape
RETURN cPrefix + ::cName + Str( nWidth, 1 )

CLASS Polygon INHERIT Shape IMPLEMENTS IShape
   EXPORTED:
   VAR aPoints AS ARRAY OF ARRAY OF NUMERIC INIT {}
   VAR oOwner AS CLASS Person
   VAR aPeople AS ARRAY OF CLASS Person
   VAR xEither AS NUMERIC|CHARACTER|NIL
   VAR bRule AS CODEBLOCK
   VAR dWhen TYPE Date
   VAR oOther TYPE Person
   VAR hMap AS HASH
   VAR oAny AS OBJECT
   VAR xAll AS ANYTYPE
   VAR untyped
   METHOD Area() AS DOUBLE
   ACCESS Label INLINE Upper( ::cName )
   ASSIGN Label( c AS STRING ) INLINE ::cName := c
   HIDDEN:
   VAR mySecret INIT "s"
ENDCLASS

METHOD Area() CLASS Polygon
RETURN 0.0

STATIC CLASS Local
   VAR x
ENDCLASS

CLASS Person
   EXPORTED:
   VAR FirstName INIT "Ana"
ENDCLASS

PROCEDURE Main()
   LOCAL o := Polygon(), a, e, oNew, nSecret, nSides
   o:cname := "tri"
   o:CNAME += "angle"
   ? o:cName, o:CNAME, o:cname, ObjHasVar( o, "cname" ), ObjHasVar( o, "CName" )
   ? Join( ObjVars( o ) )
   ? Join( ObjMethods( o ) )
   ? Join( ObjVars( o, .F., .T. ) )
   ? "vars:"
   FOR EACH a IN ObjVars( o, .T. )
      ? Details( a )
   NEXT
   ? "all vars:"
   FOR EACH a IN ObjVars( o, .T., .T. )
      IF a[ MEMBER_SCOPE ] != MEMBER_EXPORTED
         ? Details( a )
      ENDIF
   NEXT
   ? "methods:"
   FOR EACH a IN ObjMethods( o, .T. )
      ? Details( a )
   NEXT
   ? "error object:"
   a := ObjVars( ErrorNew(), .T. )
   ? Details( a[ 1 ] )
   ? Details( a[ 2 ] )
   ? Len( ObjMethods( ErrorNew(), .T. ) )

   oNew := ObjFromClass( "polygon" )
   ? oNew:ClassName(), oNew:cName, Len( oNew:aPoints ), oNew == o, ObjFromClass( "PERSON" ):FirstName
   ? ObjFromClass( "NoSuchClass" ), ObjFromClass( "IShape" ), ObjFromClass( "Local" ), ObjFromClass( "" )

   a := ObjVars( o, .T., .T. )
   AEval( a, {| m | IIF( m[ MEMBER_NAME ] == "MYSECRET", nSecret := m[ MEMBER_SLOT ], NIL ) } )
   AEval( a, {| m | IIF( m[ MEMBER_NAME ] == "NSIDES", nSides := m[ MEMBER_SLOT ], NIL ) } )
   AEval( a, {| m | IIF( m[ MEMBER_NAME ] == "CNAME", e := m[ MEMBER_SLOT ], NIL ) } )
   ? "readonly slot:", __ObjGetSlot( o, nSides ), o:nSides
   ? "exported slot:", __ObjGetSlot( o, e ), __ObjSetSlot( o, e, "new" ), o:cName

   FOR EACH a IN { {|| ObjVars( 1 ) }, {|| ObjVars( o, "x" ) }, {|| ObjMethods( o, .T., 1 ) }, ;
                   {|| ObjFromClass( 1 ) }, {|| ObjFromClass() }, {|| __ObjGetSlot( o, 0 ) }, ;
                   {|| __ObjGetSlot( o, 99 ) }, {|| __ObjGetSlot( "x", 1 ) }, {|| __ObjSetSlot( o, 1 ) }, ;
                   {|| __ObjGetSlot( o, "1" ) }, {|| __ObjGetSlot( o, nSecret ) }, ;
                   {|| __ObjSetSlot( o, nSecret, "new" ) }, {|| __ObjSetSlot( o, nSides, 3 ) } }
      TRY
         Eval( a )
         ? "no error"
      CATCH e
         ? "error:", e:subSystem, e:subCode, e:operation, e:description
      END
   NEXT
RETURN

STATIC FUNCTION Join( a )
   LOCAL c := "", x
   FOR EACH x IN a
      c += IIF( Empty( c ), "", " " ) + x
   NEXT
RETURN c

// A member's details on one line.
STATIC FUNCTION Details( a )
   LOCAL c := a[ MEMBER_NAME ] + " " + a[ MEMBER_DECLARED ] + " [" + IIF( a[ MEMBER_TYPE ] == NIL, "NIL", ;
      a[ MEMBER_TYPE ] ) + "] attrs " + LTrim( Str( Len( a[ MEMBER_ATTRIBUTES ] ) ) ) + " scope " + ;
      LTrim( Str( a[ MEMBER_SCOPE ] ) ) + IIF( a[ MEMBER_READONLY ], " readonly", "" ) + " of " + a[ MEMBER_CLASS ] + ;
      " slot " + LTrim( Str( a[ MEMBER_SLOT ] ) ) + " kind " + LTrim( Str( a[ MEMBER_KIND ] ) ), p
   IF Len( a ) != MEMBER_LEN
      c += " (length " + LTrim( Str( Len( a ) ) ) + ")"
   ENDIF
   FOR EACH p IN a[ MEMBER_PARAMS ]
      c += " (" + p[ PARAM_NAME ] + " " + IIF( p[ PARAM_TYPE ] == NIL, "NIL", p[ PARAM_TYPE ] ) + ")"
   NEXT
RETURN c

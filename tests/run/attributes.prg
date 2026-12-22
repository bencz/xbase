// ATTRIBUTE lines before a class and its members, read back with ObjAttributes(): several attributes on a line and
// several lines adding up in order; names kept as written; constant arguments of every kind (literals, #define
// constants, folded expressions, arrays and hashes of constants, codeblocks, function references, none, empty
// parentheses); the variables of one VAR line sharing a list; CLASSVAR, METHOD, ACCESS, ASSIGN (its "_NAME" message)
// and OPERATOR members; a member found by its name in any letter case, of any scope; a member without attributes and
// one the class does not answer ({}); inheritance (a subclass's own class attributes only, all of its line with
// lInherited, an inherited member's attributes, an overriding method's own); a STATIC CLASS; the attributes made anew
// at each call; and the argument errors.
#include "reflect.ch"

#define ROOT "/api"
#define LIMIT 100

ATTRIBUTE Route( ROOT + "/users" ), ApiController
ATTRIBUTE Description( "users" ), Version( 2, LIMIT * 2 )
CLASS UserController
   EXPORTED:
   ATTRIBUTE JsonName( "id" )
   ATTRIBUTE Required(), Range( 1, LIMIT )
   VAR nId INIT 0
   ATTRIBUTE MaxLength( 40 )
   VAR cFirst, cLast
   VAR plain
   ATTRIBUTE Counter( -1.5, .T., .F., NIL )
   CLASSVAR count INIT 0
   ATTRIBUTE Mixed( { 1, "two", { 3 } }, { "k" => "v", 1 => .T. }, {| x | x * 2 }, @Twice() )
   METHOD Get( id )
   ATTRIBUTE Computed()
   ACCESS Full INLINE ::cFirst + " " + ::cLast
   ATTRIBUTE Setter( "full" )
   ASSIGN Full( c ) INLINE ::cFirst := c
   ATTRIBUTE Overloaded( "+" )
   OPERATOR "+" ARG x INLINE ::nId + x
   HIDDEN:
   ATTRIBUTE Secret()
   VAR token
ENDCLASS

METHOD Get( id ) CLASS UserController
RETURN id

ATTRIBUTE Admin()
CLASS AdminController INHERIT UserController
   EXPORTED:
   ATTRIBUTE Override()
   METHOD Get( id )
ENDCLASS

METHOD Get( id ) CLASS AdminController
RETURN -id

CLASS PlainController INHERIT UserController
ENDCLASS

ATTRIBUTE Local( "static" )
STATIC CLASS Hidden
   ATTRIBUTE Tag()
   VAR x
ENDCLASS

CLASS NoAttributes
   VAR x
ENDCLASS

FUNCTION Twice( n )
RETURN n * 2

PROCEDURE Main()
   LOCAL o := UserController(), a, aMixed, e, aOne, aTwo
   ? "class:", Show( ObjAttributes( o ) )
   ? "nid:", Show( ObjAttributes( o, "nId" ) )
   ? "NID:", Show( ObjAttributes( o, "NID" ) ), "_nid:", Show( ObjAttributes( o, "_nid" ) )
   ? "cFirst:", Show( ObjAttributes( o, "cfirst" ) ), "cLast:", Show( ObjAttributes( o, "CLAST" ) )
   ? "plain:", Show( ObjAttributes( o, "plain" ) ), "unknown:", Show( ObjAttributes( o, "nope" ) )
   ? "count:", Show( ObjAttributes( o, "count" ) )
   ? "full:", Show( ObjAttributes( o, "Full" ) ), "_full:", Show( ObjAttributes( o, "_Full" ) )
   ? "+:", Show( ObjAttributes( o, "+" ) ), "token:", Show( ObjAttributes( o, "token" ) )
   aMixed := ObjAttributes( o, "get" )
   ? "get:", Len( aMixed ), aMixed[ 1 ][ ATTRIBUTE_NAME ], Len( aMixed[ 1 ][ ATTRIBUTE_ARGS ] )
   a := aMixed[ 1 ][ ATTRIBUTE_ARGS ]
   ? Show( a[ 1 ] ), a[ 2 ][ "k" ], a[ 2 ][ 1 ], ValType( a[ 3 ] ), Eval( a[ 3 ], 21 ), ;
      ValType( a[ 4 ] ), Eval( a[ 4 ], 5 )

   ? "admin:", Show( ObjAttributes( AdminController() ) )
   ? "admin all:", Show( ObjAttributes( AdminController(), , .T. ) )
   ? "admin get:", Show( ObjAttributes( AdminController(), "Get" ) )
   ? "admin nid:", Show( ObjAttributes( AdminController(), "nid" ) )
   ? "plain own:", Show( ObjAttributes( PlainController() ) ), ;
      "all:", Show( ObjAttributes( PlainController(), NIL, .T. ) )
   ? "plain get:", Show( ObjAttributes( PlainController(), "GET" ) )
   ? "static:", Show( ObjAttributes( Hidden() ) ), Show( ObjAttributes( Hidden(), "x" ) )
   ? "none:", Show( ObjAttributes( NoAttributes() ) ), Show( ObjAttributes( NoAttributes(), , .T. ) ), ;
      Show( ObjAttributes( NoAttributes(), "x" ) )
   ? "runtime class:", Show( ObjAttributes( ErrorNew() ) ), Show( ObjAttributes( ErrorNew(), "description" ) )

   aOne := ObjAttributes( o, "nid" )
   aOne[ 1 ][ ATTRIBUTE_ARGS ][ 1 ] := "changed"
   aTwo := ObjAttributes( o, "nid" )
   ? "fresh:", aTwo[ 1 ][ ATTRIBUTE_ARGS ][ 1 ], aOne[ 1 ] == aTwo[ 1 ]
   ? "via o:", o:Get( 4 ), AdminController():Get( 4 ), ( o + 1 ), o:Full := "Ann", o:cFirst

   FOR EACH a IN { {|| ObjAttributes( 1 ) }, {|| ObjAttributes() }, {|| ObjAttributes( o, 5 ) }, ;
                   {|| ObjAttributes( o, "nid", "yes" ) } }
      TRY
         Eval( a )
         ? "no error"
      CATCH e
         ? "error:", e:subSystem, e:subCode, e:genCode, e:operation, e:description
      END
   NEXT
RETURN

// An attribute list as text: { Name( args ), ... }.
STATIC FUNCTION Show( x )
   LOCAL c := "", e
   DO CASE
   CASE ValType( x ) == "A"
      FOR EACH e IN x
         c += IIF( Empty( c ), "", ", " ) + Show( e )
      NEXT
      RETURN "{" + c + "}"
   CASE ValType( x ) == "H"
      RETURN JsonEncode( x )
   CASE ValType( x ) == "C"
      RETURN '"' + x + '"'
   CASE ValType( x ) == "B"
      RETURN "{||...}"
   CASE ValType( x ) == "N"
      RETURN LTrim( Str( x ) )
   CASE ValType( x ) == "L"
      RETURN IIF( x, ".T.", ".F." )
   ENDCASE
RETURN ValType( x )

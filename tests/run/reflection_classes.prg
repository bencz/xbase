// Reflection across classes: __ObjGetSlot()/__ObjSetSlot() refuse objects of the runtime's own classes (a generator, an
// Error, a mutex, a thread, a C structure's object), whose slots hold what only the runtime reads and writes, and leave
// them unchanged; of a compiled class they reach a variable EXPORTED (assigned when not READONLY) or marked JsonInclude
// (any scope, READONLY too), not another HIDDEN or PROTECTED one; a runtime class's methods have slot 0 and kind
// MEMBER_METHOD; MEMBER_KIND of each kind of member and MEMBER_READONLY of an ACCESS (no EXPORTED ASSIGN, a HIDDEN one,
// an EXPORTED one, a variable's assignment); ObjClassNumber() (one per class, the same for two objects of a class, 0
// for the runtime's classes); ObjFromClass() by name and through a member's AS type, which reaches a STATIC CLASS of
// the member's module (in ARRAY OF and among alternatives too), the member named by message or, a variable, by slot
// (one a subclass's variable of its name hides); and the argument errors.
#include "reflect.ch"

CLASS Account
   EXPORTED:
   VAR nId INIT 1
   CLASSVAR nOpened INIT 0
   VAR oPart AS CLASS Part
   VAR aParts AS ARRAY OF CLASS Part
   VAR xEither AS NUMERIC|CLASS Part
   VAR oNamed AS CLASS Named
   VAR oUntyped
   METHOD Close()
   ACCESS Balance INLINE 10
   ACCESS Owner INLINE ::cOwner
   ASSIGN Owner( c ) INLINE ::cOwner := c
   ACCESS Secret INLINE "s"
   ACCESS Note INLINE "n"
   HIDDEN:
   VAR cOwner INIT "Ana"
   ASSIGN Secret( c ) INLINE c
ENDCLASS

METHOD Close() CLASS Account
RETURN Self

CLASS Savings INHERIT Account
   EXPORTED:
   VAR nRate INIT 2
   ACCESS nId INLINE 99
ENDCLASS

STATIC CLASS Part
   EXPORTED:
   VAR cCode INIT "p"
ENDCLASS

CLASS Named
   EXPORTED:
   VAR cName INIT "named"
ENDCLASS

CLASS Shadow INHERIT Account // its own oPart (slot 1) hides Account's (slot 3: Account's variables follow its own)
   HIDDEN:
   VAR oPart AS CLASS Named
ENDCLASS

CLASS Vault
   EXPORTED:
   VAR Pub INIT "pub"
   VAR Fixed INIT "fixed" READONLY
   ATTRIBUTE JsonInclude()
   VAR Pinned INIT "pinned" READONLY
   PROTECTED:
   VAR nKept INIT 1
   HIDDEN:
   VAR pHandle INIT "handle"
   ATTRIBUTE jsoninclude()
   VAR cShown INIT "shown"
ENDCLASS

STRUCTURE RPoint
   x AS INT32
   y AS INT32
ENDSTRUCTURE

PROCEDURE Main()
   LOCAL g := Numbers(), e := ErrorNew(), oMutex := Mutex(), oThread, oPoint := RPoint(), o := Account(), a, x
   LOCAL oSavings := Savings()
   oThread := ThreadStart( {|| 1 } )
   oThread:Join()
   ? "runtime objects:"
   FOR EACH x IN { g, e, oMutex, oThread, oPoint }
      ? x:ClassName(), ObjClassNumber( x ), SlotError( {|| __ObjGetSlot( x, 1 ) } ), ;
        SlotError( {|| __ObjSetSlot( x, 1, 12345 ) } ), SlotError( {|| __ObjSetSlot( x, 4, 12345 ) } )
   NEXT
   ? "the generator still runs:", g:MoveNext(), g:Current, g:MoveNext(), g:Current, g:MoveNext()
   e:description := "kept"
   ? "the error keeps its fields:", e:description, e:tries, e:subSystem
   ? "methods of a generator:"
   FOR EACH a IN ObjMethods( Numbers(), .T. )
      ? a[ MEMBER_NAME ], a[ MEMBER_SLOT ], a[ MEMBER_KIND ] == MEMBER_METHOD
   NEXT
   FOR EACH a IN ObjVars( Numbers(), .T. )
      ? a[ MEMBER_NAME ], a[ MEMBER_SLOT ], a[ MEMBER_KIND ] == MEMBER_VARIABLE
   NEXT

   ? "kinds:"
   FOR EACH a IN ObjVars( o, .T., .T. )
      ? a[ MEMBER_NAME ], a[ MEMBER_KIND ], a[ MEMBER_SLOT ], a[ MEMBER_READONLY ]
   NEXT
   FOR EACH a IN ObjMethods( o, .T., .T. )
      ? a[ MEMBER_NAME ], a[ MEMBER_KIND ], a[ MEMBER_SLOT ], a[ MEMBER_READONLY ]
   NEXT
   ? "an ACCESS over an inherited variable:"
   FOR EACH a IN ObjMethods( oSavings, .T. )
      IF a[ MEMBER_NAME ] == "NID"
         ? a[ MEMBER_NAME ], a[ MEMBER_KIND ], a[ MEMBER_CLASS ], a[ MEMBER_READONLY ], oSavings:nId
      ENDIF
   NEXT
   ? AScan( ObjVars( oSavings ), "NID" )

   ? "class numbers:"
   ? ObjClassNumber( o ) > 0, ObjClassNumber( o ) == ObjClassNumber( Account() ), ;
     ObjClassNumber( o ) != ObjClassNumber( oSavings ), ObjClassNumber( Named() ) != ObjClassNumber( o )

   ? "from classes:"
   ? ObjFromClass( "account" ):ClassName(), ObjFromClass( "Part" ), ObjFromClass( "Part", o, "oPart" ):cCode
   ? ObjFromClass( "PART", o, "APARTS" ):ClassName(), ObjFromClass( "part", o, "xEither" ):ClassName()
   ? ObjFromClass( "Part", o, "nId" ), ObjFromClass( "Part", o, "NoSuchMember" ), ;
     ObjFromClass( "Named", o, "oPart" ):cName
   ? ObjFromClass( "Named", o, "oNamed" ):cName, ObjFromClass( "Part", oSavings, "oPart" ):cCode
   ? ObjFromClass( "Account", NIL, NIL ):nId
   x := Shadow()
   ? ObjFromClass( "Part", x, 3 ):ClassName(), ObjFromClass( "Named", x, 1 ):ClassName(), ;
     ObjFromClass( "Named", x, "oPart" ):ClassName(), ObjFromClass( "Part", x, "oPart" ), ObjFromClass( "Part", x, 1 )

   ? "slots of a compiled class:"
   x := Vault()
   FOR EACH a IN ObjVars( x, .T., .T. )
      ? a[ MEMBER_DECLARED ], SlotValue( {|| __ObjGetSlot( x, a[ MEMBER_SLOT ] ) } ), ;
        SlotValue( {|| __ObjSetSlot( x, a[ MEMBER_SLOT ], "set" ) } ), ;
        SlotValue( {|| __ObjGetSlot( x, a[ MEMBER_SLOT ] ) } )
   NEXT
   ? x:Pub, x:Fixed, x:Pinned

   FOR EACH a IN { {|| ObjClassNumber( 1 ) }, {|| ObjClassNumber() }, {|| ObjFromClass( "Part", o ) }, ;
                   {|| ObjFromClass( "Part", 1, "oPart" ) }, {|| ObjFromClass( "Part", o, 0 ) }, ;
                   {|| ObjFromClass( "Part", o, 99 ) }, {|| ObjFromClass( "Part", e, 1 ) }, ;
                   {|| ObjFromClass( "Part", o, NIL ) } }
      TRY
         Eval( a )
         ? "no error"
      CATCH x
         ? "error:", x:subSystem, x:subCode, x:operation, x:description
      END
   NEXT
RETURN

FUNCTION Numbers()
   YIELD 1
   YIELD 2
RETURN

// The error a slot function raises, as "SUBSYSTEM/code OPERATION".
STATIC FUNCTION SlotError( bCall )
   LOCAL oError
   TRY
      Eval( bCall )
   CATCH oError
      RETURN oError:subSystem + "/" + LTrim( Str( oError:subCode ) ) + " " + oError:operation
   END
RETURN "no error"

// What a slot function returns, or its error as SlotError() gives it.
STATIC FUNCTION SlotValue( bCall )
   LOCAL xValue, cError := SlotError( {|| xValue := Eval( bCall ) } )
RETURN IIF( cError == "no error", xValue, cError )

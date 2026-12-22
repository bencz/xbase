// The orders of a driver written in xBase whose answers break the protocol (docs/rdd.md#drivers-written-in-xbase,
// include/dborder.ch): an answer of another shape is "Corruption detected" (the driver's name as the subsystem,
// 1012), raised alone (no open error after it), never an entry nor a count read from it; a well-formed answer moves
// the area.
#include "dborder.ch"

PROCEDURE Main()
   LOCAL cHow
   ? OrdersDriver():New( "ORDS" ):Register()
   USE table VIA "ORDS" NEW
   ? "good", Attempt( {|| dbSetIndex( "good" ) } ), ordCount(), ordName( 1 ), ordKey( 1 )
   ? "top", Attempt( {|| dbGoTop() } ), RecNo(), Trim( FIELD->TEXT )
   ? "count", Attempt( {|| ordKeyCount() } )
   FOR EACH cHow IN { "notarray", "shortentry", "badlen" }
      ? cHow, Attempt( {|| dbSetIndex( cHow ) } ), ordCount()
   NEXT
   FOR EACH cHow IN { "nothex", "shortkey", "recnozero", "notentry" }
      TheTable():cMove := ""
      ordListClear()
      dbSetIndex( "good" )
      TheTable():cMove := cHow
      ? cHow, Attempt( {|| dbGoTop() } ), RecNo(), Eof()
   NEXT
   TheTable():cMove := ""
   TheTable():cCount := "text"
   ordListClear()
   dbSetIndex( "good" )
   ? "badcount", Attempt( {|| ordKeyCount() } )
   CLOSE ALL
RETURN

// The error, or the value, of bWork.
STATIC FUNCTION Attempt( bWork )
   LOCAL oError, xValue
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      xValue := Eval( bWork )
   RECOVER USING oError
      RETURN oError:subSystem + "/" + LTrim( Str( oError:subCode ) ) + " " + oError:description + " " + ;
             oError:filename
   END SEQUENCE
RETURN xValue

CLASS OrdersDriver INHERIT DatabaseDriver
   METHOD Open( cPath, lReadonly, lExclusive ) INLINE TheTable()
   METHOD Orders() INLINE .T.
ENDCLASS

// Two records, TEXT "first" and "second"; one order whose keys are TEXT, answered as the switches say.
CLASS OrdersTable INHERIT DriverTable
   VAR nRecord INIT 1
   VAR cMove INIT ""
   VAR cCount INIT ""
   METHOD Fields() INLINE { { "TEXT", "C", 8, 0 } }
   METHOD LastRec() INLINE 2
   METHOD GoTo( nRecord ) INLINE ::nRecord := nRecord, .T.
   METHOD Get( nField ) INLINE PadR( IIF( ::nRecord == 1, "first", "second" ), 8 )
   METHOD OrderBag( cBag )
   METHOD OrderMove( nHandle, nHow, cKey, nRecno )
   METHOD OrderCount( nHandle, aLo, aHi ) INLINE IIF( ::cCount == "text", "two", 2 )
   METHOD Close() INLINE NIL
ENDCLASS

METHOD OrderBag( cBag ) CLASS OrdersTable
   LOCAL aOrder := Array( ORDER_SIZE )
   aOrder[ ORDER_HANDLE ] := 1
   aOrder[ ORDER_TAG ] := "BYTEXT"
   aOrder[ ORDER_KEY ] := "TEXT"
   aOrder[ ORDER_FOR ] := ""
   aOrder[ ORDER_UNIQUE ] := .F.
   aOrder[ ORDER_DESCEND ] := .F.
   aOrder[ ORDER_KEYLEN ] := 8
   aOrder[ ORDER_KEYDEC ] := 0
   SWITCH Lower( cBag )
   CASE "good"
      RETURN { aOrder }
   CASE "notarray"
      RETURN "orders"
   CASE "shortentry"
      RETURN { ASize( aOrder, ORDER_SIZE - 1 ) }
   CASE "badlen"
      aOrder[ ORDER_KEYLEN ] := 0
      RETURN { aOrder }
   ENDSWITCH
RETURN NIL

// The first entry: record 1, its key "first" padded (in hexadecimal), unless a switch breaks it.
METHOD OrderMove( nHandle, nHow, cKey, nRecno ) CLASS OrdersTable
   LOCAL cHex := ""
   AEval( Array( 8 ), {| x, n | cHex += HexByte( Asc( SubStr( PadR( "first", 8 ), n, 1 ) ) ) } )
   SWITCH ::cMove
   CASE "nothex"
      RETURN { 1, Replicate( "ZZ", 8 ) }
   CASE "shortkey"
      RETURN { 1, Left( cHex, 14 ) }
   CASE "recnozero"
      RETURN { 0, cHex }
   CASE "notentry"
      RETURN "first"
   ENDSWITCH
RETURN IIF( nHow == ORDER_MOVE_FIRST, { 1, cHex }, NIL )

STATIC FUNCTION HexByte( n )
RETURN SubStr( "0123456789ABCDEF", Int( n / 16 ) + 1, 1 ) + SubStr( "0123456789ABCDEF", n % 16 + 1, 1 )

// The one table every USE of the driver opens.
STATIC FUNCTION TheTable()
   STATIC s_oTable
   IF s_oTable == NIL
      s_oTable := OrdersTable():New()
   ENDIF
RETURN s_oTable

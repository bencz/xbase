// The DBF engine of the data layer (docs/data.md#the-common-layer), over the work areas: a DbfDatabase is a directory
// of tables of one driver, a DbfTable one of its tables (each query and change opening it in an area of its own for
// as long as it runs), a WorkArea the table open in a work area (its alias as an object: cli:Where( ... ),
// dbArea()). Both are queries of TableQueryProvider (rtl/database.prg): the leading Where blocks keep the rows, an
// order of the table scoped first for the comparisons of their trees that match its key; the rest of the query runs
// in memory on the rows kept. The blocks run with the caller's area current and its record where it was, as in memory.
#include "directry.ch"

INIT PROCEDURE DbfEngine()
   Database():Register( "DBF", {| cWhere, hOptions | DbfDatabase():New( cWhere, hOptions ) } )
RETURN

// A directory of tables (cWhere; "" the current one) of the driver hOptions[ "DRIVER" ] (the default driver's without
// it or with ""), opened shared (hOptions[ "SHARED" ], .T. without it) and for writing (hOptions[ "READONLY" ], .F.
// without it: a read-only one's Create() and Drop() are DATA/1006).
CLASS DbfDatabase INHERIT Database
   EXPORTED:
   VAR cDirectory INIT ""
   VAR cDriver INIT ""
   VAR lShared INIT .T.
   VAR lReadonly INIT .F.
   METHOD New( cWhere, hOptions )
   METHOD Engine() INLINE "DBF"
   METHOD Path( cName ) INLINE IIF( Empty( ::cDirectory ), cName, ::cDirectory + "/" + cName )
   METHOD Table( cName ) INLINE DbfTable():New( Self, cName )
   METHOD Tables()
   METHOD Create( cName, aStruct ) INLINE IIF( ::lReadonly, __DataReadonly( ::Path( cName ) ), ;
                                               ( dbCreate( ::Path( cName ), aStruct, ::cDriver ), ::Table( cName ) ) )
   METHOD Drop( cName ) INLINE IIF( ::lReadonly, __DataReadonly( ::Path( cName ) ), ;
                                    dbDrop( ::Path( cName ), , ::cDriver ) )
   METHOD Exists( cName ) INLINE File( ::Path( cName ) + IIF( "." $ cName, "", dbTableExt( ::cDriver ) ) )
   METHOD AreaFile( cName ) INLINE { ::cDriver, ::Path( cName ), ::lReadonly }
   METHOD Supports( cFeature )
ENDCLASS

METHOD New( cWhere, hOptions ) CLASS DbfDatabase
   ::cDirectory := IIF( ValType( cWhere ) $ "CM", AllTrim( cWhere ), "" )
   DO WHILE Len( ::cDirectory ) > 1 .AND. Right( ::cDirectory, 1 ) $ "/\"
      ::cDirectory := Left( ::cDirectory, Len( ::cDirectory ) - 1 )
   ENDDO
   ::cDriver := IIF( "DRIVER" $ hOptions, hOptions[ "DRIVER" ], "" )
   IF Empty( ::cDriver )
      ::cDriver := RddSetDefault()
      IF ! Lower( dbTableExt( ::cDriver ) ) == ".dbf" // a default of another engine's tables
         ::cDriver := "DBFNTX"
      ENDIF
   ENDIF
   ::lShared := IIF( "SHARED" $ hOptions, hOptions[ "SHARED" ], .T. )
   ::lReadonly := IIF( "READONLY" $ hOptions, hOptions[ "READONLY" ], .F. )
RETURN Self

// The names of the tables in the directory (without one, SET DEFAULT's), in upper case, sorted.
METHOD Tables() CLASS DbfDatabase
   LOCAL cExt := dbTableExt( ::cDriver ), aNames := {}, aFile
   FOR EACH aFile IN Directory( IIF( Empty( ::cDirectory ), DefPath(), "" ) + ::Path( "*" + cExt ) )
      AAdd( aNames, Upper( Left( aFile[ F_NAME ], Len( aFile[ F_NAME ] ) - Len( cExt ) ) ) )
   NEXT
RETURN ASort( aNames )

// What a directory of tables has: record locks and orders, deleted marks; no transactions, no SQL.
METHOD Supports( cFeature ) CLASS DbfDatabase
   LOCAL cName := IIF( ValType( cFeature ) $ "CM", Upper( AllTrim( cFeature ) ), "" )
RETURN cName == "RECORD LOCKS" .OR. cName == "ORDERS" .OR. cName == "DELETED"

// A table of a DbfDatabase. Its natural order is the record order; the ascending orders of its production order file
// without a condition, not unique, are those a query may use.
CLASS DbfTable INHERIT Table
   EXPORTED:
   VAR oDatabase
   METHOD New( oDatabase, cName ) INLINE ::oDatabase := oDatabase, ::cName := cName, ;
      ::Queryable:New( TableQueryProvider():New(), SourceExpr():New( Self ) ), Self
   METHOD Structure() INLINE ::Run( {|| dbStruct() }, .T. )
   METHOD Insert( hValues ) INLINE ::Run( {|| AppendRow( hValues ) }, .F. )
   METHOD Rows( aTests )
   METHOD Change( aTests, xChanges, lDelete )
   METHOD OpenOwn( lRead )
   HIDDEN:
   METHOD Run( bWork, lRead )
ENDCLASS

// The rows of the records for which every block of aTests is .T.
METHOD Rows( aTests ) CLASS DbfTable
   LOCAL aComparisons := __QueryComparisons( aTests )
RETURN Kept( ::Run( {|| Candidates( aComparisons, .F. ) }, .T. ), aTests )

// Changes the records for which every block of aTests is .T. (or deletes them, with lDelete), the file locked first;
// how many.
METHOD Change( aTests, xChanges, lDelete ) CLASS DbfTable
   LOCAL aComparisons := __QueryComparisons( aTests ), nCaller := Select()
RETURN ::Run( {|| ChangeRows( aComparisons, aTests, xChanges, lDelete, .F., .T., nCaller ) }, .F. )

// bWork's value, run with the table open in an area of its own (read-only for reading, or as the database says), which
// is not the current area, closed when it ends however it ends. A table that cannot be opened (its error handled) is
// DATA/1002.
METHOD Run( bWork, lRead ) CLASS DbfTable
   LOCAL nArea := ::OpenOwn( lRead ), xResult
   IF nArea == 0
      RETURN __DataNotOpen( ::oDatabase:Path( ::cName ) )
   ENDIF
   BEGIN SEQUENCE
      xResult := ( nArea )->( Eval( bWork ) )
   ALWAYS
      ( nArea )->( dbCloseArea() )
   END SEQUENCE
RETURN xResult

// The table open in an area of its own, not the current one: read-only with lRead, else as the database says (USE
// QUERY's writes); 0 when it cannot be opened (its error handled).
METHOD OpenOwn( lRead ) CLASS DbfTable
RETURN __dbOpenOwn( ::oDatabase:Path( ::cName ), ::oDatabase:cDriver, lRead .OR. ::oDatabase:lReadonly, ;
                    ! ::oDatabase:lShared )

// The table open in a work area: its alias as an object (cli:Where( ... ), dbArea( xArea )). Its natural order is the
// area's: its controlling order with its scope and filter, which a query uses only when it is ascending and unscoped.
// A query leaves the area as it was; Update() and Delete() go through the records as the area does, as REPLACE and
// DELETE (a shared area's locks are the program's to take). Used once the area is closed, or another table is opened in
// it, it is DBCMD/2001.
CLASS WorkArea INHERIT Table
   EXPORTED:
   VAR nArea INIT 0
   VAR nGeneration INIT 0
   METHOD New( nArea ) INLINE ::nArea := nArea, ::nGeneration := __AreaGeneration( nArea ), ;
      ::cName := ( nArea )->( Alias() ), ::Queryable:New( TableQueryProvider():New(), SourceExpr():New( Self ) ), Self
   METHOD Alias() INLINE __AreaCheck( ::nArea, ::nGeneration ), ::cName
   METHOD Movable() INLINE .F.
   METHOD Number() INLINE __AreaCheck( ::nArea, ::nGeneration ), ::nArea
   METHOD Structure() INLINE ( ::Number() )->( dbStruct() )
   METHOD Insert( hValues ) INLINE ( ::Number() )->( AppendRow( hValues ) )
   METHOD Rows( aTests )
   METHOD Change( aTests, xChanges, lDelete )
ENDCLASS

METHOD Rows( aTests ) CLASS WorkArea
   LOCAL aComparisons := __QueryComparisons( aTests )
RETURN Kept( ( ::Number() )->( Restored( {|| Candidates( aComparisons, .T. ) } ) ), aTests )

METHOD Change( aTests, xChanges, lDelete ) CLASS WorkArea
   LOCAL aComparisons := __QueryComparisons( aTests ), nCaller := Select()
RETURN ( ::Number() )->( Restored( {|| ChangeRows( aComparisons, aTests, xChanges, lDelete, .T., .F., nCaller ) } ) )

// dbArea( [xArea] ): the area an alias or a number names (the current area without it) as a WorkArea.
FUNCTION dbArea( xArea )
RETURN __AreaObject( xArea )

// __AreaRecords( nArea, aChain, lControlling ): the { record number, row } of area nArea's records a query of
// Where, OrderBy, ThenBy, Skip and Take alone (aChain, __QueryChain's) keeps, in its order: the leading Where blocks of
// one parameter keep the records as Rows() does (with lControlling, in the area's controlling order: a WorkArea's;
// else the record order), the area left as it was; the operators after them run in memory on the pairs (USE QUERY).
FUNCTION __AreaRecords( nArea, aChain, lControlling )
   LOCAL aTests := __QueryTests( aChain ), k, aComparisons, oPairs
   aComparisons := __QueryComparisons( aTests )
   oPairs := Queryable():From( __QueryKept( ( nArea )->( Restored( {|| Candidates( aComparisons, lControlling ) } ) ), ;
                                          aTests ) )
   FOR k := Len( aTests ) + 1 TO Len( aChain )
      oPairs := OnPairs( oPairs, aChain[ k ] )
   NEXT
RETURN oPairs:ToArray()

// __AreaKeeps( cOperator ): whether __AreaRecords applies the operator, one that keeps, orders or counts the records
// (OnPairs).
FUNCTION __AreaKeeps( cOperator )
RETURN AScan( { "WHERE", "ORDERBY", "THENBY", "SKIP", "TAKE" }, cOperator ) > 0

// oPairs ({ record number, row } each) with the operator oNode applied to their rows (one __AreaKeeps() names).
STATIC FUNCTION OnPairs( oPairs, oNode )
   LOCAL a := oNode:Arguments, b := a[ 1 ]
   SWITCH oNode:Operator
   CASE "WHERE"
      RETURN oPairs:Where( {| p, n | Eval( b, p[ 2 ], n ) } )
   CASE "ORDERBY"
      RETURN oPairs:OrderBy( {| p | Eval( b, p[ 2 ] ) }, a[ 2 ] )
   CASE "THENBY"
      RETURN oPairs:ThenBy( {| p | Eval( b, p[ 2 ] ) }, a[ 2 ] )
   CASE "SKIP"
      RETURN oPairs:Skip( b )
   CASE "TAKE"
      RETURN oPairs:Take( b )
   ENDSWITCH
RETURN oPairs

// The rows of the candidates (Candidates' { record number, row }) for which every block of aTests is .T. (run where
// the query runs: the current area and its record as they are).
STATIC FUNCTION Kept( aFound, aTests )
   LOCAL aRows := {}, a
   FOR EACH a IN __QueryKept( aFound, aTests )
      AAdd( aRows, a[ 2 ] )
   NEXT
RETURN aRows

// bWork's value in the current area, its record, controlling order and that order's scope as they were when it ends,
// however it ends.
STATIC FUNCTION Restored( bWork )
   LOCAL nRecord := RecNo(), nOrder := IndexOrd(), xTop, xBottom, xResult
   IF nOrder > 0
      xTop := ordScope( 0 )
      xBottom := ordScope( 1 )
   ENDIF
   BEGIN SEQUENCE
      xResult := Eval( bWork )
   ALWAYS
      ordSetFocus( nOrder )
      IF nOrder > 0
         ordScope( 0, xTop )
         ordScope( 1, xBottom )
      ENDIF
      dbGoto( nRecord )
   END SEQUENCE
RETURN xResult

// The { record number, row } of the current area's records its navigation reaches (SET DELETED and the filter
// applying), in its order: its controlling order with lControlling (a WorkArea), else the record order (a DbfTable's
// own area). An order it may use (the controlling one, ascending and unscoped; else any of Orders()) whose key
// aComparisons bound is scoped to them first: the records out of the scope are those no block would keep. The order and
// scope it changes are the caller's to restore (Restored), or go with the area.
STATIC FUNCTION Candidates( aComparisons, lControlling )
   LOCAL oTemplate := __RowTemplate( FieldNames() ), aFound := {}, aPlan, nOrder := IndexOrd(), aOrders := {}
   IF ! lControlling
      aOrders := Orders()
   ELSEIF nOrder > 0 .AND. ! ordDescend( nOrder ) .AND. ordScope( 0 ) == NIL .AND. ordScope( 1 ) == NIL
      aOrders := { nOrder }
   ENDIF
   IF ( aPlan := Plan( aComparisons, aOrders ) ) != NIL
      ordSetFocus( aPlan[ 1 ] )
      ordScope( 0, aPlan[ 2 ] )
      ordScope( 1, aPlan[ 3 ] )
   ENDIF
   dbGoTop()
   DO WHILE ! Eof()
      AAdd( aFound, { RecNo(), __dbRow( oTemplate ) } )
      dbSkip()
   ENDDO
   IF aPlan != NIL .AND. ! lControlling // the record order, whatever order was read
      ASort( aFound, , , {| a, b | a[ 1 ] < b[ 1 ] } )
   ENDIF
RETURN aFound

STATIC FUNCTION FieldNames()
   LOCAL aNames := Array( FCount() ), k
   FOR k := 1 TO FCount()
      aNames[ k ] := FieldName( k )
   NEXT
RETURN aNames

// The orders of a DbfTable's own area a query may use: ascending, without a FOR condition, not unique (which would
// show only one record of a key).
STATIC FUNCTION Orders()
   LOCAL aOrders := {}, k
   FOR k := 1 TO ordCount()
      IF ! ordDescend( k ) .AND. Empty( ordFor( k ) ) .AND. ! ordIsUnique( k )
         AAdd( aOrders, k )
      ENDIF
   NEXT
RETURN aOrders

// The order of aOrders whose key aComparisons bound, in the current area: { order, top, bottom } (NIL for no bound
// that side), the one with bounds on both sides first; NIL for none. A comparison whose row's side is the key's tree (a
// field r:NAME standing for the key's NAME) and whose value is of the key's type bounds it: ==, = both sides; >=, >
// the top; <=, < the bottom (the bounds hold every key the comparison keeps). A number too wide for the key's width
// bounds nothing. An order whose key cannot be read is passed over.
STATIC FUNCTION Plan( aComparisons, aOrders )
   LOCAL aBest, nOrder, oKey, xSample, aComparison, xTop, xBottom, cOp
   FOR EACH nOrder IN aOrders
      IF ! KeyOf( nOrder, @oKey, @xSample )
         LOOP
      ENDIF
      xTop := xBottom := NIL
      FOR EACH aComparison IN aComparisons
         cOp := aComparison[ 2 ]
         IF ! SameKey( aComparison[ 1 ], oKey ) .OR. ! Fits( aComparison[ 3 ], xSample )
            LOOP
         ENDIF
         IF xTop == NIL .AND. ( cOp == "==" .OR. cOp == "=" .OR. cOp == ">=" .OR. cOp == ">" )
            xTop := aComparison[ 3 ]
         ENDIF
         IF xBottom == NIL .AND. ( cOp == "==" .OR. cOp == "=" .OR. cOp == "<=" .OR. cOp == "<" )
            xBottom := aComparison[ 3 ]
         ENDIF
      NEXT
      IF ( xTop != NIL .OR. xBottom != NIL ) .AND. ;
         ( aBest == NIL .OR. ( xTop != NIL .AND. xBottom != NIL .AND. ( aBest[ 2 ] == NIL .OR. aBest[ 3 ] == NIL ) ) )
         aBest := { nOrder, xTop, xBottom }
      ENDIF
   NEXT
RETURN aBest

// Whether order nOrder's key is read: its tree (the key text compiled by the macro compiler) into oKey, its value for
// the current record into xSample.
STATIC FUNCTION KeyOf( nOrder, oKey, xSample )
   LOCAL lDone := .F.
   BEGIN SEQUENCE WITH {| e | Break( e ) } // a key that cannot be read helps nothing
      oKey := &( "{|| " + ordKey( nOrder ) + " }" ):Expression():Body
      xSample := &( ordKey( nOrder ) )
      lDone := .T.
   END SEQUENCE
RETURN lDone

// Whether a value bounds a key like xSample: of its type, and a number within its width and decimals.
STATIC FUNCTION Fits( xValue, xSample )
   LOCAL cSample, nDec
   IF ValType( xValue ) != ValType( xSample )
      RETURN .F.
   ELSEIF ValType( xValue ) != "N"
      RETURN .T.
   ENDIF
   cSample := Str( xSample )
   nDec := IIF( "." $ cSample, Len( cSample ) - At( ".", cSample ), 0 )
RETURN ! "*" $ Str( xValue, Len( cSample ), nDec )

// Whether a query's node computes an order's key: the same tree, a field of the row (r:NAME) standing for the key's
// field (a name nothing declares, or FIELD->NAME).
STATIC FUNCTION SameKey( oQuery, oKey )
   LOCAL k, aQuery, aKey
   IF oQuery:Kind() == "MEMBER" .AND. oQuery:Object:Kind() == "PARAMETER" .AND. oQuery:Object:Position == 1
      RETURN ( oKey:Kind() == "VARIABLE" .AND. oKey:Scope == "NAME" .AND. oKey:Name == oQuery:Message ) .OR. ;
             ( oKey:Kind() == "FIELD" .AND. Empty( oKey:Alias ) .AND. oKey:Name == oQuery:Message )
   ENDIF
   IF oQuery:Kind() != oKey:Kind() .OR. ;
      AScan( { "PARAMETER", "VARIABLE", "FIELD", "OTHER", "MEMBER", "SEND" }, oQuery:Kind() ) > 0 .OR. ;
      ! NodeLabel( oQuery ) == NodeLabel( oKey )
      RETURN .F.
   ENDIF
   aQuery := oQuery:Children()
   aKey := oKey:Children()
   IF Len( aQuery ) != Len( aKey )
      RETURN .F.
   ENDIF
   FOR k := 1 TO Len( aQuery )
      IF ! SameKey( aQuery[ k ], aKey[ k ] )
         RETURN .F.
      ENDIF
   NEXT
RETURN .T.

// What a node is besides its children: its operator, a call's name, a constant's value.
STATIC FUNCTION NodeLabel( oNode )
   SWITCH oNode:Kind()
   CASE "BINARY"
   CASE "UNARY"
      RETURN oNode:Operator
   CASE "CALL"
      RETURN IIF( oNode:Bound, "", oNode:Name )
   CASE "CONSTANT"
      RETURN __ValueKey( oNode:Value )
   ENDSWITCH
RETURN oNode:Kind()

// Appends a record of the values hValues gives its fields (by name, any letter case), checked first: nothing is
// appended for a name of no field or a value its field refuses (the errors of reading and writing a field); its
// number.
STATIC FUNCTION AppendRow( hValues )
   IF __dbFieldsFit( hValues )
      dbAppend()
      PutFields( hValues )
   ENDIF
RETURN RecNo()

STATIC PROCEDURE PutFields( hValues )
   LOCAL cName
   FOR EACH cName IN HKeys( hValues )
      FieldPut( FieldPos( cName ), hValues[ cName ] )
   NEXT
RETURN

// Changes the records of Candidates (with lControlling, as the area goes through them) for which every block of aTests
// is .T. (each field xChanges names takes its value: a hash, or a block that gives one from the row), or deletes them
// with lDelete; with lLock, the file locked first and released after (a lock not had leaves the writes their own
// error). The blocks run with area nCaller current and the current area's record where it was. How many.
STATIC FUNCTION ChangeRows( aComparisons, aTests, xChanges, lDelete, lControlling, lLock, nCaller )
   LOCAL nRecord := RecNo(), aFound, aChanges := {}, a, hValues
   IF lLock
      FLock()
   ENDIF
   IF ! lDelete .AND. ValType( xChanges ) == "H" .AND. ! __dbFieldsFit( xChanges )
      RETURN 0
   ENDIF
   aFound := Candidates( aComparisons, lControlling )
   dbGoto( nRecord )
   FOR EACH a IN ( nCaller )->( __QueryKept( aFound, aTests ) )
      hValues := IIF( lDelete .OR. ValType( xChanges ) != "B", xChanges, ( nCaller )->( Eval( xChanges, a[ 2 ] ) ) )
      AAdd( aChanges, { a[ 1 ], hValues } )
   NEXT
   FOR EACH a IN aChanges
      dbGoto( a[ 1 ] )
      IF lDelete
         dbDelete()
      ELSEIF __dbFieldsFit( a[ 2 ] )
         PutFields( a[ 2 ] )
      ENDIF
   NEXT
   dbCommit()
   IF lLock
      dbUnlock()
   ENDIF
RETURN Len( aChanges )

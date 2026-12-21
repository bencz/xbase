// The SQLite engine of the data layer (docs/libraries.md#sqlite, docs/data.md#sql-engines): a SqliteDatabase is one
// database file, opened through the system's SQLite library (sqlite3.ch); its tables are SqliteTables. Statements are
// prepared, their parameters bound (never written into the SQL), and run with BLOCKING calls (other threads and the
// collector go on while SQLite works; a worker that waits hands its place to another). One connection serves every
// flow that uses the object: its Mutex keeps each statement, and what it changed, whole. An error SQLite reports is
// SQLITE/<its result code>, the description its message.
#include "dborder.ch"
#include "dbstruct.ch"
#include "error.ch"
#include "set.ch"
#include "sqlite3.ch"

#define TIMEOUT_DEFAULT 5000         // milliseconds a statement waits for another connection's lock
#define RECNO_COLUMN    "XB_RECNO"   // a table Create() made: the rowid, its work areas' record number
#define MARK_COLUMN     "XB_DELETED" // a table Create() made: its work areas' deleted mark, 1 for a deleted row
#define INTEGER_DIGITS  20           // the digits of a 64-bit integer with its sign
#define REAL_DECIMALS   6            // the decimals of a field of a floating-point column
#define STATEMENTS_MOST 64           // the prepared statements a database keeps for their SQL to run again
#define RECORDS_MOST    4294967294   // the last record number a work area has (rdd/objdriver.c: UINT32_MAX - 1)
#define ENGINE          "SQLITE"     // the engine's name, its work areas' driver's, its names' in their paths
#define OWN_PREFIX      "XB_"        // a column or table of xbase's own (record number, deleted mark, keys, orders)
#define CATALOG         "XB_ORDERS"  // the orders' definitions: the table, the bag, the tag, ... (SqliteAreaTable)

// An order of a work area's table (SqliteAreaTable:aOrders): its bag and tag, key and FOR texts, flags, key length (its
// definition as the area opened it), the SQL of its key (the key's bytes in hexadecimal: the engine's expression, or
// its key column), its rows' condition, and the database's version of its orders that SQL was read in (nOrders).
#define O_BAG      1
#define O_TAG      2
#define O_KEY      3
#define O_FOR      4
#define O_UNIQUE   5
#define O_DESC     6
#define O_LEN      7
#define O_COLUMN   8
#define O_SQL      9
#define O_WHERE    10
#define O_SQLS     11   // the SQL of its moves of each shape (ORDER_MOVE_*, M_FIND), made once
#define O_VERSION  12
#define O_SIZE     12

// The move to an entry, or the first after where it would be (OrderFind()): the shape after dborder.ch's moves.
#define M_FIND    ( ORDER_MOVE_PREV + 1 )
#define M_SHAPES  M_FIND

STATIC s_hNamed // the databases whose tables work areas open, by the name their paths start with (AreaFile())
STATIC s_oNamed // their Mutex
STATIC s_oNames // the names' count
STATIC s_oUses  // the uses of kept statements, counted to know the one used least lately

INIT PROCEDURE SqliteEngine()
   s_hNamed := { => }
   s_oNamed := Mutex()
   s_oNames := AtomicInt()
   s_oUses := AtomicInt()
   Database():Register( ENGINE, {| cWhere, hOptions | SqliteDatabase():New( cWhere, hOptions ) } )
   SqliteDriver():New( ENGINE ):Register()
RETURN

// The database of the file cWhere (made when it is not there, unless hOptions[ "READONLY" ]), its statements waiting
// hOptions[ "TIMEOUT" ] milliseconds for another connection's lock (5000 without it).
CLASS SqliteDatabase INHERIT Database
   EXPORTED:
   VAR cFile INIT ""
   VAR lReadonly INIT .F.
   METHOD New( cWhere, hOptions )
   METHOD Engine() INLINE ENGINE
   METHOD Table( cName ) INLINE SqliteTable():New( Self, cName )
   METHOD Tables()
   METHOD Create( cName, aStruct )
   METHOD Drop( cName )
   METHOD Exists( cName )
   METHOD Supports( cFeature )
   METHOD Begin() INLINE ::Execute( "BEGIN" ), NIL
   METHOD Commit() INLINE ::Execute( "COMMIT" ), NIL
   METHOD Rollback() INLINE ::Execute( "ROLLBACK" ), NIL
   METHOD Query( cSql, aParams )
   METHOD Execute( cSql, aParams )
   METHOD Close()
   // Runs the statements of cSql, aParams bound to their ? in turn, bRow( aNames, aValues ) for each row one gives
   // (none: NIL); .F. after an error.
   METHOD Each( cSql, aParams, bRow ) INLINE ::Run( cSql, aParams, bRow )[ 1 ]
   // Runs the statements of cSql (aParams bound): { whether they all ran, the rows they changed }.
   METHOD Statements( cSql, aParams ) INLINE ::Run( cSql, aParams )
   // bWork's value, run with the connection the object's alone (its Mutex held: what a statement leaves on the
   // connection, LastRowid(), read before another flow's statement runs) in a savepoint: its changes kept, or undone
   // when it gives .F. (its value then .F.) or ends in an error or a BREAK, which goes on to the caller's RECOVER.
   METHOD Atomic( bWork )
   // The rowid of the row the last INSERT made (in Atomic()'s work).
   METHOD LastRowid() INLINE sqlite3_last_insert_rowid( ::Handle() )
   // The version of its tables' orders: every change of their definitions through it (made, removed, forgotten)
   // makes it another (OrdersChanged()), so that the work areas see an order another one made again.
   VAR nOrders INIT 0 READONLY
   METHOD OrdersChanged() INLINE ++::nOrders
   // Where the commands find table cName (USE, dbCreate() under SET DATABASE or USE ... DATABASE): through the driver
   // SQLITE, its path the database's name in the process and the table's, "SQLITE<n>/cName" (the table's name the
   // work area's alias without one).
   METHOD AreaFile( cName )
   // Table cName as it was named to AreaFile() (SET FILECASE may have changed the letters of the path).
   METHOD Spelled( cName ) INLINE IIF( HHasKey( ::hSpelled, Upper( cName ) ), ::hSpelled[ Upper( cName ) ], cName )
   HIDDEN:
   VAR pDb
   VAR oLock
   VAR hStatements          // the statements kept prepared, by their SQL: { pStmt, lBusy, nUse } (Statements())
   VAR nRunning INIT 0      // the statements running now (a row's block may run another)
   VAR cNamed INIT ""       // the name its work areas' paths start with ("": none yet)
   VAR hSpelled             // the tables' names given to AreaFile(), by their names in upper case
   METHOD Named()
   METHOD Forget()
   METHOD Handle()
   METHOD Run( cSql, aParams, bRow )
ENDCLASS

METHOD New( cWhere, hOptions ) CLASS SqliteDatabase
   LOCAL nRc, pDb
   hOptions := IIF( ValType( hOptions ) == "H", hOptions, { => } )
   ::oLock := Mutex()
   ::hStatements := { => }
   ::hSpelled := { => }
   ::cFile := IIF( ValType( cWhere ) $ "CM", cWhere, "" )
   ::lReadonly := "READONLY" $ hOptions .AND. hOptions[ "READONLY" ] == .T.
   nRc := sqlite3_open_v2( ::cFile, @pDb, SQLITE_OPEN_FULLMUTEX + ;
                           IIF( ::lReadonly, SQLITE_OPEN_READONLY, SQLITE_OPEN_READWRITE + SQLITE_OPEN_CREATE ) )
   ::pDb := pDb
   IF nRc != SQLITE_OK
      Failure( ::pDb, nRc, EG_OPEN, "OPEN", ::cFile )
      ::Close()
      RETURN Self
   ENDIF
   sqlite3_busy_timeout( ::pDb, IIF( "TIMEOUT" $ hOptions, hOptions[ "TIMEOUT" ], TIMEOUT_DEFAULT ) )
RETURN Self

// The connection; NIL once closed, after DATA/1007.
METHOD Handle() CLASS SqliteDatabase
   IF ::pDb == NIL
      __DataClosed( ::cFile )
   ENDIF
RETURN ::pDb

METHOD Atomic( bWork ) CLASS SqliteDatabase
   LOCAL xResult := .F., lDone := .F.
   SYNCHRONIZED ::oLock
      ::Execute( "SAVEPOINT xb_atomic" )
      BEGIN SEQUENCE
         xResult := Eval( bWork )
         lDone := !( ValType( xResult ) == "L" .AND. ! xResult )
      ALWAYS
         IF ! lDone
            ::Execute( "ROLLBACK TO xb_atomic" )
         ENDIF
         ::Execute( "RELEASE xb_atomic" )
      END SEQUENCE
   END
RETURN IIF( lDone, xResult, .F. )

// The names of its tables (but SQLite's own), sorted.
METHOD Tables() CLASS SqliteDatabase
   LOCAL aNames := {}
   ::Each( "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite\_%' ESCAPE '\' " + ;
           "AND name NOT LIKE '" + StrTran( OWN_PREFIX, "_", "\_" ) + "%' ESCAPE '\' " + ;
           "ORDER BY name", {}, {| a, x | AAdd( aNames, x[ 1 ] ) } )
RETURN aNames

// Whether it has a table of the name (in any letter case, as SQLite's names are).
METHOD Exists( cName ) CLASS SqliteDatabase
   LOCAL lThere := .F.
   ::Each( "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ? COLLATE NOCASE", { cName }, ;
           {|| lThere := .T. } )
RETURN lThere

// A table of the fields aStruct gives (dbStruct()'s form, as dbCreate() takes it; the caller's array left as it is),
// with the record number and the deleted mark of the work areas (SqliteTable), replacing a table of the name, as
// dbCreate() replaces a file; the new table, NIL after an error.
METHOD Create( cName, aStruct ) CLASS SqliteDatabase
   IF ::lReadonly
      RETURN __DataReadonly( cName )
   ENDIF
   aStruct := IIF( ValType( aStruct ) == "A", AClone( aStruct ), aStruct )
   IF ! __dbStructFits( aStruct ) .OR. Own( cName ) .OR. ; // its names and sizes then as the table keeps them
      AScan( aStruct, {| f | Own( f[ DBS_NAME ] ) } ) > 0
      RETURN Raised( "DBCMD", EG_ARG, 1014, "Argument error", "CREATE " + cName )
   ENDIF
   IF ! ::Atomic( {|| ::Each( "DROP TABLE IF EXISTS " + Quoted( cName ) + "; " + CreateSql( cName, aStruct ) ) .AND. ;
                      Forgotten( Self, cName ) } )
      RETURN NIL
   ENDIF
RETURN ::Table( cName )

METHOD Drop( cName ) CLASS SqliteDatabase
   IF ::lReadonly
      RETURN __DataReadonly( cName )
   ENDIF
RETURN ::Atomic( {|| ::Each( "DROP TABLE " + Quoted( cName ) ) .AND. Forgotten( Self, cName ) } )

// Whether cName is one of xbase's names (OWN_PREFIX), which the program's tables and fields do not take.
STATIC FUNCTION Own( cName )
RETURN Upper( Left( cName, Len( OWN_PREFIX ) ) ) == OWN_PREFIX

// The catalog's orders of table cName forgotten (its indexes and key columns went with it): whether they were.
STATIC FUNCTION Forgotten( oDb, cName )
   oDb:OrdersChanged()
RETURN ! oDb:Exists( CATALOG ) .OR. oDb:Each( "DELETE FROM " + CATALOG + " WHERE TBL = ? COLLATE NOCASE", { cName } )

// Transactions and SQL, the deleted mark of the tables it makes, orders of its tables' work areas; no record locks.
METHOD Supports( cFeature ) CLASS SqliteDatabase
   LOCAL cName := IIF( ValType( cFeature ) $ "CM", Upper( AllTrim( cFeature ) ), "" )
RETURN cName == "TRANSACTIONS" .OR. cName == "SQL" .OR. cName == "DELETED" .OR. cName == "ORDERS"

// The rows the statements of cSql give (aParams bound), as a Queryable of rows of their columns.
METHOD Query( cSql, aParams ) CLASS SqliteDatabase
   LOCAL aRows := {}, oTemplate, aLast
   ::Each( cSql, aParams, {| aNames, aValues | ;
           oTemplate := IIF( aNames == aLast, oTemplate, __RowTemplate( aNames ) ), aLast := aNames, ;
           AAdd( aRows, __RowNew( oTemplate, aValues ) ) } )
RETURN Queryable():From( aRows )

// Runs the statements of cSql (aParams bound): the rows they inserted, changed or deleted.
METHOD Execute( cSql, aParams ) CLASS SqliteDatabase
RETURN ::Run( cSql, aParams )[ 2 ]

// { whether every statement of cSql ran, the rows they changed }, with the connection the object's alone.
METHOD Run( cSql, aParams, bRow ) CLASS SqliteDatabase
   LOCAL aResult
   SYNCHRONIZED ::oLock
      ::nRunning++
      BEGIN SEQUENCE
         aResult := Statements( ::Handle(), ::hStatements, cSql, IIF( ValType( aParams ) == "A", aParams, {} ), bRow )
      ALWAYS
         ::nRunning--
      END SEQUENCE
   END
RETURN aResult

// The connection closed (its kept statements finalized, its work areas' name of it forgotten); not while one of its
// statements runs (a row's block closing it: SQLITE/0).
METHOD Close() CLASS SqliteDatabase
   SYNCHRONIZED ::oLock
      IF ::nRunning > 0
         Failure( NIL, SQLITE_OK, EG_ARG, "CLOSE", "A statement of the database is running: " + ::cFile )
      ELSEIF ::pDb != NIL
         ::Forget()
         AEval( HValues( ::hStatements ), {| a | sqlite3_finalize( a[ 1 ] ) } )
         ::hStatements := { => }
         sqlite3_close_v2( ::pDb )
         ::pDb := NIL
      ENDIF
   END
RETURN NIL

// Runs the statements of cSql one after the other (a statement's text the one sqlite3_sql() gives, the rest after
// it), aParams bound to their ? in turn: { whether they all ran, the rows they changed }. Parameters left over are
// an error. SQL of one statement keeps it prepared in hCache, to run again without being prepared again, unless it is
// running (a row's block running it again prepares another); past STATEMENTS_MOST, the one used least lately goes.
STATIC FUNCTION Statements( pDb, hCache, cSql, aParams, bRow )
   LOCAL cRest := cSql, pStmt, nRc, nUsed := 0, nBefore, lDone := .T., aEntry
   IF pDb == NIL
      RETURN { .F., 0 }
   ENDIF
   nBefore := sqlite3_total_changes( pDb )
   DO WHILE lDone .AND. ! Empty( cRest )
      aEntry := IIF( cRest == cSql .AND. HHasKey( hCache, cSql ), hCache[ cSql ], NIL )
      IF aEntry != NIL .AND. ! aEntry[ 2 ]
         pStmt := aEntry[ 1 ]
         aEntry[ 3 ] := s_oUses:Add( 1 )
         cRest := ""
      ELSE
         aEntry := NIL
         pStmt := NIL
         nRc := sqlite3_prepare_v2( pDb, cRest, -1, @pStmt )
         IF nRc != SQLITE_OK
            Failure( pDb, nRc, EG_SYNTAX, "PREPARE", cRest )
            lDone := .F.
            EXIT
         ENDIF
         IF pStmt == NIL // only blanks or comments left
            EXIT
         ENDIF
         cRest := SubStr( cRest, Len( sqlite3_sql( pStmt ) ) + 1 )
         IF Empty( cRest ) .AND. Len( cSql ) == Len( sqlite3_sql( pStmt ) ) .AND. ! HHasKey( hCache, cSql ) .AND. ;
            ( Len( hCache ) < STATEMENTS_MOST .OR. Evicted( hCache ) )
            aEntry := { pStmt, .F., s_oUses:Add( 1 ) }
            hCache[ cSql ] := aEntry
         ENDIF
      ENDIF
      lDone := Statement( pDb, pStmt, aParams, @nUsed, bRow, cSql, aEntry )
   ENDDO
   IF lDone .AND. nUsed < Len( aParams )
      Failure( pDb, SQLITE_OK, EG_ARG, "BIND", "More parameters than the SQL takes: " + cSql )
      lDone := .F.
   ENDIF
RETURN { lDone, IIF( lDone, sqlite3_total_changes( pDb ) - nBefore, 0 ) }

// Whether the statement of hCache used least lately (and not running) went (finalized), to make room.
STATIC FUNCTION Evicted( hCache )
   LOCAL cOldest, nOldest, cSql, aEntry
   FOR EACH cSql IN HKeys( hCache )
      aEntry := hCache[ cSql ]
      IF ! aEntry[ 2 ] .AND. ( nOldest == NIL .OR. aEntry[ 3 ] < nOldest )
         cOldest := cSql
         nOldest := aEntry[ 3 ]
      ENDIF
   NEXT
   IF cOldest == NIL
      RETURN .F.
   ENDIF
   sqlite3_finalize( hCache[ cOldest ][ 1 ] )
   HDel( hCache, cOldest )
RETURN .T.

// Whether the prepared statement ran to its end, its parameters the next of aParams (nUsed counting those taken),
// bRow given its rows; however it ends, finalized, or reset to run again when it is kept (aEntry, busy meanwhile).
STATIC FUNCTION Statement( pDb, pStmt, aParams, nUsed, bRow, cSql, aEntry )
   LOCAL nRc, aNames, lDone := .F.
   IF aEntry != NIL
      aEntry[ 2 ] := .T.
   ENDIF
   BEGIN SEQUENCE
      IF Bound( pDb, pStmt, aParams, @nUsed )
         DO WHILE ( nRc := sqlite3_step( pStmt ) ) == SQLITE_ROW
            IF bRow != NIL
               aNames := IIF( aNames == NIL, ColumnNames( pStmt ), aNames )
               Eval( bRow, aNames, ColumnValues( pStmt ) )
            ENDIF
         ENDDO
         lDone := nRc == SQLITE_DONE
         IF ! lDone
            Failure( pDb, nRc, IIF( nRc == SQLITE_BUSY .OR. nRc == SQLITE_LOCKED, EG_LOCK, EG_WRITE ), "STEP", cSql )
         ENDIF
      ENDIF
   ALWAYS
      IF aEntry == NIL
         sqlite3_finalize( pStmt )
      ELSE
         sqlite3_reset( pStmt )
         sqlite3_clear_bindings( pStmt )
         aEntry[ 2 ] := .F.
      ENDIF
   END SEQUENCE
RETURN lDone

// Whether the statement's parameters took the next values of aParams (from nUsed + 1; none left: NULL): numbers
// (integers as such), strings (one with a NUL byte, which SQLite's text would end at, is an error), dates as
// YYYY-MM-DD (an empty one NULL), logicals as 1 or 0, NIL as NULL; a value of another type is an error, raised.
STATIC FUNCTION Bound( pDb, pStmt, aParams, nUsed )
   LOCAL nCount := sqlite3_bind_parameter_count( pStmt ), k, x, nRc, cText
   FOR k := 1 TO nCount
      x := IIF( nUsed + k <= Len( aParams ), aParams[ nUsed + k ], NIL )
      SWITCH ValType( x )
      CASE "N"
         nRc := IIF( x == Int( x ) .AND. Abs( x ) < 2 ^ 63, sqlite3_bind_int64( pStmt, k, x ), ;
                     sqlite3_bind_double( pStmt, k, x ) )
         EXIT
      CASE "C"
      CASE "M"
         IF Chr( 0 ) $ x
            Failure( pDb, SQLITE_OK, EG_DATATYPE, "BIND", "Parameter " + LTrim( Str( nUsed + k ) ) + ;
                     ": a string with a NUL byte" )
            RETURN .F.
         ENDIF
         nRc := sqlite3_bind_text( pStmt, k, x, Len( x ), SQLITE_TRANSIENT )
         EXIT
      CASE "D"
         cText := IIF( Empty( x ), NIL, DateText( x ) )
         nRc := IIF( cText == NIL, sqlite3_bind_null( pStmt, k ), ;
                     sqlite3_bind_text( pStmt, k, cText, Len( cText ), SQLITE_TRANSIENT ) )
         EXIT
      CASE "L"
         nRc := sqlite3_bind_int64( pStmt, k, IIF( x, 1, 0 ) )
         EXIT
      CASE "U"
         nRc := sqlite3_bind_null( pStmt, k )
         EXIT
      OTHERWISE
         Failure( pDb, SQLITE_OK, EG_ARG, "BIND", "Parameter " + LTrim( Str( nUsed + k ) ) + " of type " + ;
                  ValType( x ) )
         RETURN .F.
      ENDSWITCH
      IF nRc != SQLITE_OK
         Failure( pDb, nRc, EG_ARG, "BIND", "Parameter " + LTrim( Str( nUsed + k ) ) )
         RETURN .F.
      ENDIF
   NEXT
   nUsed += nCount
RETURN .T.

STATIC FUNCTION ColumnNames( pStmt )
   LOCAL aNames := {}, k
   FOR k := 0 TO sqlite3_column_count( pStmt ) - 1
      AAdd( aNames, sqlite3_column_name( pStmt, k ) )
   NEXT
RETURN aNames

// The current row's values: integers and doubles as numbers, text and blobs as strings, NULL as NIL.
STATIC FUNCTION ColumnValues( pStmt )
   LOCAL aValues := {}, k
   FOR k := 0 TO sqlite3_column_count( pStmt ) - 1
      SWITCH sqlite3_column_type( pStmt, k )
      CASE SQLITE_INTEGER
         AAdd( aValues, sqlite3_column_int64( pStmt, k ) )
         EXIT
      CASE SQLITE_FLOAT
         AAdd( aValues, sqlite3_column_double( pStmt, k ) )
         EXIT
      CASE SQLITE_NULL
         AAdd( aValues, NIL )
         EXIT
      OTHERWISE
         AAdd( aValues, sqlite3_column_text( pStmt, k ) )
      ENDSWITCH
   NEXT
RETURN aValues

// SQLITE/nRc (SQLITE_OK: an argument error of the library's, cWhat telling it), the message SQLite gives, raised; its
// handler's value. The operation is cOperation, with cWhat after it (the file, the SQL).
STATIC FUNCTION Failure( pDb, nRc, nGenCode, cOperation, cWhat )
RETURN Raised( ENGINE, nGenCode, nRc, IIF( nRc == SQLITE_OK .OR. pDb == NIL, cWhat, sqlite3_errmsg( pDb ) ), ;
               cOperation + " " + cWhat )

// A table of a SqliteDatabase (or a view of it): a query of its rows (TableQueryProvider: its leading Where blocks
// keep the rows Rows() reads, narrowed in SQL to a set that holds every row they keep: Narrowed()) that can change it.
// Its fields are its columns as a DBF table's (FieldOf()) but the work areas' record number (RECNO_COLUMN, the rowid)
// and deleted mark (MARK_COLUMN) of a table Create() made, whose deleted rows SET DELETED hides and Delete() marks.
// A row reads a value as its field would hold it when the field can (a character field's padded to its length), else
// as SQL keeps it (a longer string, a number of more digits or decimals: nothing lost); writes keep it as SQL does (a
// character field's trailing blanks left out, an empty date as NULL, a logical as 1 or 0). A view, or a table WITHOUT
// ROWID, has no rowid: its rows are read, not changed (DATA/1001).
CLASS SqliteTable INHERIT Table
   EXPORTED:
   VAR oDatabase
   METHOD New( oDatabase, cName ) INLINE ::oDatabase := oDatabase, ::cName := cName, ;
      ::Queryable:New( TableQueryProvider():New(), SourceExpr():New( Self ) ), Self
   METHOD Structure()
   METHOD Insert( hValues )
   METHOD Rows( aTests )
   METHOD Change( aTests, xChanges, lDelete )
   // Its columns as fields ({ cName, cType, nLength, nDecimals } each), whether it has the deleted mark and whether
   // its rows have a rowid: { aFields, lMarks, lRowid }; NIL for a table the database has not (DATA/1002, raised).
   METHOD Columns()
   // The { rowid, row } of the rows every block of aTests keeps (SET DELETED hiding the marked ones).
   METHOD Pairs( aTests, aColumns )
ENDCLASS

METHOD Structure() CLASS SqliteTable
   LOCAL aColumns := ::Columns()
RETURN IIF( aColumns == NIL, {}, aColumns[ 1 ] )

METHOD Columns() CLASS SqliteTable
   LOCAL aFields := {}, lMarks := .F., lRowid := .T., lThere := .F.
   ::oDatabase:Each( "SELECT type, sql FROM sqlite_master WHERE name = ? COLLATE NOCASE " + ;
                     "AND type IN ('table', 'view')", { ::cName }, {| a, x | lThere := .T., ;
                     lRowid := x[ 1 ] == "table" .AND. ! "WITHOUTROWID" $ Upper( StrTran( StrTran( ;
                        IIF( ValType( x[ 2 ] ) == "C", x[ 2 ], "" ), " " ), Chr( 10 ) ) ) } )
   IF ! lThere
      __DataNotOpen( ::cName )
      RETURN NIL
   ENDIF
   ::oDatabase:Each( "SELECT name, type FROM pragma_table_info( ? )", { ::cName }, {| a, x | ;
      IIF( Upper( x[ 1 ] ) == MARK_COLUMN, lMarks := .T., ;
           IIF( Own( x[ 1 ] ), NIL, ;
                AAdd( aFields, FieldOf( x[ 1 ], x[ 2 ] ) ) ) ) } )
RETURN { aFields, lMarks, lRowid }

// A row of the values hValues gives its fields (by name, any letter case), checked first (a name of no field is
// BASE/1003, a value its field does not take SQLITE/1020: nothing written); its rowid, 0 after an error.
METHOD Insert( hValues ) CLASS SqliteTable
RETURN RowInserted( Self, hValues, .T. )

// Insert()'s work: lStale when the rows' keys of the table's column orders are no longer kept (Staled()), as
// SqliteAreaTable's appends, which keep them, are not.
STATIC FUNCTION RowInserted( oTable, hValues, lStale )
   LOCAL aColumns := oTable:Columns(), aNames := {}, aParams := {}, oDb := oTable:oDatabase, cSql, cName := oTable:cName
   LOCAL nRowid := 0
   IF aColumns == NIL
      RETURN 0
   ENDIF
   IF oDb:lReadonly
      __DataReadonly( cName )
      RETURN 0
   ENDIF
   IF ! Fitted( hValues, aColumns[ 1 ], aNames, aParams )
      RETURN 0
   ENDIF
   cSql := "INSERT INTO " + Quoted( cName ) + IIF( Empty( aNames ), " DEFAULT VALUES", ;
           " (" + Listed( aNames, "" ) + ") VALUES (" + Listed( aNames, "?" ) + ")" )
   IF ! oDb:Atomic( {|| nRowid := IIF( oDb:Each( cSql, aParams ), oDb:LastRowid(), 0 ), ;
                        nRowid > 0 .AND. ( ! lStale .OR. Staled( oDb, cName ) ) } )
      RETURN 0 // undone
   ENDIF
RETURN nRowid

// The table's orders whose keys are xBase's (in key columns) marked as no longer the rows': the work area that opens
// them builds them again. Whether they were (none: .T.).
STATIC FUNCTION Staled( oDb, cName )
RETURN ! oDb:Exists( CATALOG ) .OR. ;
       oDb:Each( "UPDATE " + CATALOG + " SET STALE = 1 WHERE TBL = ? COLLATE NOCASE AND KEYCOL = 1", { cName } )

// The rows every block of aTests keeps.
METHOD Rows( aTests ) CLASS SqliteTable
   LOCAL aColumns := ::Columns(), aRows := {}, a
   IF aColumns != NIL
      FOR EACH a IN ::Pairs( aTests, aColumns )
         AAdd( aRows, a[ 2 ] )
      NEXT
   ENDIF
RETURN aRows

METHOD Pairs( aTests, aColumns ) CLASS SqliteTable
   LOCAL aFields := aColumns[ 1 ], aParams := {}, aPairs := {}, oTemplate, cSql
   oTemplate := __RowTemplate( Names( aFields ) )
   cSql := "SELECT " + IIF( aColumns[ 3 ], "rowid", "NULL" ) + IIF( Empty( aFields ), "", ", " ) + ;
           Listed( Names( aFields ), "" ) + " FROM " + Quoted( ::cName ) + ;
           Narrowed( __QueryComparisons( aTests ), aFields, aColumns[ 2 ], aParams )
   ::oDatabase:Each( cSql, aParams, {| a, x | AAdd( aPairs, { x[ 1 ], __RowNew( oTemplate, Read( x, aFields ) ) } ) } )
RETURN __QueryKept( aPairs, aTests )

// Changes the rows every block of aTests keeps (each field xChanges names takes its value: a hash, or a block that
// gives one from the row), or deletes them with lDelete (marks them, in a table with the deleted mark): the rows read
// and changed in one savepoint with the connection the object's alone (all of them or none). How many.
METHOD Change( aTests, xChanges, lDelete ) CLASS SqliteTable
   LOCAL aColumns := ::Columns(), oDb := ::oDatabase, oSelf := Self, nChanged
   IF aColumns == NIL
      RETURN 0
   ENDIF
   IF ! aColumns[ 3 ]
      __DataUnsupported( ENGINE, IIF( lDelete, "DELETE", "UPDATE" ) + " " + ::cName )
      RETURN 0
   ENDIF
   IF oDb:lReadonly
      __DataReadonly( ::cName )
      RETURN 0
   ENDIF
   IF ! lDelete .AND. ValType( xChanges ) == "H" .AND. ! Fitted( xChanges, aColumns[ 1 ], {}, {} )
      RETURN 0
   ENDIF
   nChanged := oDb:Atomic( {|| Changed( oDb, oSelf, aColumns, aTests, xChanges, lDelete ) } )
RETURN IIF( ValType( nChanged ) == "N", nChanged, 0 )

// The work of Change(), in a savepoint: how many rows it changed.
STATIC FUNCTION Changed( oDb, oTable, aColumns, aTests, xChanges, lDelete )
   LOCAL aPairs := oTable:Pairs( aTests, aColumns ), a, hValues, aNames, aParams, cTable := Quoted( oTable:cName )
   FOR EACH a IN aPairs
      IF lDelete
         IF ! oDb:Each( IIF( aColumns[ 2 ], "UPDATE " + cTable + " SET " + MARK_COLUMN + " = 1", ;
                             "DELETE FROM " + cTable ) + " WHERE rowid = ?", { a[ 1 ] } )
            RETURN .F.
         ENDIF
         LOOP
      ENDIF
      hValues := IIF( ValType( xChanges ) == "B", Eval( xChanges, a[ 2 ] ), xChanges )
      aNames := {}
      aParams := {}
      IF Fitted( hValues, aColumns[ 1 ], aNames, aParams ) .AND. ! Empty( aNames )
         AAdd( aParams, a[ 1 ] )
         IF ! oDb:Each( "UPDATE " + cTable + " SET " + Listed( aNames, "= ?" ) + " WHERE rowid = ?", aParams )
            RETURN .F.
         ENDIF
      ENDIF
   NEXT
   IF ! lDelete .AND. ! Empty( aPairs ) .AND. ! Staled( oDb, oTable:cName )
      RETURN .F.
   ENDIF
RETURN Len( aPairs )

// The SQL that makes table cName of the fields aStruct (checked, its names and sizes as the table keeps them): its
// record number first, its deleted mark last.
STATIC FUNCTION CreateSql( cName, aStruct )
   LOCAL cSql := "CREATE TABLE " + Quoted( cName ) + " (" + RECNO_COLUMN + " INTEGER PRIMARY KEY", a
   FOR EACH a IN aStruct
      cSql += ", " + Quoted( a[ DBS_NAME ] ) + " "
      SWITCH Upper( Left( a[ DBS_TYPE ], 1 ) )
      CASE "C"
         cSql += "CHARACTER(" + LTrim( Str( a[ DBS_LEN ] ) ) + ")"
         EXIT
      CASE "N"
      CASE "F"
         cSql += "NUMERIC(" + LTrim( Str( a[ DBS_LEN ] ) ) + "," + ;
                 LTrim( Str( IIF( Len( a ) < DBS_DEC, 0, a[ DBS_DEC ] ) ) ) + ")"
         EXIT
      CASE "D"
         cSql += "DATE"
         EXIT
      CASE "L"
         cSql += "BOOLEAN"
         EXIT
      OTHERWISE
         cSql += "TEXT"
      ENDSWITCH
   NEXT
RETURN cSql + ", " + MARK_COLUMN + " INTEGER NOT NULL DEFAULT 0)"

// The field a column of the declared type cType is: CHARACTER( n ) and the like a character field of n (a memo past
// what one holds), NUMERIC( l, d ) and DECIMAL a number's of their sizes, the INTEGER types a number of 20 digits, the
// floating-point ones 20 with 6 decimals, DATE a date, BOOLEAN a logical, any other (TEXT, BLOB, none) a memo; its
// sizes as a table keeps them.
STATIC FUNCTION FieldOf( cName, cType )
   LOCAL cBase := Upper( AllTrim( IIF( ValType( cType ) $ "CM", cType, "" ) ) ), aSizes := {}, nAt, aField, aStruct
   nAt := At( "(", cBase )
   IF nAt > 0
      aSizes := Sizes( SubStr( cBase, nAt + 1 ) )
      cBase := AllTrim( Left( cBase, nAt - 1 ) )
   ENDIF
   DO CASE
   CASE Among( cBase, { "CHARACTER", "CHAR", "VARCHAR", "VARYING CHARACTER", "NCHAR", "NVARCHAR", ;
                        "NATIVE CHARACTER" } ) .AND. Len( aSizes ) > 0
      aField := { cName, "C", aSizes[ 1 ], 0 }
   CASE ( cBase == "NUMERIC" .OR. cBase == "DECIMAL" ) .AND. Len( aSizes ) > 0
      aField := { cName, "N", aSizes[ 1 ], IIF( Len( aSizes ) > 1, aSizes[ 2 ], 0 ) }
   CASE "INT" $ cBase
      aField := { cName, "N", INTEGER_DIGITS, 0 }
   CASE Among( cBase, { "REAL", "DOUBLE", "DOUBLE PRECISION", "FLOAT", "NUMERIC", "DECIMAL" } )
      aField := { cName, "N", INTEGER_DIGITS, REAL_DECIMALS }
   CASE cBase == "DATE"
      aField := { cName, "D", 0, 0 }
   CASE cBase == "BOOLEAN" .OR. cBase == "BOOL"
      aField := { cName, "L", 0, 0 }
   OTHERWISE
      aField := { cName, "M", 0, 0 }
   ENDCASE
   aStruct := { { "F", aField[ DBS_TYPE ], aField[ DBS_LEN ], aField[ DBS_DEC ] } }
   IF ! __dbStructFits( aStruct ) // a size no field has: a memo
      aStruct := { { "F", "M", 0, 0 } }
      __dbStructFits( aStruct )
   ENDIF
RETURN { cName, aStruct[ 1 ][ DBS_TYPE ], aStruct[ 1 ][ DBS_LEN ], aStruct[ 1 ][ DBS_DEC ] }

// Whether cText is one of the strings of aList, exactly.
STATIC FUNCTION Among( cText, aList )
RETURN AScan( aList, {| c | c == cText } ) > 0

// The numbers of a declared type's sizes, "10,2)" giving { 10, 2 }.
STATIC FUNCTION Sizes( cText )
   LOCAL aSizes := {}, nAt
   cText := Left( cText, At( ")", cText + ")" ) - 1 )
   DO WHILE ! Empty( cText )
      nAt := At( ",", cText + "," )
      AAdd( aSizes, Val( Left( cText, nAt - 1 ) ) )
      cText := SubStr( cText, nAt + 1 )
   ENDDO
RETURN aSizes

// A name in SQL: between double quotes, a double quote doubled.
STATIC FUNCTION Quoted( cName )
RETURN '"' + StrTran( cName, '"', '""' ) + '"'

// The names aNames joined: quoted (cHow ""), as parameters ("?"), or as assignments of parameters ("= ?").
STATIC FUNCTION Listed( aNames, cHow )
   LOCAL aItems := {}, cName
   FOR EACH cName IN aNames
      AAdd( aItems, IIF( cHow == "?", "?", Quoted( cName ) + IIF( Empty( cHow ), "", " " + cHow ) ) )
   NEXT
RETURN Joined( aItems, ", " )

// The strings of aItems with cBetween between them.
STATIC FUNCTION Joined( aItems, cBetween )
   LOCAL cText := "", k
   FOR k := 1 TO Len( aItems )
      cText += IIF( k > 1, cBetween, "" ) + aItems[ k ]
   NEXT
RETURN cText

STATIC FUNCTION Names( aFields )
   LOCAL aNames := {}, a
   FOR EACH a IN aFields
      AAdd( aNames, a[ DBS_NAME ] )
   NEXT
RETURN aNames

// The date as SQL keeps it: YYYY-MM-DD.
STATIC FUNCTION DateText( dDate )
   LOCAL cDigits := DToS( dDate )
RETURN Left( cDigits, 4 ) + "-" + SubStr( cDigits, 5, 2 ) + "-" + Right( cDigits, 2 )

// The WHERE clause that narrows the rows read to a set holding every row the blocks keep (aParams receiving its
// parameters): each comparison of a field (r:NAME) with a value, as a term that holds every row whose value as Read()
// gives it compares so (Term()), and with SET DELETED the rows not marked; "" for none.
STATIC FUNCTION Narrowed( aComparisons, aFields, lMarks, aParams )
   LOCAL aTerms := {}, a, oNode, nAt, cTerm
   FOR EACH a IN aComparisons
      oNode := a[ 1 ]
      IF ! oNode:Kind() == "MEMBER" .OR. ! oNode:Object:Kind() == "PARAMETER" .OR. ! oNode:Object:Position == 1
         LOOP
      ENDIF
      nAt := AScan( aFields, {| f | Upper( f[ DBS_NAME ] ) == Upper( oNode:Message ) } )
      cTerm := IIF( nAt == 0, "", Term( aFields[ nAt ], a[ 2 ], a[ 3 ], aParams ) )
      IF ! Empty( cTerm )
         AAdd( aTerms, cTerm )
      ENDIF
   NEXT
   IF lMarks .AND. Set( _SET_DELETED )
      AAdd( aTerms, "NOT " + MarkedSql() )
   ENDIF
RETURN IIF( Empty( aTerms ), "", " WHERE " + Joined( aTerms, " AND " ) )

// The SQL term for field aField compared with x by cOp (==, =, >=, >, <=, <, the field on the left) that holds every
// row whose value, as Read() gives it, compares so (aParams receiving its parameter); "" when there is none:
// - a number's: the column compared as SQL compares numbers, a value that SQL keeps as no number (text, NULL) kept;
// - a date's, with ==, =, >= or > a non-empty date (Read()'s blank of a value that is no date never compares so): the
//   column's digits YYYYMMDD at Read()'s places compared as text;
// - a logical's, with == or =: Read()'s .T. a number not 0;
// - a character field's, with == a string as long as the field (Read() pads a shorter value to it, the same with its
//   trailing blanks left out) or longer (Read() keeps a longer one: the column the same); a value SQL keeps as no text
//   kept.
STATIC FUNCTION Term( aField, cOp, x, aParams )
   LOCAL cColumn := Quoted( aField[ DBS_NAME ] ), cSqlOp := IIF( cOp == "==", "=", cOp ), nLen := aField[ DBS_LEN ]
   SWITCH aField[ DBS_TYPE ]
   CASE "N"
      IF ValType( x ) == "N"
         AAdd( aParams, x )
         RETURN "(" + cColumn + " " + cSqlOp + " ? OR typeof(" + cColumn + ") NOT IN ('integer', 'real'))"
      ENDIF
      EXIT
   CASE "D"
      IF ValType( x ) == "D" .AND. ! Empty( x ) .AND. AScan( { "==", "=", ">=", ">" }, {| c | c == cOp } ) > 0
         AAdd( aParams, DToS( x ) )
         RETURN "(substr(" + cColumn + ", 1, 4) || substr(" + cColumn + ", 6, 2) || substr(" + cColumn + ", 9, 2) " + ;
                cSqlOp + " ?)"
      ENDIF
      EXIT
   CASE "L"
      IF ValType( x ) == "L" .AND. cSqlOp == "="
         RETURN IIF( x, "", "NOT " ) + "(typeof(" + cColumn + ") IN ('integer', 'real') AND " + cColumn + " <> 0)"
      ENDIF
      EXIT
   CASE "C"
      IF ValType( x ) $ "CM" .AND. cOp == "==" .AND. Len( x ) >= nLen
         AAdd( aParams, IIF( Len( x ) == nLen, RTrim( x ), x ) )
         RETURN "(" + IIF( Len( x ) == nLen, "rtrim(" + cColumn + ", ' ')", cColumn ) + " = ? OR typeof(" + ;
                cColumn + ") <> 'text')"
      ENDIF
      EXIT
   ENDSWITCH
RETURN ""

// The values of a row SQL gave (its rowid first) as its fields hold them when they can: a character field's padded to
// its length (a longer one kept), a number with the field's decimals when it holds it exactly, else as SQL keeps it
// (text read as a number), a date from YYYY-MM-DD, a logical from a number (not 0: .T.); NIL, and a value of another
// kind, the field's blank. With lHeld (a work area's), each value as the field holds it whatever it is (a longer
// string cut, a number rounded to the decimals, one too wide 0, as DBF's stars read back).
STATIC FUNCTION Read( aRow, aFields, lHeld )
   LOCAL aValues := {}, k, x, a
   FOR k := 1 TO Len( aFields )
      a := aFields[ k ]
      x := aRow[ k + 1 ]
      SWITCH a[ DBS_TYPE ]
      CASE "D"
         x := IIF( ValType( x ) == "C" .AND. Len( x ) >= 10, ;
                   SToD( Left( x, 4 ) + SubStr( x, 6, 2 ) + SubStr( x, 9, 2 ) ), NIL )
         x := IIF( x == NIL .OR. Empty( x ), NIL, x )
         EXIT
      CASE "L"
         x := IIF( ValType( x ) == "N", x != 0, NIL )
         EXIT
      CASE "N"
         x := IIF( ValType( x ) == "C", Val( x ), IIF( ValType( x ) == "N", x, NIL ) )
         x := IIF( x != NIL .AND. __dbFieldHeld( x, "N", a[ DBS_LEN ], a[ DBS_DEC ] ) == x, ;
                   __dbFieldHeld( x, "N", a[ DBS_LEN ], a[ DBS_DEC ] ), x ) // the field's decimals when exact
         EXIT
      CASE "C"
         x := IIF( ValType( x ) == "N", LTrim( Str( x ) ), x )
         x := IIF( ValType( x ) == "C" .AND. Len( x ) <= a[ DBS_LEN ], __dbFieldHeld( x, "C", a[ DBS_LEN ], 0 ), x )
         EXIT
      OTHERWISE // M
         x := IIF( ValType( x ) == "N", LTrim( Str( x ) ), x )
      ENDSWITCH
      IF lHeld == .T. .AND. x != NIL
         x := __dbFieldHeld( x, a[ DBS_TYPE ], a[ DBS_LEN ], a[ DBS_DEC ] )
      ENDIF
      AAdd( aValues, IIF( x == NIL, __dbFieldHeld( NIL, a[ DBS_TYPE ], a[ DBS_LEN ], a[ DBS_DEC ] ), x ) )
   NEXT
RETURN aValues

// Whether every key of hValues names a field of aFields (any letter case) whose type takes its value (a name of no
// field is BASE/1003, a value of another type SQLITE/1020, raised: nothing written); the fields' names into aNames and
// the values as SQL keeps them into aParams.
STATIC FUNCTION Fitted( hValues, aFields, aNames, aParams )
   LOCAL cKey, nAt, a, x
   IF ! ValType( hValues ) == "H"
      Raised( "BASE", EG_ARG, 1003, "Argument error", "UPDATE" )
      RETURN .F.
   ENDIF
   FOR EACH cKey IN HKeys( hValues )
      nAt := IIF( ValType( cKey ) $ "CM", ;
                  AScan( aFields, {| f | Upper( f[ DBS_NAME ] ) == Upper( AllTrim( cKey ) ) } ), 0 )
      IF nAt == 0
         Raised( "BASE", EG_NOVAR, 1003, "Variable does not exist", IIF( ValType( cKey ) $ "CM", cKey, "" ) )
         RETURN .F.
      ENDIF
      a := aFields[ nAt ]
      x := __dbFieldHeld( hValues[ cKey ], a[ DBS_TYPE ], a[ DBS_LEN ], a[ DBS_DEC ] )
      IF x == NIL .AND. hValues[ cKey ] != NIL
         Raised( ENGINE, EG_DATATYPE, 1020, "Data type error", a[ DBS_NAME ] )
         RETURN .F.
      ENDIF
      AAdd( aNames, a[ DBS_NAME ] )
      AAdd( aParams, Stored( x, a ) )
   NEXT
RETURN .T.

// The error of the subsystem, raised; its handler's value.
STATIC FUNCTION Raised( cSubsystem, nGenCode, nSubCode, cDescription, cOperation )
   LOCAL oError := ErrorNew()
   oError:severity := ES_ERROR
   oError:genCode := nGenCode
   oError:subSystem := cSubsystem
   oError:subCode := nSubCode
   oError:description := cDescription
   oError:operation := cOperation
RETURN Eval( ErrorBlock(), oError )

// Where the commands find table cName (USE, dbCreate() under SET DATABASE or USE ... DATABASE): through the driver
// SQLITE, its path the database's name in the process and the table's, "SQLITE<n>/cName" (the table's name the work
// area's alias without one); a closed database is DATA/1007.
METHOD AreaFile( cName ) CLASS SqliteDatabase
   IF ::Handle() == NIL
      RETURN NIL
   ENDIF
   SYNCHRONIZED ::oLock
      ::hSpelled[ Upper( cName ) ] := cName
   END
RETURN { ENGINE, ::Named() + "/" + cName, ::lReadonly }

// The name its work areas' paths start with, given the first time (the database then found by it, and kept, until
// its Close()).
METHOD Named() CLASS SqliteDatabase
   SYNCHRONIZED s_oNamed
      IF Empty( ::cNamed )
         ::cNamed := ENGINE + LTrim( Str( s_oNames:Add( 1 ) ) )
         s_hNamed[ ::cNamed ] := Self
      ENDIF
   END
RETURN ::cNamed

// Its name forgotten: it closes.
METHOD Forget() CLASS SqliteDatabase
   SYNCHRONIZED s_oNamed
      IF HHasKey( s_hNamed, ::cNamed )
         HDel( s_hNamed, ::cNamed )
      ENDIF
   END
RETURN NIL

// The database and table a work area's path names ("SQLITE<n>/cName", after what the work area put before it: SET
// DEFAULT's directory, SET FILECASE's letter case): { oDb, cName }, NIL for another path.
STATIC FUNCTION Located( cPath )
   LOCAL cText := StrTran( StrTran( cPath, "\", "/" ), ":", "/" ), nAt, cName, cDb, oDb
   nAt := RAt( "/", cText )
   IF nAt == 0
      RETURN NIL
   ENDIF
   cName := SubStr( cText, nAt + 1 )
   cDb := Left( cText, nAt - 1 )
   cDb := Upper( SubStr( cDb, RAt( "/", cDb ) + 1 ) )
   SYNCHRONIZED s_oNamed
      oDb := IIF( HHasKey( s_hNamed, cDb ), s_hNamed[ cDb ], NIL )
   END
RETURN IIF( oDb == NIL .OR. Empty( cName ), NIL, { oDb, oDb:Spelled( cName ) } )

// The work areas' driver SQLITE (docs/rdd.md#drivers-written-in-xbase): a table of a SqliteDatabase as a work area,
// opened by the path its AreaFile() gives.
STATIC CLASS SqliteDriver INHERIT DatabaseDriver
   EXPORTED:
   METHOD Open( cPath, lReadonly, lExclusive )
   // Its tables keep orders (INDEX ON, SEEK: SqliteAreaTable's Order... methods).
   METHOD Orders() INLINE .T.
   // dbCreate()'s table, made by the database (its Create()).
   METHOD Create( cPath, aStruct )
ENDCLASS

// The table of cPath (SqliteAreaTable); NIL for a path of no database, a table it has not (DATA/1002), a view or a
// table WITHOUT ROWID (DATA/1001: no record numbers), and one with a rowid outside 1 .. RECORDS_MOST, the record
// numbers of a work area (SQLITE/0).
METHOD Open( cPath, lReadonly, lExclusive ) CLASS SqliteDriver
   LOCAL aPlace := Located( cPath ), aColumns, aRange
   IF aPlace == NIL
      RETURN NIL
   ENDIF
   aColumns := SqliteTable():New( aPlace[ 1 ], aPlace[ 2 ] ):Columns()
   IF aColumns == NIL
      RETURN NIL
   ENDIF
   IF ! aColumns[ 3 ]
      __DataUnsupported( ENGINE, "USE " + aPlace[ 2 ] )
      RETURN NIL
   ENDIF
   aPlace[ 1 ]:Each( "SELECT min(rowid), max(rowid) FROM " + Quoted( aPlace[ 2 ] ), {}, {| a, x | aRange := x } )
   IF aRange != NIL .AND. aRange[ 1 ] != NIL .AND. ( aRange[ 1 ] < 1 .OR. aRange[ 2 ] > RECORDS_MOST )
      Failure( NIL, SQLITE_OK, EG_LIMIT, "USE", "Rowids outside the record numbers of a work area (1 .. " + ;
               LTrim( Str( RECORDS_MOST ) ) + "): " + aPlace[ 2 ] )
      RETURN NIL
   ENDIF
RETURN SqliteAreaTable():New( aPlace[ 1 ], aPlace[ 2 ], aColumns )

METHOD Create( cPath, aStruct ) CLASS SqliteDriver
   LOCAL aPlace := Located( cPath )
RETURN aPlace != NIL .AND. ValType( aPlace[ 1 ]:Create( aPlace[ 2 ], aStruct ) ) == "O"

// A table of a SqliteDatabase as a work area's: its records the rows by rowid (RecNo() the rowid, LastRec() the
// largest; a rowid without a row a blank deleted record, each one a step of a move), each read as the area moves to
// it, its values what DBF fields of its columns' fields hold (Read()); REPLACE changes the record, written as one
// UPDATE when the area leaves it, commits or closes (a row removed meanwhile, or by PACK under another area:
// SQLITE/0); APPEND BLANK inserts a row of the columns' defaults; DELETE and RECALL set the deleted mark (in a table
// without it DELETE removes the row, RECALL is DATA/1001); PACK removes the marked rows and numbers the rest from 1
// again (a table without the mark: nothing); ZAP removes every row. Locks succeed without locking: SQLite serializes
// the writes itself.
STATIC CLASS SqliteAreaTable INHERIT DriverTable
   EXPORTED:
   METHOD New( oDb, cName, aColumns )
   METHOD Fields() INLINE ::aFields
   METHOD LastRec()
   METHOD GoTo( nRecord )
   METHOD Get( nField ) INLINE ::aValues[ nField ]
   METHOD Put( nField, xValue )
   METHOD Append()
   METHOD Deleted() INLINE ::lDeleted
   METHOD SetDeleted( lDeleted )
   METHOD Flush( lHeader ) INLINE ::Write()
   METHOD Sync() INLINE ::Write()
   METHOD Pack()
   METHOD Zap()
   METHOD Close() INLINE ::Write(), NIL
   METHOD OrderBag( cBag )
   METHOD OrderCreate( cBag, cTag, cKey, cFor, lUnique, lDescending, lFresh, cKeys, aRecnos, nKeyLen, nKeyDec, ;
                       lWhole )
   METHOD OrderRemove( nHandle )
   METHOD OrderMove( nHandle, nHow, cKey, nRecno )
   METHOD OrderSeek( nHandle, cKey, nLen, lLast )
   METHOD OrderFind( nHandle, cKey, nRecno )
   METHOD OrderCount( nHandle, aLo, aHi )
   METHOD OrderCountBefore( nHandle, aLo, cKey, nRecno )
   METHOD OrderSelect( nHandle, aLo, nK )
   METHOD OrderKey( nHandle, nRecord, cKey )
   HIDDEN:
   VAR aOrders INIT {}      // its orders (O_*), by their handles
   METHOD Ordered( cBag, cTag, cKey, cFor, lUnique, lDescending, nLen, lColumn, cSql )
   METHOD Order( nHandle )
   METHOD Moved( aOrder, aConds, lBack, nSkip, nShape )
   METHOD Counted( aOrder, aConds )
   VAR oDb
   VAR cName                // its name
   VAR cTable               // its name in SQL, quoted
   VAR cRead                // the SQL that reads a row by its rowid
   VAR aFields INIT {}
   VAR lMarks INIT .F.      // whether it has the deleted mark
   VAR nRecord INIT 0       // the current rowid
   VAR aValues INIT {}      // its values
   VAR aChanged INIT {}     // whether each was changed since it was read
   VAR lDeleted INIT .F.    // its deleted mark (a rowid without a row: .T.)
   VAR lThere INIT .F.      // whether a row has the rowid
   METHOD Write()
ENDCLASS

METHOD New( oDb, cName, aColumns ) CLASS SqliteAreaTable
   ::oDb := oDb
   ::cName := cName
   ::cTable := Quoted( cName )
   ::aFields := aColumns[ 1 ]
   ::lMarks := aColumns[ 2 ]
   ::cRead := "SELECT rowid, " + Joined( ColumnsRead( ::aFields ), ", " ) + ;
              IIF( ::lMarks, ", " + MARK_COLUMN, "" ) + " FROM " + ::cTable + " WHERE rowid = ?"
RETURN Self

METHOD LastRec() CLASS SqliteAreaTable
   LOCAL nLast := 0
   ::oDb:Each( "SELECT max(rowid) FROM " + ::cTable, {}, {| a, x | nLast := IIF( x[ 1 ] == NIL, 0, x[ 1 ] ) } )
RETURN nLast

METHOD GoTo( nRecord ) CLASS SqliteAreaTable
   LOCAL aRow
   ::nRecord := nRecord
   ::oDb:Each( ::cRead, { nRecord }, {| a, x | aRow := x } )
   ::lThere := aRow != NIL
   ::aValues := IIF( ::lThere, Read( aRow, ::aFields, .T. ), Blanks( ::aFields ) )
   ::aChanged := Array( Len( ::aFields ) )
   AFill( ::aChanged, .F. )
   ::lDeleted := ! ::lThere .OR. ( ::lMarks .AND. Marked( aRow[ Len( aRow ) ] ) )
RETURN .T.

// The field changed in the record (a rowid without a row: SQLITE/0 "The row was removed").
METHOD Put( nField, xValue ) CLASS SqliteAreaTable
   IF ! ::lThere
      Failure( NIL, SQLITE_OK, EG_WRITE, "REPLACE", "The row was removed: " + LTrim( Str( ::nRecord ) ) )
      RETURN .F.
   ENDIF
   ::aValues[ nField ] := xValue
   ::aChanged[ nField ] := .T.
RETURN .T.

// The fields changed in the record written as one UPDATE; whether it was (a row no longer there: SQLITE/0).
METHOD Write() CLASS SqliteAreaTable
   LOCAL aNames := {}, aParams := {}, k, aDone
   FOR k := 1 TO Len( ::aChanged )
      IF ::aChanged[ k ]
         AAdd( aNames, ::aFields[ k ][ DBS_NAME ] )
         AAdd( aParams, Stored( ::aValues[ k ], ::aFields[ k ] ) )
      ENDIF
   NEXT
   IF Empty( aNames )
      RETURN .T.
   ENDIF
   AFill( ::aChanged, .F. )
   AAdd( aParams, ::nRecord )
   aDone := ::oDb:Statements( "UPDATE " + ::cTable + " SET " + Listed( aNames, "= ?" ) + " WHERE rowid = ?", aParams )
   IF aDone[ 1 ] .AND. aDone[ 2 ] != 1
      Failure( NIL, SQLITE_OK, EG_WRITE, "REPLACE", "The row was removed: " + LTrim( Str( ::nRecord ) ) )
   ENDIF
RETURN aDone[ 1 ] .AND. aDone[ 2 ] == 1

// A row of the columns' defaults: its rowid, current (past the records a work area numbers: SQLITE/0).
METHOD Append() CLASS SqliteAreaTable
   LOCAL nRowid
   IF ! ::Write()
      RETURN 0
   ENDIF
   nRowid := RowInserted( SqliteTable():New( ::oDb, ::cName ), { => }, .F. )
   IF nRowid > RECORDS_MOST
      Failure( NIL, SQLITE_OK, EG_LIMIT, "APPEND", "A rowid past the records a work area numbers: " + ::cName )
      RETURN 0
   ENDIF
   IF nRowid > 0
      ::GoTo( nRowid )
   ENDIF
RETURN nRowid

METHOD SetDeleted( lDeleted ) CLASS SqliteAreaTable
   LOCAL nDone
   IF ! ::Write()
      RETURN .F.
   ENDIF
   IF ::lMarks .AND. ::lThere
      nDone := ::oDb:Execute( "UPDATE " + ::cTable + " SET " + MARK_COLUMN + " = ? WHERE rowid = ?", ;
                              { IIF( lDeleted, 1, 0 ), ::nRecord } )
   ELSEIF lDeleted .AND. ::lThere
      nDone := ::oDb:Execute( "DELETE FROM " + ::cTable + " WHERE rowid = ?", { ::nRecord } )
      ::lThere := nDone == 0
   ELSEIF ! lDeleted .AND. ::lDeleted
      __DataUnsupported( ENGINE, "RECALL" )
      RETURN .F.
   ELSE
      nDone := 1
   ENDIF
   IF nDone != 1
      RETURN .F.
   ENDIF
   ::lDeleted := lDeleted
RETURN .T.

// The marked rows removed and the rest numbered from 1 again in their order (the record numbers PACK gives a DBF
// table), in one savepoint; a table without the mark has none to remove.
METHOD Pack() CLASS SqliteAreaTable
   LOCAL oDb := ::oDb, cTable := ::cTable
RETURN ::Write() .AND. ( ! ::lMarks .OR. oDb:Atomic( {|| Packed( oDb, cTable ) } ) )

METHOD Zap() CLASS SqliteAreaTable
   AFill( ::aChanged, .F. )
RETURN ::oDb:Each( "DELETE FROM " + ::cTable )

// PACK's work, in a savepoint: whether the marked rows were removed and the others numbered again, the rowids first
// made negative so that no new number meets an old one.
STATIC FUNCTION Packed( oDb, cTable )
RETURN oDb:Each( "DELETE FROM " + cTable + " WHERE " + MarkedSql() + "; " + ;
                 "UPDATE " + cTable + " SET rowid = -rowid; " + ;
                 "UPDATE " + cTable + " SET rowid = m.n FROM (SELECT rowid AS r, " + ;
                 "row_number() OVER (ORDER BY rowid DESC) AS n FROM " + cTable + ") AS m " + ;
                 "WHERE " + cTable + ".rowid = m.r" )

// The orders of bag cBag (the catalog's, in the order they were made): { aOrder, ... } (dborder.ch's ORDER_*), NIL
// when the bag has none.
METHOD OrderBag( cBag ) CLASS SqliteAreaTable
   LOCAL aFound := {}, aBag := {}, a, aOrder
   IF ! ::oDb:Exists( CATALOG )
      RETURN NIL
   ENDIF
   ::oDb:Each( "SELECT TAG, KEYEXPR, CONDEXPR, UNIQ, DESCEND, KEYCOL, KEYSQL, KEYLEN, KEYDEC, STALE FROM " + CATALOG + ;
               " WHERE TBL = ? COLLATE NOCASE AND BAG = ? COLLATE NOCASE ORDER BY ID", { ::cName, cBag }, ;
               {| n, x | AAdd( aFound, x ) } )
   FOR EACH a IN aFound
      aOrder := Array( ORDER_SIZE )
      aOrder[ ORDER_HANDLE ] := ::Ordered( cBag, a[ 1 ], a[ 2 ], a[ 3 ], a[ 4 ] == 1, a[ 5 ] == 1, a[ 8 ], ;
                                           a[ 6 ] == 1, a[ 7 ] )
      aOrder[ ORDER_TAG ] := a[ 1 ]
      aOrder[ ORDER_KEY ] := a[ 2 ]
      aOrder[ ORDER_FOR ] := a[ 3 ]
      aOrder[ ORDER_UNIQUE ] := a[ 4 ] == 1
      aOrder[ ORDER_DESCEND ] := a[ 5 ] == 1
      aOrder[ ORDER_KEYLEN ] := a[ 8 ]
      aOrder[ ORDER_KEYDEC ] := a[ 9 ]
      aOrder[ ORDER_STALE ] := a[ 10 ] == 1
      AAdd( aBag, aOrder )
   NEXT
RETURN IIF( Empty( aBag ), NIL, aBag )

// The handle of order cTag of bag cBag, known to this table from now on as described (one of the bag and tag again:
// the same handle).
METHOD Ordered( cBag, cTag, cKey, cFor, lUnique, lDescending, nLen, lColumn, cSql ) CLASS SqliteAreaTable
   LOCAL aOrder := Array( O_SIZE ), nAt
   aOrder[ O_BAG ] := cBag
   aOrder[ O_TAG ] := cTag
   aOrder[ O_KEY ] := cKey
   aOrder[ O_FOR ] := cFor
   aOrder[ O_UNIQUE ] := lUnique
   aOrder[ O_DESC ] := lDescending
   aOrder[ O_LEN ] := nLen
   Defined( aOrder, lColumn, cSql )
   aOrder[ O_VERSION ] := ::oDb:nOrders
   nAt := AScan( ::aOrders, {| a | Upper( a[ O_BAG ] ) == Upper( cBag ) .AND. Upper( a[ O_TAG ] ) == Upper( cTag ) } )
   IF nAt == 0
      AAdd( ::aOrders, aOrder )
      RETURN Len( ::aOrders )
   ENDIF
   ::aOrders[ nAt ] := aOrder
RETURN nAt

// Order nHandle with the SQL the catalog has for it now: made again by another work area of the database since (its
// version of the orders changed), its new key column or index. NIL after an error (raised) when the catalog no longer
// has it as this area opened it (removed, or another definition of the name). Another connection's change is seen
// as SQLite's error of a key column or index no longer there (their names are never another order's).
METHOD Order( nHandle ) CLASS SqliteAreaTable
   LOCAL aOrder := ::aOrders[ nHandle ], nVersion := ::oDb:nOrders, a
   IF aOrder[ O_VERSION ] == nVersion
      RETURN aOrder
   ENDIF
   ::oDb:Each( "SELECT KEYEXPR, CONDEXPR, UNIQ, DESCEND, KEYLEN, KEYCOL, KEYSQL FROM " + CATALOG + ;
               " WHERE TBL = ? COLLATE NOCASE AND BAG = ? COLLATE NOCASE AND TAG = ? COLLATE NOCASE", ;
               { ::cName, aOrder[ O_BAG ], aOrder[ O_TAG ] }, {| n, x | a := x } )
   IF a == NIL .OR. !( a[ 1 ] == aOrder[ O_KEY ] ) .OR. !( a[ 2 ] == aOrder[ O_FOR ] ) .OR. ;
      ( a[ 3 ] == 1 ) != aOrder[ O_UNIQUE ] .OR. ( a[ 4 ] == 1 ) != aOrder[ O_DESC ] .OR. a[ 5 ] != aOrder[ O_LEN ]
      Raised( ENGINE, EG_CORRUPTION, SQLITE_OK, "Order changed by another user", aOrder[ O_BAG ] + ":" + ;
              aOrder[ O_TAG ] )
      RETURN NIL
   ENDIF
   Defined( aOrder, a[ 6 ] == 1, a[ 7 ] )
   aOrder[ O_VERSION ] := nVersion
RETURN aOrder

// aOrder's SQL: its key's (lColumn: a key column's), and its rows' (a column order's those with a key; a unique one's
// entries the first row of each key of those: Composed()), its moves' made again.
STATIC FUNCTION Defined( aOrder, lColumn, cSql )
   aOrder[ O_COLUMN ] := lColumn
   aOrder[ O_SQL ] := cSql
   aOrder[ O_WHERE ] := IIF( lColumn, cSql + " IS NOT NULL", "1" )
   aOrder[ O_SQLS ] := Array( M_SHAPES )
RETURN NIL

// Order cTag of bag cBag made (lFresh: the bag's others removed first; one of the name replaced): an index of the
// engine's on the key when the dialect computes it exactly as xBase does (Translated()) for every record (a whole
// build, no FOR condition), else a key column of its own, its keys those given (cKeys: nKeyLen bytes each in
// hexadecimal, of the records aRecnos), indexed; its definition in the catalog. Its handle, NIL after an error.
METHOD OrderCreate( cBag, cTag, cKey, cFor, lUnique, lDescending, lFresh, cKeys, aRecnos, nKeyLen, nKeyDec, ;
                    lWhole ) CLASS SqliteAreaTable
   LOCAL oDb := ::oDb, cName := ::cName, cExpr, cSql
   IF oDb:lReadonly
      __DataReadonly( cName )
      RETURN NIL
   ENDIF
   cExpr := IIF( lWhole .AND. Empty( cFor ), Translated( oDb, cKey, ::aFields, nKeyLen ), NIL )
   cSql := oDb:Atomic( {|| OrderMade( oDb, cName, cBag, cTag, cKey, cFor, lUnique, lDescending, lFresh, cKeys, ;
                                      aRecnos, nKeyLen, nKeyDec, cExpr ) } )
   IF ValType( cSql ) != "C"
      RETURN NIL
   ENDIF
RETURN ::Ordered( cBag, cTag, cKey, cFor, lUnique, lDescending, nKeyLen, cExpr == NIL, cSql )

METHOD OrderRemove( nHandle ) CLASS SqliteAreaTable
   LOCAL aOrder := ::Order( nHandle ), oDb := ::oDb, cName := ::cName
   IF aOrder == NIL
      RETURN .F.
   ENDIF
   IF oDb:lReadonly
      __DataReadonly( cName )
      RETURN .F.
   ENDIF
RETURN oDb:Atomic( {|| DroppedOrders( oDb, cName, aOrder[ O_BAG ], aOrder[ O_TAG ] ) } )

METHOD OrderMove( nHandle, nHow, cKey, nRecno ) CLASS SqliteAreaTable
   LOCAL aOrder := ::Order( nHandle )
   DO CASE
   CASE aOrder == NIL
      RETURN NIL
   CASE nHow == ORDER_MOVE_NEXT
      RETURN ::Moved( aOrder, { EntryCond( aOrder, ">", cKey, nRecno ) }, .F., 0, nHow )
   CASE nHow == ORDER_MOVE_PREV
      RETURN ::Moved( aOrder, { EntryCond( aOrder, "<", cKey, nRecno ) }, .T., 0, nHow )
   ENDCASE
RETURN ::Moved( aOrder, {}, nHow == ORDER_MOVE_LAST, 0, nHow )

METHOD OrderSeek( nHandle, cKey, nLen, lLast ) CLASS SqliteAreaTable
   LOCAL aOrder := ::Order( nHandle )
   IF aOrder == NIL
      RETURN NIL
   ENDIF
RETURN ::Moved( aOrder, { PrefixCond( aOrder, IIF( lLast, "<=", ">=" ), cKey, nLen ) }, lLast, 0, NIL )

METHOD OrderFind( nHandle, cKey, nRecno ) CLASS SqliteAreaTable
   LOCAL aOrder := ::Order( nHandle )
   IF aOrder == NIL
      RETURN NIL
   ENDIF
RETURN ::Moved( aOrder, { EntryCond( aOrder, ">=", cKey, nRecno ) }, .F., 0, M_FIND )

METHOD OrderCount( nHandle, aLo, aHi ) CLASS SqliteAreaTable
   LOCAL aOrder := ::Order( nHandle )
   IF aOrder == NIL
      RETURN 0
   ENDIF
RETURN ::Counted( aOrder, { BoundCond( aOrder, aLo, .F. ), BoundCond( aOrder, aHi, .T. ) } )

METHOD OrderCountBefore( nHandle, aLo, cKey, nRecno ) CLASS SqliteAreaTable
   LOCAL aOrder := ::Order( nHandle )
   IF aOrder == NIL
      RETURN 0
   ENDIF
RETURN ::Counted( aOrder, { BoundCond( aOrder, aLo, .F. ), ;
                            IIF( cKey == NIL, NIL, EntryCond( aOrder, "<", cKey, nRecno ) ) } )

METHOD OrderSelect( nHandle, aLo, nK ) CLASS SqliteAreaTable
   LOCAL aOrder := ::Order( nHandle )
   IF aOrder == NIL
      RETURN NIL
   ENDIF
RETURN ::Moved( aOrder, { BoundCond( aOrder, aLo, .F. ) }, .F., nK, NIL )

// Record nRecord's entry changed: the record written (an order on the engine's expression follows it), and a column
// order's key cKey with it.
METHOD OrderKey( nHandle, nRecord, cKey ) CLASS SqliteAreaTable
   LOCAL aOrder := ::Order( nHandle )
   IF aOrder == NIL .OR. ! ::Write()
      RETURN .F.
   ENDIF
   IF ! aOrder[ O_COLUMN ]
      RETURN .T.
   ENDIF
RETURN ::oDb:Each( "UPDATE " + ::cTable + " SET " + aOrder[ O_SQL ] + " = ? WHERE rowid = ?", { cKey, nRecord } )

// The entry of aOrder's (and conditions aConds') that comes first in its own order (lBack: last), past nSkip of
// them: { nRecno, cKey }, NIL for none. A move of shape nShape (ORDER_MOVE_*, M_FIND) has the same SQL each time,
// kept in the order.
METHOD Moved( aOrder, aConds, lBack, nSkip, nShape ) CLASS SqliteAreaTable
   LOCAL cDir, aQuery, cSql := IIF( nShape == NIL, NIL, aOrder[ O_SQLS ][ nShape ] ), aEntry
   aQuery := Composed( aOrder, aConds, cSql == NIL )
   IF cSql == NIL
      cDir := IIF( aOrder[ O_DESC ] != lBack, " DESC", " ASC" )
      cSql := "SELECT " + aQuery[ 1 ] + ", " + aOrder[ O_SQL ] + " FROM " + ::cTable + aQuery[ 2 ] + ;
              " ORDER BY " + aOrder[ O_SQL ] + cDir + IIF( aOrder[ O_UNIQUE ], "", ", rowid" + cDir ) + ;
              " LIMIT 1" + IIF( nSkip > 0, " OFFSET " + LTrim( Str( nSkip ) ), "" )
      IF nShape != NIL
         aOrder[ O_SQLS ][ nShape ] := cSql
      ENDIF
   ENDIF
   ::oDb:Each( cSql, aQuery[ 3 ], {| a, x | aEntry := x } )
RETURN aEntry

// How many entries of aOrder's (and conditions aConds') there are.
METHOD Counted( aOrder, aConds ) CLASS SqliteAreaTable
   LOCAL aQuery := Composed( aOrder, aConds, .T. ), nCount := 0
   ::oDb:Each( IIF( aOrder[ O_UNIQUE ], "SELECT count(*) FROM (SELECT 1 FROM " + ::cTable + aQuery[ 2 ] + ")", ;
                    "SELECT count(*) FROM " + ::cTable + aQuery[ 2 ] ), aQuery[ 3 ], {| a, x | nCount := x[ 1 ] } )
RETURN nCount

// The SQL of aOrder's entries meeting conditions aConds (EntryCond(), PrefixCond(); NIL: none): { cRecno, cFrom,
// aParams }, the record number of an entry and the text after FROM's table (lText .F.: the parameters alone, the
// texts NIL). A unique order's entry is the first row of each key: its rows grouped by key, an entry's condition on
// the group (HAVING) and a condition of the key alone on the rows, which the index serves.
STATIC FUNCTION Composed( aOrder, aConds, lText )
   LOCAL cRecno := IIF( aOrder[ O_UNIQUE ], "min(rowid)", "rowid" ), cWhere := aOrder[ O_WHERE ], cHaving := ""
   LOCAL aWhere := {}, aHaving := {}, aCond, cKey := aOrder[ O_SQL ]
   FOR EACH aCond IN aConds
      DO CASE
      CASE aCond == NIL
      CASE aCond[ 1 ] .AND. aOrder[ O_UNIQUE ] // an entry: ( key, record number ) cOp ( ?, ? ), on the groups
         IF lText
            cWhere += " AND " + cKey + " " + Left( aCond[ 2 ], 1 ) + "= ?"
            cHaving += IIF( Empty( cHaving ), " HAVING ", " AND " ) + "(" + cKey + ", " + cRecno + ") " + ;
                       aCond[ 2 ] + " (?, ?)"
         ENDIF
         AAdd( aWhere, aCond[ 3 ] )
         AAdd( aHaving, aCond[ 3 ] )
         AAdd( aHaving, aCond[ 4 ] )
      CASE aCond[ 1 ] // as a range of the key, which the engine's index on an expression serves (a row value it scans)
         IF lText
            cWhere += " AND " + cKey + " " + Left( aCond[ 2 ], 1 ) + "= ? AND (" + cKey + " " + ;
                      Left( aCond[ 2 ], 1 ) + " ? OR rowid " + aCond[ 2 ] + " ?)"
         ENDIF
         AAdd( aWhere, aCond[ 3 ] )
         AAdd( aWhere, aCond[ 3 ] )
         AAdd( aWhere, aCond[ 4 ] )
      OTHERWISE // the key alone
         IF lText
            cWhere += " AND " + aCond[ 2 ]
         ENDIF
         AEval( aCond[ 3 ], {| x | AAdd( aWhere, x ) } )
      ENDCASE
   NEXT
   AEval( aHaving, {| x | AAdd( aWhere, x ) } )
   IF ! lText
      RETURN { NIL, NIL, aWhere }
   ENDIF
RETURN { cRecno, " WHERE " + cWhere + IIF( aOrder[ O_UNIQUE ], " GROUP BY " + cKey + cHaving, "" ), aWhere }

// The SQL operator of cOp (>, >=, <, <=) in aOrder's own order: turned for a descending one.
STATIC FUNCTION OwnOp( aOrder, cOp )
   IF ! aOrder[ O_DESC ]
      RETURN cOp
   ENDIF
RETURN IIF( Left( cOp, 1 ) == ">", "<", ">" ) + SubStr( cOp, 2 )

// The entries cOp the entry (cKey, nRecno) in aOrder's own order: { .T., cSqlOp, cKey, nRecno }.
STATIC FUNCTION EntryCond( aOrder, cOp, cKey, nRecno )
RETURN { .T., OwnOp( aOrder, cOp ), cKey, nRecno }

// The entries whose key's first nLen bytes (cKey: theirs, in hexadecimal) come cOp in aOrder's own order: { .F.,
// cSql, aParams }. A key's first bytes come at or after those, or before them, when the whole key does; they come
// after them when the key comes at or after their successor (Successor()), and at or before them when the key comes
// before it: each a comparison of the whole key, which the index serves.
STATIC FUNCTION PrefixCond( aOrder, cOp, cKey, nLen )
   LOCAL cSqlOp := OwnOp( aOrder, cOp ), cNext
   IF nLen >= aOrder[ O_LEN ] .OR. cSqlOp == ">=" .OR. cSqlOp == "<"
      RETURN { .F., aOrder[ O_SQL ] + " " + cSqlOp + " ?", { cKey } }
   ENDIF
   cNext := Successor( cKey )
   DO CASE
   CASE cNext == NIL // none of the key's bytes count: every key comes at or before them, none after
      RETURN { .F., IIF( cSqlOp == "<=", "1", "0" ), {} }
   CASE cSqlOp == "<="
      RETURN { .F., aOrder[ O_SQL ] + " < ?", { cNext } }
   ENDCASE
RETURN { .F., aOrder[ O_SQL ] + " >= ?", { cNext } }

// The first text after every text that starts with c (hexadecimal digits): c with its last character the next one
// (none is the last of all); NIL for "".
STATIC FUNCTION Successor( c )
   IF Len( c ) == 0
      RETURN NIL
   ENDIF
RETURN Left( c, Len( c ) - 1 ) + Chr( Asc( Right( c, 1 ) ) + 1 )

// The entries from bound aBound on (lHi: before it), NIL for no bound (dborder.ch's ORDER_BOUND_*).
STATIC FUNCTION BoundCond( aOrder, aBound, lHi )
   IF ValType( aBound ) != "A"
      RETURN NIL
   ENDIF
   IF aBound[ ORDER_BOUND_WHOLE ] // the entry ( key, record number ) itself
      RETURN EntryCond( aOrder, IIF( lHi, "<", ">=" ), aBound[ ORDER_BOUND_KEY ], aBound[ ORDER_BOUND_RECNO ] )
   ENDIF
RETURN PrefixCond( aOrder, IIF( lHi, IIF( aBound[ ORDER_BOUND_PAST ], "<=", "<" ), ;
                                IIF( aBound[ ORDER_BOUND_PAST ], ">", ">=" ) ), aBound[ ORDER_BOUND_KEY ], ;
                   aBound[ ORDER_BOUND_LEN ] )

// The work of OrderCreate(), in a savepoint: the SQL of the order's key (cExpr's, else its key column's), .F. after
// an error. The index and the key column are named by the definition's number in the catalog, which no other order
// gets after it (AUTOINCREMENT): a stale definition built again keeps its number, so its place among the bag's.
STATIC FUNCTION OrderMade( oDb, cName, cBag, cTag, cKey, cFor, lUnique, lDescending, lFresh, cKeys, aRecnos, nKeyLen, ;
                           nKeyDec, cExpr )
   LOCAL cTable := Quoted( cName ), cIndex, cSql := cExpr, k, nWidth := 2 * nKeyLen, nId, nKept
   IF ! oDb:Each( "CREATE TABLE IF NOT EXISTS " + CATALOG + " (ID INTEGER PRIMARY KEY AUTOINCREMENT, TBL TEXT, " + ;
                  "BAG TEXT, TAG TEXT, KEYEXPR TEXT, CONDEXPR TEXT, UNIQ INTEGER, DESCEND INTEGER, KEYCOL INTEGER, " + ;
                  "KEYSQL TEXT, KEYLEN INTEGER, KEYDEC INTEGER, STALE INTEGER)" ) .OR. ;
      ( ! lFresh .AND. ! oDb:Each( "SELECT ID FROM " + CATALOG + " WHERE TBL = ? COLLATE NOCASE AND BAG = ? " + ;
                                   "COLLATE NOCASE AND TAG = ? COLLATE NOCASE AND STALE = 1", { cName, cBag, cTag }, ;
                                   {| n, x | nKept := x[ 1 ] } ) ) .OR. ;
      ! DroppedOrders( oDb, cName, cBag, IIF( lFresh, NIL, cTag ) ) .OR. ;
      ! oDb:Each( "INSERT INTO " + CATALOG + " (ID, TBL, BAG, TAG, KEYEXPR, CONDEXPR, UNIQ, DESCEND, KEYCOL, " + ;
                  "KEYLEN, KEYDEC, STALE) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0)", ;
                  { nKept, cName, cBag, cTag, cKey, cFor, lUnique, lDescending, cExpr == NIL, nKeyLen, nKeyDec } )
      RETURN .F.
   ENDIF
   nId := oDb:LastRowid()
   cIndex := OwnName( "I", nId )
   IF cExpr != NIL
      IF ! oDb:Each( "CREATE INDEX " + cIndex + " ON " + cTable + " (" + cSql + ")" )
         RETURN .F.
      ENDIF
   ELSE
      cSql := OwnName( "K", nId )
      IF ! oDb:Each( "ALTER TABLE " + cTable + " ADD COLUMN " + cSql + " TEXT" )
         RETURN .F.
      ENDIF
      FOR k := 1 TO Len( aRecnos )
         IF ! oDb:Each( "UPDATE " + cTable + " SET " + cSql + " = ? WHERE rowid = ?", ;
                        { SubStr( cKeys, ( k - 1 ) * nWidth + 1, nWidth ), aRecnos[ k ] } )
            RETURN .F.
         ENDIF
      NEXT
      IF ! oDb:Each( "CREATE INDEX " + cIndex + " ON " + cTable + " (" + cSql + ") WHERE " + cSql + " IS NOT NULL" )
         RETURN .F.
      ENDIF
   ENDIF
   IF ! oDb:Each( "UPDATE " + CATALOG + " SET KEYSQL = ? WHERE ID = ?", { cSql, nId } )
      RETURN .F.
   ENDIF
   oDb:OrdersChanged()
RETURN cSql

// The name of the index (cKind "I") or key column ("K") of the catalog's order nId: unique in the database, an
// identifier SQL needs no quotes for (a quoted name of no column would be read as a string).
STATIC FUNCTION OwnName( cKind, nId )
RETURN OWN_PREFIX + cKind + "_" + LTrim( Str( nId ) )

// The orders of table cName's bag cBag (cTag: that one alone) removed: their indexes, their key columns, their
// definitions. Whether they were.
STATIC FUNCTION DroppedOrders( oDb, cName, cBag, cTag )
   LOCAL aFound := {}, a, aParams := { cName, cBag }
   LOCAL cWhere := " WHERE TBL = ? COLLATE NOCASE AND BAG = ? COLLATE NOCASE"
   IF ! oDb:Exists( CATALOG )
      RETURN .T.
   ENDIF
   IF cTag != NIL
      cWhere += " AND TAG = ? COLLATE NOCASE"
      AAdd( aParams, cTag )
   ENDIF
   IF ! oDb:Each( "SELECT ID, KEYCOL, KEYSQL FROM " + CATALOG + cWhere, aParams, {| n, x | AAdd( aFound, x ) } )
      RETURN .F.
   ENDIF
   oDb:OrdersChanged()
   FOR EACH a IN aFound
      IF ! oDb:Each( "DROP INDEX IF EXISTS " + OwnName( "I", a[ 1 ] ) ) .OR. ;
         ( a[ 2 ] == 1 .AND. ValType( a[ 3 ] ) == "C" .AND. ;
           ! oDb:Each( "ALTER TABLE " + Quoted( cName ) + " DROP COLUMN " + a[ 3 ] ) )
         RETURN .F.
      ENDIF
   NEXT
RETURN oDb:Each( "DELETE FROM " + CATALOG + cWhere, aParams )

// The SQL of key cKey's bytes in hexadecimal when the dialect computes them exactly as xBase does for every row
// (KeyPart(): character fields, nKeyLen bytes in all, in a database of UTF-8 text, which its blobs' bytes are); NIL
// otherwise.
STATIC FUNCTION Translated( oDb, cKey, aFields, nKeyLen )
   LOCAL bKey, oTree, aPart, cEncoding := ""
   oDb:Each( "PRAGMA encoding", {}, {| a, x | cEncoding := x[ 1 ] } )
   IF !( cEncoding == "UTF-8" )
      RETURN NIL
   ENDIF
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      bKey := &( "{|| " + cKey + " }" )
   RECOVER
      RETURN NIL
   END SEQUENCE
   oTree := bKey:Expression()
   aPart := IIF( oTree == NIL, NIL, KeyPart( oTree:Body, aFields ) )
RETURN IIF( aPart == NIL .OR. aPart[ 2 ] != nKeyLen, NIL, "hex(" + aPart[ 1 ] + ")" )

// A part of a key as SQL that computes its bytes as xBase does (a blob): { cSql, nLength }, NIL for one it does not. A
// character field (a name of the table's, as a key reads it): its column's text as the work areas read it (CAST(col
// AS TEXT), up to a NUL byte), padded with blanks and cut to the field's length; character parts joined with +.
STATIC FUNCTION KeyPart( oNode, aFields )
   LOCAL aField, cText, cLen, aLeft, aRight
   DO CASE
   CASE oNode:Kind() == "VARIABLE" .AND. oNode:Scope == "NAME"
      aField := FieldNamed( oNode:Name, aFields )
      IF aField == NIL .OR. !( aField[ DBS_TYPE ] == "C" )
         RETURN NIL
      ENDIF
      cText := "CAST(" + TextRead( aField ) + " AS BLOB)"
      cLen := LTrim( Str( aField[ DBS_LEN ] ) )
      RETURN { "substr(CAST(coalesce(CASE WHEN instr(" + cText + ", X'00') > 0 THEN substr(" + cText + ", 1, " + ;
               "instr(" + cText + ", X'00') - 1) ELSE " + cText + " END, X'') || X'" + ;
               Replicate( "20", aField[ DBS_LEN ] ) + "' AS BLOB), 1, " + cLen + ")", aField[ DBS_LEN ] }
   CASE oNode:Kind() == "BINARY" .AND. oNode:Operator == "+"
      aLeft := KeyPart( oNode:Left, aFields )
      aRight := KeyPart( oNode:Right, aFields )
      IF aLeft != NIL .AND. aRight != NIL
         RETURN { "CAST(" + aLeft[ 1 ] + " || " + aRight[ 1 ] + " AS BLOB)", aLeft[ 2 ] + aRight[ 2 ] }
      ENDIF
   ENDCASE
RETURN NIL

// The columns of aFields as the work areas read them (TextRead()).
STATIC FUNCTION ColumnsRead( aFields )
   LOCAL aColumns := {}, a
   FOR EACH a IN aFields
      AAdd( aColumns, IIF( a[ DBS_TYPE ] == "C", TextRead( a ), Quoted( a[ DBS_NAME ] ) ) )
   NEXT
RETURN aColumns

// A character field's column as the work areas read it: its text (a number's or a blob's as SQLite writes it).
STATIC FUNCTION TextRead( aField )
RETURN "CAST(" + Quoted( aField[ DBS_NAME ] ) + " AS TEXT)"

// The field of aFields named cName (any letter case), NIL for none.
STATIC FUNCTION FieldNamed( cName, aFields )
   LOCAL nAt := AScan( aFields, {| f | Upper( f[ DBS_NAME ] ) == Upper( cName ) } )
RETURN IIF( nAt == 0, NIL, aFields[ nAt ] )

// Whether a row's deleted mark marks it: a number not 0 (NULL, and a value of another kind, do not).
STATIC FUNCTION Marked( xMark )
RETURN ValType( xMark ) == "N" .AND. xMark != 0

// The SQL that is true for a marked row, as Marked() decides.
STATIC FUNCTION MarkedSql()
RETURN "(typeof(" + MARK_COLUMN + ") IN ('integer', 'real') AND " + MARK_COLUMN + " <> 0)"

// The blank values of fields aFields.
STATIC FUNCTION Blanks( aFields )
   LOCAL aValues := {}, a
   FOR EACH a IN aFields
      AAdd( aValues, __dbFieldHeld( NIL, a[ DBS_TYPE ], a[ DBS_LEN ], a[ DBS_DEC ] ) )
   NEXT
RETURN aValues

// A field's value as SQL keeps it: a character field's trailing blanks left out.
STATIC FUNCTION Stored( xValue, aField )
RETURN IIF( aField[ DBS_TYPE ] == "C" .AND. ValType( xValue ) $ "CM", RTrim( xValue ), xValue )

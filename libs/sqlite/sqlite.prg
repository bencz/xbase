// The SQLite engine of the data layer (docs/libraries.md#sqlite, docs/data.md#sql-engines): a SqliteDatabase is one
// database file, opened through the system's SQLite library (sqlite3.ch); its tables are SqliteTables. Statements are
// prepared, their parameters bound (never written into the SQL), and run with BLOCKING calls (other threads and the
// collector go on while SQLite works; a worker that waits hands its place to another). One connection serves every
// flow that uses the object: its Mutex keeps each statement, and what it changed, whole. An error SQLite reports is
// SQLITE/<its result code>, the description its message.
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
   // bWork's value, run with the connection the object's alone (its Mutex held): what a statement leaves on the
   // connection (LastRowid()) read before another flow's statement runs.
   METHOD Locked( bWork )
   // The rowid of the row the last INSERT made (in Locked()'s work).
   METHOD LastRowid() INLINE sqlite3_last_insert_rowid( ::Handle() )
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

METHOD Locked( bWork ) CLASS SqliteDatabase
   LOCAL xResult
   SYNCHRONIZED ::oLock
      xResult := Eval( bWork )
   END
RETURN xResult

// The names of its tables (but SQLite's own), sorted.
METHOD Tables() CLASS SqliteDatabase
   LOCAL aNames := {}
   ::Each( "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite\_%' ESCAPE '\' " + ;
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
   IF ! __dbStructFits( aStruct ) // its names and sizes then as the table keeps them
      RETURN Raised( "DBCMD", EG_ARG, 1014, "Argument error", "CREATE " + cName )
   ENDIF
   IF ! ::Each( "DROP TABLE IF EXISTS " + Quoted( cName ) + "; " + CreateSql( cName, aStruct ) )
      RETURN NIL
   ENDIF
RETURN ::Table( cName )

METHOD Drop( cName ) CLASS SqliteDatabase
   IF ::lReadonly
      RETURN __DataReadonly( cName )
   ENDIF
RETURN ::Each( "DROP TABLE " + Quoted( cName ) )

// Transactions and SQL, the deleted mark of the tables it makes; no record locks, no orders.
METHOD Supports( cFeature ) CLASS SqliteDatabase
   LOCAL cName := IIF( ValType( cFeature ) $ "CM", Upper( AllTrim( cFeature ) ), "" )
RETURN cName == "TRANSACTIONS" .OR. cName == "SQL" .OR. cName == "DELETED"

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
           IIF( Upper( x[ 1 ] ) == RECNO_COLUMN, NIL, AAdd( aFields, FieldOf( x[ 1 ], x[ 2 ] ) ) ) ) } )
RETURN { aFields, lMarks, lRowid }

// A row of the values hValues gives its fields (by name, any letter case), checked first (a name of no field is
// BASE/1003, a value its field does not take SQLITE/1020: nothing written); its rowid, 0 after an error.
METHOD Insert( hValues ) CLASS SqliteTable
   LOCAL aColumns := ::Columns(), aNames := {}, aParams := {}, oDb := ::oDatabase, cSql
   IF aColumns == NIL
      RETURN 0
   ENDIF
   IF oDb:lReadonly
      __DataReadonly( ::cName )
      RETURN 0
   ENDIF
   IF ! Fitted( hValues, aColumns[ 1 ], aNames, aParams )
      RETURN 0
   ENDIF
   cSql := "INSERT INTO " + Quoted( ::cName ) + IIF( Empty( aNames ), " DEFAULT VALUES", ;
           " (" + Listed( aNames, "" ) + ") VALUES (" + Listed( aNames, "?" ) + ")" )
RETURN oDb:Locked( {|| IIF( oDb:Each( cSql, aParams ), oDb:LastRowid(), 0 ) } )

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
   LOCAL aColumns := ::Columns(), oDb := ::oDatabase, oSelf := Self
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
RETURN oDb:Locked( {|| Changed( oDb, oSelf, aColumns, aTests, xChanges, lDelete ) } )

// The work of Change(), the connection held.
STATIC FUNCTION Changed( oDb, oTable, aColumns, aTests, xChanges, lDelete )
   LOCAL aPairs := {}, a, hValues, aNames, aParams, lDone := .F., cTable := Quoted( oTable:cName )
   oDb:Execute( "SAVEPOINT xb_change" )
   BEGIN SEQUENCE
      aPairs := oTable:Pairs( aTests, aColumns )
      FOR EACH a IN aPairs
         IF lDelete
            oDb:Execute( IIF( aColumns[ 2 ], "UPDATE " + cTable + " SET " + MARK_COLUMN + " = 1", ;
                              "DELETE FROM " + cTable ) + " WHERE rowid = ?", { a[ 1 ] } )
            LOOP
         ENDIF
         hValues := IIF( ValType( xChanges ) == "B", Eval( xChanges, a[ 2 ] ), xChanges )
         aNames := {}
         aParams := {}
         IF Fitted( hValues, aColumns[ 1 ], aNames, aParams ) .AND. ! Empty( aNames )
            AAdd( aParams, a[ 1 ] )
            oDb:Execute( "UPDATE " + cTable + " SET " + Listed( aNames, "= ?" ) + " WHERE rowid = ?", aParams )
         ENDIF
      NEXT
      lDone := .T.
   ALWAYS
      IF ! lDone
         oDb:Execute( "ROLLBACK TO xb_change" )
      ENDIF
      oDb:Execute( "RELEASE xb_change" )
   END SEQUENCE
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
   HIDDEN:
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
   ::cRead := "SELECT rowid, " + Listed( Names( ::aFields ), "" ) + IIF( ::lMarks, ", " + MARK_COLUMN, "" ) + ;
              " FROM " + ::cTable + " WHERE rowid = ?"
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
   nRowid := SqliteTable():New( ::oDb, ::cName ):Insert( { => } )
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
RETURN ::Write() .AND. ( ! ::lMarks .OR. oDb:Locked( {|| Packed( oDb, cTable ) } ) )

METHOD Zap() CLASS SqliteAreaTable
   AFill( ::aChanged, .F. )
RETURN ::oDb:Each( "DELETE FROM " + ::cTable )

// PACK's work, the connection held: whether the marked rows were removed and the others numbered again, the rowids
// first made negative so that no new number meets an old one.
STATIC FUNCTION Packed( oDb, cTable )
   LOCAL lDone := .F.
   oDb:Execute( "SAVEPOINT xb_pack" )
   BEGIN SEQUENCE
      lDone := oDb:Each( "DELETE FROM " + cTable + " WHERE " + MarkedSql() + "; " + ;
                         "UPDATE " + cTable + " SET rowid = -rowid; " + ;
                         "UPDATE " + cTable + " SET rowid = m.n FROM (SELECT rowid AS r, " + ;
                         "row_number() OVER (ORDER BY rowid DESC) AS n FROM " + cTable + ") AS m " + ;
                         "WHERE " + cTable + ".rowid = m.r" )
   ALWAYS
      IF ! lDone
         oDb:Execute( "ROLLBACK TO xb_pack" )
      ENDIF
      oDb:Execute( "RELEASE xb_pack" )
   END SEQUENCE
RETURN lDone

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

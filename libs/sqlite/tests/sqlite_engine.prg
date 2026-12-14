// The SQLite engine (libs/sqlite, docs/libraries.md#sqlite): a database file opened by name, SQL with bound
// parameters (Execute, Query), tables made from a structure (Create: the record number and deleted mark beside the
// fields), Tables(), Exists(), Drop(), a table's Structure(), Insert(); queries of a table give the rows the memory
// provider gives for the same data (Where narrowed in SQL or not, OrderBy, Select, Join, Count, the query syntax);
// Update() and Delete() (rows marked, SET DELETED hiding them), transactions; the awaitable forms (QueryAsync,
// ExecuteAsync, ToArrayAsync, AWAIT FOR EACH) as tasks on the pool, returned before their work ends; a table another
// program made (its declared types as fields); the errors.
#include "error.ch"
#include "set.ch"

#define FILE "sqlite_engine_test.db"

PROCEDURE Main()
   LOCAL oDb
   FErase( FILE )
   oDb := Database():Open( "SQLITE", FILE )
   ? oDb:Engine(), oDb:Supports( "TRANSACTIONS" ), oDb:Supports( "RECORD LOCKS" )
   Tables( oDb )
   Queries( oDb )
   Changes( oDb )
   ? "async", Async( oDb ):Result
   NotInline( oDb )
   Foreign( oDb )
   Narrowing( oDb )
   Statements( oDb )
   Concurrent( oDb )
   WithArea( oDb )
   Errors( oDb )
   oDb:Close()
   FErase( FILE )
RETURN

STATIC PROCEDURE Tables( oDb )
   LOCAL oCli, a, n
   ? "-- tables"
   oCli := oDb:Create( "cli", { { "ID", "N", 5, 0 }, { "NOME", "C", 10, 0 }, { "CID", "C", 2, 0 }, ;
                                { "DESDE", "D", 8, 0 }, { "ATIVO", "L", 1, 0 }, { "OBS", "M", 10, 0 }, ;
                                { "SALDO", "N", 8, 2 } } )
   FOR EACH a IN oCli:Structure()
      ?? " " + a[ 1 ] + ":" + a[ 2 ] + LTrim( Str( a[ 3 ] ) ) + "," + LTrim( Str( a[ 4 ] ) )
   NEXT
   FOR n := 1 TO 6
      oCli:Insert( { "ID" => n, "NOME" => "Name" + LTrim( Str( n ) ), "CID" => SubStr( "SPRJSPMGSPRJ", 2 * n - 1, 2 ), ;
                     "DESDE" => SToD( "2024010" + LTrim( Str( n ) ) ), "ATIVO" => n % 2 == 0, ;
                     "OBS" => Replicate( "x", n * 100 ), "SALDO" => n * 10.25 } )
   NEXT
   oDb:Create( "ped", { { "CLI", "N", 5, 0 }, { "TOTAL", "N", 8, 2 } } )
   FOR n := 1 TO 4
      oDb:Table( "ped" ):Insert( { "cli" => IIF( n < 4, n, 3 ), "total" => n * 10.25 } )
   NEXT
   ? oDb:Tables()[ 1 ], oDb:Tables()[ 2 ], Len( oDb:Tables() ), oDb:Exists( "cli" ), oDb:Exists( "none" )
   a := oCli:ToArray()
   ? Len( a ), "[" + a[ 1 ]:NOME + "]", a[ 2 ]:DESDE, a[ 2 ]:ATIVO, Len( a[ 3 ]:OBS ), a[ 4 ]:SALDO
RETURN

// Each query against the same rows in memory: the same rows in the same order.
STATIC PROCEDURE Queries( oDb )
   LOCAL oCli := oDb:Table( "cli" ), oPed := oDb:Table( "ped" ), oMem, oMemPed, dDay := SToD( "20240103" )
   ? "-- queries"
   oMem := Queryable():From( oCli:ToArray() )
   oMemPed := Queryable():From( oPed:ToArray() )
   Same( "where ==", oCli:Where( {| c | c:CID == "SP" } ), oMem:Where( {| c | c:CID == "SP" } ) )
   Same( "where =", oCli:Where( {| c | c:CID = "S" } ), oMem:Where( {| c | c:CID = "S" } ) )
   Same( "numbers", oCli:Where( {| c | c:ID >= 2 .AND. c:ID < 5 } ), oMem:Where( {| c | c:ID >= 2 .AND. c:ID < 5 } ) )
   Same( "dates", oCli:Where( {| c | c:DESDE > dDay } ), oMem:Where( {| c | c:DESDE > dDay } ) )
   Same( "logical", oCli:Where( {| c | c:ATIVO == .T. } ), oMem:Where( {| c | c:ATIVO == .T. } ) )
   Same( "flipped", oCli:Where( {| c | 3 <= c:ID } ), oMem:Where( {| c | 3 <= c:ID } ) )
   Same( "in memory", oCli:Where( {| c | "2" $ c:NOME .OR. c:SALDO > 50 } ), ;
         oMem:Where( {| c | "2" $ c:NOME .OR. c:SALDO > 50 } ) )
   Same( "order", oCli:OrderBy( {| c | c:CID } ):ThenBy( {| c | c:ID }, .T. ), ;
         oMem:OrderBy( {| c | c:CID } ):ThenBy( {| c | c:ID }, .T. ) )
   Same( "select", oCli:Where( {| c | c:ID > 4 } ):Select( {| c | { "N" => c:NOME, "TWICE" => c:ID * 2 } } ), ;
         oMem:Where( {| c | c:ID > 4 } ):Select( {| c | { "N" => c:NOME, "TWICE" => c:ID * 2 } } ) )
   Same( "join", FROM c IN oCli JOIN p IN oPed ON c:ID EQUALS p:CLI WHERE p:TOTAL > 15 ;
                 SELECT { "WHO" => c:NOME, "T" => p:TOTAL }, ;
                 FROM c IN oMem JOIN p IN oMemPed ON c:ID EQUALS p:CLI WHERE p:TOTAL > 15 ;
                 SELECT { "WHO" => c:NOME, "T" => p:TOTAL } )
   ? "count", oCli:Where( {| c | c:CID == "RJ" } ):Count(), oMem:Where( {| c | c:CID == "RJ" } ):Count()
RETURN

STATIC PROCEDURE Same( cWhat, oQuery, oMemory )
   LOCAL aGot := oQuery:ToArray(), aWanted := oMemory:ToArray(), k, lSame := Len( aGot ) == Len( aWanted )
   FOR k := 1 TO IIF( lSame, Len( aGot ), 0 )
      lSame := lSame .AND. Shown( aGot[ k ] ) == Shown( aWanted[ k ] )
   NEXT
   ? cWhat, Len( aGot ), IIF( lSame, "same", "DIFFERENT" )
RETURN

STATIC FUNCTION Shown( oRow )
   LOCAL cText := "", x
   FOR EACH x IN oRow:Values()
      cText += "|" + ValType( x ) + ":" + IIF( ValType( x ) == "N", Str( x ), IIF( ValType( x ) == "D", DToS( x ), ;
                 IIF( ValType( x ) == "L", IIF( x, "T", "F" ), IIF( ValType( x ) $ "CM", x, "" ) ) ) )
   NEXT
RETURN cText

// Update() and Delete() over Where; deleted rows marked, hidden by SET DELETED; a transaction rolled back.
STATIC PROCEDURE Changes( oDb )
   LOCAL oCli := oDb:Table( "cli" )
   ? "-- changes"
   ? oCli:Where( {| c | c:CID == "SP" } ):Update( { "SALDO" => 1 } ), ;
     oCli:Where( {| c | c:SALDO == 1 } ):Count()
   ? oCli:Where( {| c | c:ID > 4 } ):Update( {| c | { "NOME" => Upper( c:NOME ) } } ), ;
     oCli:Where( {| c | c:ID == 6 } ):ToArray()[ 1 ]:NOME
   ? oCli:Where( {| c | c:ID == 1 } ):Delete(), oCli:Count()
   SET DELETED ON
   ? oCli:Count(), oDb:Query( "SELECT count(*) AS N FROM cli" ):ToArray()[ 1 ]:N
   SET DELETED OFF
   oDb:Transaction( {| d | d:Table( "ped" ):Where( {| p | p:CLI == 3 } ):Delete(), ;
                           d:Table( "ped" ):Insert( { "CLI" => 9 } ) } )
   ? "committed", oDb:Table( "ped" ):Count()
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      oDb:Transaction( {| d | d:Table( "ped" ):Insert( { "CLI" => 10 } ), 1 + "x" } )
   END SEQUENCE
   ? "rolled back", oDb:Table( "ped" ):Count()
   ? oDb:Execute( "UPDATE ped SET TOTAL = TOTAL + ? WHERE CLI = ?", { 1, 9 } ), ;
     oDb:Query( "SELECT TOTAL FROM ped WHERE CLI = ?", { 9 } ):ToArray()[ 1 ]:TOTAL
RETURN

ASYNC FUNCTION Async( oDb )
   LOCAL x, c := "", oCli := oDb:Table( "cli" )
   AWAIT FOR EACH x IN oCli:Where( {| r | r:CID == "RJ" } )
      c += LTrim( Str( x:ID ) )
   NEXT
   c += " " + LTrim( Str( Len( AWAIT oCli:ToArrayAsync() ) ) )
   c += " " + LTrim( Str( Len( ( AWAIT oDb:QueryAsync( "SELECT * FROM ped" ) ):ToArray() ) ) )
   c += " " + LTrim( Str( AWAIT oDb:ExecuteAsync( "UPDATE ped SET TOTAL = 0 WHERE CLI = ?", { 2 } ) ) )
RETURN c

// The awaitable forms run as tasks on the pool and return at once: a query whose block waits for a gate the caller
// opens only after the call returned ends (run inline, it would wait forever).
STATIC PROCEDURE NotInline( oDb )
   LOCAL oGate := TaskCompletionSource(), oTask, oCount
   oTask := oDb:Table( "cli" ):Where( {| c | oGate:Task:Wait(), c:ID > 2 } ):ToArrayAsync()
   oCount := oDb:QueryAsync( "SELECT count(*) AS N FROM cli" )
   ? "not inline", oTask:IsCompleted()
   oGate:SetResult( .T. )
   ? Len( oTask:Result ), oCount:Result:ToArray()[ 1 ]:N
RETURN

// A table SQL made: its declared types as fields, no record number of its own nor deleted mark.
STATIC PROCEDURE Foreign( oDb )
   LOCAL a, oOther
   ? "-- foreign"
   oDb:Execute( "CREATE TABLE other (code INTEGER, price REAL, name VARCHAR(5), born DATE, ok BOOLEAN, notes TEXT, " + ;
                "amount DECIMAL(9,3), raw)" )
   oDb:Execute( "INSERT INTO other VALUES (?, ?, ?, ?, ?, ?, ?, ?)", ;
                { 7, 2.5, "abc", SToD( "20240229" ), .T., "long text", 1.125, NIL } )
   oDb:Execute( "INSERT INTO other (code) VALUES (8)" )
   oOther := oDb:Table( "other" )
   FOR EACH a IN oOther:Structure()
      ?? " " + a[ 1 ] + ":" + a[ 2 ] + LTrim( Str( a[ 3 ] ) ) + "," + LTrim( Str( a[ 4 ] ) )
   NEXT
   a := oOther:ToArray()
   ? a[ 1 ]:CODE, a[ 1 ]:PRICE, "[" + a[ 1 ]:NAME + "]", a[ 1 ]:BORN, a[ 1 ]:OK, a[ 1 ]:NOTES, a[ 1 ]:AMOUNT
   ? a[ 2 ]:CODE, a[ 2 ]:PRICE, "[" + a[ 2 ]:NAME + "]", Empty( a[ 2 ]:BORN ), a[ 2 ]:OK
   ? oOther:Where( {| o | o:CODE == 8 } ):Delete(), oOther:Count()
   ? oDb:Drop( "other" ), oDb:Exists( "other" )
RETURN

// Values another program stored: each comparison narrowed in SQL keeps the rows the blocks keep in memory over the
// same rows, whatever SQL keeps (doubles past a field's decimals, text in a number's column, strings longer than the
// field, dates not as YYYY-MM-DD, logicals not 0 or 1, NULL).
STATIC PROCEDURE Narrowing( oDb )
   LOCAL oOdd, oMem, dDay := SToD( "20240103" )
   ? "-- narrowing"
   oDb:Execute( "CREATE TABLE odd (p REAL, n INTEGER, s VARCHAR(3), d DATE, b BOOLEAN)" )
   oDb:Execute( "INSERT INTO odd VALUES (0.1 + 0.2, '', 'abcdef', '2024-01-03 10:00', 2); " + ;
                "INSERT INTO odd VALUES (1.0 / 3, 'x12', 'abc', '2024-1-3', 0.5); " + ;
                "INSERT INTO odd VALUES (1e15, 7, 'ab ', '2024/01/03', 0); " + ;
                "INSERT INTO odd VALUES (NULL, NULL, NULL, NULL, NULL)" )
   oOdd := oDb:Table( "odd" )
   oMem := Queryable():From( oOdd:ToArray() )
   Same( "real ==", oOdd:Where( {| r | r:P == 0.3 } ), oMem:Where( {| r | r:P == 0.3 } ) )
   Same( "real <", oOdd:Where( {| r | r:P < 1 } ), oMem:Where( {| r | r:P < 1 } ) )
   Same( "big", oOdd:Where( {| r | r:P > 10 ^ 14 } ), oMem:Where( {| r | r:P > 10 ^ 14 } ) )
   Same( "text as 0", oOdd:Where( {| r | r:N == 0 } ), oMem:Where( {| r | r:N == 0 } ) )
   Same( "long", oOdd:Where( {| r | r:S == "abc" } ), oMem:Where( {| r | r:S == "abc" } ) )
   Same( "longer", oOdd:Where( {| r | r:S == "abcdef" } ), oMem:Where( {| r | r:S == "abcdef" } ) )
   Same( "blank", oOdd:Where( {| r | r:S == "   " } ), oMem:Where( {| r | r:S == "   " } ) )
   Same( "date", oOdd:Where( {| r | r:D == dDay } ), oMem:Where( {| r | r:D == dDay } ) )
   Same( "date >=", oOdd:Where( {| r | r:D >= dDay } ), oMem:Where( {| r | r:D >= dDay } ) )
   Same( "true", oOdd:Where( {| r | r:B == .T. } ), oMem:Where( {| r | r:B == .T. } ) )
   Same( "false", oOdd:Where( {| r | r:B == .F. } ), oMem:Where( {| r | r:B == .F. } ) )
   ? "kept", oOdd:ToArray()[ 3 ]:P == 10 ^ 15, "[" + oOdd:ToArray()[ 1 ]:S + "]"
   oDb:Drop( "odd" )
RETURN

// Every statement of a string runs, its ? numbered across them; Execute() counts the rows they changed (none for a
// table made); a view's rows are read, not changed; names in any letter case.
STATIC PROCEDURE Statements( oDb )
   LOCAL a
   ? "-- statements"
   ? oDb:Execute( "CREATE TABLE many (a); INSERT INTO many VALUES (?); INSERT INTO many VALUES (?);", { 1, 2 } ), ;
     oDb:Query( "SELECT a FROM many ORDER BY a" ):Count()
   a := oDb:Query( "SELECT 1 AS X; SELECT 'two' AS Y, 3 AS Z" ):ToArray()
   ? Len( a ), a[ 1 ]:X, a[ 2 ]:Y, a[ 2 ]:Z
   ? oDb:Execute( "CREATE VIEW many_view AS SELECT a FROM many" ), oDb:Table( "MANY_VIEW" ):Count(), ;
     oDb:Exists( "MANY" )
   ? Failure( {|| oDb:Table( "many_view" ):Where( {| r | r:A == 1 } ):Delete() } )
   oDb:Execute( "DROP VIEW many_view; DROP TABLE many" )
RETURN

// Flows sharing the database: each statement's count and each row's rowid are its own.
STATIC PROCEDURE Concurrent( oDb )
   LOCAL aTasks := {}, n, lRight := .T., aRowids := {}, oNums
   ? "-- concurrent"
   oNums := oDb:Create( "nums", { { "N", "N", 5, 0 } } )
   FOR n := 1 TO 60
      AAdd( aTasks, TaskRun( {| k | oNums:Insert( { "N" => k } ) }, n ) )
   NEXT
   FOR n := 1 TO 60
      AAdd( aRowids, aTasks[ n ]:Result )
   NEXT
   FOR n := 1 TO 60
      lRight := lRight .AND. oDb:Query( "SELECT N FROM nums WHERE rowid = ?", { aRowids[ n ] } ):ToArray()[ 1 ]:N == n
   NEXT
   ? "rowids", lRight
   aTasks := {}
   FOR n := 1 TO 60
      AAdd( aTasks, oDb:ExecuteAsync( "UPDATE nums SET N = N WHERE N <= ?", { n } ) )
   NEXT
   lRight := .T.
   FOR n := 1 TO 60
      lRight := lRight .AND. aTasks[ n ]:Result == n
   NEXT
   ? "counts", lRight
   oDb:Drop( "nums" )
RETURN

// A query that reaches a work area (a Join's inner source) runs in the caller's flow, its work area seen.
STATIC PROCEDURE WithArea( oDb )
   LOCAL oTask
   ? "-- with a work area"
   dbCreate( "sqlite_engine_area", { { "ID", "N", 5, 0 } } )
   USE sqlite_engine_area ALIAS kk NEW EXCLUSIVE
   APPEND BLANK
   REPLACE ID WITH 2
   oTask := oDb:Table( "cli" ):Join( dbArea( "kk" ), {| c | c:ID }, {| k | k:ID }, ;
                                     {| c, k | { "N" => c:NOME, "K" => k:ID } } ):ToArrayAsync()
   ? oTask:IsCompleted(), Len( oTask:Result )
   USE
   FErase( "sqlite_engine_area.dbf" )
RETURN

STATIC PROCEDURE Errors( oDb )
   LOCAL oRo, a
   ? "-- errors"
   ? Failure( {|| oDb:Execute( "SELEC 1" ) } )
   ? Failure( {|| oDb:Table( "cli" ):Insert( { "NONE" => 1 } ) } )
   ? Failure( {|| oDb:Table( "cli" ):Insert( { "ID" => "x" } ) } )
   ? Failure( {|| oDb:Create( "bad", { { "A", "X", 1, 0 } } ) } )
   ? Failure( {|| oDb:Query( "SELECT ?", { {} } ) } )
   ? Failure( {|| oDb:Query( "SELECT ?", { 1, 2 } ) } )
   ? Failure( {|| oDb:Execute( "SELECT ?", { "a" + Chr( 0 ) + "b" } ) } )
   ? Failure( {|| oDb:Table( "nowhere" ):Count() } )
   a := { { "id", "n", 3, 0 } }
   oDb:Create( "copy", a )
   ? "caller's array", a[ 1 ][ 1 ], a[ 1 ][ 2 ], oDb:Table( "copy" ):Structure()[ 1 ][ 1 ]
   oDb:Drop( "copy" )
   ? Failure( {|| Database():Open( "SQLITE", "no_such_dir/x.db", { "READONLY" => .T. } ) } )
   oRo := Database():Open( "SQLITE", FILE, { "READONLY" => .T. } )
   ? Failure( {|| oRo:Execute( "DELETE FROM cli" ) } ), Failure( {|| oRo:Create( "t", { { "A", "C", 1, 0 } } ) } ), ;
     Failure( {|| oRo:Table( "cli" ):Insert( { "ID" => 1 } ) } )
   oRo:Close()
   ? Failure( {|| oRo:Query( "SELECT 1" ) } )
RETURN

STATIC FUNCTION Failure( bWork )
   LOCAL oError, cOut := "none"
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      Eval( bWork )
   RECOVER USING oError
      cOut := oError:subSystem + "/" + LTrim( Str( oError:subCode ) ) + " " + oError:description
   END SEQUENCE
RETURN cOut

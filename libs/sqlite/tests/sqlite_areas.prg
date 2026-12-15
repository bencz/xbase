// SQLite tables as work areas (libs/sqlite, docs/libraries.md#sqlite): under SET DATABASE of a SqliteDatabase,
// dbCreate() makes a table and USE opens it through the driver SQLITE, its alias the table's name; APPEND BLANK,
// REPLACE, navigation (GO, SKIP, EOF, LIST), RecNo() the rowid; DELETE and RECALL set the deleted mark, SET DELETED
// hides it, PACK removes the marked rows and numbers the rest again, ZAP empties it; COPY TO and APPEND FROM between
// two of its tables; a table SQL made (no deleted mark: DELETE removes the row, the rowid left a blank deleted record,
// RECALL DATA/1001); USE ... DATABASE without SET DATABASE; locks that succeed; a value as a DBF field holds it; the
// alias as a query; a read-only database; a view and a table it has not.
#include "error.ch"
#include "set.ch"

#define FILE "sqlite_areas_test.db"

FIELD ID, NOME, SALDO
AREA cli

PROCEDURE Main()
   LOCAL oDb
   FErase( FILE )
   oDb := Database():Open( "SQLITE", FILE )
   SET DATABASE TO oDb
   Made()
   Marks()
   Copies()
   SET DATABASE TO
   Foreign( oDb )
   Edges( oDb )
   Others( oDb )
   dbCloseAll()
   FErase( FILE )
RETURN

STATIC PROCEDURE Made()
   LOCAL n
   ? "-- made"
   dbCreate( "cli", { { "ID", "N", 5, 0 }, { "NOME", "C", 8, 0 }, { "SALDO", "N", 8, 2 }, { "DESDE", "D", 8, 0 } } )
   USE cli NEW
   ? Alias(), RddName(), LastRec(), Eof(), FCount(), FieldName( 2 )
   FOR n := 1 TO 5
      APPEND BLANK
      REPLACE ID WITH n, NOME WITH "Name" + LTrim( Str( n ) ), SALDO WITH n * 1.5, ;
              FIELD->DESDE WITH SToD( "2024010" + LTrim( Str( n ) ) )
   NEXT
   ? RecNo(), LastRec(), ID, NOME, SALDO, FIELD->DESDE
   GO TOP
   ? RecNo(), ID, "[" + NOME + "]"
   SKIP 2
   ? RecNo(), ID
   GO BOTTOM
   SKIP
   ? Eof(), RecNo()
   GO 3
   REPLACE NOME WITH "A long name", SALDO WITH 1.239
   ? "[" + NOME + "]", SALDO, RLock(), FLock()
   GO TOP
   LIST ID, NOME, SALDO
   ? cli:Where( {| c | c:SALDO > 4 } ):Count(), dbArea():Where( {| c | c:ID == 2 } ):ToArray()[ 1 ]:NOME
RETURN

// The deleted mark: DELETE, SET DELETED, RECALL; PACK numbers the rest from 1; ZAP.
STATIC PROCEDURE Marks()
   ? "-- marks"
   SELECT cli
   GO 2
   DELETE
   GO 4
   DELETE
   ? Deleted(), RecNo()
   SET DELETED ON
   GO TOP
   ? "hidden", RecNo(), Count()
   SET DELETED OFF
   GO 4
   RECALL
   ? Deleted()
   PACK
   ? "packed", LastRec(), RecNo()
   GO TOP
   DO WHILE ! Eof()
      ?? " " + LTrim( Str( RecNo() ) ) + ":" + LTrim( Str( ID ) )
      SKIP
   ENDDO
RETURN

STATIC FUNCTION Count()
   LOCAL n := 0
   DO WHILE ! Eof()
      n++
      SKIP
   ENDDO
RETURN n

// COPY TO a new table of the database and APPEND FROM it; ZAP.
STATIC PROCEDURE Copies()
   ? "-- copies"
   SELECT cli
   COPY TO cli2 FOR SALDO > 2
   USE cli2 NEW
   ? Alias(), LastRec(), ID, NOME
   APPEND FROM cli FOR ID == 1
   ? LastRec(), ID
   ZAP
   ? "zapped", LastRec(), Eof()
   USE
   SELECT cli
RETURN

// A table SQL made: no deleted mark; DELETE removes the row, its rowid a blank deleted record; a row another program
// removed reads so too; RECALL of it is DATA/1001; USE ... DATABASE.
STATIC PROCEDURE Foreign( oDb )
   ? "-- foreign"
   oDb:Execute( "CREATE TABLE plain (code INTEGER, name VARCHAR(4), price REAL)" )
   oDb:Execute( "INSERT INTO plain VALUES (1, 'abcdef', 2.555); INSERT INTO plain VALUES (2, 'b', 1); " + ;
                "INSERT INTO plain VALUES (3, 'c', 99999999999999999999)" )
   USE plain DATABASE oDb ALIAS pl NEW
   ? Alias(), LastRec(), FieldName( 1 ), "[" + FieldGet( 2 ) + "]", FieldGet( 3 )
   GO 3
   ? FieldGet( 3 )
   GO 2
   DELETE
   ? Deleted(), "[" + FieldGet( 2 ) + "]", oDb:Query( "SELECT count(*) AS N FROM plain" ):ToArray()[ 1 ]:N
   ? Failure( {|| dbRecall() } )
   oDb:Execute( "DELETE FROM plain WHERE code = 1" )
   GO 1
   ? Deleted(), FieldGet( 1 )
   PACK
   ? LastRec()
   USE
RETURN

// Rowids no work area numbers; PACK under another area; a table made again; the database's statements: Close() inside
// one, the same SQL inside its own rows, a BREAK in the middle, more SQL than it keeps prepared; PACK of an empty table
// and twice; copies between SQLite and DBF both ways, SORT and TOTAL; rowids without rows under SET DELETED; APPEND
// into a table whose column takes no NULL; SET FILECASE keeping the table's name.
STATIC PROCEDURE Edges( oDb )
   LOCAL n, nRows := 0, aSeen := {}
   ? "-- edges"
   oDb:Execute( "CREATE TABLE far (a INTEGER); INSERT INTO far (rowid, a) VALUES (1, 1); " + ;
                "INSERT INTO far (rowid, a) VALUES (1000000000000, 2); CREATE TABLE zero (a INTEGER); " + ;
                "INSERT INTO zero (rowid, a) VALUES (0, 1)" )
   ? Failure( {|| __dbUseDatabase( oDb, "far", "far", .T. ) } )
   ? Failure( {|| __dbUseDatabase( oDb, "zero", "zr", .T. ) } )
   SET DATABASE TO oDb
   dbCreate( "two", { { "N", "N", 3, 0 } } )
   USE two NEW
   FOR n := 1 TO 3
      APPEND BLANK
      REPLACE FIELD->N WITH n
   NEXT
   GO 1
   DELETE
   USE two ALIAS other NEW
   GO 3
   SELECT two
   PACK
   SELECT other
   REPLACE FIELD->N WITH 9
   ? "under pack", Failure( {|| dbSkip() } )
   other->( dbCloseArea() )
   two->( dbCloseArea() )
   dbCreate( "two", { { "M", "C", 2, 0 } } )
   USE two NEW
   ? "made again", FieldName( 1 ), LastRec()
   PACK
   PACK
   ? "packed empty", LastRec()
   USE
   ? Failure( {|| oDb:Each( "SELECT 1", {}, {|| oDb:Close() } ) } )
   oDb:Each( "SELECT a FROM far", {}, {|| oDb:Each( "SELECT a FROM far", {}, {|| nRows++ } ) } )
   ? "nested", nRows
   BEGIN SEQUENCE
      oDb:Each( "SELECT a FROM far", {}, {|| Break( NIL ) } )
   END SEQUENCE
   oDb:Each( "SELECT a FROM far", {}, {| a, x | AAdd( aSeen, x[ 1 ] ) } )
   ? "after a break", Len( aSeen )
   FOR n := 1 TO 70
      oDb:Execute( "SELECT " + LTrim( Str( n ) ) )
   NEXT
   ? "kept", oDb:Query( "SELECT 1 AS X" ):ToArray()[ 1 ]:X
   SELECT cli
   COPY TO sqlite_areas_copy VIA "DBFNTX"
   USE sqlite_areas_copy VIA "DBFNTX" NEW
   ? "to dbf", RddName(), LastRec(), FieldGet( 2 )
   USE
   dbCreate( "back", { { "ID", "N", 5, 0 }, { "NOME", "C", 8, 0 } } )
   USE back NEW
   APPEND FROM sqlite_areas_copy VIA "DBFNTX"
   ? "from dbf", LastRec(), FieldGet( 2 )
   SORT ON NOME /D TO sorted
   USE sorted NEW
   ? "sorted", RddName(), LastRec(), FieldGet( 2 )
   USE
   SELECT back
   TOTAL ON ID TO totals
   USE totals NEW
   ? "totals", LastRec()
   USE
   back->( dbCloseArea() )
   FErase( "sqlite_areas_copy.dbf" )
   oDb:Execute( "CREATE TABLE gaps (a INTEGER); INSERT INTO gaps (rowid, a) VALUES (1, 1); " + ;
                "INSERT INTO gaps (rowid, a) VALUES (5, 5); INSERT INTO gaps (rowid, a) VALUES (9, 9)" )
   SET DELETED ON
   USE gaps NEW
   nRows := 0
   DO WHILE ! Eof()
      nRows++
      SKIP
   ENDDO
   ? "gaps", nRows, LastRec()
   GO BOTTOM
   ? RecNo(), FieldGet( 1 )
   USE
   SET DELETED OFF
   oDb:Execute( "CREATE TABLE strict (a INTEGER NOT NULL)" )
   USE strict NEW
   ? Failure( {|| dbAppend() } ), LastRec()
   USE
   SET FILECASE UPPER
   dbCreate( "mixed", { { "A", "C", 1, 0 } } )
   SET FILECASE MIXED
   ? "spelled", AScan( oDb:Tables(), {| c | c == "mixed" } ) > 0
   SET DATABASE TO
RETURN

// A read-only database's work area refuses writes; a view and a table it has not are no work areas; a closed
// database's tables neither.
STATIC PROCEDURE Others( oDb )
   LOCAL oRo := Database():Open( "SQLITE", FILE, { "READONLY" => .T. } )
   ? "-- others"
   USE cli DATABASE oRo ALIAS ro NEW
   ? Alias(), LastRec(), Failure( {|| FieldPut( 1, 9 ) } )
   USE
   oRo:Close()
   oDb:Execute( "CREATE VIEW cli_view AS SELECT * FROM cli" )
   ? Failure( {|| __dbUseDatabase( oDb, "cli_view", "cv", .T. ) } )
   ? Failure( {|| __dbUseDatabase( oDb, "nowhere", "nw", .T. ) } )
   oDb:Close()
   ? Failure( {|| __dbUseDatabase( oDb, "cli", "cl", .T. ) } )
RETURN

STATIC FUNCTION Failure( bWork )
   LOCAL oError, cOut := "none"
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      Eval( bWork )
   RECOVER USING oError
      cOut := oError:subSystem + "/" + LTrim( Str( oError:subCode ) ) + " " + oError:description
   END SEQUENCE
RETURN cOut

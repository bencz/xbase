// USE ... DATABASE and SET DATABASE (docs/data.md#work-areas-and-queries): under SET DATABASE the commands' tables
// and order files named without a directory and without a driver are the database's (dbCreate, USE, INDEX ON, SET
// INDEX, COPY TO, APPEND FROM, SORT, TOTAL, dbExists, dbDrop, dbRename); a driver named (COPY TO ... SDF, the bag of
// dbExists() with a driver) or a directory given keeps the name's own place; SET DATABASE TO alone returns to the
// files' places. USE ... DATABASE opens one table of a Database with USE's clauses, its order files beside it (also
// after, without SET DATABASE), SET DATABASE as it was after. A read-only database's tables open read-only and its
// files are not made, erased or renamed (DATA/1006, its Create() and Drop() too); a new thread starts with its
// creator's database; Set() keeps a value that is no Database out (a runtime class's object too); an AreaFile() that
// closes the area a command copies from, one that uses the commands, one that gives no place (DATA/1005); a Database
// without work areas is DATA/1001, USE ... DATABASE of no Database DATA/1004.
#include "error.ch"
#include "set.ch"
#include "dbinfo.ch"

#define DIR "data_set_database_dir"

FIELD ID, NOME

PROCEDURE Main()
   LOCAL oDb
   Clean()
   MakeDir( DIR )
   oDb := Database():Open( "DBF", DIR )
   Commands( oDb )
   Outside()
   UseDatabase( oDb )
   Readonly()
   Others( oDb )
   Clean()
RETURN

// The commands under SET DATABASE: their files in its directory.
STATIC PROCEDURE Commands( oDb )
   LOCAL n
   ? "-- commands"
   SET DATABASE TO oDb
   ? ValType( Set( _SET_DATABASE ) ), Set( _SET_DATABASE ) == oDb
   dbCreate( "cli", { { "ID", "N", 3, 0 }, { "NOME", "C", 10, 0 } } )
   ? "created", File( DIR + "/cli.dbf" ), File( "cli.dbf" )
   USE cli NEW EXCLUSIVE
   FOR n := 1 TO 4
      APPEND BLANK
      REPLACE ID WITH n, NOME WITH "Name" + Str( 5 - n, 1 )
   NEXT
   INDEX ON NOME TO cliname
   ? "index", File( DIR + "/cliname.ntx" ), dbExists( "cli", "cliname" ), dbExists( "cli" ), dbExists( "nothing" )
   dbGoTop()
   ? ID, NOME
   COPY TO cli2
   COPY TO data_set_database_sdf SDF
   ? "copies", File( DIR + "/cli2.dbf" ), File( "data_set_database_sdf.txt" ), ;
     File( DIR + "/data_set_database_sdf.txt" ), dbExists( "cli", "cliname", "DBFNTX" )
   SORT ON ID /D TO cli3
   TOTAL ON ID TO cli4
   ? "sort, total", File( DIR + "/cli3.dbf" ), File( DIR + "/cli4.dbf" )
   USE cli3 NEW
   ? "sorted", ID
   USE
   SELECT cli
   SET INDEX TO
   SET INDEX TO cliname
   ? "set index", ordCount(), IndexKey( 1 )
   APPEND FROM cli2
   ? "appended", LastRec()
   USE
   ? "drop", dbDrop( "cli2" ), File( DIR + "/cli2.dbf" ), dbRename( "cli4", "cli5" ), File( DIR + "/cli5.dbf" )
   ? "a driver named", Failure( {|| dbUseArea( .T., "DBFNTX", "cli" ) } )
   USE ( DIR + "/cli" ) NEW
   ? "a directory given", Used(), LastRec()
   USE
   SET DATABASE TO
   ? ValType( Set( _SET_DATABASE ) )
RETURN

// Without SET DATABASE the names are the files' own: the table is not in the current directory.
STATIC PROCEDURE Outside()
   ? "-- outside"
   ? Failure( {|| dbUseArea( .T., , "cli" ) } ), dbExists( "cli" )
RETURN

// USE ... DATABASE: one table with USE's clauses and its order files; SET DATABASE as it was.
STATIC PROCEDURE UseDatabase( oDb )
   ? "-- use database"
   USE cli DATABASE oDb ALIAS c2 NEW SHARED INDEX cliname
   ? Alias(), dbInfo( DBI_SHARED ), ordCount(), LastRec(), ValType( Set( _SET_DATABASE ) )
   dbGoTop()
   ? ID, NOME
   USE
   USE cli DATABASE oDb NEW READONLY
   ? Alias(), Failure( {|| FieldPut( 1, 9 ) } )
   SET INDEX TO cliname
   ? "bags beside it", ordCount(), ValType( Set( _SET_DATABASE ) )
   USE
RETURN

// A read-only database's tables refuse writes, its files are not made, erased or renamed.
STATIC PROCEDURE Readonly()
   LOCAL oRo := Database():Open( "DBF", DIR, { "READONLY" => .T. } )
   ? "-- read-only"
   USE cli DATABASE oRo NEW
   ? Failure( {|| FieldPut( 1, 9 ) } )
   SET DATABASE TO oRo
   ? Failure( {|| dbCreate( "new", { { "A", "C", 1, 0 } } ) } ), File( DIR + "/new.dbf" )
   ? Failure( {|| __dbCopy( "cli6" ) } ), File( DIR + "/cli6.dbf" )
   ? Failure( {|| dbDrop( "cli3" ) } ), Failure( {|| dbRename( "cli3", "cli7" ) } ), File( DIR + "/cli3.dbf" )
   ? dbExists( "cli3" )
   SET DATABASE TO
   ? Failure( {|| oRo:Create( "new", { { "A", "C", 1, 0 } } ) } ), Failure( {|| oRo:Drop( "cli3" ) } )
   USE
RETURN

// A thread starts with its creator's database; a value that is no Database leaves Set() as it was; AreaFile()s that
// close areas, use the commands, give no place; the errors.
STATIC PROCEDURE Others( oDb )
   LOCAL oThread := ThreadStart( {|| Set( _SET_DATABASE ) } )
   ? "-- others"
   oThread:Join()
   SET DATABASE TO oDb
   ? ThreadStart( {|| Set( _SET_DATABASE ) == oDb } ):Join()
   Set( _SET_DATABASE, "no database" )
   Set( _SET_DATABASE, oThread )
   ? Set( _SET_DATABASE ) == oDb
   USE cli NEW
   SET DATABASE TO Closing():New( DIR, { => } )
   ? "closing", Failure( {|| __dbSortTo( "s1", , { { 1, .F., .F. } } ) } ), Used(), File( DIR + "/s1.dbf" )
   SET DATABASE TO Looking():New( DIR, { => } )
   USE cli NEW
   ? "looking", Used(), LastRec()
   USE
   SET DATABASE TO Nowhere():New()
   ? Failure( {|| dbUseArea( .T., , "cli" ) } )
   SET DATABASE TO NoAreas():New()
   ? Failure( {|| dbUseArea( .T., , "cli" ) } )
   SET DATABASE TO
   ? Failure( {|| __dbUseDatabase( "no database", "cli" ) } )
RETURN

STATIC PROCEDURE Clean()
   LOCAL c
   dbCloseAll()
   FOR EACH c IN { "cli.dbf", "cli2.dbf", "cli3.dbf", "cli4.dbf", "cli5.dbf", "cliname.ntx", "s1.dbf", "new.dbf" }
      FErase( DIR + "/" + c )
   NEXT
   FErase( "data_set_database_sdf.txt" )
   DirRemove( DIR )
RETURN

STATIC FUNCTION Failure( bWork )
   LOCAL oError, cOut := "none"
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      Eval( bWork )
   RECOVER USING oError
      cOut := oError:subSystem + "/" + LTrim( Str( oError:subCode ) ) + " " + oError:description + ;
              IIF( Empty( oError:operation ), "", " " + oError:operation )
   END SEQUENCE
RETURN cOut

// A directory's Database whose AreaFile() closes every area.
STATIC CLASS Closing INHERIT DbfDatabase
   EXPORTED:
   METHOD AreaFile( cName ) INLINE dbCloseAll(), ::Super:AreaFile( cName )
ENDCLASS

// A directory's Database whose AreaFile() looks for the table with the commands.
STATIC CLASS Looking INHERIT DbfDatabase
   EXPORTED:
   METHOD AreaFile( cName ) INLINE IIF( dbExists( ::Path( cName ) ), ::Super:AreaFile( cName ), NIL )
ENDCLASS

// A Database whose AreaFile() gives no place.
STATIC CLASS Nowhere INHERIT Database
   EXPORTED:
   METHOD AreaFile( cName ) INLINE { 1, 2 }
ENDCLASS

// A Database whose engine has no work areas.
STATIC CLASS NoAreas INHERIT Database
   EXPORTED:
   METHOD Engine() INLINE "NOAREAS"
ENDCLASS

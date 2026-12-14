// USE QUERY (docs/data.md#work-areas-and-queries): a query's elements as the records of a work area. A query of one
// table of Where, OrderBy, Skip and Take keeps its fields and record numbers and changes the table's records
// (REPLACE, DELETE, RECALL, APPEND BLANK), the table's own area left where it was; a Select of named columns gives a
// read-only area whose fields are a table's (c:NAME), AsField()'s or what the values need, through a join too and on
// a collection in memory; LIST over the area; an empty query; the default alias; a table of a Database. Locks: a
// shared alias's taken through the query, released with it; a Database's table's query another user; another user's
// file lock; the append lock error under two handlers; a Database's area reused. Order files kept (a key naming the
// alias too). Paths under SET DEFAULT and SET FILECASE, a PACK while the query is open, the alias's area refused, no
// area left by an error, live reads, structures (names, sizes, memos, SET FIXED), a READONLY table, the natives'
// arguments. The errors: a write to a read-only query, a value that is no query, elements that are not rows, a
// column of two types. The tables start with "data_use_query", deleted at the end.
#include "error.ch"
#include "dbinfo.ch"

AREA cli, ped // the whole file
FIELD WHO, TWICE, NOME

PROCEDURE Main()
   Clean()
   Tables()
   Writable()
   ReadOnly()
   Joined()
   InMemory()
   NoRecords()
   OfDatabase()
   Errors()
   Paths()
   Locks()
   Indexed()
   Packed()
   SameArea()
   Leaks()
   Live()
   Structures()
   ReadonlySource()
   Natives()
   Clean()
RETURN

STATIC PROCEDURE Clean()
   dbCloseAll()
   FErase( "data_use_query_cli.dbf" )
   FErase( "data_use_query_ped.dbf" )
   FErase( "data_use_query_nome.ntx" )
   FErase( "data_use_query_alias.ntx" )
RETURN

STATIC PROCEDURE Tables()
   LOCAL n
   dbCreate( "data_use_query_cli", { { "ID", "N", 5, 0 }, { "NOME", "C", 10, 0 }, { "CID", "C", 2, 0 }, ;
                                     { "DESDE", "D", 8, 0 } } )
   dbCreate( "data_use_query_ped", { { "CLI", "N", 5, 0 }, { "TOTAL", "N", 8, 2 } } )
   USE data_use_query_cli ALIAS cli NEW EXCLUSIVE
   FOR n := 1 TO 6
      APPEND BLANK
      REPLACE ID WITH n, NOME WITH "Name" + LTrim( Str( n ) ), CID WITH SubStr( "SPRJSPMGSPRJ", 2 * n - 1, 2 ), ;
              DESDE WITH SToD( "2024010" + LTrim( Str( n ) ) )
   NEXT
   USE data_use_query_ped ALIAS ped NEW EXCLUSIVE
   FOR n := 1 TO 4
      APPEND BLANK
      REPLACE CLI WITH IIF( n < 4, n, 3 ), TOTAL WITH n * 10.25
   NEXT
RETURN

// A query of one table: its fields, the table's records in the query's order, changes that go to them.
STATIC PROCEDURE Writable()
   LOCAL aStruct
   ? "-- writable"
   SELECT cli
   GO 2
   USE QUERY cli:Where( {| c | c:CID == "SP" } ):OrderByDescending( {| c | c:ID } ) ALIAS q NEW
   aStruct := dbStruct()
   ? Alias(), RddName(), LastRec(), Len( aStruct ), aStruct[ 2 ][ 1 ], aStruct[ 2 ][ 2 ], aStruct[ 2 ][ 3 ]
   DO WHILE ! Eof()
      ?? " " + LTrim( Str( RecNo() ) ) + ":" + LTrim( Str( q->ID ) )
      SKIP
   ENDDO
   GO 2
   REPLACE NOME WITH "Changed"
   DELETE
   ? "q", RecNo(), q->NOME, Deleted(), "cli", cli->( RecNo() )
   cli->( dbGoto( 3 ) )
   ? "table", cli->NOME, cli->( Deleted() )
   q->( dbRecall() )
   cli->( dbGoto( 3 ) )
   ? "recalled", cli->( Deleted() )
   APPEND BLANK
   REPLACE ID WITH 77, CID WITH "SP"
   ? "appended", RecNo(), LastRec(), "table", cli->( LastRec() ), cli->( RecNo() )
   cli->( dbGoBottom() )
   ? "table last", cli->ID, cli->CID
   USE
   ? "closed", Select( "q" ), Used(), cli->( Used() )
RETURN

// A Select of named columns: a read-only area, its fields a table's, AsField()'s, or what the values need.
STATIC PROCEDURE ReadOnly()
   LOCAL aStruct, a, oErr
   ? "-- read-only"
   USE QUERY cli:Where( {| c | c:ID <= 3 } ):Select( {| c | { "WHO" => c:NOME, "TWICE" => c:ID * 2.5, ;
      "CODE" => AsField( Lower( c:CID ), "C", 4 ), "SINCE" => c:DESDE } } ) ALIAS r NEW
   aStruct := dbStruct()
   FOR EACH a IN aStruct
      ?? " " + a[ 1 ] + "," + a[ 2 ] + "," + LTrim( Str( a[ 3 ] ) ) + "," + LTrim( Str( a[ 4 ] ) )
   NEXT
   ? LastRec(), r->WHO, r->TWICE, "[" + r->CODE + "]", r->SINCE
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      REPLACE WHO WITH "x"
      ? "written"
   RECOVER USING oErr
      ? "write", oErr:subSystem, oErr:subCode, oErr:genCode == EG_READONLY
   END SEQUENCE
   LIST WHO, TWICE
   USE
RETURN

// A join's columns: each keeps the field of its table.
STATIC PROCEDURE Joined()
   LOCAL a
   ? "-- join"
   USE QUERY cli:Join( ped, {| c | c:ID }, {| p | p:CLI } ):Select( {| c, p | { "NOME" => c:NOME, ;
      "TOTAL" => p:TOTAL } } ) ALIAS jq NEW
   FOR EACH a IN dbStruct()
      ?? " " + a[ 1 ] + "," + a[ 2 ] + "," + LTrim( Str( a[ 3 ] ) ) + "," + LTrim( Str( a[ 4 ] ) )
   NEXT
   DO WHILE ! Eof()
      ? RecNo(), jq->NOME, jq->TOTAL
      SKIP
   ENDDO
   USE
RETURN

// Rows in memory: the fields their values need (no value but NIL: a character field of 1).
STATIC PROCEDURE InMemory()
   LOCAL t := __RowTemplate( { "N", "S", "D", "L", "E" } ), aRows := {}, a
   ? "-- memory"
   AAdd( aRows, __RowNew( t, { 12.5, "ab", SToD( "20240229" ), .T., NIL } ) )
   AAdd( aRows, __RowNew( t, { -1234, "abcdef", NIL, .F., NIL } ) )
   AAdd( aRows, __RowNew( t, { 3.125, NIL, SToD( "20231231" ), NIL, NIL } ) )
   USE QUERY Queryable():From( aRows )
   ? Alias()
   FOR EACH a IN dbStruct()
      ?? " " + a[ 1 ] + "," + a[ 2 ] + "," + LTrim( Str( a[ 3 ] ) ) + "," + LTrim( Str( a[ 4 ] ) )
   NEXT
   DO WHILE ! Eof()
      ? FieldGet( 1 ), "[" + FieldGet( 2 ) + "]", DToS( FieldGet( 3 ) ), FieldGet( 4 ), "[" + FieldGet( 5 ) + "]"
      SKIP
   ENDDO
   USE
RETURN

// A query that keeps no record: the table's fields, no record.
STATIC PROCEDURE NoRecords()
   ? "-- empty"
   USE QUERY cli:Where( {| c | c:CID == "XX" } ) ALIAS eq NEW
   ? LastRec(), Eof(), Bof(), FCount(), FieldName( 4 )
   USE
RETURN

// A table of a Database: its own area, open while the query's is, closed with it.
STATIC PROCEDURE OfDatabase()
   LOCAL oDb := Database():Open( "DBF", "." ), nAreas
   ? "-- database"
   dbCloseAll()
   nAreas := Areas()
   USE QUERY oDb:Table( "data_use_query_ped" ):Where( {| p | p:CLI == 3 } ) ALIAS dq NEW
   ? LastRec(), dq->TOTAL, Areas() - nAreas
   GO 2
   ? "locked", RLock(), dbRLockList()[ 1 ]
   REPLACE TOTAL WITH 1.5
   UNLOCK
   USE
   ? "after", Areas() - nAreas, oDb:Table( "data_use_query_ped" ):Where( {| p | p:TOTAL == 1.5 } ):Count()
RETURN

STATIC FUNCTION Areas()
   LOCAL n := 0, k
   FOR k := 1 TO 250
      n += IIF( ( k )->( Used() ), 1, 0 )
   NEXT
RETURN n

STATIC PROCEDURE Errors()
   ? "-- errors"
   USE data_use_query_cli ALIAS cli NEW
   ? Failure( {|| __dbUseQuery( 5 ) } )
   ? Failure( {|| __dbUseQuery( cli:Select( {| c | c:NOME } ) ) } )
   ? Failure( {|| __dbUseQuery( cli:Select( {| c | { "X" => IIF( c:ID == 1, "a", 1 ) } } ) ) } )
   ? Failure( {|| __dbUseQuery( Queryable():From( {} ):Select( {| x | x } ) ) } )
   ? Select( "QUERY" ), Alias()
   dbCloseAll()
RETURN

// The token the area opens the query by stays the query's under SET DEFAULT and SET FILECASE.
STATIC PROCEDURE Paths()
   ? "-- paths"
   SET DEFAULT TO "no_such_directory"
   USE QUERY Queryable():From( { __RowNew( __RowTemplate( { "A" } ), { 1 } ) } ) ALIAS p1 NEW
   ? Alias(), LastRec()
   USE
   SET DEFAULT TO
   SET FILECASE LOWER
   USE QUERY Queryable():From( { __RowNew( __RowTemplate( { "A" } ), { 2 } ) } ) ALIAS p2 NEW
   ? Alias(), FieldGet( 1 )
   USE
   SET FILECASE MIXED
RETURN

// A shared alias: the query's locks are the alias's area's (RLock(), FLock() and UNLOCK through it act there, closing
// the query releases those taken through it); another user's file lock keeps the query's out, and an append it keeps
// from the table is the query area's append lock error once (NetErr() with the default handler; with a handler that
// only refuses it, no record added and none overwritten). A Database's table: the query another user of it; its own
// area reused by another table is DBCMD/2001, that table left open.
STATIC PROCEDURE Locks()
   LOCAL nErrors := 0, bError, oDb := Database():Open( "DBF", "." ), nOwn
   ? "-- locks"
   USE data_use_query_cli ALIAS cli NEW SHARED
   USE QUERY cli:Where( {| c | c:ID <= 3 } ) ALIAS lq NEW
   GO 2
   ? dbInfo( DBI_SHARED ), RLock(), cli->( dbRLockList()[ 1 ] )
   USE
   ? "closed", Len( cli->( dbRLockList() ) )
   cli->( dbRLock( 1 ) )
   USE QUERY cli:Where( {| c | c:ID <= 3 } ) ALIAS lq NEW
   GO 1
   ? "alias's", RLock(), Len( cli->( dbRLockList() ) )
   GO 2
   ? "flock", FLock(), Len( cli->( dbRLockList() ) ), cli->( dbInfo( DBI_ISFLOCK ) )
   UNLOCK
   ? "unlock", cli->( dbInfo( DBI_ISFLOCK ) )
   USE data_use_query_cli ALIAS other NEW SHARED
   ? "other", FLock(), lq->( RLock() )
   SELECT lq
   bError := ErrorBlock( {| e | nErrors++, e:genCode == 0 } )
   APPEND BLANK
   ErrorBlock( bError )
   ? "refused", nErrors, NetErr(), LastRec(), cli->( LastRec() ), RecNo()
   APPEND BLANK
   ? "append", NetErr(), LastRec()
   other->( dbCloseArea() )
   lq->( dbCloseArea() )
   USE QUERY oDb:Table( "data_use_query_cli" ):Where( {| c | c:ID <= 3 } ) ALIAS bq NEW
   ? "database", RLock(), cli->( dbRLock( 1 ) ), cli->( dbRLock( 2 ) )
   cli->( dbUnlock() )
   USE
   ? "released", cli->( dbRLock( 1 ) )
   cli->( dbUnlock() )
   USE QUERY oDb:Table( "data_use_query_cli" ):Where( {| c | c:ID <= 3 } ) ALIAS bq NEW
   nOwn := OwnArea()
   ? "own", ( nOwn )->( Used() ), ( nOwn )->( Alias() ) == ""
   GO 1
   RLock()
   SELECT ( nOwn )
   USE data_use_query_ped ALIAS ped2 SHARED
   ped2->( dbRLock( 1 ) )
   ? Failure( {|| bq->( dbGoto( 2 ) ) } )
   bq->( dbCloseArea() )
   ? "kept", ped2->( Used() ), Len( ped2->( dbRLockList() ) )
   ped2->( dbCloseArea() )
RETURN

// The area a Database's table is open in: in use, without an alias.
STATIC FUNCTION OwnArea()
   LOCAL k
   FOR k := 1 TO 250
      IF ( k )->( Used() ) .AND. Empty( ( k )->( Alias() ) )
         RETURN k
      ENDIF
   NEXT
RETURN 0

// The query writes the table in the alias's area, with its order files: a REPLACE through it is found by a seek there,
// in an order whose key names the alias too.
STATIC PROCEDURE Indexed()
   ? "-- indexed"
   cli->( dbCloseArea() )
   USE data_use_query_cli ALIAS cli NEW EXCLUSIVE
   INDEX ON NOME TO data_use_query_nome
   INDEX ON cli->NOME TO data_use_query_alias
   USE data_use_query_cli ALIAS cli SHARED INDEX data_use_query_nome, data_use_query_alias
   cli->( dbGoto( 3 ) )
   USE QUERY cli:Where( {| c | c:ID == 1 } ) ALIAS iq NEW
   RLock()
   REPLACE NOME WITH "Zeta"
   UNLOCK
   USE
   SELECT cli
   ? dbSeek( "Zeta" ), cli->ID, dbSeek( "Name1" ), RecNo()
   ordSetFocus( 2 )
   ? dbSeek( "Zeta" ), cli->ID, ordKeyCount() == LastRec()
   dbCloseArea()
RETURN

// A PACK of the table while the query is open: its records renumbered, moving to one of the query's is an error (with
// a handler that substitutes a value, the blank record's values); appending still adds a record.
STATIC PROCEDURE Packed()
   LOCAL bError
   ? "-- packed"
   USE data_use_query_cli ALIAS cli NEW EXCLUSIVE
   USE QUERY cli:Where( {| c | c:ID > 0 } ) ALIAS pq NEW
   cli->( dbGoto( 1 ) )
   cli->( dbDelete() )
   cli->( __dbPack() )
   ? Failure( {|| pq->( dbGoto( 1 ) ) } )
   bError := ErrorBlock( {| e | "substituted" } )
   pq->( dbGoto( 2 ) )
   ErrorBlock( bError )
   ? "handled", pq->( RecNo() ), pq->ID, pq->NOME
   SELECT pq
   APPEND BLANK
   ? "appended", RecNo(), cli->( LastRec() )
   pq->( dbCloseArea() )
RETURN

// USE QUERY without NEW in the area of the table it changes is refused: the table stays open.
STATIC PROCEDURE SameArea()
   ? "-- same area"
   SELECT cli
   ? Failure( {|| __dbUseQuery( cli:Where( {| c | c:ID > 0 } ) ) } ), Alias(), Used()
RETURN

// A query of a Database's table that fails as it runs leaves no area open.
STATIC PROCEDURE Leaks()
   LOCAL oDb := Database():Open( "DBF", "." ), nAreas := Areas()
   ? "-- leaks"
   ? Failure( {|| __dbUseQuery( oDb:Table( "data_use_query_ped" ):Where( {| p | p:CLI + "x" == "" } ) ) } )
   ? Areas() - nAreas
RETURN

// The area reads a writable query's record from the table as it moves to it.
STATIC PROCEDURE Live()
   ? "-- live"
   USE QUERY cli:Where( {| c | c:ID > 0 } ) ALIAS vq NEW
   GO 1
   cli->( dbGoto( 2 ) )
   REPLACE cli->NOME WITH "Direct"
   GO 1
   GO 2
   ? vq->ID, vq->NOME, cli->NOME
   USE
RETURN

// Fields: names that become one in their first 10 letters, a name of no variable, AsField() of a character field with
// decimals (dropped, as dbCreate() drops them), a number its field is too narrow for (its stars, read back 0), numbers
// too wide for a field, the source's fields kept through Distinct().
STATIC PROCEDURE Structures()
   LOCAL t := __RowTemplate( { "N" } ), a, o
   ? "-- structures"
   ? Failure( {|| __dbUseQuery( cli:Select( {| c | { "CUSTOMERNAME1" => c:ID, "CUSTOMERNAME2" => c:ID } } ) ) } )
   ? Failure( {|| __dbUseQuery( cli:Select( {| c | { "TOTAL PRICE" => c:ID } } ) ) } )
   USE QUERY cli:Select( {| c | { "C" => AsField( c:NOME, "C", 10, 2 ), "N" => AsField( c:ID * 1000, "N", 2 ) } } ) ;
      ALIAS sq NEW
   a := dbStruct()
   ? a[ 1 ][ 2 ], a[ 1 ][ 3 ], a[ 1 ][ 4 ], a[ 2 ][ 2 ], a[ 2 ][ 3 ], sq->N
   USE
   ? Failure( {|| __dbUseQuery( Queryable():From( { __RowNew( t, { 10 ^ 300 } ) } ) ) } )
   USE QUERY cli:Distinct() ALIAS dq NEW
   a := dbStruct()
   ? a[ 1 ][ 1 ], a[ 1 ][ 2 ], a[ 1 ][ 3 ], LastRec(), cli->( LastRec() )
   USE
   o := Queryable():From( { __RowNew( t, { 5 } ), __RowNew( t, { 1 / 3 } ) } )
   SET FIXED ON
   SET DECIMALS TO 4
   USE QUERY o ALIAS fq NEW
   a := dbStruct()
   SET FIXED OFF
   SET DECIMALS TO 2
   ? "fixed", a[ 1 ][ 3 ], a[ 1 ][ 4 ]
   USE
   t := __RowTemplate( { "A", "B", "C" } )
   USE QUERY Queryable():From( { __RowNew( t, { Replicate( "a", 40000 ), Replicate( "b", 30000 ), "c" } ) } ) ;
      ALIAS wq NEW
   a := dbStruct()
   ? "wide", a[ 1 ][ 2 ], a[ 2 ][ 2 ], a[ 2 ][ 3 ], a[ 3 ][ 2 ], Len( wq->A ), Len( wq->B )
   USE
   USE QUERY Queryable():From( { __RowNew( __RowTemplate( { " ID " } ), { 1 } ) } ) ALIAS bq NEW
   ? "blanks", FieldName( 1 ), bq->ID
   USE
   SELECT cli
   ? Failure( {|| __dbUseQuery( "no query", , .T. ) } ), Select() != Select( "cli" ), Used()
   SELECT cli
RETURN

// A table open read-only gives a read-only query.
STATIC PROCEDURE ReadonlySource()
   ? "-- read-only table"
   cli->( dbCloseArea() )
   USE data_use_query_cli ALIAS cli NEW READONLY
   USE QUERY cli:Where( {| c | c:ID > 0 } ) ALIAS rq NEW
   ? Failure( {|| rq->( FieldPut( 2, "x" ) ) } )
   USE
   cli->( dbCloseArea() )
RETURN

// __dbFieldHeld() and __dbStructFits() take any argument: sizes the type does not have, none.
STATIC PROCEDURE Natives()
   ? "-- natives"
   ? __dbFieldHeld( Date(), "D", 3, 0 ) == Date(), __dbFieldHeld( 1, "N", 3, -1 ), __dbFieldHeld( 1, "N", 5, 100 )
   ? __dbFieldHeld( 12.5, "N", 5, 1 ), __dbFieldHeld( 123456, "N", 3, 0 ), __dbFieldHeld( "x", "N", 3, 0 )
   ? __dbFieldHeld( "ab", "C", 4, 2 ), __dbFieldHeld( "ab", "C", 100000 ), __dbFieldHeld(), __dbFieldHeld( NIL, "L" )
   ? __dbStructFits( { { " ID", "N", 3, 0 } } ), __dbStructFits( { { "1D", "N", 3, 0 } } ), __dbStructFits( {} ), ;
     __dbStructFits(), __dbStructFits( { { "A", "C", 65535, 0 } } ), __dbStructFits( { { "A", "C", 65534, 0 } } )
RETURN

STATIC FUNCTION Failure( bWork )
   LOCAL oErr, cOut := "none"
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      Eval( bWork )
   RECOVER USING oErr
      cOut := oErr:subSystem + "/" + LTrim( Str( oErr:subCode ) ) + " " + oErr:description
   END SEQUENCE
RETURN cOut

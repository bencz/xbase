// SQLite tables' orders (libs/sqlite, docs/libraries.md#sqlite, docs/rdd.md#drivers-written-in-xbase): the same work
// on a DBFCDX table and on a SQLite one through the driver SQLITE gives the same lines, which the SQLite run prints
// with the lines that differ (none). INDEX ON a key the engine computes (a field of each type, DTOS() and character
// fields joined: an index of the engine's on the expression) and on one it does not (a key column), DESCENDING,
// UNIQUE, FOR; SEEK exact, partial, soft and last; SKIP both ways; scopes, key numbers, ordKeyGoto(); REPLACE and
// APPEND moving the entries of every order; SET DELETED; the production bag opened again with the table, another bag
// by SET INDEX; REINDEX; a relation; PACK, ZAP, ordDestroy(). Then SQLite's own: the hidden columns and catalog, the
// engine's indexes, a query on the table, a UNIQUE order keeping the entries it has as records change.
#include "ord.ch"

#define FILE "sqlite_orders_test.db"

FIELD ID, NOME, SALDO, DESDE, ATIVO, CLI_ID
AREA cli, ped

MEMVAR aLog

PROCEDURE Main()
   LOCAL aDbf, aSql, oDb, k, nDiffer := 0
   PRIVATE aLog
   Cleaned()
   aLog := {}
   Work( "DBFCDX" )
   aDbf := aLog
   oDb := Database():Open( "SQLITE", FILE )
   SET DATABASE TO oDb
   aLog := {}
   Work( NIL )
   aSql := aLog
   FOR k := 1 TO Max( Len( aDbf ), Len( aSql ) )
      ? IIF( k <= Len( aSql ), aSql[ k ], "(none)" )
      IF k > Len( aDbf ) .OR. k > Len( aSql ) .OR. !( aDbf[ k ] == aSql[ k ] )
         ?? "   <> DBFCDX: " + IIF( k <= Len( aDbf ), aDbf[ k ], "(none)" )
         ++nDiffer
      ENDIF
   NEXT
   ? "lines that differ:", nDiffer
   Own( oDb )
   Foreign( oDb )
   Collected( oDb )
   Atomics( oDb )
   Shared( oDb )
   Undone( oDb )
   Closing( oDb )
   Seen( oDb )
   Upgrades( oDb )
   dbCloseAll()
   SET DATABASE TO
   oDb:Close()
   Cleaned()
RETURN

STATIC PROCEDURE Cleaned()
   AEval( { FILE, "cli.dbf", "cli.cdx", "ped.dbf", "ped.cdx", "extra.cdx", "part.cdx", "a.cdx", "a_b.cdx" }, ;
          {| c | FErase( c ) } )
RETURN

STATIC PROCEDURE L( ... )
   LOCAL c := "", k
   FOR k := 1 TO PCount()
      c += IIF( k == 1, "", " " ) + Shown( PValue( k ) )
   NEXT
   AAdd( aLog, c )
RETURN

STATIC FUNCTION Shown( x )
   SWITCH ValType( x )
   CASE "C"
      RETURN "[" + x + "]"
   CASE "N"
      RETURN LTrim( Str( x ) )
   CASE "D"
      RETURN DToS( x )
   CASE "L"
      RETURN IIF( x, ".T.", ".F." )
   ENDSWITCH
RETURN "NIL"

// The records in the current order: record number and name each, then the position after the end.
STATIC PROCEDURE Listed( cTitle )
   LOCAL c := ""
   GO TOP
   DO WHILE ! Eof()
      c += " " + LTrim( Str( RecNo() ) ) + ":" + Trim( NOME )
      SKIP
   ENDDO
   L( cTitle, ordSetFocus(), c, Eof(), Bof() )
RETURN

STATIC PROCEDURE Backward()
   LOCAL c := ""
   GO BOTTOM
   DO WHILE ! Bof()
      c += " " + LTrim( Str( RecNo() ) )
      SKIP -1
   ENDDO
   L( "back", ordSetFocus(), c )
RETURN

// The work on the database set (cDriver NIL: SET DATABASE's tables) or the files of driver cDriver.
STATIC PROCEDURE Work( cDriver )
   LOCAL n, k
   dbCreate( "cli", { { "ID", "N", 5, 0 }, { "NOME", "C", 8, 0 }, { "SALDO", "N", 8, 2 }, { "DESDE", "D", 8, 0 }, ;
                      { "ATIVO", "L", 1, 0 } }, cDriver )
   USE cli NEW VIA cDriver
   FOR n := 1 TO 8
      APPEND BLANK
      REPLACE ID WITH 9 - n, NOME WITH { "Maria", "Ana", "Joao", "Carla", "Bruno", "Ana", "", "Ze" }[ n ], ;
              SALDO WITH { 3.5, -2.25, 10, 0, 3.5, 7.75, -2.25, 1 }[ n ], ;
              DESDE WITH { SToD( "20240301" ), SToD( "20231231" ), CToD( "" ), SToD( "20240301" ), ;
                           SToD( "20220115" ), SToD( "20231231" ), CToD( "" ), SToD( "20240101" ) }[ n ], ;
              ATIVO WITH n % 3 == 0
   NEXT

   INDEX ON NOME TAG nome
   Listed( "nome" )
   Backward()
   L( "seek", dbSeek( "Carla" ), RecNo(), dbSeek( "An" ), RecNo(), dbSeek( "Ana", , .T. ), RecNo() )
   L( "soft", dbSeek( "Bz", .T. ), RecNo(), NOME, dbSeek( "Zz", .T. ), Eof(), dbSeek( "Zz" ), Eof() )
   L( "found", dbSeek( "Ana" ), Found(), ordKeyNo(), ordKeyCount() )
   L( "bytes 255", dbSeek( Chr( 255 ), , .T. ), RecNo(), dbSeek( Chr( 255 ) + Chr( 255 ), .T. ), Eof(), ;
      dbSeek( "Z" + Chr( 255 ), , .T. ), RecNo() )
   SKIP
   L( "skip", RecNo(), ordKeyNo() )
   SKIP -2
   L( "skip -2", RecNo(), Bof() )
   SKIP -1
   L( "skip -1", RecNo(), Bof() )

   INDEX ON SALDO TAG saldo
   Listed( "saldo" )
   L( "seek n", dbSeek( -2.25 ), RecNo(), dbSeek( 3.5, , .T. ), RecNo(), dbSeek( 5, .T. ), RecNo(), SALDO )

   INDEX ON DToS( DESDE ) + NOME TAG dn
   Listed( "dn" )
   L( "seek dn", dbSeek( "20231231" ), RecNo(), dbSeek( "2024" ), RecNo(), dbSeek( "        " ), RecNo() )

   INDEX ON DESDE TAG desde
   Listed( "desde" )
   L( "seek d", dbSeek( SToD( "20240301" ) ), RecNo(), dbSeek( CToD( "" ) ), RecNo(), ;
      dbSeek( SToD( "20230601" ), .T. ), RecNo() )

   INDEX ON ATIVO TAG ativo
   Listed( "ativo" )
   L( "seek l", dbSeek( .T. ), RecNo(), dbSeek( .F., , .T. ), RecNo() )

   INDEX ON Upper( NOME ) TAG up DESCENDING
   Listed( "up" )
   Backward()
   L( "seek up", dbSeek( "ANA" ), RecNo(), dbSeek( "C" ), RecNo(), dbSeek( "BZ", .T. ), RecNo(), ;
      dbSeek( "ANA", , .T. ), RecNo() )

   INDEX ON ID TAG big FOR SALDO > 2
   Listed( "big" )
   L( "big", ordKeyCount(), dbSeek( 4 ), dbSeek( 8 ), RecNo() )

   INDEX ON NOME TAG uni UNIQUE
   Listed( "uni" )

   INDEX ON Str( ID, 5 ) + Upper( NOME ) TAG mix
   Listed( "mix" )
   L( "seek mix", dbSeek( "    3" ), RecNo(), dbSeek( "    6ANA" ), RecNo() )

   ordSetFocus( "nome" )
   L( "nul", dbSeek( Chr( 0 ), .T. ), RecNo(), dbSeek( "a" + Chr( 0 ), .T. ), RecNo(), dbSeek( "Ana" + Chr( 0 ) ), ;
      RecNo() )
   ordScope( TOPSCOPE, "Bruno" + Chr( 0 ) )
   L( "nul scope", ordKeyCount() )
   ordScope( TOPSCOPE, NIL )

   GO 2
   INDEX ON NOME TAG nx TO part NEXT 3
   Listed( "next 3" )
   GO 3
   INDEX ON NOME TAG wh TO part WHILE ! Empty( NOME )
   Listed( "while" )
   INDEX ON NOME TAG rc TO part RECORD 4
   Listed( "record 4" )
   INDEX ON NOME TAG ev TO part EVAL {|| RecNo() < 5 } EVERY 1
   Listed( "eval" )
   GO 1
   REPLACE SALDO WITH SALDO
   ordSetFocus( "wh" )
   Listed( "while" )
   L( "partial gone", ordDestroy( "nx" ), ordDestroy( "wh" ), ordDestroy( "rc" ), ordDestroy( "ev" ), ordCount() )
   INDEX ON Upper( NOME ) TAG c TO a_b
   INDEX ON Lower( NOME ) TAG b_c TO a ADDITIVE
   Listed( "names" )
   ordSetFocus( "c" )
   Listed( "names" )
   L( "names", ordDestroy( "c" ), ordDestroy( "b_c" ), ordCount() )

   ordSetFocus( "nome" )
   GO 4
   L( "keyno", ordKeyNo(), ordKeyGoto( 3 ), RecNo(), ordKeyNo() )
   ordScope( TOPSCOPE, "B" )
   ordScope( BOTTOMSCOPE, "J" )
   Listed( "scoped" )
   L( "scoped", ordKeyCount(), ordKeyNo(), dbSeek( "Ana" ), Eof(), dbSeek( "Carla" ), RecNo() )
   ordScope( TOPSCOPE, NIL )
   ordScope( BOTTOMSCOPE, NIL )

   GO 2
   REPLACE NOME WITH "Zeca", SALDO WITH 99
   APPEND BLANK
   REPLACE ID WITH 20, NOME WITH "Beto", SALDO WITH 2.5, DESDE WITH SToD( "20240115" )
   GO 5
   REPLACE SALDO WITH 1.5, ATIVO WITH .T.
   FOR k := 1 TO ordCount()
      ordSetFocus( k )
      Listed( "after" )
   NEXT
   ordSetFocus( "uni" )
   GO 6
   REPLACE NOME WITH "Maria" // a key the order has: no entry
   Listed( "unique dup" )
   GO 1
   REPLACE NOME WITH "Mario" // the key's entry goes; record 6 gets none
   Listed( "unique moved" )
   GO 6
   REPLACE NOME WITH "Ana"   // a key no record has: its entry
   Listed( "unique new" )
   FOR k := 1 TO 30
      REINDEX
   NEXT
   Listed( "reindexed 30" )
   REINDEX
   ordSetFocus( "uni" )
   Listed( "reindexed" )
   ordSetFocus( "dn" )
   Listed( "reindexed" )

   ordSetFocus( "nome" )
   GO 3
   DELETE
   SET DELETED ON
   Listed( "deleted" )
   SET DELETED OFF

   USE
   USE cli NEW VIA cDriver
   L( "reopened", ordCount(), ordName( 1 ), ordKey( 3 ), ordFor( 7 ), ordDescend( 6 ), ordIsUnique( 8 ), ;
      ordSetFocus() )
   ordSetFocus( "saldo" )
   Listed( "reopened" )

   dbCreate( "ped", { { "CLI_ID", "N", 5, 0 }, { "QTD", "N", 3, 0 } }, cDriver )
   USE ped NEW VIA cDriver
   FOR n := 1 TO 4
      APPEND BLANK
      REPLACE CLI_ID WITH { 3, 20, 7, 99 }[ n ], FIELD->QTD WITH n
   NEXT
   SELECT cli
   INDEX ON ID TAG id
   SELECT ped
   SET RELATION TO CLI_ID INTO cli
   GO TOP
   DO WHILE ! Eof()
      L( "related", CLI_ID, cli->( RecNo() ), cli->NOME, cli->( Eof() ) )
      SKIP
   ENDDO
   SET RELATION TO
   USE

   SELECT cli
   INDEX ON NOME TO extra
   USE
   USE cli NEW VIA cDriver
   SET INDEX TO extra
   L( "set index", ordCount(), ordName( ordCount() ), ordBagName( ordCount() ) )
   ordSetFocus( ordCount() )
   Listed( "extra" )

   ordSetFocus( "nome" )
   PACK
   Listed( "packed" )
   ordSetFocus( "big" )
   Listed( "packed" )
   ordSetFocus( "mix" )
   Listed( "packed" )
   L( "destroy", ordDestroy( "saldo" ), ordCount(), ordNumber( "saldo" ) )
   ZAP
   L( "zapped", ordCount(), ordKeyCount(), Eof(), LastRec() )
   APPEND BLANK
   REPLACE ID WITH 1, NOME WITH "Novo"
   Listed( "zapped" )
   USE
RETURN

// SQLite's own: the columns and the catalog of xbase's are hidden; the engine's indexes; a query on the table; rows
// written outside the work areas (a table's Insert(), a query's Update()): an order on an expression of the engine's
// has them at once, an order of a key column once it is opened again (built again then); a table made again by
// dbCreate() has none of the old one's orders; names that start with XB_ are refused.
STATIC PROCEDURE Own( oDb )
   LOCAL oCli := oDb:Table( "cli" )
   USE cli NEW
   ? "fields", FCount(), Len( dbStruct() ), AScan( dbStruct(), {| f | Left( f[ 1 ], 3 ) == "XB_" } )
   ? "tables", Len( oDb:Tables() ), AScan( oDb:Tables(), {| c | Upper( c ) == "XB_ORDERS" } )
   ? "indexes", oDb:Query( "SELECT name FROM sqlite_master WHERE type = 'index' AND tbl_name = 'cli'" ):Count()
   ? "query", cli:Where( {| c | c:ID == 1 } ):ToArray()[ 1 ]:NOME
   APPEND BLANK
   REPLACE ID WITH 2, NOME WITH "Novo"
   ordSetFocus( "uni" )
   ? "unique", ordKeyCount(), RecNo()
   GO TOP
   REPLACE NOME WITH "Outro"
   GO TOP
   ? "unique", ordKeyCount(), RecNo(), NOME
   SKIP
   ? "unique", RecNo(), NOME
   USE
   oCli:Insert( { "ID" => 40, "NOME" => "Aaron" } )
   ? "updated", oCli:Where( {| c | c:NOME = "Outro" } ):Update( { "NOME" => "Bia" } )
   ? "marked", Marks( oDb, "up" ) > 0, Marks( oDb, "mix" ) > 0
   USE cli NEW
   ordSetFocus( "nome" )
   ? "outside", ordKeyCount(), Lines()
   ordSetFocus( "up" )
   ? "outside", ordKeyCount(), Lines()
   ordSetFocus( "mix" )
   ? "outside", ordKeyCount(), Lines()
   ? "marked", Marks( oDb, "up" ), Marks( oDb, "mix" )
   // another program's SQL while the area is open: seen from the next move on
   oDb:Execute( "UPDATE cli SET NOME = 'Abel' WHERE ID = 40" )
   oDb:Execute( "INSERT INTO cli (ID, NOME) VALUES (41, 'Zilda')" )
   ordSetFocus( "up" )
   GO TOP
   ? "plain sql", ordKeyCount(), Lines()
   SEEK "ZILDA"
   ? "plain sql", Found(), FIELD->ID, Marks( oDb, "up" )
   ? "own write", Marks( oDb, "mix" ) // rows 3 and 4: mix not read since
   GO 2
   REPLACE NOME WITH "Nova" // the area's own write: no mark (its keys kept by the area)
   ? "own write", Marks( oDb, "up" ), Marks( oDb, "mix" ), Lines()
   ordSetFocus( "mix" )
   ? "own write", Lines(), Marks( oDb, "mix" )
   USE
   dbCreate( "cli", { { "ID", "N", 5, 0 } } )
   USE cli NEW
   ? "made again", ordCount(), oDb:Query( "SELECT count(*) AS n FROM XB_ORDERS WHERE TBL = 'cli'" ):ToArray()[ 1 ]:n
   USE
   ? "own names", Refused( {|| dbCreate( "other", { { "XB_CODE", "C", 3, 0 } } ) } ), ;
     Refused( {|| dbCreate( "xb_table", { { "CODE", "C", 3, 0 } } ) } ), oDb:Exists( "other" )
RETURN

// The records of table cli marked for its order cTag (their keys to be made again).
STATIC FUNCTION Marks( oDb, cTag )
RETURN oDb:Query( "SELECT count(*) AS n FROM XB_DIRTY WHERE ORD = (SELECT ID FROM XB_ORDERS WHERE TBL = 'cli' " + ;
                  "AND TAG = '" + Upper( cTag ) + "')" ):ToArray()[ 1 ]:n

// The error a block raises: its subsystem/code, "none".
STATIC FUNCTION Refused( bWork )
   LOCAL cError := "none", oError
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      Eval( bWork )
   RECOVER USING oError
      cError := oError:SubSystem + "/" + LTrim( Str( oError:SubCode ) )
   END SEQUENCE
RETURN cError

// The records in the current order, names each.
STATIC FUNCTION Lines()
   LOCAL c := ""
   GO TOP
   DO WHILE ! Eof()
      c += " " + LTrim( Str( RecNo() ) ) + ":" + Trim( FIELD->NOME )
      SKIP
   ENDDO
RETURN c

// Rows another program wrote (values no work area writes): an order on a character field (the engine's) keeps them
// as the area reads them (a number's text, a blob up to its NUL byte, NULL blank, a longer text cut in bytes); the
// others (key columns) as the area computes their keys (a date that is none blank, a number too wide 0, a logical from
// a number alone). Each order lists the records in the order of the values the area shows, and SEEK finds each.
STATIC PROCEDURE Foreign( oDb )
   LOCAL cKey
   dbCreate( "frn", { { "C", "C", 4, 0 }, { "D", "D", 8, 0 }, { "N", "N", 5, 2 }, { "L", "L", 1, 0 } } )
   oDb:Execute( "INSERT INTO frn (C, D, N, L) VALUES ('bb', '2024-13-45', 5000, 'x'), (12, '2024-1-5', 1.005, 1), " + ;
                "(X'610062', 20240105, -3, 0), (NULL, '2023-12-31', 2, NULL), ('a', NULL, 1.5, 1), " + ;
                "('ab', '2024-02-31', 99.999, 2.5), ('ééx', '2024-02-29', 7, 0), ('éa', '2024-03-01', 7.5, 1)" )
   USE frn NEW
   FOR EACH cKey IN { "C", "D", "N", "L", "C + C" }
      INDEX ON &cKey TAG t
      ? "foreign", cKey, Shown( ordKeyCount() ), Walked( cKey ), Sought( cKey ), ;
        IIF( oDb:Query( "SELECT KEYCOL FROM XB_ORDERS WHERE TBL = 'frn'" ):ToArray()[ 1 ]:KEYCOL == 1, "column", ;
             "engine" )
   NEXT
   USE
RETURN

// The records in the order (number and key each), "unordered" when a key comes before the one before it.
STATIC FUNCTION Walked( cKey )
   LOCAL c := "", xLast, xKey, lOrdered := .T.
   GO TOP
   DO WHILE ! Eof()
      xKey := &cKey
      lOrdered := lOrdered .AND. ( xLast == NIL .OR. xLast <= xKey )
      xLast := xKey
      c += " " + LTrim( Str( RecNo() ) ) + ":" + Shown( xKey )
      SKIP
   ENDDO
RETURN c + IIF( lOrdered, "", " unordered" )

// Whether SEEK finds every record by its key.
STATIC FUNCTION Sought( cKey )
   LOCAL n, lAll := .T., xKey
   FOR n := 1 TO LastRec()
      GO n
      xKey := &cKey
      lAll := lAll .AND. dbSeek( xKey ) .AND. &cKey == xKey
   NEXT
RETURN IIF( lAll, "found", "not found" )

// The keys of an order opened earlier stay alive while another order of its bag computes its key as it opens (a
// collection then), and while records another write marked get their keys.
STATIC PROCEDURE Collected( oDb )
   LOCAL n
   dbCreate( "gcx", { { "ID", "N", 5, 0 }, { "NOME", "C", 8, 0 } } )
   USE gcx NEW
   FOR n := 1 TO 50
      APPEND BLANK
      REPLACE ID WITH n, NOME WITH "N" + StrZero( 100 - n, 3 )
   NEXT
   INDEX ON Left( NOME, 2 ) + Str( ID ) TAG a
   INDEX ON KeyCollected( NOME ) TAG b
   USE
   oDb:Table( "gcx" ):Insert( { "ID" => 51, "NOME" => "A" } )
   USE gcx NEW
   ? "collected", ordCount(), ordKeyCount(), RecNo(), FIELD->ID, FIELD->NOME
   GO BOTTOM
   REPLACE ID WITH ID + 100
   SKIP -1
   ? "collected", RecNo(), FIELD->NOME, ordKeyNo()
   ordSetFocus( "b" )
   SEEK "N060"
   ? "collected", RecNo(), FIELD->ID, FIELD->NOME, ordKeyNo()
   USE
RETURN

// A key that collects as it is computed.
FUNCTION KeyCollected( cName )
   __GcCollect()
RETURN Upper( cName )

// Atomic(): the work kept when it ends well, undone when it gives .F., breaks (the BREAK reaching the caller's RECOVER)
// or fails; one inside another undone alone.
STATIC PROCEDURE Atomics( oDb )
   LOCAL xBroke, oTable
   oDb:Execute( "CREATE TABLE at (n INTEGER)" )
   oTable := oDb:Table( "at" )
   ? "atomic", oDb:Atomic( {|| oDb:Execute( "INSERT INTO at VALUES (1)" ), .T. } ), ;
     oDb:Atomic( {|| oDb:Execute( "INSERT INTO at VALUES (2)" ), .F. } ), Counted( oDb )
   BEGIN SEQUENCE
      oDb:Atomic( {|| oDb:Execute( "INSERT INTO at VALUES (3)" ), Break( "broke" ) } )
   RECOVER USING xBroke
   END SEQUENCE
   ? "atomic", xBroke, Counted( oDb )
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      oDb:Atomic( {|| oDb:Execute( "INSERT INTO at VALUES (4)" ), oDb:Execute( "INSERT INTO nowhere VALUES (1)" ) } )
   RECOVER USING xBroke
   END SEQUENCE
   ? "atomic", ValType( xBroke ), Counted( oDb )
   ? "atomic", oDb:Atomic( {|| oDb:Execute( "INSERT INTO at VALUES (5)" ), ;
                              oDb:Atomic( {|| oDb:Execute( "INSERT INTO at VALUES (6)" ), .F. } ) .OR. .T. } ), ;
     Counted( oDb ), oTable:Count()
   oDb:Execute( "DROP TABLE at" )
RETURN

// The rows of table at, as text.
STATIC FUNCTION Counted( oDb )
   LOCAL c := ""
   AEval( oDb:Query( "SELECT n FROM at ORDER BY n" ):ToArray(), {| r | c += LTrim( Str( r:n ) ) } )
RETURN "[" + c + "]"

// Two areas of one table: what one makes again of an order (the same definition) the other uses as it is now, its
// tags in their places; an order the other removed or defined anew is an error there, not another order's keys. One
// made again through another connection is found when SQL refuses its old key column, and used as it is now.
STATIC PROCEDURE Shared( oDb )
   LOCAL n, xErr, oOther
   dbCreate( "sh", { { "ID", "N", 5, 0 }, { "NOME", "C", 8, 0 } } )
   USE sh NEW SHARED ALIAS s1
   FOR n := 1 TO 3
      APPEND BLANK
      REPLACE ID WITH n, NOME WITH { "carla", "ana", "bia" }[ n ]
   NEXT
   INDEX ON Upper( NOME ) TAG up
   INDEX ON NOME TAG nm
   INDEX ON ID TAG id
   INDEX ON -ID TAG b
   USE sh NEW SHARED ALIAS s2
   INDEX ON Upper( NOME ) TAG up
   SELECT s1
   ordSetFocus( "up" )
   GO TOP
   ? "shared again", RecNo(), dbSeek( "CARLA" ), RecNo(), ordKeyCount()
   oDb:Table( "sh" ):Insert( { "ID" => 4, "NOME" => "dora" } )
   SELECT s2
   USE sh SHARED ALIAS s2
   ? "shared marked", ordName( 1 ), ordName( 2 ), ordName( 3 ), ordName( 4 )
   SELECT s1
   ordSetFocus( "id" )
   GO TOP
   ? "shared rebuilt", RecNo(), dbSeek( 4 ), RecNo(), ordKeyCount()
   SELECT s2
   ordDestroy( "b" )
   INDEX ON -ID TAG c
   INDEX ON Lower( NOME ) TAG up
   SELECT s1
   FOR EACH n IN { "b", "up" }
      ordSetFocus( n )
      xErr := NIL
      BEGIN SEQUENCE WITH {| e | Break( e ) }
         GO TOP
      RECOVER USING xErr
      END SEQUENCE
      ? "shared changed", n, IIF( xErr == NIL, "none", xErr:subSystem + "/" + LTrim( Str( xErr:subCode ) ) + " " + ;
        xErr:description + " " + xErr:operation )
   NEXT
   ordSetFocus( "id" )
   GO TOP
   oOther := Database():Open( "SQLITE", FILE )
   USE sh DATABASE oOther NEW SHARED ALIAS s3
   INDEX ON ID TAG id
   CLOSE s3
   oOther:Close()
   SELECT s1
   ordSetFocus( "id" )
   xErr := NIL
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      GO TOP
   RECOVER USING xErr
   END SEQUENCE
   ? "shared other", IIF( xErr == NIL, "none", xErr:subSystem + "/" + LTrim( Str( xErr:subCode ) ) + " " + ;
     xErr:description ), RecNo(), dbSeek( 4 ), RecNo(), ordKeyCount()
   CLOSE s1
   CLOSE s2
   USE sh NEW
   ? "shared reopened", ordName( 1 ), ordName( 2 ), ordName( 3 ), ordName( 4 ), ordName( 5 )
   USE
RETURN

// An insert whose key columns' marks could not be written fails whole: no row, record number 0.
STATIC PROCEDURE Undone( oDb )
   LOCAL bOld, nRowid
   dbCreate( "un", { { "ID", "N", 5, 0 } } )
   USE un NEW
   INDEX ON Str( ID ) TAG s
   USE
   oDb:Execute( "CREATE TRIGGER xb_test_no BEFORE INSERT ON XB_DIRTY BEGIN SELECT RAISE(ABORT, 'no'); END" )
   bOld := ErrorBlock( {| e | QOut( "undone error", e:subSystem, e:description ), .F. } )
   nRowid := oDb:Table( "un" ):Insert( { "ID" => 1 } )
   ErrorBlock( bOld )
   oDb:Execute( "DROP TRIGGER xb_test_no" )
   ? "undone", nRowid, oDb:Table( "un" ):Count()
RETURN

// An error handler that closes the areas while an order's message runs: the command ends, nothing used after.
STATIC PROCEDURE Closing( oDb )
   LOCAL bOld, n
   dbCreate( "cl", { { "ID", "N", 5, 0 }, { "NOME", "C", 8, 0 } } )
   USE cl NEW
   FOR n := 1 TO 5
      APPEND BLANK
      REPLACE ID WITH n, NOME WITH "N" + Str( n, 1 )
   NEXT
   INDEX ON NOME TAG nm
   GO 3
   oDb:Execute( "ALTER TABLE cl RENAME TO cl2" )
   bOld := ErrorBlock( {| e | dbCloseAll(), .F. } )
   SKIP -1
   ErrorBlock( bOld )
   ? "closing", Used(), Select( "cl" )
   oDb:Execute( "DROP TABLE cl2" )
RETURN

// Rows written outside the work areas, seen by the next read of an order: another connection's insert by the very
// next SEEK; the area's own connection's writes inside a transaction before COMMIT; a row another program's insert
// gives a rowid no work area numbers (no mark, the order still read); a deleted mark set through the Table (an order
// FOR ! Deleted() loses the record). Giving keys to marked records leaves a relation's child where it is. PACK numbers
// again the marks of a bag no area has open.
STATIC PROCEDURE Seen( oDb )
   LOCAL oOther, n
   dbCreate( "sn", { { "ID", "N", 5, 0 }, { "NOME", "C", 8, 0 } } )
   dbCreate( "sk", { { "ID", "N", 5, 0 } } )
   USE sk NEW
   FOR n := 1 TO 3
      APPEND BLANK
      REPLACE ID WITH n
   NEXT
   USE sn NEW
   FOR n := 1 TO 3
      APPEND BLANK
      REPLACE ID WITH n, NOME WITH { "carla", "ana", "bia" }[ n ]
   NEXT
   INDEX ON Upper( NOME ) TAG up
   INDEX ON NOME TAG live TO other FOR ! Deleted()
   SET INDEX TO sn
   ordSetFocus( "up" )
   oOther := Database():Open( "SQLITE", FILE )
   oOther:Execute( "INSERT INTO sn (ID, NOME) VALUES (4, 'adam')" )
   ? "seen other", dbSeek( "ADAM" ), RecNo(), ordKeyCount()
   oDb:Execute( "BEGIN" )
   oDb:Execute( "UPDATE sn SET NOME = 'zeca' WHERE ID = 1" )
   oDb:Execute( "INSERT INTO sn (ID, NOME) VALUES (5, 'beto')" )
   GO TOP
   ? "seen begin", ordKeyCount(), Lines(), dbSeek( "BETO" ), RecNo()
   oDb:Execute( "COMMIT" )
   oOther:Execute( "INSERT INTO sn (rowid, ID, NOME) VALUES (0, 0, 'zero')" )
   GO TOP
   ? "seen rowid 0", ordKeyCount(), Lines()
   oOther:Close()
   SET RELATION TO ID INTO sk
   GO 2
   sk->( dbSkip() )
   oDb:Execute( "UPDATE sn SET NOME = 'clara' WHERE ID = 3" )
   ? "seen relation", sk->( RecNo() ), ordKeyCount(), sk->( RecNo() ), RecNo()
   SET RELATION TO
   SET INDEX TO other
   ordSetFocus( "live" )
   ? "seen deleted", ordKeyCount(), oDb:Table( "sn" ):Where( {| r | r:ID == 2 } ):Delete(), ordKeyCount(), Lines()
   SET INDEX TO sn
   oDb:Execute( "UPDATE sn SET NOME = 'otto' WHERE ID = 5" )
   ? "seen pack", Marks2( oDb, "sn", "LIVE" )
   PACK
   ? "seen pack", Marks2( oDb, "sn", "LIVE" ), oDb:Query( "SELECT RID FROM XB_DIRTY WHERE ORD = " + ;
     "(SELECT ID FROM XB_ORDERS WHERE TAG = 'LIVE')" ):ToArray()[ 1 ]:RID
   SET INDEX TO other
   ordSetFocus( "live" )
   ? "seen pack", ordKeyCount(), Lines(), Marks2( oDb, "sn", "LIVE" )
   CLOSE sn
   CLOSE sk
RETURN

// The records of table cTable marked for its order cTag.
STATIC FUNCTION Marks2( oDb, cTable, cTag )
RETURN oDb:Query( "SELECT count(*) AS n FROM XB_DIRTY WHERE ORD = (SELECT ID FROM XB_ORDERS WHERE TBL = '" + ;
                  cTable + "' AND TAG = '" + cTag + "')" ):ToArray()[ 1 ]:n

// Orders of an older catalog: a key column's without triggers, a unique one on an index of the engine's (what the
// catalog's first version made); each made as this version makes it as its bag opens, the unique one keeping the first
// record of each key.
STATIC PROCEDURE Upgrades( oDb )
   LOCAL n, nId
   dbCreate( "up", { { "ID", "N", 5, 0 }, { "NOME", "C", 8, 0 } } )
   USE up NEW
   FOR n := 1 TO 5
      APPEND BLANK
      REPLACE ID WITH n, NOME WITH { "ana", "bia", "ana", "caio", "bia" }[ n ]
   NEXT
   INDEX ON Upper( NOME ) TAG col
   INDEX ON NOME TAG uni UNIQUE
   USE
   AEval( oDb:Query( "SELECT ID FROM XB_ORDERS WHERE TBL = 'up'" ):ToArray(), {| r | ;
          oDb:Execute( "DROP TRIGGER XB_TI_" + Num( r:ID ) + "; DROP TRIGGER XB_TU_" + Num( r:ID ) ) } )
   nId := oDb:Query( "SELECT ID FROM XB_ORDERS WHERE TBL = 'up' AND TAG = 'UNI'" ):ToArray()[ 1 ]:ID
   oDb:Execute( "DROP INDEX XB_I_" + Num( nId ) + "; ALTER TABLE up DROP COLUMN XB_K_" + Num( nId ) + ;
                "; CREATE INDEX XB_I_" + Num( nId ) + " ON up (hex(CAST(NOME AS TEXT)))" + ;
                "; UPDATE XB_ORDERS SET KEYCOL = 0, KEYSQL = 'hex(CAST(NOME AS TEXT))' WHERE ID = " + Num( nId ) )
   oDb:Execute( "UPDATE up SET NOME = 'zeca' WHERE ID = 4" )
   USE up NEW
   ordSetFocus( "col" )
   ? "upgraded", ordKeyCount(), Lines()
   ordSetFocus( "uni" )
   ? "upgraded", ordKeyCount(), Lines()
   ? "upgraded", oDb:Query( "SELECT count(*) AS n FROM sqlite_master WHERE type = 'trigger' AND " + ;
                            "tbl_name = 'up'" ):ToArray()[ 1 ]:n
   USE
RETURN

// A number's digits.
STATIC FUNCTION Num( n )
RETURN LTrim( Str( n ) )


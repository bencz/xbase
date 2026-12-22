// The reference's order functions on every order format (NTX, NDX, CDX, MDX, NSX, SIx's CDX): ordKeyRelPos (read and
// set, at the end, in a scope, past hidden records), ordWildSeek (forward, backward, continued, none, a key that is no
// string, patterns that match the start of a key, a custom order's own keys), ordFindRec (in the order, outside its
// condition, past the last, continued after the current entry, a custom order's entries), ordSkipRaw (through the
// filter and deleted records, past both ends, back from the end, Bof() left behind), ordBagClear (a file open, by
// position, one not open, a key changed before) and ordCustom. Checked against the reference on NTX and CDX; where
// xbase differs on purpose (docs/rdd.md#orders): ordBagClear closes the file's orders (the production one's too) and is
// .F. for a file not open, ordCustom turns the flag both ways (as dbOrderInfo( DBOI_CUSTOM )), a position read is exact
// (also in a scope) and one set is the one moved to, and a filter that closes the orders it is read through is
// DBCMD/1050 (the reference's crashes).
#include "set.ch"

REQUEST DBFCDX, DBFNDX, DBFMDX, DBFNSX, SIXCDX

FIELD K, N

STATIC s_nCode := 0

PROCEDURE Main()
   LOCAL cDrv
   FOR EACH cDrv IN { "DBFNTX", "DBFNDX", "DBFCDX", "DBFMDX", "DBFNSX", "SIXCDX" }
      Exercise( cDrv )
      Edges( cDrv )
   NEXT
   RETURN

STATIC PROCEDURE Exercise( cDrv )
   LOCAL a := { "apple", "banana", "cherry", "date", "elder", "fig", "grape" }, i, cBag
   AEval( Directory( "roe.*" ), {| e | FErase( e[ 1 ] ) } )
   dbCreate( "roe", { { "K", "C", 8, 0 }, { "N", "N", 3, 0 } }, cDrv )
   USE roe VIA cDrv EXCLUSIVE
   FOR i := 1 TO Len( a )
      APPEND BLANK
      REPLACE K WITH a[ i ], N WITH i
   NEXT
   cBag := iif( cDrv $ "DBFCDX,DBFMDX,DBFNSX,SIXCDX", NIL, "roek" )
   IF cBag == NIL
      INDEX ON K TAG k
      INDEX ON N TAG n
      ordSetFocus( "k" )
   ELSE
      INDEX ON K TO roek
      INDEX ON N TO roen ADDITIVE
      ordSetFocus( 1 )
   ENDIF
   ? cDrv
   GO TOP
   ? "positions"
   FOR i := 1 TO 7
      ?? Str( ordKeyRelPos(), 6, 3 )
      SKIP
   NEXT
   ?? " end", ordKeyRelPos()
   ? "set", ordKeyRelPos( 0.5 ), K, ordKeyRelPos( 0 ), K, ordKeyRelPos( 1 ), K, ordKeyRelPos( 0.99 ), K
   ? "wild", ordWildSeek( "*an*" ), K, ordWildSeek( "*an*", .T. ), Eof(), ordWildSeek( "?a*" ), K, ;
      ordWildSeek( "D*" ), Eof()
   ? "back", ordWildSeek( "*e*", .F., .T. ), K, ordWildSeek( "*e*", .T., .T. ), K, ordWildSeek( "zz*", .F., .T. ), ;
      Bof(), RecNo()
   ? "findrec", ordFindRec( 5 ), K, ordFindRec( 99 ), Eof(), ordFindRec( 3, .T. ), K
   ordSetFocus( iif( cBag == NIL, "n", 2 ) )
   ? "number keys", ordWildSeek( "*" ), RecNo()
   ordSetFocus( iif( cBag == NIL, "k", 1 ) )
   SET FILTER TO K != "cherry"
   SET DELETED ON
   GO 1
   DELETE
   GO TOP
   ? "raw", RecNo(), ordSkipRaw(), RecNo(), ordSkipRaw( 1 ), RecNo(), ordSkipRaw( -2 ), RecNo(), Bof(), ;
      ordSkipRaw( -1 ), RecNo(), Bof(), ordSkipRaw( 10 ), Eof()
   SET FILTER TO
   SET DELETED OFF
   SET SCOPE TO "b", "e"
   GO TOP
   ? "in a scope", ordKeyRelPos(), K, ordKeyRelPos( 1 ), K, ordFindRec( 7 ), Eof()
   SET SCOPE TO
   SET DESCENDING ON
   ? "turned", ordWildSeek( "*e*" ), K, ordKeyRelPos(), ordFindRec( 2 ), K
   SET DESCENDING OFF
   ? "custom", ordCustom(), ordCustom( , , .T. ), ordCustom(), ordCustom( , , .F. ), ordCustom()
   ? "bag", ordBagClear( "nobag" ), ordCount(), ordBagClear( iif( cBag == NIL, "roe", 2 ) ), ordCount(), ;
      ordBagClear( iif( cBag == NIL, "roe", "roek" ) ), ordCount()
   USE
   AEval( Directory( "roe*.*" ), {| e | FErase( e[ 1 ] ) } )
   RETURN

STATIC PROCEDURE Edges( cDrv )
   LOCAL a := { "apple", "banana", "cherry", "date", "elder", "fig", "grape" }, i, cBag
   AEval( Directory( "roe.*" ), {| e | FErase( e[ 1 ] ) } )
   dbCreate( "roe", { { "K", "C", 8, 0 }, { "N", "N", 3, 0 } }, cDrv )
   USE roe VIA cDrv EXCLUSIVE
   FOR i := 1 TO Len( a )
      APPEND BLANK
      REPLACE K WITH a[ i ], N WITH i
   NEXT
   cBag := iif( cDrv $ "DBFCDX,DBFMDX,DBFNSX,SIXCDX", "roe", "roek" )
   IF cDrv $ "DBFCDX,DBFMDX,DBFNSX,SIXCDX"
      INDEX ON K TAG k
   ELSE
      INDEX ON K TO roek
   ENDIF
   ? cDrv, "edges"
   ? "prefix", ordWildSeek( "banana" ), RecNo(), ordWildSeek( "ban" ), RecNo(), ordWildSeek( "*na" ), RecNo(), ;
      ordWildSeek( "" ), RecNo(), ordWildSeek( "*e", , .T. ), RecNo(), ordWildSeek( "apple   x" ), Eof()
   ? "prefix more", ordWildSeek( "c?err" ), RecNo(), ordWildSeek( "d*", .T. ), Eof(), ordWildSeek( "f", .F., .T. ), ;
      RecNo(), ordWildSeek( "q*" ), Eof()
   GO 5
   ? "findrec cont", ordFindRec( 3, .T. ), Eof(), RecNo()
   GO 3
   ? "findrec self", ordFindRec( 3, .T. ), Eof()
   GO 2
   ? "findrec after", ordFindRec( 5, .T. ), RecNo()
   ? "findrec none", ordFindRec( 0 ), Eof(), ordFindRec( -1 ), Eof()
   GO TOP
   ? "skipraw", ordSkipRaw( -1 ), Bof(), RecNo(), ordSkipRaw( 1 ), Bof(), RecNo()
   GO 9999
   ? "skipraw from the end", Eof(), Bof(), ordSkipRaw( -1 ), Eof(), Bof(), RecNo()
   SET SCOPE TO "c", "f"
   ? "wild in a scope", ordWildSeek( "a*" ), Eof(), ordWildSeek( "d*" ), RecNo(), ordWildSeek( "e*", , .T. ), RecNo(), ;
      ordWildSeek( "g*" ), Eof(), ordWildSeek( "f*", , .T. ), RecNo(), ordWildSeek( "b*", , .T. ), Bof(), RecNo()
   SET SCOPE TO
   GO 7
   DELETE
   SET DELETED ON
   ? "relpos last hidden", ordKeyRelPos( 1 ), K, ordKeyRelPos( 0.95 ), K
   SET FILTER TO K < "c"
   ? "relpos filter", ordKeyRelPos( 0.5 ), K, ordKeyRelPos( 0.9 ), K, ordKeyRelPos( 0 ), K, ordKeyRelPos( -3 ), K
   SET FILTER TO Clearing()
   ? "filter clears", ordWildSeek( "*" ), RecNo(), s_nCode, ordCount()
   SET FILTER TO
   SET DELETED OFF
   GO 1
   REPLACE K WITH "zzz"
   ? "bag stale", ordBagClear( cBag ), ordCount()
   ordListAdd( cBag )
   ordSetFocus( 1 )
   ? "after", dbSeek( "zzz" ), RecNo(), dbSeek( "apple" )
   IF cDrv $ "DBFCDX,DBFNSX,SIXCDX"
      INDEX ON K TAG c CUSTOM
      GO 2
      ordKeyAdd( , , "zzzz    " )
      GO 4
      ordKeyAdd()
      ? "custom", ordKeyCount(), ordWildSeek( "zz*" ), RecNo(), ordWildSeek( "ban*" ), Eof()
      GO 2
      ? "custom pos", ordKeyNo(), ordFindRec( 2 ), RecNo(), ordFindRec( 4 ), RecNo(), ordFindRec( 2, .T. ), Eof()
      GO 4
      ? "custom skip", RecNo(), ordKeyNo()
      SKIP
      ?? "", RecNo(), Eof()
   ENDIF
   USE
   AEval( Directory( "roe*.*" ), {| e | FErase( e[ 1 ] ) } )
   RETURN

STATIC FUNCTION Clearing()
   LOCAL bOld := ErrorBlock( {| e | Break( e ) } ), oErr
   BEGIN SEQUENCE
      ordListClear()
   RECOVER USING oErr
      s_nCode := oErr:subCode
   END SEQUENCE
   ErrorBlock( bOld )
   RETURN .T.

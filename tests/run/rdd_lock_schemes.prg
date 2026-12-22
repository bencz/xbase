// SET DBFLOCKSCHEME, SET HARDCOMMIT and rddInfo() (the reference's, docs/rdd.md#the-file-protocol): the scheme a
// table follows is the one set when it opened (dbInfo( DBI_LOCKSCHEME )); two areas on one table lock each other out
// only where their schemes' bytes meet, as two programs do (1 and 2 share the table's bytes, 4 and 6 too; 1 and 4, 3,
// 5 and 7 do not); an unknown number is the driver's own; a negative one is BASE/2020. rddInfo() of each driver.
#include "dbinfo.ch"
#include "set.ch"

REQUEST DBFCDX, DBFMDX, DBFNDX, DBFMEMO, DBFBLOB, _DBFCDX

PROCEDURE Main()
   LOCAL aPair, cDrv, n
   FErase( "rls.dbf" )
   dbCreate( "rls", { { "N", "N", 3, 0 } }, "DBFNTX" )
   USE rls VIA "DBFNTX" EXCLUSIVE
   APPEND BLANK
   APPEND BLANK
   USE
   ? "defaults", Set( _SET_DBFLOCKSCHEME ), Set( _SET_HARDCOMMIT )
   FOR EACH aPair IN { { 0, 0 }, { 1, 2 }, { 1, 4 }, { 4, 6 }, { 4, 5 }, { 1, 3 }, { 1, 7 }, { 3, 3 }, { 5, 5 }, ;
                       { 7, 7 }, { 2, 9 } }
      Meet( aPair[ 1 ], aPair[ 2 ] )
   NEXT
   SET DBFLOCKSCHEME TO
   ? "reset", Set( _SET_DBFLOCKSCHEME )
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      Set( _SET_DBFLOCKSCHEME, -1 )
   RECOVER USING n
      ? "negative:", n:subSystem, n:subCode, Set( _SET_DBFLOCKSCHEME )
   END SEQUENCE

   SET HARDCOMMIT OFF
   USE rls VIA "DBFNTX" SHARED
   RLock()
   REPLACE FIELD->N WITH 7
   COMMIT
   ? "commit without the disk", FIELD->N, Set( _SET_HARDCOMMIT )
   SET HARDCOMMIT ON
   REPLACE FIELD->N WITH 8
   COMMIT
   ? "commit to the disk", FIELD->N, Set( _SET_HARDCOMMIT )
   USE

   FErase( "rlsc.dbf" )
   FErase( "rlsc.cdx" )
   dbCreate( "rlsc", { { "K", "C", 4, 0 } }, "DBFCDX" )
   ?
   FOR EACH n IN { 1, 4, 5, 6 } // its order file's locks: one byte, a gate and readers' bytes, past 32 and 63 bits
      SET DBFLOCKSCHEME TO n
      USE rlsc VIA "DBFCDX" SHARED
      IF n == 1
         FLock()
         INDEX ON FIELD->K TAG k
      ENDIF
      ordSetFocus( "k" ) // SET AUTORDER 0: the production file opens with no controlling order
      dbAppend()
      REPLACE FIELD->K WITH "k" + LTrim( Str( n ) )
      dbCommit()
      dbUnlock()
      ?? iif( n == 1, "order locks:", "" ), n, dbSeek( "k" + LTrim( Str( n ) ) ), ordKeyCount()
      USE
   NEXT
   SET DBFLOCKSCHEME TO
   USE rlsc VIA "DBFCDX" SHARED
   ? "DBFCDX's own scheme", dbInfo( DBI_LOCKSCHEME )
   USE
   FOR EACH aPair IN { { 3, 3 }, { 2, 4 }, { 1, 2 } } // with the production order file open in both areas
      Orders( aPair[ 1 ], aPair[ 2 ] )
   NEXT
   SET DBFLOCKSCHEME TO
   FErase( "rlsc.dbf" )
   FErase( "rlsc.cdx" )
   FErase( "rlsm.dbf" )
   FErase( "rlsm.mdx" )
   dbCreate( "rlsm", { { "K", "C", 4, 0 } }, "DBFMDX" )
   USE rlsm VIA "DBFMDX" SHARED
   ? "DBFMDX's own scheme", dbInfo( DBI_LOCKSCHEME )
   USE
   FErase( "rlsm.dbf" )
   ?
   FOR EACH cDrv IN { "DBFNTX", "DBFCDX", "DBFNDX", "DBFMDX", "_DBFCDX", "DBFMEMO", "DBFBLOB", "DBFFPT", "DBFDBT", ;
                      "DBFSMT", "DBFNSX", "SIXCDX", "SDF", "DELIM" }
      ? cDrv
      FOR EACH n IN { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 14, 15, 16, 21, 22, 24, 26, 27, 28, 29, 30, 31, 32, 33, ;
                      36, 37, 99 }
         ?? " " + LTrim( Str( n ) ) + "=" + Shown( rddInfo( n, , cDrv ) )
      NEXT
   NEXT
   ? "set through it", rddInfo( RDDI_OPTIMIZE, .F. ), Set( _SET_OPTIMIZE ), rddInfo( RDDI_OPTIMIZE, .T. )
   ? "memo block", rddInfo( RDDI_MEMOBLOCKSIZE, 32, "DBFCDX" ), Set( _SET_MBLOCKSIZE ), ;
      rddInfo( RDDI_MEMOBLOCKSIZE, , "DBFNTX" )
   SET MBLOCKSIZE TO 64
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      rddInfo( RDDI_ISDBF, , "NODRIVER" )
   RECOVER USING n
      ? "unknown driver:", n:subSystem, n:subCode
   END SEQUENCE
   FErase( "rls.dbf" )
   RETURN

// Area 1 opens the table under scheme n1, area 2 under n2; each takes a lock while the other holds one
STATIC PROCEDURE Meet( n1, n2 )
   SET DBFLOCKSCHEME TO n1
   USE rls VIA "DBFNTX" SHARED NEW ALIAS one
   SET DBFLOCKSCHEME TO n2
   USE rls VIA "DBFNTX" SHARED NEW ALIAS two
   one->( dbRLock( 1 ) )
   ? n1, n2, "schemes", one->( dbInfo( DBI_LOCKSCHEME ) ), two->( dbInfo( DBI_LOCKSCHEME ) ), ;
      "same record", two->( dbRLock( 1 ) ), "another", two->( dbRLock( 2 ) )
   two->( dbRUnlock() )
   ?? " file", two->( FLock() )
   one->( dbRUnlock() )
   two->( dbRUnlock() )
   ?? " after", two->( FLock() ), "then", one->( dbRLock( 2 ) )
   one->( dbCloseArea() )
   two->( dbCloseArea() )

// The CDX table under schemes n1 and n2, its production order open in both areas: records where the table's bytes
// meet, and each area's order kept up to date and searched while the other changes keys
STATIC PROCEDURE Orders( n1, n2 )
   SET DBFLOCKSCHEME TO n1
   USE rlsc VIA "DBFCDX" SHARED NEW ALIAS one
   one->( ordSetFocus( "k" ) )
   SET DBFLOCKSCHEME TO n2
   USE rlsc VIA "DBFCDX" SHARED NEW ALIAS two
   two->( ordSetFocus( "k" ) )
   one->( dbGoTop(), dbRLock() )
   ? n1, n2, "orders", "record", two->( dbGoTop(), dbRLock() ), ;
      "key changed", one->( FieldPut( 1, "z" + LTrim( Str( n2 ) ) ), dbCommit(), dbRUnlock() ) == NIL, ;
      "found in the other", two->( dbSeek( "z" + LTrim( Str( n2 ) ) ) ), two->( ordKeyCount() ), ;
      "and back", one->( dbRLock(), FieldPut( 1, "k1" ), dbCommit(), dbRUnlock() ) == NIL, two->( dbSeek( "k1" ) )
   one->( dbCloseArea() )
   two->( dbCloseArea() )

STATIC FUNCTION Shown( x )
   DO CASE
   CASE x == NIL
      RETURN "NIL"
   CASE ValType( x ) == "C"
      RETURN '"' + x + '"'
   CASE ValType( x ) == "L"
      RETURN iif( x, ".T.", ".F." )
   ENDCASE
   RETURN LTrim( Str( x ) )

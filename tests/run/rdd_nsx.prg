// DBFNSX, SIx's driver (the reference's): its NSX orders and SMT memos. The driver in the registry, what rddName(),
// dbInfo() and ordBagExt() tell, the header's version byte; tags of every key type (C, N, D, L), descending, unique and
// conditional, walked, sought (SOFTSEEK, LAST), counted, scoped; custom tags and ordKeyAdd()/ordKeyDel() (an order that
// is not custom: the driver's 1052), a tag replaced (it keeps its place), a tag removed, REINDEX, PACK and ZAP, a key
// cut at 250 bytes, an empty key (1021); memos of every type. After each step the files' lengths and checksums, which
// are the reference's after the same steps (docs/rdd.md#files). The files start with "rdd_nsx", deleted at the end.
#include "dbinfo.ch"
#include "ord.ch"

REQUEST DBFNSX

FIELD C, N, D, L, M

STATIC s_nSeed := 2024

STATIC FUNCTION Rnd( n )
   s_nSeed := ( s_nSeed * 1103 + 12345 ) % 1000003
RETURN Int( s_nSeed / 7 ) % n

STATIC FUNCTION RKey( nLen )
   LOCAL c := "", k
   DO WHILE Len( c ) < nLen
      k := Rnd( 6 )
      IF k == 0
         c += Replicate( Chr( 255 ), 1 + Rnd( 3 ) )
      ELSEIF k == 1
         c += Replicate( Chr( 65 + Rnd( 3 ) ), 1 + Rnd( 8 ) )
      ELSEIF k == 2
         c += Space( Rnd( 5 ) )
      ELSE
         c += Chr( 48 + Rnd( 10 ) )
      ENDIF
   ENDDO
RETURN Left( c, Rnd( nLen + 1 ) )

// A file's length and an Adler-32 of its bytes.
STATIC FUNCTION Sum( cFile )
   LOCAL h := FOpen( cFile ), c := Space( 4096 ), n, i, s1 := 1, s2 := 0, nLen := 0
   DO WHILE ( n := FRead( h, @c, 4096 ) ) > 0
      FOR i := 1 TO n
         s1 := ( s1 + Asc( SubStr( c, i, 1 ) ) ) % 65521
         s2 := ( s2 + s1 ) % 65521
      NEXT
      nLen += n
   ENDDO
   FClose( h )
RETURN Str( nLen, 8 ) + Str( s2 * 65536 + s1, 11 )

STATIC PROCEDURE Sums( cStep )
   COMMIT
   ? cStep, "nsx", Sum( "rdd_nsx.nsx" ), "smt", Sum( "rdd_nsx.smt" )
RETURN

// Each order: its name, count and records walked top to bottom (a checksum of their numbers and places).
STATIC PROCEDURE Walk()
   LOCAL i, n, nSum
   FOR i := 1 TO ordCount()
      ordSetFocus( i )
      n := 0
      nSum := 0
      GO TOP
      DO WHILE ! Eof()
         nSum += RecNo() * ( ( n % 13 ) + 1 )
         ++n
         SKIP
      ENDDO
      ? "  ", PadR( ordName( i ), 4 ), Str( ordKeyCount(), 6 ), Str( n, 6 ), Str( nSum, 10 )
   NEXT
RETURN

STATIC PROCEDURE Changes( nOps )
   LOCAL i, k
   FOR i := 1 TO nOps
      k := Rnd( 10 )
      IF k < 3
         APPEND BLANK
         REPLACE C WITH RKey( 30 ), N WITH Rnd( 1000 ) - 500, D WITH SToD( "20210101" ) + Rnd( 50 ), L WITH k == 1
      ELSE
         GO 1 + Rnd( LastRec() )
         DO CASE
         CASE k < 5
            DELETE
         CASE k < 8
            REPLACE C WITH RKey( 30 )
         OTHERWISE
            REPLACE N WITH Rnd( 100000 ) / 100 - 300, D WITH SToD( "20200101" ) + Rnd( 500 )
         ENDCASE
      ENDIF
   NEXT
RETURN

STATIC PROCEDURE Seeks()
   LOCAL x
   ordSetFocus( "TC" )
   ? "  keys"
   FOR EACH x IN { "", "A", "AAA", "B", "0", "9", Chr( 255 ), "ZZZ" }
      ?? " " + Str( iif( dbSeek( x ), RecNo(), 0 ), 5 ) + Str( iif( dbSeek( x, .T. ), RecNo(), 0 ), 5 ) + ;
         Str( iif( dbSeek( x, , .T. ), RecNo(), 0 ), 5 )
   NEXT
   ordSetFocus( "TN" )
   ? "  numbers"
   FOR EACH x IN { 0, -300, 100.5, 700, -1000 }
      ?? " " + Str( iif( dbSeek( x, .T. ), 1, 0 ), 1 ) + Str( RecNo(), 5 ) + Str( iif( Found(), 1, 0 ), 2 )
   NEXT
   ordSetFocus( "TD" )
   ? "  dates"
   FOR EACH x IN { SToD( "20200105" ), SToD( "20200601" ), SToD( "19991231" ), SToD( "20300101" ) }
      ?? " " + Str( iif( dbSeek( x, .T. ), 1, 0 ), 1 ) + Str( RecNo(), 5 )
   NEXT
   ordSetFocus( "TC" )
   ordScope( 0, "1" )
   ordScope( 1, "5" )
   GO TOP
   ? "  scope", Str( ordKeyCount(), 5 ), Str( RecNo(), 5 ), Str( ordKeyNo(), 5 )
   GO BOTTOM
   ?? Str( RecNo(), 5 ), Str( ordKeyNo(), 5 )
   ordScope( 0, NIL )
   ordScope( 1, NIL )
RETURN

PROCEDURE Main()
   LOCAL i, e, a, h, cByte := " "
   AEval( Directory( "rdd_nsx*.*" ), {| f | FErase( f[ 1 ] ) } )
   a := rddList()
   ? "drivers", AScan( a, "DBFNSX" ) > 0, AScan( a, "SIXCDX" ) > 0, AScan( a, "DBFFPT" ) > 0
   rddSetDefault( "DBFNSX" )
   dbCreate( "rdd_nsx", { { "C", "C", 30, 0 }, { "N", "N", 10, 2 }, { "D", "D", 8, 0 }, { "L", "L", 1, 0 }, ;
      { "M", "M", 10, 0 } } )
   h := FOpen( "rdd_nsx.dbf" )
   FRead( h, @cByte, 1 )
   FClose( h )
   USE rdd_nsx EXCLUSIVE
   ? rddName(), dbInfo( DBI_MEMOEXT ), Str( dbInfo( DBI_MEMOBLOCKSIZE ), 4 ), Str( dbInfo( DBI_LOCKSCHEME ), 2 ), ;
      ordBagExt(), Str( Asc( cByte ), 4 )
   FOR i := 1 TO 600
      APPEND BLANK
      REPLACE C WITH RKey( 30 ), N WITH Rnd( 100000 ) / 100 - 300, D WITH SToD( "20200101" ) + Rnd( 500 ), ;
         L WITH Rnd( 2 ) == 1
      IF i % 7 == 0
         REPLACE M WITH iif( i % 2 == 0, Replicate( Chr( 65 + i % 26 ), i % 200 ), ;
            { i, "x" + Str( i, 4 ), SToD( "20240101" ) + i, i % 3 == 0, NIL, i / 8 } )
      ENDIF
   NEXT
   INDEX ON C TAG TC
   INDEX ON N TAG TN DESCENDING
   INDEX ON D TAG TD
   INDEX ON L TAG TL
   INDEX ON Left( C, 4 ) TAG TU UNIQUE
   INDEX ON Upper( C ) TAG TF FOR N > 0
   Sums( "built" )
   Walk()
   Seeks()
   ordDestroy( "TU" )
   ? "removed", Str( ordCount(), 2 )
   Changes( 1500 )
   Sums( "changed" )
   Walk()
   Seeks()
   INDEX ON N TAG TC DESCENDING
   ? "replaced:"
   FOR i := 1 TO ordCount()
      ?? " " + ordName( i )
   NEXT
   ?? ordDescend( "TC" ), IndexKey( 1 )
   INDEX ON C TAG TK CUSTOM
   ? "custom", ordCustom(), Str( ordKeyCount(), 5 )
   FOR i := 1 TO 60
      GO 1 + Rnd( LastRec() )
      ordKeyAdd( "TK" )
   NEXT
   FOR i := 1 TO 20
      GO 1 + Rnd( LastRec() )
      ordKeyDel( "TK" )
   NEXT
   ?? Str( ordKeyCount(), 5 )
   GO 1
   BEGIN SEQUENCE WITH {| x | Break( x ) }
      ordKeyAdd( "TD" )
   RECOVER USING e
      ?? "", e:subSystem, Str( e:subCode, 5 )
   END SEQUENCE
   Sums( "custom" )
   Walk()
   REINDEX
   Sums( "reindex" )
   Walk()
   Changes( 300 )
   PACK
   Sums( "pack" )
   Walk()
   GO TOP
   a := {}
   DO WHILE ! Eof() .AND. Len( a ) < 6
      IF ! Empty( M )
         AAdd( a, ValType( M ) + iif( ValType( M ) == "C", Str( Len( M ), 4 ), "" ) )
      ENDIF
      SKIP
   ENDDO
   ? "memos", Len( a )
   AEval( a, {| x | QQOut( " " + x ) } )
   ZAP
   Sums( "zap" )
   Walk()
   Changes( 40 )
   Sums( "after zap" )
   INDEX ON Replicate( C, 9 ) TAG TW
   ? "long key", Str( Len( ordKeyVal() ), 4 ), Str( dbOrderInfo( DBOI_KEYSIZE ), 4 )
   BEGIN SEQUENCE WITH {| x | Break( x ) }
      INDEX ON "" TAG TE
   RECOVER USING e
      ? "empty key", e:subSystem, Str( e:subCode, 5 ), Str( e:genCode, 3 )
   END SEQUENCE
   CLOSE
   USE rdd_nsx EXCLUSIVE
   ? "opened again", Str( ordCount(), 2 ), ordName( 1 ), ordName( ordCount() )
   CLOSE
   AEval( Directory( "rdd_nsx*.*" ), {| f | FErase( f[ 1 ] ) } )
RETURN

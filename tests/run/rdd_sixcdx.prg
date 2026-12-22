// SIXCDX, SIx's CDX driver (the reference's, docs/rdd.md#drivers): its files byte for byte as the reference writes them
// (a key repeats no byte of the trailing blanks or zeros of the key before it) through builds and thousands of random
// changes, exclusive and shared, of keys ending in blanks and of numbers; a custom tag marked partial too, made empty
// by REINDEX; ordKeyAdd() of an order that is not custom nothing (.F., no error); FoxPro's lock scheme; the production
// file found through SET PATH for a table named without a directory. After each part the index's length and checksum,
// the reference's after the same steps. The files start with "rdd_sixcdx", deleted at the end.
#include "dbinfo.ch"
#include "ord.ch"

REQUEST SIXCDX, DBFCDX

FIELD C, N, D

STATIC s_nSeed := 99

STATIC FUNCTION Rnd( n )
   s_nSeed := ( s_nSeed * 1103 + 12345 ) % 1000003
RETURN Int( s_nSeed / 7 ) % n

STATIC FUNCTION RKey( nLen )
   LOCAL c := "", k
   DO WHILE Len( c ) < nLen
      k := Rnd( 5 )
      IF k == 0
         c += Replicate( Chr( 65 + Rnd( 3 ) ), 1 + Rnd( 8 ) )
      ELSEIF k == 1
         c += Space( 1 + Rnd( 6 ) )
      ELSE
         c += Chr( 48 + Rnd( 10 ) )
      ENDIF
   ENDDO
RETURN Left( c, Rnd( nLen + 1 ) )

// A file's length and an Adler-32 of its bytes.
STATIC FUNCTION Sum( cFile )
   LOCAL h := FOpen( cFile ), c := Space( 65536 ), n, i, s1 := 1, s2 := 0, nLen := 0
   DO WHILE ( n := FRead( h, @c, 65536 ) ) > 0
      FOR i := 1 TO n
         s1 := ( s1 + Asc( SubStr( c, i, 1 ) ) ) % 65521
         s2 := ( s2 + s1 ) % 65521
      NEXT
      nLen += n
   ENDDO
   FClose( h )
RETURN Str( nLen, 9 ) + Str( s2 * 65536 + s1, 11 )

STATIC PROCEDURE Walk()
   LOCAL i, n, nSum
   FOR i := 1 TO ordCount()
      ordSetFocus( i )
      n := 0
      nSum := 0
      GO TOP
      DO WHILE ! Eof()
         nSum += RecNo() * ( ( n % 7 ) + 1 )
         ++n
         SKIP
      ENDDO
      ? "  ", PadR( ordName( i ), 4 ), Str( n, 7 ), Str( nSum, 14 )
   NEXT
RETURN

STATIC PROCEDURE Changes( nOps, lShared )
   LOCAL i, nOp
   FOR i := 1 TO nOps
      nOp := Rnd( 10 )
      IF nOp < 3
         APPEND BLANK
         REPLACE C WITH RKey( 40 ), N WITH Rnd( 1000 ) - 500, D WITH SToD( "20210101" ) + Rnd( 50 )
      ELSE
         GO 1 + Rnd( LastRec() )
         IF ! lShared .OR. RLock()
            IF nOp < 4
               DELETE
            ELSEIF nOp < 7
               REPLACE C WITH RKey( 40 )
            ELSE
               REPLACE N WITH Rnd( 100 ) * 1000, D WITH SToD( "20200101" ) + Rnd( 500 )
            ENDIF
         ENDIF
      ENDIF
      IF lShared
         dbUnlock()
      ENDIF
   NEXT
RETURN

PROCEDURE Main()
   LOCAL i, e
   AEval( Directory( "rdd_sixcdx*.*" ), {| f | FErase( f[ 1 ] ) } )
   rddSetDefault( "SIXCDX" )
   dbCreate( "rdd_sixcdx", { { "C", "C", 40, 0 }, { "N", "N", 10, 0 }, { "D", "D", 8, 0 } } )
   USE rdd_sixcdx EXCLUSIVE
   ? rddName(), Str( dbInfo( DBI_LOCKSCHEME ), 2 ), ordBagExt(), dbInfo( DBI_MEMOEXT )
   FOR i := 1 TO 2000
      APPEND BLANK
      REPLACE C WITH RKey( 40 ), N WITH Rnd( 100 ) * 1000, D WITH SToD( "20200101" ) + Rnd( 500 )
   NEXT
   INDEX ON C TAG TC
   INDEX ON N TAG TN
   INDEX ON D TAG TD DESCENDING
   INDEX ON Left( C, 10 ) TAG TF FOR N > 20000
   COMMIT
   ? "built", Sum( "rdd_sixcdx.cdx" )
   Changes( 2500, .F. )
   Walk()
   CLOSE
   ? "exclusive", Sum( "rdd_sixcdx.cdx" )
   USE rdd_sixcdx SHARED
   Changes( 1000, .T. )
   Walk()
   CLOSE
   ? "shared", Sum( "rdd_sixcdx.cdx" )
   USE rdd_sixcdx EXCLUSIVE
   INDEX ON C TAG TK CUSTOM
   FOR i := 1 TO 50
      GO 1 + Rnd( LastRec() )
      ordKeyAdd( "TK" )
   NEXT
   ? "custom", ordCustom( "TK" ), Str( ordKeyCount( "TK" ), 5 )
   GO 1
   ? "not custom", ordKeyAdd( "TC" ), ordKeyDel( "TC" ), ordCustom( "TC" )
   ordCustom( "TN", , .T. )
   ? "turned on", ordCustom( "TN" )
   COMMIT
   ? "custom", Sum( "rdd_sixcdx.cdx" )
   REINDEX
   COMMIT
   ? "reindex", Str( ordKeyCount( "TK" ), 5 ), Sum( "rdd_sixcdx.cdx" )
   Walk()
   CLOSE
   USE rdd_sixcdx EXCLUSIVE
   ? "opened again", ordCustom( "TK" ), ordCustom( "TN" ), Str( ordCount(), 2 )
   CLOSE
   MakeDir( "rdd_sixcdx_dir" )
   FRename( "rdd_sixcdx.cdx", "rdd_sixcdx_dir/rdd_sixcdx.cdx" )
   SET PATH TO rdd_sixcdx_dir
   USE rdd_sixcdx EXCLUSIVE
   ? "through the path", Str( ordCount(), 2 )
   CLOSE
   USE rdd_sixcdx VIA "DBFCDX" EXCLUSIVE
   ? "DBFCDX", Str( ordCount(), 2 )
   CLOSE
   SET PATH TO
   FErase( "rdd_sixcdx_dir/rdd_sixcdx.cdx" )
   DirRemove( "rdd_sixcdx_dir" )
   AEval( Directory( "rdd_sixcdx*.*" ), {| f | FErase( f[ 1 ] ) } )
RETURN

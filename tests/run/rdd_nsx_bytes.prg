// NSX files byte for byte as the reference's DBFNSX writes them (docs/rdd.md#files): thousands of random changes of
// four tags (keys with runs of a byte, of 0xFF and of blanks; numbers descending; dates; a condition), exclusive, then
// shared under record locks (each change a session: the header's counter as the reference counts it), then a table of
// more than 65,536 records (3-byte record numbers in the leaves) built and changed, records appended past the size
// its leaves were built for. After each part the index's length and checksum, the reference's after the same steps, and
// each order walked. The files start with "rdd_nsx_bytes", deleted at the end.
REQUEST DBFNSX

FIELD C, N, D

STATIC s_nSeed := 777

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

STATIC PROCEDURE Make( nCount, nLen )
   LOCAL i
   dbCreate( "rdd_nsx_bytes", { { "C", "C", nLen, 0 }, { "N", "N", 10, 2 }, { "D", "D", 8, 0 } } )
   USE rdd_nsx_bytes EXCLUSIVE
   FOR i := 1 TO nCount
      APPEND BLANK
      REPLACE C WITH RKey( nLen ), N WITH Rnd( 100000 ) / 100 - 300, D WITH SToD( "20200101" ) + Rnd( 500 )
   NEXT
   INDEX ON C TAG TC
   INDEX ON N TAG TN DESCENDING
   INDEX ON D TAG TD
   INDEX ON Left( C, 5 ) + DToS( D ) TAG TF FOR N > -100
   CLOSE
RETURN

STATIC PROCEDURE Changes( nOps, nLen, lShared )
   LOCAL i, nOp
   FOR i := 1 TO nOps
      nOp := Rnd( 10 )
      IF nOp < 2
         GO 1 + Rnd( LastRec() )
         IF ! lShared .OR. RLock()
            DELETE
            REPLACE C WITH RKey( nLen )
         ENDIF
      ELSEIF nOp < 4
         APPEND BLANK
         REPLACE C WITH RKey( nLen ), N WITH Rnd( 1000 ) - 500, D WITH SToD( "20210101" ) + Rnd( 50 )
      ELSE
         GO 1 + Rnd( LastRec() )
         IF ! lShared .OR. RLock()
            IF Rnd( 2 ) == 0
               REPLACE C WITH RKey( nLen )
            ELSE
               REPLACE N WITH Rnd( 100000 ) / 100 - 300, D WITH SToD( "20200101" ) + Rnd( 500 )
            ENDIF
         ENDIF
      ENDIF
      IF lShared
         dbUnlock()
      ENDIF
   NEXT
RETURN

PROCEDURE Main()
   AEval( Directory( "rdd_nsx_bytes*.*" ), {| f | FErase( f[ 1 ] ) } )
   rddSetDefault( "DBFNSX" )
   Make( 3000, 60 )
   ? "built", Sum( "rdd_nsx_bytes.nsx" )
   USE rdd_nsx_bytes EXCLUSIVE
   Changes( 3000, 60, .F. )
   CLOSE
   ? "exclusive", Sum( "rdd_nsx_bytes.nsx" )
   USE rdd_nsx_bytes SHARED
   Changes( 1500, 60, .T. )
   Walk()
   CLOSE
   ? "shared", Sum( "rdd_nsx_bytes.nsx" )
   Make( 66000, 12 )
   ? "large", Sum( "rdd_nsx_bytes.nsx" )
   USE rdd_nsx_bytes EXCLUSIVE
   Changes( 2000, 12, .F. )
   CLOSE
   ? "large changed", Sum( "rdd_nsx_bytes.nsx" )
   AEval( Directory( "rdd_nsx_bytes*.*" ), {| f | FErase( f[ 1 ] ) } )
RETURN

// SMT memos (SIx's, docs/rdd.md#files) byte for byte as the reference writes them: values of every type (strings
// short and long, integers, numbers with decimals, dates, logicals, arrays nested, NIL) written, replaced, emptied and
// deleted at random, the free runs taken again; PACK and ZAP; a file open shared; blocks of 32 bytes. Then the drivers
// of tables with memos and no orders: DBFSMT, DBFDBT and DBFFPT (their memo files, INDEX ON Operation not supported),
// an SMT table opened by DBFNTX (its memos by its version byte), and values SMT does not hold. After each step the
// memo file's length and checksum, the reference's after the same steps. The files start with "rdd_smt", deleted at
// the end.
#include "dbinfo.ch"
#include "set.ch"

REQUEST DBFNSX, DBFFPT

FIELD C, M

STATIC s_nSeed := 31

STATIC FUNCTION Rnd( n )
   s_nSeed := ( s_nSeed * 1103 + 12345 ) % 1000003
RETURN Int( s_nSeed / 7 ) % n

STATIC FUNCTION RVal()
   LOCAL k := Rnd( 9 )
   DO CASE
   CASE k < 4
      RETURN Replicate( Chr( 65 + Rnd( 26 ) ), Rnd( 300 ) )
   CASE k == 4
      RETURN Int( Rnd( 100000 ) - 50000 )
   CASE k == 5
      RETURN { Int( Rnd( 10 ) ), "x" + Str( Rnd( 99 ), 2 ), .T., NIL, { SToD( "20240101" ) + Rnd( 9 ), {} } }
   CASE k == 6
      RETURN SToD( "20200101" ) + Rnd( 900 )
   CASE k == 7
      RETURN Rnd( 2 ) == 1
   ENDCASE
RETURN ""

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

STATIC PROCEDURE Ops( n, nMax )
   LOCAL i
   FOR i := 1 TO n
      IF LastRec() < nMax .AND. Rnd( 4 ) == 0
         APPEND BLANK
      ELSE
         GO 1 + Rnd( Max( LastRec(), 1 ) )
      ENDIF
      IF ! Eof()
         REPLACE M WITH RVal()
         IF Rnd( 10 ) == 0
            DELETE
         ENDIF
      ENDIF
   NEXT
RETURN

// The memos read back: their types, the strings' lengths, the numbers, the arrays' items.
STATIC PROCEDURE Show( cStep )
   LOCAL v, nSum := 0, cTypes := ""
   GO TOP
   DO WHILE ! Eof()
      v := M
      cTypes += ValType( v )
      DO CASE
      CASE ValType( v ) == "C"
         nSum += Len( v )
      CASE ValType( v ) == "N"
         nSum += v
      CASE ValType( v ) == "A"
         nSum += Len( v ) + v[ 1 ] + Len( v[ 5 ] )
      CASE ValType( v ) == "D"
         nSum += v - SToD( "20200101" )
      ENDCASE
      SKIP
   ENDDO
   ? cStep, Str( LastRec(), 4 ), Str( nSum, 10 ), "smt", Sum( "rdd_smt.smt" )
   ? " ", Left( cTypes, 100 )
RETURN

PROCEDURE Main()
   LOCAL e, a
   AEval( Directory( "rdd_smt*.*" ), {| f | FErase( f[ 1 ] ) } )
   rddSetDefault( "DBFNSX" )
   dbCreate( "rdd_smt", { { "C", "C", 5, 0 }, { "M", "M", 10, 0 } } )
   ? "new", Sum( "rdd_smt.smt" )
   USE rdd_smt EXCLUSIVE
   ? "info", dbInfo( DBI_MEMOEXT ), Str( dbInfo( DBI_MEMOBLOCKSIZE ), 4 ), Str( rddInfo( RDDI_MEMOTYPE ), 2 )
   Ops( 600, 150 )
   Show( "written" )
   GO 3
   a := { 1.5, -2, "text", { "in", .F. } }
   REPLACE M WITH a
   ? "array", M[ 1 ], M[ 2 ], M[ 3 ], M[ 4, 1 ], M[ 4, 2 ], Len( M[ 4 ] )
   REPLACE M WITH 12.25
   ? "number", M, Str( M, 10, 3 )
   REPLACE M WITH ""
   ? "empty", ValType( M ), Len( M )
   BEGIN SEQUENCE WITH {| x | Break( x ) }
      REPLACE M WITH {|| 1 }
   RECOVER USING e
      ? "a codeblock", e:subSystem, Str( e:subCode, 5 ), Str( e:genCode, 3 )
   END SEQUENCE
   PACK
   Show( "pack" )
   Ops( 300, 200 )
   Show( "again" )
   ZAP
   Show( "zap" )
   Ops( 50, 20 )
   Show( "after zap" )
   CLOSE
   USE rdd_smt VIA "DBFNTX" EXCLUSIVE
   ? "by DBFNTX", rddName(), dbInfo( DBI_MEMOEXT )
   GO 2
   ?? "", ValType( M )
   CLOSE
   FErase( "rdd_smt.dbf" )
   FErase( "rdd_smt.smt" )
   SET MBLOCKSIZE TO 32
   dbCreate( "rdd_smt", { { "C", "C", 5, 0 }, { "M", "M", 10, 0 } } )
   SET MBLOCKSIZE TO 64
   USE rdd_smt SHARED
   ? "shared", Str( dbInfo( DBI_MEMOBLOCKSIZE ), 4 ), FLock()
   Ops( 400, 100 )
   Show( "shared" )
   CLOSE
   FErase( "rdd_smt.dbf" )
   FErase( "rdd_smt.smt" )
   FOR EACH a IN { "DBFSMT", "DBFDBT", "DBFFPT" }
      dbCreate( "rdd_smt", { { "C", "C", 5, 0 }, { "M", "M", 10, 0 } }, a )
      USE rdd_smt VIA a EXCLUSIVE
      APPEND BLANK
      REPLACE M WITH "memo of " + a
      ? a, rddName(), dbInfo( DBI_MEMOEXT ), M, ordBagExt()
      BEGIN SEQUENCE WITH {| x | Break( x ) }
         INDEX ON C TAG T
      RECOVER USING e
         ?? "", e:subSystem, Str( e:genCode, 3 )
      END SEQUENCE
      CLOSE
      AEval( Directory( "rdd_smt*.*" ), {| f | FErase( f[ 1 ] ) } )
   NEXT
RETURN

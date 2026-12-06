// What xbase's DBFNDX answers where Clipper 5.3's gives NIL or never returns (docs/rdd.md, Orders): counts and
// positions (Clipper's ordKeyCount() does not return), key values, scopes, ordSkipUnique(), SET DESCENDING, the
// orders' information; and its errors where Clipper's ends the program: a logical key. The files start with "rni",
// deleted at the end.
#include "dbinfo.ch"
#include "ord.ch"

REQUEST DBFNDX

FIELD NAME, NUM, DT, LG

PROCEDURE Main()
   LOCAL i, n := 0
   rddSetDefault( "DBFNDX" )
   dbCreate( "rnit", { { "NAME", "C", 6, 0 }, { "NUM", "N", 8, 2 }, { "DT", "D", 8, 0 }, { "LG", "L", 1, 0 } } )
   USE rnit EXCLUSIVE
   FOR i := 1 TO 20
      APPEND BLANK
      REPLACE NAME WITH Chr( 65 + i % 6 ) + Str( i, 2 ), NUM WITH ( i * 7 ) % 9 - 4 + ( i % 2 ) / 4, LG WITH i % 3 == 0
      IF i % 5 != 0
         REPLACE DT WITH CToD( "03/01/2004" ) + i % 7
      ENDIF
   NEXT
   INDEX ON NUM TO rnin
   ? IndexExt(), ordBagExt(), dbOrderInfo( DBOI_BAGEXT ), ordName(), ordKey(), ordFor(), ordIsUnique(), ordDescend()
   ? dbOrderInfo( DBOI_KEYTYPE ), dbOrderInfo( DBOI_KEYSIZE ), dbOrderInfo( DBOI_KEYDEC ), dbOrderInfo( DBOI_ISCOND )
   ? ordKeyCount(), ordKeyNo()
   SEEK 0.25
   ? RecNo(), NUM, ordKeyNo(), ordKeyVal()
   ordKeyGoto( 7 )
   ? RecNo(), NUM, ordKeyNo()
   ordScope( 0, -1 )
   ordScope( 1, 2 )
   ? ordKeyCount(), Walk()
   ordScope( 2 )
   GO TOP
   ordSkipUnique()
   ? RecNo(), NUM
   ordSkipUnique()
   ? RecNo(), NUM
   SET DESCENDING ON
   ? ordDescend(), Walk()
   SET DESCENDING OFF
   ? ordDescend(), Walk()

   INDEX ON DT TO rnid
   GO TOP
   ? RecNo(), DT, ordKeyVal(), dbOrderInfo( DBOI_KEYTYPE ), dbOrderInfo( DBOI_KEYSIZE )
   SEEK CToD( "03/04/2004" )
   ? Found(), RecNo(), ordKeyNo(), ordKeyCount()

   INDEX ON NAME TO rnic EVAL ( n++, .T. ) EVERY 5 UNIQUE
   ? n, ordIsUnique(), ordKeyCount(), dbOrderInfo( DBOI_KEYTYPE ), dbOrderInfo( DBOI_KEYSIZE )
   GO BOTTOM
   ? RecNo(), NAME, ordKeyVal()
   INDEX ON NAME TO rnic2 CUSTOM ADDITIVE
   ? ordCount(), dbOrderInfo( DBOI_CUSTOM ), ordKeyCount()
   ordCondSet( , , , , , , , , , , , , , .T. )
   SET ORDER TO 1
   ordCreate( "rnic3", , "NUM", {|| NUM } )
   ? ordCount(), ordKey(), ordKeyCount(), Walk()

   Try( {|| ordCreate( "rnil", , "LG", {|| LG } ) }, "logical key" )
   Try( {|| ordKeyAdd() }, "ordKeyAdd" )
   CLOSE ALL
   AEval( Directory( "rni*.*" ), {| a | FErase( a[ 1 ] ) } )
RETURN

STATIC FUNCTION Walk()
   LOCAL c := ""
   GO TOP
   DO WHILE !Eof()
      c += LTrim( Str( RecNo() ) ) + " "
      SKIP
   ENDDO
RETURN c

STATIC PROCEDURE Try( bDo, cWhat )
   LOCAL bError := ErrorBlock( {| e | Break( e ) } ), e
   BEGIN SEQUENCE
      Eval( bDo )
      ? cWhat + ": no error"
   RECOVER USING e
      ? cWhat + ": " + e:subsystem + "/" + LTrim( Str( e:subCode ) ) + " " + e:description
   END SEQUENCE
   ErrorBlock( bError )
RETURN

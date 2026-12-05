// dbOrderInfo(), custom orders (INDEX ON ... CUSTOM, ordKeyAdd(), ordKeyDel(), DBOI_CUSTOM) and _dtxCondSet(): what
// the reference gives with DBFCDX, but where docs/rdd.md says otherwise (NTX answers every code as CDX does, and keeps
// no custom order; handles and paths are the runtime's own; extensions in lower case). Clipper-compatible, so that its
// run can be compared line by line.
#include "ord.ch"

#xcommand TRY <x> => BEGIN SEQUENCE ; <x> ; END SEQUENCE

FIELD NAME, N

REQUEST DBFCDX

PROCEDURE Main()
   ErrorBlock( {| e | ShowErr( e ) } )
   Info( "DBFCDX" )
   Info( "DBFNTX" )
   Custom()
   CondSet()
   FErase( "rddo1.dbf" )
   FErase( "rddo1.cdx" )
   FErase( "rddo1n.ntx" )
   FErase( "rddo1a.ntx" )
   FErase( "rddo2.dbf" )
   FErase( "rddo2.cdx" )
   FErase( "rddo3.dbf" )
   FErase( "rddo3n.ntx" )
RETURN

STATIC PROCEDURE Fill( cRdd, cFile )
   LOCAL i
   dbCreate( cFile, { { "NAME", "C", 10, 0 }, { "N", "N", 5, 1 } }, cRdd )
   USE ( cFile ) VIA cRdd
   FOR i := 1 TO 6
      APPEND BLANK
      REPLACE NAME WITH Chr( 70 - i ), N WITH i * 1.5
   NEXT
RETURN

STATIC PROCEDURE Info( cRdd )
   LOCAL i, x
   TRY dbOrderInfo( DBOI_NAME )
   Fill( cRdd, "rddo1" )
   IF cRdd == "DBFCDX"
      INDEX ON NAME TAG nm FOR N > 2
      INDEX ON N TAG nn UNIQUE ADDITIVE
   ELSE
      INDEX ON NAME TO rddo1n FOR N > 2
      INDEX ON N TO rddo1a UNIQUE ADDITIVE
      SET INDEX TO rddo1n, rddo1a
   ENDIF
   SET ORDER TO 1
   GO 3
   ? cRdd
   FOR i := 1 TO 64
      IF i == DBOI_SKIPUNIQUE .OR. i == DBOI_SCOPETOPCLEAR .OR. i == DBOI_SCOPEBOTTOMCLEAR
         LOOP
      ENDIF
      BEGIN SEQUENCE
         x := dbOrderInfo( i )
         IF i == DBOI_FILEHANDLE
            x := ( x >= 0 )
         ELSEIF i == DBOI_BAGEXT .OR. i == DBOI_FULLPATH
            x := Upper( Right( x, 4 ) )
         ELSEIF i == DBOI_SETCODEBLOCK
            x := Eval( x )
         ENDIF
         IF x != NIL
            ? "info", i, x
         ENDIF
      END SEQUENCE
   NEXT
   ? "named", dbOrderInfo( DBOI_NAME, , 2 ), dbOrderInfo( DBOI_EXPRESSION, , 2 ), dbOrderInfo( DBOI_KEYTYPE, , 2 ), ;
     dbOrderInfo( DBOI_KEYSIZE, , 2 ), dbOrderInfo( DBOI_KEYDEC, , 2 ), dbOrderInfo( DBOI_UNIQUE, , 2 ), ;
     dbOrderInfo( DBOI_NUMBER, , 2 ), dbOrderInfo( DBOI_KEYCOUNT, , 2 ), dbOrderInfo( DBOI_NAME, , 9 )
   ? "scope", dbOrderInfo( DBOI_SCOPETOP, , , "C" ), dbOrderInfo( DBOI_SCOPEBOTTOM, , , "D" ), ;
     dbOrderInfo( DBOI_SCOPETOP ), ordKeyCount(), dbOrderInfo( DBOI_SCOPETOPCLEAR ), ;
     dbOrderInfo( DBOI_SCOPEBOTTOMCLEAR ), dbOrderInfo( DBOI_SCOPETOP ), ordKeyCount()
   GO TOP
   ? "skip unique", RecNo(), dbOrderInfo( DBOI_SKIPUNIQUE ), RecNo(), dbOrderInfo( DBOI_SKIPUNIQUE, , , -1 ), RecNo()
   ? "settings", dbOrderInfo( DBOI_STRICTREAD, , , .T. ), Set( 43 ), dbOrderInfo( DBOI_AUTOORDER ), ;
     dbOrderInfo( DBOI_STRICTREAD, , , .F. )
   SET ORDER TO 0
   ? "no order", dbOrderInfo( DBOI_NAME ), dbOrderInfo( DBOI_POSITION ), dbOrderInfo( DBOI_RECNO ), ;
     dbOrderInfo( DBOI_NUMBER ), dbOrderInfo( DBOI_BAGNAME ), dbOrderInfo( DBOI_ISCOND ), dbOrderInfo( DBOI_ORDERCOUNT )
   TRY dbOrderInfo()
   TRY dbOrderInfo( "x" )
   CLOSE
RETURN

STATIC FUNCTION Keys()
   LOCAL c := ""
   GO TOP
   DO WHILE ! Eof()
      c += LTrim( Str( RecNo() ) ) + " "
      SKIP
   ENDDO
RETURN c

// A custom order starts empty, takes the keys the program adds and drops, is kept by no change of a record, is filled
// by REINDEX as any other, and stays custom in its file; an order made custom (or standard) is so in its file at once.
STATIC PROCEDURE Custom()
   Fill( "DBFCDX", "rddo2" )
   INDEX ON NAME TAG nm
   INDEX ON NAME TAG cu FOR N > 3 CUSTOM
   ? "custom", ordKeyCount(), dbOrderInfo( DBOI_CUSTOM ), dbOrderInfo( DBOI_CUSTOM, , "NM" )
   GO 2
   ? "for", ordKeyAdd(), ordKeyCount()
   GO 4
   ? "add", ordKeyAdd(), ordKeyAdd(), ordKeyCount()
   GO 5
   ? "value", ordKeyAdd( , , "QQ" ), ordKeyAdd( , , 5 ), ordKeyAdd(), ordKeyCount(), Keys()
   GO 5
   ? "del", ordKeyDel( , , "QQ" ), ordKeyDel( , , "ZZ" ), ordKeyCount(), Keys()
   GO 4
   REPLACE NAME WITH "AAA"
   ? "kept", ordKeyCount(), Keys()
   GO 3
   REPLACE NAME WITH "C"
   SET ORDER TO TAG nm
   GO 6
   ? "by name", ordKeyAdd( "CU" ), dbOrderInfo( DBOI_KEYCOUNT, , "CU" ), dbOrderInfo( DBOI_KEYADD, , "CU", "ZZ" ), ;
     dbOrderInfo( DBOI_KEYCOUNT, , "CU" ), dbOrderInfo( DBOI_KEYDELETE, , "CU", "ZZ" ), ;
     dbOrderInfo( DBOI_KEYCOUNT, , "CU" )
   TRY ordKeyAdd()
   TRY ordKeyDel( "NM" )
   ? "of none", ordKeyAdd( 9 ), ordKeyDel( "XX" )
   SET ORDER TO TAG cu
   GO BOTTOM
   SKIP
   ? "at the end", ordKeyAdd(), ordKeyDel()
   SET ORDER TO 0
   GO 1
   ? "no order", ordKeyAdd()
   ? "turned", dbOrderInfo( DBOI_CUSTOM, , "NM", .T. ), dbOrderInfo( DBOI_CUSTOM, , "NM" ), ;
     dbOrderInfo( DBOI_CUSTOM, , "NM", .F. ), dbOrderInfo( DBOI_CUSTOM, , "NM" )
   REINDEX
   SET ORDER TO TAG cu
   ? "reindex", ordKeyCount(), dbOrderInfo( DBOI_CUSTOM ), Keys()
   CLOSE
   USE rddo2 VIA "DBFCDX"
   SET ORDER TO TAG cu
   ? "opened again", ordKeyCount(), dbOrderInfo( DBOI_CUSTOM )
   ? "made custom", dbOrderInfo( DBOI_CUSTOM, , "NM", .T. ), dbOrderInfo( DBOI_CUSTOM, , "NM" )
   GO 1
   REPLACE NAME WITH "ZZZ"
   CLOSE
   USE rddo2 VIA "DBFCDX"
   SET ORDER TO TAG nm
   ? "custom when opened", dbOrderInfo( DBOI_CUSTOM ), ordKeyCount(), Keys()
   ? "made standard", dbOrderInfo( DBOI_CUSTOM, , , .F. ), dbOrderInfo( DBOI_CUSTOM )
   CLOSE
   USE rddo2 VIA "DBFCDX"
   SET ORDER TO TAG nm
   ? "standard when opened", dbOrderInfo( DBOI_CUSTOM ), ordKeyCount()
   CLOSE
   Fill( "DBFNTX", "rddo3" )
   INDEX ON NAME TO rddo3n CUSTOM
   ? "ntx", ordKeyCount(), dbOrderInfo( DBOI_CUSTOM ), dbOrderInfo( DBOI_CUSTOM, , , .T. ), dbOrderInfo( DBOI_CUSTOM )
   TRY ordKeyAdd()
   CLOSE
RETURN

// _dtxCondSet( cFor, bFor ): the FOR condition of the next order made; DBOI_KEYSINCLUDED counts the keys an order being
// made took so far.
STATIC PROCEDURE CondSet()
   LOCAL aSeen := {}
   Fill( "DBFNTX", "rddo3" )
   ? "dtx", _dtxCondSet( "N > 5", {|| N > 5 } )
   dbCreateIndex( "rddo3n", "NAME", {|| NAME } )
   ? "for", ordFor(), ordKeyCount()
   INDEX ON NAME TO rddo3n EVAL {|| AAdd( aSeen, dbOrderInfo( DBOI_KEYSINCLUDED ) ), .T. } EVERY 2
   ? "included", Len( aSeen ), aSeen[ 1 ], aSeen[ 2 ], aSeen[ 3 ], dbOrderInfo( DBOI_KEYSINCLUDED )
   CLOSE
RETURN

STATIC FUNCTION ShowErr( e )
   ? "error", e:subsystem, e:subcode, e:genCode, e:description
   BREAK
RETURN NIL

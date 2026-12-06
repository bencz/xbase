// The DBFNDX driver as Clipper 5.3's behaves (this program's output is Clipper's): a dBASE III table with a memo,
// NDX orders on character, number and date keys (empty dates, equal keys), navigation, SEEK of each type with and
// without SOFTSEEK, keys changed and records appended with orders open, UNIQUE, PACK, ZAP, shared access, and the
// errors of what an NDX order cannot have: a FOR condition, a WHILE, NEXT, RECORD or REST scope, DESCENDING, and a
// SEEK of another type than the key's. The files start with "rnx", deleted at the end.
REQUEST DBFNDX

FIELD NAME, NUM, DT, NOTE

PROCEDURE Main()
   LOCAL i
   rddSetDefault( "DBFNDX" )
   Say( rddSetDefault() )
   dbCreate( "rnxt", { { "NAME", "C", 10, 0 }, { "NUM", "N", 8, 2 }, { "DT", "D", 8, 0 }, { "NOTE", "M", 10, 0 } } )
   USE rnxt EXCLUSIVE
   Say( rddName() + " " + Str( Header() ) + Str( RecSize() ) )
   FOR i := 1 TO 30
      APPEND BLANK
      REPLACE NAME WITH Chr( 65 + ( i * 7 ) % 9 ) + Str( i % 4, 1 ), NUM WITH ( i * 37 ) % 23 - 11 + i / 4
      IF i % 6 != 0
         REPLACE DT WITH CToD( "01/01/2000" ) + ( i * 13 ) % 10
      ENDIF
      IF i % 5 == 0
         REPLACE NOTE WITH "note of " + Str( i, 2 )
      ENDIF
   NEXT
   INDEX ON NAME TO rnxc
   INDEX ON NUM TO rnxn
   INDEX ON DT TO rnxd
   CLOSE ALL
   Say( "version " + Str( Asc( Bytes( "rnxt.dbf", 1 ) ) ) )

   USE rnxt INDEX rnxc, rnxn, rnxd EXCLUSIVE
   Say( "orders " + Str( IndexOrd() ) + " " + IndexKey( 1 ) + " " + IndexKey( 2 ) + " " + IndexKey( 3 ) + " " + ;
        ordName( 2 ) )
   Walk( "by name" )
   SEEK "C"
   Say( "seek C " + Found2() )
   SEEK "C2"
   Say( "seek C2 " + Found2() )
   SEEK "Z"
   Say( "seek Z " + Found2() )
   SET SOFTSEEK ON
   SEEK "D5"
   Say( "soft D5 " + Found2() )
   SEEK "Z"
   Say( "soft Z " + Found2() )
   SET SOFTSEEK OFF
   GO BOTTOM
   Say( "bottom " + Found2() )
   SKIP
   Say( "past " + Found2() )
   SKIP -1
   Say( "back " + Found2() )
   GO TOP
   SKIP -1
   Say( "before " + Found2() )

   SET ORDER TO 2
   Walk( "by number" )
   SEEK -8.75
   Say( "seek -8.75 " + Found2() )
   SEEK 13 / 4
   Say( "seek 3.25 " + Found2() )
   SEEK 0.1
   Say( "seek 0.1 " + Found2() )
   SET SOFTSEEK ON
   SEEK 0.1
   Say( "soft 0.1 " + Found2() )
   SEEK 1000
   Say( "soft 1000 " + Found2() )
   SET SOFTSEEK OFF

   SET ORDER TO 3
   Walk( "by date" )
   SEEK CToD( "01/04/2000" )
   Say( "seek date " + Found2() )
   SEEK CToD( "" )
   Say( "seek empty " + Found2() )

   SET ORDER TO 1
   GO 7
   REPLACE NAME WITH "A9"
   SKIP
   Say( "after change " + Found2() )
   GO 8
   REPLACE NAME WITH "J0", NUM WITH 99, DT WITH CToD( "12/31/1999" )
   APPEND BLANK
   REPLACE NAME WITH "B1", NUM WITH -50, NOTE WITH "appended"
   Walk( "changed" )
   SET ORDER TO 2
   Walk( "changed by number" )
   SET ORDER TO 3
   Walk( "changed by date" )
   FOR i := 1 TO 31 STEP 4
      GO i
      DELETE
   NEXT
   PACK
   SET ORDER TO 1
   Walk( "packed" )
   SET ORDER TO 2
   Walk( "packed by number" )
   CLOSE ALL

   USE rnxt EXCLUSIVE
   SET UNIQUE ON
   INDEX ON Left( NAME, 1 ) TO rnxu
   SET UNIQUE OFF
   Walk( "unique" )
   CLOSE ALL

   USE rnxt INDEX rnxc, rnxn SHARED
   GO TOP
   Say( "shared " + Found2() + iif( RLock(), " locked", " not locked" ) )
   REPLACE NAME WITH "A0"
   dbUnlock()
   APPEND BLANK
   REPLACE NAME WITH "C7", NUM WITH 7
   dbUnlock()
   Walk( "shared" )
   CLOSE ALL

   USE rnxt INDEX rnxc EXCLUSIVE
   Try( {|| dbSeek( 5 ) }, "seek a number" )
   Try( {|| dbSeek( Date() ) }, "seek a date" )
   Errors()
   CLOSE ALL
   USE rnxt INDEX rnxc EXCLUSIVE
   ZAP
   Say( "zapped " + Str( LastRec() ) + iif( Eof(), " eof", "" ) )
   APPEND BLANK
   REPLACE NAME WITH "Q1"
   Walk( "after zap" )
   CLOSE ALL
   AEval( { "rnxt.dbf", "rnxt.dbt", "rnxc.ndx", "rnxn.ndx", "rnxd.ndx", "rnxu.ndx", "rnxe.ndx" }, {| c | FErase( c ) } )
RETURN

// What an NDX order cannot have.
STATIC PROCEDURE Errors()
   Try( {|| ordCondSet( "NUM > 0", {|| NUM > 0 } ), ordCreate( "rnxe", , "NUM", {|| NUM } ) }, "for" )
   Try( {|| ordCondSet( , , , {|| NUM > 0 }, , , RecNo() ), ordCreate( "rnxe", , "NUM", {|| NUM } ) }, "while" )
   Try( {|| ordCondSet( , , , , , , RecNo(), 5 ), ordCreate( "rnxe", , "NUM", {|| NUM } ) }, "next" )
   Try( {|| ordCondSet( , , , , , , RecNo(), , 3 ), ordCreate( "rnxe", , "NUM", {|| NUM } ) }, "record" )
   Try( {|| ordCondSet( , , , , , , RecNo(), , , .T. ), ordCreate( "rnxe", , "NUM", {|| NUM } ) }, "rest" )
   Try( {|| ordCondSet( , , , , , , , , , , .T. ), ordCreate( "rnxe", , "NUM", {|| NUM } ) }, "descending" )
RETURN

STATIC PROCEDURE Try( bDo, cWhat )
   LOCAL bError := ErrorBlock( {| e | Say( cWhat + ": " + e:subsystem + "/" + LTrim( Str( e:subCode ) ) + " " + ;
                                           LTrim( Str( e:genCode ) ) + " " + e:description ), Break( e ) } )
   BEGIN SEQUENCE
      Eval( bDo )
      Say( cWhat + ": no error" )
   END SEQUENCE
   ErrorBlock( bError )
RETURN

STATIC PROCEDURE Walk( cTitle )
   LOCAL c := ""
   GO TOP
   DO WHILE !Eof()
      c += LTrim( Str( RecNo() ) ) + " "
      SKIP
   ENDDO
   Say( cTitle + ": " + c )
RETURN

STATIC FUNCTION Found2()
RETURN iif( Found(), "T", "F" ) + Str( RecNo(), 3 ) + iif( Eof(), " eof", "" ) + iif( Bof(), " bof", "" ) + " " + ;
       NAME + Str( NUM, 7, 2 ) + " " + DToC( DT ) + " " + Trim( NOTE )

STATIC PROCEDURE Say( c )
   OutStd( c + Chr( 10 ) )
RETURN

// The first n bytes of a file.
STATIC FUNCTION Bytes( cFile, n )
   LOCAL h := FOpen( cFile ), c
   c := Space( n )
   FRead( h, @c, n )
   FClose( h )
RETURN c

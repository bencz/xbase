// SET DESCENDING and ordDescend( , , lDescend ): an ascending order turned walks, seeks, counts and scopes exactly as
// an order built DESCENDING on the same key does (unique keys: equal keys aside), NTX, CDX, NSX and SIx's CDX, at every
// place; the turn is the area's, not the file's (the order opened again walks as built). Then Clipper's example (CDX
// tags).
#include "ord.ch"

FIELD NAME, N

PROCEDURE Main()
   LOCAL cRdd
   FOR EACH cRdd IN { "DBFNTX", "DBFCDX", "DBFNSX", "SIXCDX" }
      Compare( cRdd )
   NEXT
   Example()
   FErase( "rdddesc.dbf" )
   FErase( "rdddesc_a.ntx" )
   FErase( "rdddesc_d.ntx" )
   FErase( "rdddesc.cdx" )
   FErase( "rdddesc2.dbf" )
   FErase( "rdddesc2.cdx" )
RETURN

// The same walk of the turned order (1) and the descending one (2): what each step gives.
STATIC FUNCTION Walk( nOrder, bSteps )
   LOCAL cOut := ""
   ordSetFocus( nOrder )
   Eval( bSteps, {| c | cOut += c + " " } )
RETURN cOut

STATIC PROCEDURE Check( cWhat, bSteps )
   LOCAL c1 := Walk( 1, bSteps ), c2 := Walk( 2, bSteps )
   ? cWhat, iif( c1 == c2, "same", "DIFFERENT" ), c1
   IF !( c1 == c2 )
      ? "  descending:", c2
   ENDIF
RETURN

STATIC PROCEDURE Backward( b )
   GO BOTTOM
   DO WHILE ! Bof()
      Eval( b, Here() )
      SKIP -1
   ENDDO
   Eval( b, Here() )
RETURN

STATIC FUNCTION Here()
RETURN LTrim( Str( RecNo() ) ) + iif( Eof(), "E", "" ) + iif( Bof(), "B", "" ) + iif( Found(), "F", "" )

STATIC PROCEDURE Compare( cRdd )
   LOCAL n, aKeys := { "M", "C", "X", "A", "Q", "F", "K", "T", "B", "W" }
   dbCreate( "rdddesc", { { "NAME", "C", 4, 0 }, { "N", "N", 3, 0 } }, cRdd )
   USE rdddesc VIA cRdd EXCLUSIVE
   FOR n := 1 TO Len( aKeys )
      APPEND BLANK
      REPLACE NAME WITH aKeys[ n ], N WITH n
   NEXT
   IF cRdd == "DBFNTX"
      INDEX ON NAME TO rdddesc_a
      INDEX ON NAME TO rdddesc_d DESCENDING ADDITIVE
      SET INDEX TO rdddesc_a, rdddesc_d
   ELSE
      INDEX ON NAME TAG asc
      INDEX ON NAME TAG desc DESCENDING
   ENDIF
   ? cRdd, ordDescend( 1 ), ordDescend( 2 )
   SET ORDER TO 1
   ? "turn", ordDescend( , , .T. ), ordDescend( 1 ), dbOrderInfo( DBOI_ISDESC )
   Check( "top to bottom", {| b | dbGoTop(), dbEval( {|| Eval( b, Here() ) } ) } )
   Check( "bottom to top", {| b | Backward( b ) } )
   Check( "seek", {| b | AEval( { "Q", "A", "W", "X", "N", "D", "Z", "0", "" }, ;
                  {| k | dbSeek( k ), Eval( b, k + "=" + Here() ) } ) } )
   Check( "soft seek", {| b | AEval( { "N", "D", "Z", "0", "R" }, ;
                       {| k | dbSeek( k, .T. ), Eval( b, k + "=" + Here() ) } ) } )
   Check( "seek last", {| b | AEval( { "N", "D", "Q" }, ;
                       {| k | dbSeek( k, .T., .T. ), Eval( b, k + "=" + Here() ) } ) } )
   Check( "key numbers", {| b | dbGoTop(), dbEval( {|| Eval( b, Str( ordKeyNo(), 2 ) ) } ) } )
   Check( "key goto", {| b | AEval( { 1, 4, 10, 11, 0 }, ;
                      {| k | ordKeyGoto( k ), Eval( b, Here() ) } ) } )
   Check( "count", {| b | Eval( b, Str( ordKeyCount(), 2 ) ) } )
   Check( "scope", {| b | ordScope( TOPSCOPE, "T" ), ordScope( BOTTOMSCOPE, "C" ), ;
                  Eval( b, Str( ordKeyCount(), 2 ) ), dbGoTop(), ;
                  dbEval( {|| Eval( b, Here() + "/" + LTrim( Str( ordKeyNo() ) ) ) } ), ;
                  dbGoBottom(), Eval( b, Here() ), dbSkip(), Eval( b, Here() ), ;
                  ordKeyGoto( 2 ), Eval( b, Here() ), ;
                  dbSeek( "X" ), Eval( b, "X=" + Here() ), dbSeek( "X", .T. ), Eval( b, "X~" + Here() ), ;
                  dbSeek( "A", .T. ), Eval( b, "A~" + Here() ), ;
                  ordScope( TOPSCOPE, NIL ), ordScope( BOTTOMSCOPE, NIL ) } )
   Check( "top only", {| b | ordScope( TOPSCOPE, "M" ), Eval( b, Str( ordKeyCount(), 2 ) ), dbGoTop(), ;
                      dbEval( {|| Eval( b, Here() + "/" + LTrim( Str( ordKeyNo() ) ) ) } ), dbGoBottom(), ;
                      Eval( b, Here() ), ordKeyGoto( 3 ), Eval( b, Here() ), ordScope( TOPSCOPE, NIL ) } )
   Check( "bottom only", {| b | ordScope( BOTTOMSCOPE, "M" ), Eval( b, Str( ordKeyCount(), 2 ) ), dbGoTop(), ;
                         dbEval( {|| Eval( b, Here() + "/" + LTrim( Str( ordKeyNo() ) ) ) } ), dbGoBottom(), ;
                         Eval( b, Here() ), ordKeyGoto( 2 ), Eval( b, Here() ), ordScope( BOTTOMSCOPE, NIL ) } )
   Check( "empty scope", {| b | ordScope( TOPSCOPE, "O" ), ordScope( BOTTOMSCOPE, "N" ), ;
                         Eval( b, Str( ordKeyCount(), 2 ) ), dbGoTop(), Eval( b, Here() ), dbGoBottom(), ;
                         Eval( b, Here() ), ordKeyGoto( 1 ), Eval( b, Here() ), dbGoto( 1 ), ;
                         Eval( b, Str( ordKeyNo(), 2 ) ), ordScope( TOPSCOPE, NIL ), ordScope( BOTTOMSCOPE, NIL ) } )
   Check( "skip unique", {| b | dbGoTop(), ordSkipUnique(), Eval( b, Here() ), ordSkipUnique( -1 ), ;
                         Eval( b, Here() ), ordSkipUnique( -1 ), Eval( b, Here() ) } )
   Check( "change", {| b | dbGoto( 5 ), Eval( b, ordKeyVal() ), dbGoTop(), Eval( b, Here() ) } )
   SET ORDER TO 1
   dbGoto( 5 )
   REPLACE NAME WITH "Z"
   GO TOP
   ? "after a change", RecNo(), ordKeyNo()
   REPLACE NAME WITH "Q"
   SET DESCENDING OFF
   GO TOP
   ? "turned back", RecNo(), ordDescend()
   SET DESCENDING ( .T. )
   CLOSE
   USE rdddesc VIA cRdd
   IF cRdd == "DBFNTX"
      SET INDEX TO rdddesc_a
   ENDIF
   SET ORDER TO 1
   GO TOP
   ? "opened again", ordDescend(), RecNo()
   CLOSE
RETURN

// Clipper's example: every order ascending and descending at will.
STATIC PROCEDURE Example()
   dbCreate( "rdddesc2", { { "LAST", "C", 8, 0 }, { "FIRST", "C", 8, 0 } }, "DBFCDX" )
   USE rdddesc2 VIA "DBFCDX"
   APPEND BLANK
   REPLACE FIELD->LAST WITH "Brown", FIELD->FIRST WITH "Zoe"
   APPEND BLANK
   REPLACE FIELD->LAST WITH "Adams", FIELD->FIRST WITH "Yan"
   APPEND BLANK
   REPLACE FIELD->LAST WITH "Clark", FIELD->FIRST WITH "Al"
   INDEX ON FIELD->LAST TAG Last
   INDEX ON FIELD->FIRST TAG First DESCENDING
   SET ORDER TO TAG Last
   SET DESCENDING ON
   GO TOP
   ? "last, descending", FIELD->LAST
   SET ORDER TO TAG First
   SET DESCENDING OFF
   GO TOP
   ? "first, ascending", FIELD->FIRST, dbOrderInfo( DBOI_ISDESC, , "FIRST" ), dbOrderInfo( DBOI_ISDESC, , "LAST" )
   ? "turned by number", dbOrderInfo( DBOI_ISDESC, , 1, .F. ), ordDescend( "LAST" )
   ? "no order", ordDescend( 0, , .T. ), ordDescend( 5, , .T. )
   CLOSE
RETURN

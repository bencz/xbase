// How changes keep an order, SIx 3's sx_Thermometer() (docs/rdd.md#six-functions): 1 fully, 2 an order lacking
// records (built with NEXT, read so from its CDX file again, chilled or custom since), 3 chilled (sx_Chill(): a change
// moves the entry a record has and gives none to a record without one, an appended record too), 4 frozen (sx_Freeze(),
// a custom order); sx_Warm() ends the chill (changes give entries again), ordCustom( .F. ) a freeze, a build ends
// both; a custom order is not chilled, NTX keeps no custom order. Then what an EVAL block of INDEX ON, REINDEX and PACK
// sees of the order being made (sx_IsReindex, sx_Step, sx_KeysIncluded, sx_I_IndexName, sx_I_TagName), and sx_Step()
// of a pending ordCondSet(); a record whose change is not written yet when its order is chilled keeps that change's
// entry. Where xbase differs from the reference on purpose: a chilled order keeps its entries as SIx's does (the
// reference's only notes the mode), and a frozen one is thawed by ordCustom( .F. ).
REQUEST DBFCDX

FIELD NAME, N

MEMVAR aSeen

PROCEDURE Main()
   PUBLIC aSeen := {}
   Modes( "DBFCDX" )
   Modes( "DBFNTX" )
   Building()
   AEval( Directory( "sixm*.*" ), {| a | FErase( a[ 1 ] ) } )
RETURN

STATIC PROCEDURE Fill( cDriver, nRecords )
   LOCAL i
   AEval( Directory( "sixm*.*" ), {| a | FErase( a[ 1 ] ) } )
   dbCreate( "sixm", { { "NAME", "C", 4, 0 }, { "N", "N", 3, 0 } }, cDriver )
   USE sixm VIA cDriver EXCLUSIVE
   FOR i := 1 TO nRecords
      APPEND BLANK
      REPLACE NAME WITH Chr( 64 + i ), N WITH i
   NEXT
RETURN

// The keys of an order, in its order.
STATIC FUNCTION Keys( cOrder )
   LOCAL cKeys := "", cWas := ordSetFocus( cOrder ), nRecord := RecNo()
   GO TOP
   DO WHILE ! Eof()
      cKeys += Trim( NAME ) + " "
      SKIP
   ENDDO
   ordSetFocus( cWas )
   GO nRecord
RETURN cKeys

STATIC PROCEDURE Modes( cDriver )
   LOCAL cName := IIf( cDriver == "DBFCDX", "NAME", "SIXMN" ), cNum := IIf( cDriver == "DBFCDX", "NUM", "SIXMU" )
   Fill( cDriver, 6 )
   ? cDriver
   IF cDriver == "DBFCDX"
      INDEX ON NAME TAG NAME TO sixmc
      INDEX ON N TAG NUM TO sixmc ADDITIVE
   ELSE
      INDEX ON NAME TO sixmn
      INDEX ON N TO sixmu ADDITIVE
   ENDIF
   ? "full", sx_Thermometer( cName ), sx_Thermometer( cNum ), sx_Warm( cName ), sx_Thermometer( cName )
   ? "chill", sx_Chill( cName ), sx_Thermometer( cName ), sx_Chill( cName ), sx_Thermometer( cNum )
   GO 2
   REPLACE NAME WITH "Z"
   ? "moved", Keys( cName )
   APPEND BLANK
   REPLACE NAME WITH "B2", N WITH 7
   ? "appended", Keys( cName ), "/", sx_KeyCount( cName ), sx_KeyCount( cNum )
   REPLACE NAME WITH "C2"
   GO 7
   REPLACE NAME WITH "C3"
   ? "no entry", Keys( cName ), "/", sx_KeyCount( cName )
   ? "warm", sx_Warm( cName ), sx_Thermometer( cName )
   APPEND BLANK
   REPLACE NAME WITH "B4", N WITH 8
   GO 7
   REPLACE NAME WITH "C5"
   ? "warmed", Keys( cName ), "/", sx_KeyCount( cName )
   ? "freeze", sx_Freeze( cName ), sx_Thermometer( cName ), sx_Chill( cName ), sx_Thermometer( cName ), ;
      sx_Warm( cName ), sx_Thermometer( cName ), ordCustom( cName, , .F. ), sx_Thermometer( cName )
   sx_Chill( cNum )
   REINDEX
   ? "reindexed", sx_Thermometer( cName ), sx_Thermometer( cNum ), Keys( cName )
   ? "none", sx_Thermometer( "ZZ" ), sx_Chill( "ZZ" ), sx_Warm( "ZZ" ), sx_Freeze( "ZZ" ), sx_Chill( 1, 0 ), ;
      sx_Warm( 1, -1 ), sx_Freeze( 1, 0 ), sx_Thermometer( 1, 0 )
   IF cDriver == "DBFCDX"
      GO 2
      INDEX ON NAME TAG PART TO sixmc NEXT 3 ADDITIVE
      ? "partial", sx_Thermometer( "PART" ), sx_KeyCount( "PART" )
      GO 6
      REPLACE NAME WITH "Y"
      ? "chilled while changing", sx_Chill( "PART" ), sx_KeyCount( "PART" ), Keys( "PART" )
      APPEND BLANK
      REPLACE NAME WITH "X", N WITH 9
      ? "then appended", sx_KeyCount( "PART" ), sx_Warm( "PART" )
      CLOSE ALL
      USE sixm VIA cDriver EXCLUSIVE
      SET INDEX TO sixmc
      ? "reopened", sx_Thermometer( "PART" ), sx_Thermometer( "NAME" )
   ENDIF
   CLOSE ALL
RETURN

STATIC FUNCTION Seen()
   AAdd( aSeen, { sx_IsReindex(), sx_Step(), sx_KeysIncluded(), sx_I_IndexName(), sx_I_TagName() } )
RETURN .T.

STATIC PROCEDURE ShowSeen( cTitle )
   LOCAL a
   ? cTitle
   FOR EACH a IN aSeen
      ?? " [", a[ 1 ], a[ 2 ], a[ 3 ], a[ 4 ], a[ 5 ], "]"
   NEXT
   aSeen := {}
RETURN

STATIC PROCEDURE Building()
   Fill( "DBFCDX", 6 )
   ? "outside", sx_IsReindex(), sx_Step(), sx_KeysIncluded(), "[" + sx_I_IndexName() + "]", "[" + sx_I_TagName() + "]"
   INDEX ON NAME TAG A TO sixmb EVAL {|| Seen() } EVERY 2
   ShowSeen( "index on" )
   INDEX ON N TO sixmd EVAL {|| Seen() } EVERY 4 ADDITIVE
   ShowSeen( "index on file" )
   ordCondSet( , , , , {|| Seen() }, 3 )
   ? "pending", sx_Step(), sx_IsReindex()
   REINDEX
   ShowSeen( "reindex" )
   ? "after", sx_IsReindex(), sx_Step(), sx_KeysIncluded(), "[" + sx_I_IndexName() + "]"
   REINDEX EVAL {|| Seen() } EVERY 5
   ShowSeen( "reindex eval" )
   CLOSE ALL
   ? "closed", sx_IsReindex(), sx_Step(), sx_KeysIncluded(), "[" + sx_I_IndexName() + "]", "[" + sx_I_TagName() + "]"
RETURN

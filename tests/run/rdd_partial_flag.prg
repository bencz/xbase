// The partial mark of an order built from some records only (docs/rdd.md#files): a tag built with WHILE, NEXT or REST
// is marked partial in its header, one built whole (with or without FOR) is not. CDX keeps the mark in a tag's
// options byte, as Clipper 5.3's DBFCDX writes it (0x60 whole, 0x68 with FOR, 0x62 partial, 0x6A partial with FOR);
// SIx's CDX the same; NSX in a tag's flags byte (0x01). The files start with "rdd_partial", deleted at the end.
REQUEST DBFCDX, SIXCDX, DBFNSX

FIELD C

// The byte `nAt` bytes before the text `cKey` in the file `cFile` (a tag's header, found by its key expression).
STATIC FUNCTION ByteBefore( cFile, cKey, nAt )
   LOCAL h := FOpen( cFile ), n := FSeek( h, 0, 2 ), c := Space( n ), i
   FSeek( h, 0, 0 )
   FRead( h, @c, n )
   FClose( h )
   i := At( cKey + Chr( 0 ), c )
RETURN iif( i > nAt, Asc( SubStr( c, i - nAt, 1 ) ), -1 )

STATIC FUNCTION Hex( n )
RETURN SubStr( "0123456789ABCDEF", Int( n / 16 ) + 1, 1 ) + SubStr( "0123456789ABCDEF", n % 16 + 1, 1 )

PROCEDURE Main()
   LOCAL cRdd, i, aTags, cExt, nAt
   aTags := { "PLAIN", "WHILE", "FORX", "NEXTX", "REST", "WHFOR" }
   FOR EACH cRdd IN { "DBFCDX", "SIXCDX", "DBFNSX" }
      AEval( Directory( "rdd_partial*.*" ), {| f | FErase( f[ 1 ] ) } )
      dbCreate( "rdd_partial", { { "C", "C", 10, 0 } }, cRdd )
      USE rdd_partial VIA cRdd EXCLUSIVE
      FOR i := 1 TO 50
         APPEND BLANK
         REPLACE C WITH Chr( 65 + i % 26 ) + Str( i, 3 )
      NEXT
      GO TOP
      INDEX ON C + "PLAIN" TAG TP
      GO TOP
      INDEX ON C + "WHILE" TAG TW WHILE C < "M"
      GO TOP
      INDEX ON C + "FORX" TAG TF FOR C < "M"
      GO TOP
      INDEX ON C + "NEXTX" TAG TN NEXT 10
      GO 5
      INDEX ON C + "REST" TAG TR REST
      GO TOP
      INDEX ON C + "WHFOR" TAG TWF FOR C > "B" WHILE C < "M"
      cExt := ordBagExt()
      CLOSE
      nAt := iif( cRdd == "DBFNSX", 13, 512 - 14 )
      ? cRdd
      FOR EACH i IN aTags
         ?? "", i + ":" + Hex( ByteBefore( "rdd_partial" + cExt, 'C + "' + i + '"', nAt ) )
      NEXT
   NEXT
   AEval( Directory( "rdd_partial*.*" ), {| f | FErase( f[ 1 ] ) } )
RETURN

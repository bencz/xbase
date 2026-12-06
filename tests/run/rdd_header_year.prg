// The year of a table's last update in its header: written as Clipper 5.3 writes it, the year's last two digits
// (26 for 2026, its byte checked with FOpen() and FRead()); read from Clipper's files (two digits: the latest year
// ending in them that is not past the next one, where Clipper reads 1926) and from dBASE's (years since 1900, 100
// on), by LUpdate() and by DIR's list of tables (docs/rdd.md, Files). The table is "rhy.dbf", deleted at the end.
#include "fileio.ch"

PROCEDURE Main()
   LOCAL h, c := Space( 4 ), aYear := { 5, 99, 126, 200 }, i
   SET DATE ANSI
   SET CENTURY ON
   dbCreate( "rhy", { { "N", "N", 3, 0 } } )
   h := FOpen( "rhy.dbf" )
   FRead( h, @c, 4 )
   FClose( h )
   ? "written", Asc( SubStr( c, 2 ) ) == Year( Date() ) % 100, Asc( SubStr( c, 3 ) ) == Month( Date() ), ;
     Asc( SubStr( c, 4 ) ) == Day( Date() )
   USE rhy
   ? "read", LUpdate() == Date()
   APPEND BLANK
   CLOSE
   h := FOpen( "rhy.dbf" )
   FRead( h, @c, 4 )
   FClose( h )
   ? "appended", Asc( SubStr( c, 2 ) ) == Year( Date() ) % 100
   FOR i := 1 TO Len( aYear )
      h := FOpen( "rhy.dbf", FO_READWRITE )
      FSeek( h, 1 )
      FWrite( h, Chr( aYear[ i ] ) + Chr( 3 ) + Chr( 4 ) )
      FClose( h )
      USE rhy
      ? "byte", aYear[ i ], LUpdate()
      CLOSE
      DIR
   NEXT
   ? "next year", Stamped( ( Year( Date() ) + 1 ) % 100 ) == Year( Date() ) + 1
   ? "two years on", Stamped( ( Year( Date() ) + 2 ) % 100 ) == Year( Date() ) + 2 - 100
   FErase( "rhy.dbf" )
RETURN

// The year LUpdate() reads from a header whose year byte is `n`.
STATIC FUNCTION Stamped( n )
   LOCAL h := FOpen( "rhy.dbf", FO_READWRITE ), nYear
   FSeek( h, 1 )
   FWrite( h, Chr( n ) )
   FClose( h )
   USE rhy
   nYear := Year( LUpdate() )
   CLOSE
RETURN nYear

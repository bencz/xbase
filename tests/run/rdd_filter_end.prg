// A backward skip that finds no record that shows (a filter or SET DELETED hiding every one, or an empty table) ends at
// the blank record after the last with Bof() true and Eof() false, in record order and in an order; SKIP 0 keeps that,
// a forward skip or any other move makes Eof() true again; a field written there is read back until the table moves;
// a REST, WHILE or NEXT scope from there visits that record (LOCATE, COUNT). GO TOP and GO BOTTOM with nothing showing
// give both true; a backward skip that finds a record makes both false. As Clipper's (checked against CA-Clipper 5.3).
// The table is "rdd_filter_end.dbf" with its index, deleted at the end.
#include "dbinfo.ch"

FIELD QTY

PROCEDURE Main()
   LOCAL i
   dbCreate( "rdd_filter_end", { { "QTY", "N", 3, 0 } } )
   USE rdd_filter_end NEW
   FOR i := 1 TO 3
      APPEND BLANK
      REPLACE QTY WITH i
   NEXT
   SET FILTER TO QTY > 10
   GO TOP
   Show( "go top" )
   SKIP 0
   Show( "go top, skip 0" )
   GO BOTTOM
   Show( "go bottom" )
   SKIP
   Show( "skip" )
   SKIP -1
   Show( "skip -1" )
   SKIP 0
   Show( "skip 0" )
   SKIP -1
   Show( "skip -1 again" )
   SKIP 1
   Show( "skip 1" )
   GO TOP
   SKIP -3
   Show( "skip -3" )
   GO 2
   SKIP -1
   Show( "go 2, skip -1" )
   GO 2
   SKIP 0
   Show( "go 2, skip 0" )
   GO 99
   SKIP 0
   Show( "go 99, skip 0" )
   GO 99
   SKIP -1
   Show( "go 99, skip -1" )
   GO 99
   Show( "go 99" )
   GO TOP
   SKIP -1
   REPLACE QTY WITH 77
   Show( "replace" )
   ? "qty", QTY, dbInfo( DBI_EOF ), dbInfo( DBI_BOF )
   GO TOP
   ? "qty after go top", QTY
   SKIP -1
   LOCATE FOR QTY == 1 REST
   Show( "locate rest" )
   ? "found", Found()
   GO TOP
   SKIP -1
   COUNT TO i REST
   ? "count rest", i
   Show( "after count" )
   GO TOP
   SKIP -1
   COUNT TO i WHILE .T.
   ? "count while", i
   GO TOP
   SKIP -1
   COUNT TO i NEXT 3
   ? "count next", i
   GO TOP
   COUNT TO i
   ? "count all", i
   GO TOP
   SKIP -1
   i := 0
   DO WHILE !Eof() .AND. i < 3
      i++
      SKIP
   ENDDO
   Show( "loop " + LTrim( Str( i ) ) )
   GO TOP
   SKIP -1
   dbGoBottom()
   Show( "skip -1, go bottom" )
   SET FILTER TO QTY == 2
   GO 2
   SKIP -1
   Show( "one shows, skip -1" )
   SET FILTER TO
   GO 99
   SKIP -1
   Show( "no filter, go 99, skip -1" )
   SET DELETED ON
   DELETE ALL
   GO TOP
   SKIP -1
   Show( "all deleted, skip -1" )
   SET DELETED OFF
   SET FILTER TO QTY > 10
   INDEX ON QTY TO rdd_filter_end
   GO TOP
   Show( "index go top" )
   SKIP -1
   Show( "index skip -1" )
   SKIP 0
   Show( "index skip 0" )
   SKIP 1
   Show( "index skip 1" )
   SEEK 2
   Show( "index seek 2" )
   SKIP -1
   Show( "index seek, skip -1" )
   SET FILTER TO
   SET INDEX TO
   ZAP
   GO TOP
   Show( "empty go top" )
   SKIP -1
   Show( "empty skip -1" )
   SKIP 0
   Show( "empty skip 0" )
   SKIP
   Show( "empty skip" )
   CLOSE
   FErase( "rdd_filter_end.dbf" )
   FErase( "rdd_filter_end" + IndexExt() )
RETURN

STATIC PROCEDURE Show( cWhat )
   ? cWhat, RecNo(), Eof(), Bof(), LastRec()
RETURN

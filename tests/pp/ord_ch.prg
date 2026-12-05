// ord.ch, Clipper's home of these commands, holds only constants here: with it included the std.ch rules of
// INDEX ON ... CUSTOM, SET DESCENDING and SET SCOPE expand once, and its constants are those of dbOrderInfo().
#include "ord.ch"
#include "blob.ch"
INDEX ON NAME TAG nm CUSTOM NOOPTIMIZE
SET DESCENDING ON
SET DESCENDING ( lDesc )
SET SCOPE TO "A", "B"
x := dbOrderInfo( DBOI_CUSTOM, , TOPSCOPE ) + DBS_NAME + DBI_MEMOEXT
y := BLOBGet( 2, 3 )

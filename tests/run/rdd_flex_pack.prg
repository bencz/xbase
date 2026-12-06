// PACK of a table whose memo file is a FlexFile one (DBFCDX's FPT), without a root: the memos stay where they are, as
// Clipper 5.3's, so that a value put by pointer (BLOBDirectPut()) whose pointer the program keeps in a numeric field
// survives; the memos of the records removed go to the free list, whose areas the next memos take. After each step
// the file's length and a checksum of its bytes (the writer's signature, bytes 8-15, left out). The expected output is
// Clipper's, running this same program (its output sent to a file). The files start with "rfp", deleted at the end.
#include "blob.ch"
REQUEST DBFCDX

FIELD ID, PTR, M

PROCEDURE Main()
   LOCAL p, i
   rddSetDefault( "DBFCDX" )
   dbCreate( "rfp", { { "ID", "C", 3, 0 }, { "PTR", "N", 10, 0 }, { "M", "M", 10, 0 } } )
   USE rfp EXCLUSIVE
   Add( "a", 100 )
   Add( "b", 200 )
   Add( "c", 150 )
   p := BLOBDirectPut( 0, Replicate( "p", 120 ) )
   GO 2
   REPLACE PTR WITH p
   Add( "d", 300 )
   Add( "e", 70 )
   Show( "made" )
   GO 1
   DELETE
   GO 3
   DELETE
   GO 5
   DELETE
   PACK
   Show( "packed" )
   FOR i := 1 TO LastRec()
      GO i
      ? "record", i, ID, Len( M ), Left( M, 1 ), PTR
   NEXT
   GO 1
   ? "pointer", PTR == p, BLOBDirectGet( PTR ) == Replicate( "p", 120 )
   Add( "f", 90 )
   Show( "reused" )
   Add( "g", 60 )
   Show( "reused again" )
   GO 1
   ? "pointer", BLOBDirectGet( PTR ) == Replicate( "p", 120 )
   CLOSE
   FErase( "rfp.dbf" )
   FErase( "rfp.fpt" )
RETURN

STATIC PROCEDURE Add( c, n )
   APPEND BLANK
   REPLACE ID WITH c, M WITH Replicate( c, n )
RETURN

// The memo file's length and checksum, the table closed and opened again.
STATIC PROCEDURE Show( c )
   LOCAL s, i, n := 0
   CLOSE
   s := FileBytes( "rfp.fpt" )
   USE rfp EXCLUSIVE
   s := Left( s, 8 ) + Replicate( Chr( 0 ), 8 ) + SubStr( s, 17 )
   FOR i := 1 TO Len( s )
      n := ( n * 31 + Asc( SubStr( s, i, 1 ) ) ) % 1000000007
   NEXT
   ? c, Len( s ), Int( n ), LastRec()
RETURN

STATIC FUNCTION FileBytes( cFile )
   LOCAL h, n, s
   h := FOpen( cFile )
   n := FSeek( h, 0, 2 )
   s := Space( n )
   FSeek( h, 0, 0 )
   FRead( h, @s, n )
   FClose( h )
RETURN s

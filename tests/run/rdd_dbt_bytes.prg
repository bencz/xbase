// DBT files as Clipper 5.3's DBFNTX and DBFNDX write them while no block can be taken again (docs/rdd.md, DBT): a new
// file, memos of every length around a block's (appended, rewritten in place when they fit the old text's blocks and
// emptied, exclusive; moved past the file's end when they do not, shared, where xbase writes every value there),
// written over in place exclusive again, ZAP and appends after it. After each step: the file's size, the block its
// header names, and each record's memo block and the checksum of its text with the end mark after it, as Clipper's
// files had them running this same program (the bytes Clipper leaves from its memory, in a new file's first blocks and
// between memos, are zeros here). The files start with "rdb", deleted at the end.
#include "fileio.ch"

REQUEST DBFNDX

FIELD NOTE

PROCEDURE Main()
   Steps( "DBFNTX" )
   Steps( "DBFNDX" )
   AEval( Directory( "rdb*.*" ), {| a | FErase( a[ 1 ] ) } )
RETURN

STATIC PROCEDURE Steps( cDriver )
   LOCAL aLen := { 1, 509, 510, 511, 512, 1000, 1022, 1023, 1024 }, i, aInPlace := { 1, 4, 10 }
   LOCAL aRewrite := { { 1, 509 }, { 2, 510 }, { 5, 1022 }, { 6, 10 }, { 7, 0 }, { 9, 1 } }  // in place, or emptied
   LOCAL aMove := { { 3, 512 }, { 4, 1000 }, { 8, 1023 } }                                  // past the file's end
   rddSetDefault( cDriver )
   OutStd( cDriver + Chr( 10 ) )
   dbCreate( "rdbt", { { "NAME", "C", 8, 0 }, { "NOTE", "M", 10, 0 } } )
   Show( "new" )
   USE rdbt EXCLUSIVE
   FOR i := 1 TO Len( aLen )
      APPEND BLANK
      REPLACE NOTE WITH Replicate( Chr( 64 + i ), aLen[ i ] )
   NEXT
   CLOSE ALL
   Show( "appended" )
   USE rdbt EXCLUSIVE
   FOR i := 1 TO Len( aRewrite )
      GO aRewrite[ i ][ 1 ]
      REPLACE NOTE WITH Replicate( Chr( 96 + i ), aRewrite[ i ][ 2 ] )
   NEXT
   CLOSE ALL
   Show( "rewritten" )
   USE rdbt SHARED
   FOR i := 1 TO Len( aMove )
      GO aMove[ i ][ 1 ]
      RLock()
      REPLACE NOTE WITH Replicate( Chr( 106 + i ), aMove[ i ][ 2 ] )
      dbUnlock()
   NEXT
   CLOSE ALL
   Show( "moved" )
   USE rdbt SHARED
   FOR i := 1 TO 6
      GO i
      RLock()
      REPLACE NOTE WITH Replicate( Chr( 48 + i ), Len( NOTE ) + 600 )
      dbUnlock()
   NEXT
   APPEND BLANK
   REPLACE NOTE WITH "appended shared"
   dbUnlock()
   CLOSE ALL
   Show( "shared" )
   USE rdbt EXCLUSIVE
   FOR i := 1 TO Len( aInPlace )
      GO aInPlace[ i ]
      REPLACE NOTE WITH Replicate( "w", aInPlace[ i ] * 30 )
   NEXT
   CLOSE ALL
   Show( "in place" )
   USE rdbt EXCLUSIVE
   ZAP
   CLOSE ALL
   Show( "zapped" )
   USE rdbt EXCLUSIVE
   APPEND BLANK
   REPLACE NOTE WITH "after zap"
   APPEND BLANK
   REPLACE NOTE WITH Replicate( "z", 511 )
   APPEND BLANK
   REPLACE NOTE WITH "last"
   CLOSE ALL
   Show( "after zap" )
RETURN

// The memo file's size and header, then each record's block and the sum of its memo's bytes with the end mark.
STATIC PROCEDURE Show( cStep )
   LOCAL cDbf := Get( "rdbt.dbf" ), cDbt := Get( "rdbt.dbt" )
   LOCAL nHead := Bin2W( SubStr( cDbf, 9, 2 ) ), nLen := Bin2W( SubStr( cDbf, 11, 2 ) )
   LOCAL nCount := Bin2L( SubStr( cDbf, 5, 4 ) ), c := "", i, nBlock, cText
   FOR i := 1 TO nCount
      nBlock := Val( SubStr( cDbf, nHead + ( i - 1 ) * nLen + 10, 10 ) )
      c += " " + LTrim( Str( nBlock ) )
      IF nBlock > 0
         cText := SubStr( cDbt, nBlock * 512 + 1 )
         cText := Left( cText, At( Chr( 26 ), cText ) )
         c += "/" + LTrim( Str( Len( cText ) ) ) + "/" + LTrim( Str( Sum( cText ) ) )
      ENDIF
   NEXT
   OutStd( cStep + ": " + LTrim( Str( Len( cDbt ) ) ) + " " + LTrim( Str( Bin2L( Left( cDbt, 4 ) ) ) ) + c + Chr( 10 ) )
RETURN

STATIC FUNCTION Sum( c )
   LOCAL n := 0, i
   FOR i := 1 TO Len( c )
      n := Int( ( n * 31 + Asc( SubStr( c, i, 1 ) ) ) % 1000003 )
   NEXT
RETURN n

STATIC FUNCTION Get( cFile )
   LOCAL h, n, c
   h := FOpen( cFile )
   n := FSeek( h, 0, FS_END )
   c := Space( n )
   FSeek( h, 0, FS_SET )
   FRead( h, @c, n )
   FClose( h )
RETURN c

// NDX files as Clipper 5.3's DBFNDX writes them, byte for byte: orders built on character, number and date keys
// (empty dates, equal keys, UNIQUE, keys of 100 bytes, four to a page, and of 1 byte, trees of three levels), the
// same entries added by appends with the order open, keys changed hundreds of times at random (two orders at once,
// exclusive and shared), pages joined and shared, a root that gives way to its only child, REINDEX, PACK, ZAP and
// appends after it. Each file's size and checksum, read with FOpen() and FRead(), are those of the files Clipper
// wrote running this same program (with its output sent to a file; each file below the 64 KB a Clipper string
// holds). The files start with "rnb", deleted at the end.
#include "fileio.ch"

REQUEST DBFNDX

FIELD NAME, NUM, DT, K, D, N

STATIC s_nSeed

PROCEDURE Main()
   rddSetDefault( "DBFNDX" )
   Builds()
   Appends()
   Long()
   Randomly( .F. )
   Randomly( .T. )
   Rebuilds()
   Collapse()
   AEval( Directory( "rnb*.*" ), {| a | FErase( a[ 1 ] ) } )
RETURN

// Orders built on the records of a table.
STATIC PROCEDURE Builds()
   LOCAL i
   dbCreate( "rnbt1", { { "NAME", "C", 10, 0 }, { "NUM", "N", 8, 2 }, { "DT", "D", 8, 0 } } )
   USE rnbt1 EXCLUSIVE
   FOR i := 1 TO 60
      APPEND BLANK
      REPLACE NAME WITH Chr( 65 + ( i * 7 ) % 26 ) + Str( i, 3 ), NUM WITH ( i * 37 ) % 101 - 50 + i / 4
      IF i % 5 != 0
         REPLACE DT WITH CToD( "01/01/2000" ) + ( i * 13 ) % 40
      ENDIF
   NEXT
   INDEX ON NAME TO rnbc
   INDEX ON NUM TO rnbn
   INDEX ON DT TO rnbd
   INDEX ON NAME TO rnbu UNIQUE
   INDEX ON Left( NAME, 1 ) TO rnbu1 UNIQUE
   INDEX ON Str( NUM, 8, 2 ) + NAME TO rnbs
   CLOSE ALL
   AEval( { "rnbc", "rnbn", "rnbd", "rnbu", "rnbu1", "rnbs" }, {| c | Show( c ) } )
   dbCreate( "rnbt2", { { "K", "C", 4, 0 }, { "D", "C", 1, 0 }, { "N", "N", 5, 0 }, { "DT", "D", 8, 0 } } )
   USE rnbt2 EXCLUSIVE
   FOR i := 1 TO 1200
      APPEND BLANK
      REPLACE K WITH Str( ( i * 7919 ) % 2003, 4 ), D WITH Chr( 65 + i % 5 ), N WITH i % 7 - 3
      IF i % 4 != 0
         REPLACE DT WITH CToD( "01/01/1990" ) + i % 9
      ENDIF
   NEXT
   INDEX ON K TO rnbbig
   INDEX ON D TO rnbdup
   INDEX ON N TO rnbndup
   INDEX ON DT TO rnbddup
   CLOSE ALL
   AEval( { "rnbbig", "rnbdup", "rnbndup", "rnbddup" }, {| c | Show( c ) } )
RETURN

// The entries of a build, added one by one by appends with the order open.
STATIC PROCEDURE Appends()
   LOCAL i
   dbCreate( "rnbt3", { { "NAME", "C", 10, 0 } } )
   USE rnbt3 EXCLUSIVE
   INDEX ON NAME TO rnbapp
   FOR i := 1 TO 60
      APPEND BLANK
      REPLACE NAME WITH Chr( 65 + ( i * 7 ) % 26 ) + Str( i, 3 )
   NEXT
   CLOSE ALL
   Show( "rnbapp" )
RETURN

// Keys of 100 bytes, four to a page: changes that split, join and share pages at every level.
STATIC PROCEDURE Long()
   LOCAL i, s
   dbCreate( "rnbt4", { { "K", "C", 100, 0 } } )
   USE rnbt4 EXCLUSIVE
   FOR i := 1 TO 20
      APPEND BLANK
      REPLACE K WITH Str( ( i * 7919 ) % 2003, 4 )
   NEXT
   INDEX ON K TO rnblong
   CLOSE ALL
   Show( "rnblong" )
   USE rnbt4 INDEX rnblong EXCLUSIVE
   FOR s := 1 TO 40
      GO ( s * 7 ) % 20 + 1
      REPLACE K WITH Str( ( s * 331 ) % 997, 4 )
      IF s % 10 == 0
         CLOSE ALL
         Show( "rnblong" )
         USE rnbt4 INDEX rnblong EXCLUSIVE
      ENDIF
   NEXT
   CLOSE ALL
RETURN

STATIC FUNCTION Rand( n )
   s_nSeed := ( s_nSeed * 1103 + 12345 ) % 65536
RETURN s_nSeed % n

// Keys of two orders changed at random (the same each run); a tenth of the changes write the key the record has.
STATIC PROCEDURE Randomly( lShared )
   LOCAL i, s, cKey, nNum
   s_nSeed := 7
   dbCreate( "rnbt5", { { "K", "C", 10, 0 }, { "N", "N", 8, 0 } } )
   USE rnbt5 EXCLUSIVE
   FOR i := 1 TO 300
      APPEND BLANK
      REPLACE K WITH Chr( 65 + i % 7 ) + Str( i % 13, 2 ), N WITH i % 11
   NEXT
   INDEX ON K TO rnbrk
   INDEX ON N TO rnbrn
   CLOSE ALL
   Reopen( lShared )
   FOR s := 1 TO 600
      GO Rand( 300 ) + 1
      Rand( 1 )
      cKey := Chr( 65 + s_nSeed % 9 ) + Str( s_nSeed % 17, 2 )
      nNum := s_nSeed % 23
      IF lShared
         RLock()
      ENDIF
      IF s % 10 == 0
         REPLACE K WITH K, N WITH N
      ELSE
         REPLACE K WITH cKey, N WITH nNum
      ENDIF
      IF lShared
         dbUnlock()
      ENDIF
      IF s % 200 == 0
         CLOSE ALL
         Show( "rnbrk" )
         Show( "rnbrn" )
         Reopen( lShared )
      ENDIF
   NEXT
   CLOSE ALL
RETURN

STATIC PROCEDURE Reopen( lShared )
   IF lShared
      USE rnbt5 INDEX rnbrk, rnbrn SHARED
   ELSE
      USE rnbt5 INDEX rnbrk, rnbrn EXCLUSIVE
   ENDIF
RETURN

// REINDEX after the changes, PACK, ZAP and an append after it.
STATIC PROCEDURE Rebuilds()
   LOCAL i
   USE rnbt5 INDEX rnbrk, rnbrn EXCLUSIVE
   REINDEX
   CLOSE ALL
   Show( "rnbrk" )
   Show( "rnbrn" )
   USE rnbt5 INDEX rnbrk, rnbrn EXCLUSIVE
   FOR i := 1 TO 300 STEP 3
      GO i
      DELETE
   NEXT
   PACK
   CLOSE ALL
   Show( "rnbrk" )
   Show( "rnbrn" )
   USE rnbt5 INDEX rnbrk, rnbrn EXCLUSIVE
   ZAP
   CLOSE ALL
   Show( "rnbrk" )
   USE rnbt5 INDEX rnbrk, rnbrn EXCLUSIVE
   APPEND BLANK
   REPLACE K WITH "X", N WITH 5
   CLOSE ALL
   Show( "rnbrk" )
   Show( "rnbrn" )
RETURN

// A unique order whose keys come to fewer than a page holds: its two leaves join, its root gives way.
STATIC PROCEDURE Collapse()
   LOCAL i
   dbCreate( "rnbt6", { { "K", "C", 100, 0 } } )
   USE rnbt6 EXCLUSIVE
   FOR i := 1 TO 5
      APPEND BLANK
      REPLACE K WITH Str( i * 10, 2 )
   NEXT
   INDEX ON K TO rnbcol UNIQUE
   GO 5
   REPLACE K WITH "10"
   GO 4
   REPLACE K WITH "10"
   CLOSE ALL
   Show( "rnbcol" )
RETURN

STATIC PROCEDURE Show( cName )
   LOCAL c := Get( cName + ".ndx" )
   OutStd( PadR( cName, 8 ) + Str( Len( c ), 7 ) + Str( Sum( c ), 9 ) + Chr( 10 ) )
RETURN

STATIC FUNCTION Sum( c )
   LOCAL n := 0, i
   FOR i := 1 TO Len( c )
      n := Int( ( n * 31 + Asc( SubStr( c, i, 1 ) ) ) % 1000003 )
   NEXT
RETURN n

// The file's bytes.
STATIC FUNCTION Get( cFile )
   LOCAL h, n, c
   h := FOpen( cFile )
   n := FSeek( h, 0, FS_END )
   c := Space( n )
   FSeek( h, 0, FS_SET )
   FRead( h, @c, n )
   FClose( h )
RETURN c

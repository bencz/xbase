// FPT files as Clipper 5.3's DBFCDX writes them, byte for byte: a new file, memos appended, a memo made shorter, one
// made longer, one emptied and its blocks taken again, the free list emptied and filled again, and hundreds of changes
// of random sizes (exclusive and shared, blocks of 64, 32 and 16 bytes: below 32, FlexFile's place of the size). Each
// file's size and checksum, read with FOpen() and FRead(), are those of the files Clipper wrote running this same
// program (with its output sent to a file); the bytes 0x200 to 0x21F, the FlexFile part of the header, are shown whole.
// The files start with "rfb", deleted at the end.
#include "set.ch"
#include "fileio.ch"

REQUEST DBFCDX

FIELD NOTE

STATIC s_nSeed

PROCEDURE Main()
   LOCAL k
   FOR k := 0 TO 4
      Stages( "rfb" + Str( k, 1 ), k )
   NEXT
   Randomly( "rfbr1", .F., 64, 120 )
   Randomly( "rfbr2", .T., 64, 120 )
   Randomly( "rfbr3", .F., 32, 200 )
   Randomly( "rfbr4", .F., 16, 80 )
   Emptied( "rfbe", .F. )
   Emptied( "rfbs", .T. )
   FOR k := 0 TO 4
      FErase( "rfb" + Str( k, 1 ) + ".dbf" )
      FErase( "rfb" + Str( k, 1 ) + ".fpt" )
   NEXT
   FErase( "rfbe.dbf" )
   FErase( "rfbe.fpt" )
   FErase( "rfbs.dbf" )
   FErase( "rfbs.fpt" )
   FOR k := 1 TO 4
      FErase( "rfbr" + Str( k, 1 ) + ".dbf" )
      FErase( "rfbr" + Str( k, 1 ) + ".fpt" )
   NEXT
RETURN

// The steps, each in a table of its own made anew: memos appended (1), one made shorter (2), one longer (3), one
// emptied and a memo appended after it (4).
STATIC PROCEDURE Stages( cName, nStage )
   dbCreate( cName, { { "NAME", "C", 8, 0 }, { "NOTE", "M", 10, 0 } }, "DBFCDX" )
   USE ( cName ) VIA "DBFCDX" EXCLUSIVE
   IF nStage >= 1
      APPEND BLANK
      REPLACE NOTE WITH "abc"
      APPEND BLANK
      REPLACE NOTE WITH Replicate( "x", 100 )
      APPEND BLANK
      REPLACE NOTE WITH Replicate( "y", 56 )
   ENDIF
   IF nStage >= 2
      GO 2
      REPLACE NOTE WITH "short"
   ENDIF
   IF nStage >= 3
      GO 1
      REPLACE NOTE WITH Replicate( "z", 300 )
   ENDIF
   IF nStage >= 4
      GO 3
      REPLACE NOTE WITH ""
      APPEND BLANK
      REPLACE NOTE WITH "after free"
   ENDIF
   CLOSE
   Show( cName )
RETURN

// The free list emptied (its pages kept, also when the file is shared) and given areas again, in one session.
STATIC PROCEDURE Emptied( cName, lShared )
   LOCAL i
   dbCreate( cName, { { "NAME", "C", 8, 0 }, { "NOTE", "M", 10, 0 } }, "DBFCDX" )
   IF lShared
      USE ( cName ) VIA "DBFCDX" SHARED
   ELSE
      USE ( cName ) VIA "DBFCDX" EXCLUSIVE
   ENDIF
   FOR i := 1 TO 6
      APPEND BLANK
      REPLACE NOTE WITH Replicate( Chr( 64 + i ), 100 )
      dbUnlock()
   NEXT
   PutAt( 2, "" )
   APPEND BLANK
   REPLACE NOTE WITH Replicate( "G", 100 )
   dbUnlock()
   PutAt( 4, "" )
   PutAt( 5, Replicate( "e", 30 ) )
   PutAt( 7, "" )
   PutAt( 6, Replicate( "f", 20 ) )
   CLOSE
   Show( cName )
RETURN

STATIC PROCEDURE PutAt( nRecord, c )
   GO nRecord
   RLock()
   REPLACE NOTE WITH c
   dbUnlock()
RETURN

STATIC FUNCTION Rand( n )
   s_nSeed := ( s_nSeed * 1103 + 12345 ) % 65536
RETURN Int( s_nSeed * n / 65536 )

// Memos of random sizes written over each other (the same each run).
STATIC PROCEDURE Randomly( cName, lShared, nBlock, nSteps )
   LOCAL i, n
   s_nSeed := 12345
   Set( _SET_MBLOCKSIZE, nBlock )
   dbCreate( cName, { { "NAME", "C", 8, 0 }, { "NOTE", "M", 10, 0 } }, "DBFCDX" )
   Set( _SET_MBLOCKSIZE, 64 )
   IF lShared
      USE ( cName ) VIA "DBFCDX" SHARED
   ELSE
      USE ( cName ) VIA "DBFCDX" EXCLUSIVE
   ENDIF
   FOR i := 1 TO 20
      APPEND BLANK
      REPLACE NOTE WITH Replicate( Chr( 65 + i ), Rand( 400 ) )
   NEXT
   FOR i := 1 TO nSteps
      GO Rand( 20 ) + 1
      RLock()
      n := Rand( 10 )
      IF n == 0
         REPLACE NOTE WITH ""
      ELSEIF n < 4
         REPLACE NOTE WITH Replicate( Chr( 97 + Rand( 26 ) ), Rand( 60 ) )
      ELSE
         REPLACE NOTE WITH Replicate( Chr( 97 + Rand( 26 ) ), Rand( 900 ) )
      ENDIF
      dbUnlock()
   NEXT
   CLOSE
   Show( cName )
RETURN

STATIC PROCEDURE Show( cName )
   LOCAL c := Get( cName + ".fpt" ), i, cFlex := ""
   FOR i := 513 TO 544
      cFlex += Hex( Asc( SubStr( c, i, 1 ) ) )
   NEXT
   ? cName, Len( c ), Sum( c ), cFlex
RETURN

STATIC FUNCTION Hex( n )
RETURN SubStr( "0123456789ABCDEF", Int( n / 16 ) + 1, 1 ) + SubStr( "0123456789ABCDEF", n % 16 + 1, 1 )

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

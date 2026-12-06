// NDX orders of long keys, three entries a page or one, whose trees Clipper 5.3's DBFNDX shapes otherwise than it
// does larger pages: a file Clipper changed (below, in hexadecimal: keys of 120 bytes, a root with one child and
// branches without keys) read back, changed here until the root's only child is left without keys, and walked; then
// keys of 250 bytes, one to a page, built, changed and walked, the pages a change leaves empty left out of their
// branches as Clipper reads them. The output is Clipper's running this same program. The files start with "rnl",
// deleted at the end.
#include "fileio.ch"

REQUEST DBFNDX

FIELD KC

PROCEDURE Main()
   LOCAL cNdx := "", cRoot := "", i, s, h, c := "", nSeed := 5
   rddSetDefault( "DBFNDX" )
   dbCreate( "rnlt", { { "KC", "C", 120, 0 } } )
   USE rnlt EXCLUSIVE
   FOR i := 1 TO 10
      APPEND BLANK
      REPLACE KC WITH Str( ( i * 7919 ) % 2003, 4 )
   NEXT
   FOR s := 1 TO 15
      nSeed := ( nSeed * 1103 + 12345 ) % 65536
      GO nSeed % 10 + 1
      REPLACE KC WITH Str( nSeed % 97, 4 )
   NEXT
   CLOSE ALL
   cNdx += "080000000D000000000000007800030000008000000000004B43"
   cNdx += Replicate( "00", 494 )
   cNdx += "0600000020202032"
   cNdx += Replicate( "20", 116 )
   cNdx += "000000000500000020202033"
   cNdx += Replicate( "20", 116 )
   cNdx += "000000000900000031313636"
   cNdx += Replicate( "20", 116 )
   cNdx += Replicate( "00", 132 )
   cNdx += "0200000031383137"
   cNdx += Replicate( "20", 116 )
   cNdx += "000000000100000031393130"
   cNdx += Replicate( "20", 116 )
   cNdx += Replicate( "00", 252 )
   cNdx += "03000000090000000000000020203139"
   cNdx += Replicate( "20", 116 )
   cNdx += "0C0000000000000020203236"
   cNdx += Replicate( "20", 116 )
   cNdx += "0A0000000000000020203635"
   cNdx += Replicate( "20", 116 )
   cNdx += "06"
   cNdx += Replicate( "00", 131 )
   cNdx += "0300000031373234"
   cNdx += Replicate( "20", 116 )
   cNdx += "000000000300000031373234"
   cNdx += Replicate( "20", 116 )
   cNdx += Replicate( "00", 260 )
   cNdx += "0500000031353338"
   cNdx += Replicate( "20", 116 )
   cNdx += "000000000500000031353338"
   cNdx += Replicate( "20", 116 )
   cNdx += Replicate( "00", 252 )
   cNdx += "02000000000000000300000020203835"
   cNdx += Replicate( "20", 116 )
   cNdx += "000000000800000031323539"
   cNdx += Replicate( "20", 116 )
   cNdx += "000000000800000031323539"
   cNdx += Replicate( "20", 116 )
   cNdx += Replicate( "00", 128 )
   cNdx += "020000000000000031323539"
   cNdx += Replicate( "20", 116 )
   cNdx += "020000000000000031373234"
   cNdx += Replicate( "20", 116 )
   cNdx += "02"
   cNdx += Replicate( "00", 255 )
   cNdx += "030000000000000031323539"
   cNdx += Replicate( "20", 116 )
   cNdx += "07"
   cNdx += Replicate( "00", 379 )
   cNdx += "03000000000000000900000020202033"
   cNdx += Replicate( "20", 116 )
   cNdx += "000000000700000020203131"
   cNdx += Replicate( "20", 116 )
   cNdx += "000000000500000020203139"
   cNdx += Replicate( "20", 116 )
   cNdx += Replicate( "00", 124 )
   cNdx += "03000000000000000600000020203237"
   cNdx += Replicate( "20", 116 )
   cNdx += "000000000200000020203435"
   cNdx += Replicate( "20", 116 )
   cNdx += "000000000100000020203635"
   cNdx += Replicate( "20", 116 )
   cNdx += Replicate( "00", 132 )
   cNdx += "0400000020203736"
   cNdx += Replicate( "20", 116 )
   cNdx += "000000000900000031313636"
   cNdx += Replicate( "20", 116 )
   cNdx += Replicate( "00", 252 )
   cNdx += "02000000000000000400000020203232"
   cNdx += Replicate( "20", 116 )
   cNdx += "000000000A00000020203236"
   cNdx += Replicate( "20", 116 )
   cNdx += Replicate( "00", 252 )
   FOR i := 1 TO Len( cNdx ) STEP 2
      c += Chr( Hex( SubStr( cNdx, i, 1 ) ) * 16 + Hex( SubStr( cNdx, i + 1, 1 ) ) )
   NEXT
   h := FCreate( "rnli.ndx" )
   FWrite( h, c )
   FClose( h )
   USE rnlt INDEX rnli EXCLUSIVE
   Walk( "Clipper's" )
   FOR i := 1 TO LastRec()
      GO i
      REPLACE KC WITH Str( i % 3, 4 )
   NEXT
   Walk( "joined" )
   Changes( 40, 41 )
   Walk( "changed" )
   CLOSE ALL
   Rooted( cRoot )
   OnlyChild()
   dbCreate( "rnlt", { { "KC", "C", 250, 0 } } )
   USE rnlt EXCLUSIVE
   FOR i := 1 TO 30
      APPEND BLANK
      REPLACE KC WITH Str( ( i * 7919 ) % 2003, 4 )
   NEXT
   INDEX ON KC TO rnli
   Walk( "one a page" )
   Changes( 60, 30 )
   Walk( "changed" )
   CLOSE ALL
   FErase( "rnlt.dbf" )
   FErase( "rnli.ndx" )
RETURN

// Keys changed at random (the same each run), then a record appended.
STATIC PROCEDURE Changes( nSteps, nKeys )
   LOCAL s, nSeed := 11
   FOR s := 1 TO nSteps
      nSeed := ( nSeed * 1103 + 12345 ) % 65536
      GO nSeed % LastRec() + 1
      REPLACE KC WITH Str( nSeed % nKeys, 4 )
   NEXT
   APPEND BLANK
   REPLACE KC WITH "  15"
RETURN

// A file made by hand: a root with no key over a branch of one key between two leaves of one entry; the change
// leaves the branch without keys under the root's only child.
STATIC PROCEDURE Rooted( cRoot )
   LOCAL h, c := "", i
   cRoot += "0100000005000000000000007800030000008000000000004B43"
   cRoot += Replicate( "00", 490 )
   cRoot += "02"
   cRoot += Replicate( "00", 507 )
   cRoot += "01000000030000000000000020203130"
   cRoot += Replicate( "20", 116 )
   cRoot += "04"
   cRoot += Replicate( "00", 379 )
   cRoot += "01000000000000000100000020203130"
   cRoot += Replicate( "20", 116 )
   cRoot += Replicate( "00", 380 )
   cRoot += "01000000000000000200000020203230"
   cRoot += Replicate( "20", 116 )
   cRoot += Replicate( "00", 380 )
   FOR i := 1 TO Len( cRoot ) STEP 2
      c += Chr( Hex( SubStr( cRoot, i, 1 ) ) * 16 + Hex( SubStr( cRoot, i + 1, 1 ) ) )
   NEXT
   dbCreate( "rnlt", { { "KC", "C", 120, 0 } } )
   USE rnlt EXCLUSIVE
   APPEND BLANK
   REPLACE KC WITH "  10"
   APPEND BLANK
   REPLACE KC WITH "  20"
   CLOSE ALL
   h := FCreate( "rnli.ndx" )
   FWrite( h, c )
   FClose( h )
   USE rnlt INDEX rnli EXCLUSIVE
   Walk( "made" )
   GO 1
   REPLACE KC WITH "  30"
   Walk( "emptied" )
   CLOSE ALL
RETURN

// A file made by hand: a root of one key whose first child is a branch with no key over a leaf of one entry; that
// entry's key changes, which leaves the leaf empty: it leaves its branch, and the branch the root (the root's first
// child is then the leaf of the other keys).
STATIC PROCEDURE OnlyChild()
   LOCAL cOnly := "", h, c := "", i
   cOnly += "0100000005000000000000007800030000008000000000004B43"
   cOnly += Replicate( "00", 486 )
   cOnly += "01000000020000000000000020203130"
   cOnly += Replicate( "20", 116 )
   cOnly += "03"
   cOnly += Replicate( "00", 383 )
   cOnly += "04"
   cOnly += Replicate( "00", 507 )
   cOnly += "02000000000000000200000020203230"
   cOnly += Replicate( "20", 116 )
   cOnly += "000000000300000020203330"
   cOnly += Replicate( "20", 116 )
   cOnly += Replicate( "00", 252 )
   cOnly += "01000000000000000100000020203130"
   cOnly += Replicate( "20", 116 )
   cOnly += Replicate( "00", 380 )
   FOR i := 1 TO Len( cOnly ) STEP 2
      c += Chr( Hex( SubStr( cOnly, i, 1 ) ) * 16 + Hex( SubStr( cOnly, i + 1, 1 ) ) )
   NEXT
   dbCreate( "rnlt", { { "KC", "C", 120, 0 } } )
   USE rnlt EXCLUSIVE
   FOR i := 1 TO 3
      APPEND BLANK
      REPLACE KC WITH Str( i * 10, 4 )
   NEXT
   CLOSE ALL
   h := FCreate( "rnli.ndx" )
   FWrite( h, c )
   FClose( h )
   USE rnlt INDEX rnli EXCLUSIVE
   Walk( "only child" )
   GO 1
   REPLACE KC WITH "  40"
   Walk( "its entry gone" )
   CLOSE ALL
   h := FOpen( "rnli.ndx" )
   c := Space( 8 )
   FSeek( h, Bin2L( Left( Root(), 4 ) ) * 512 )
   FRead( h, @c, 8 )
   FClose( h )
   OutStd( "root's first child: " + LTrim( Str( Bin2L( SubStr( c, 5, 4 ) ) ) ) + Chr( 10 ) )
RETURN

// The header's first bytes.
STATIC FUNCTION Root()
   LOCAL h := FOpen( "rnli.ndx" ), c := Space( 8 )
   FRead( h, @c, 8 )
   FClose( h )
RETURN c

STATIC FUNCTION Hex( c )
RETURN At( c, "0123456789ABCDEF" ) - 1

// The records in the order's order, and how many a SEEK of their keys finds.
STATIC PROCEDURE Walk( cTitle )
   LOCAL c := "", n := 0, i, k
   GO TOP
   DO WHILE !Eof()
      c += LTrim( Str( RecNo() ) ) + " "
      SKIP
   ENDDO
   FOR i := 1 TO LastRec()
      GO i
      k := KC
      SEEK k
      n += iif( Found(), 1, 0 )
   NEXT
   OutStd( cTitle + ": " + c + "/" + LTrim( Str( n ) ) + Chr( 10 ) )
RETURN

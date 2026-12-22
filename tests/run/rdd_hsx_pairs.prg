// The bits pairs of capital letters set in a HiPer-SEEK index that takes letter pairs (key size 2, case ignored,
// filter 1): an entry per pair, its text the two letters alone, so that it holds one bit; each line gives, for a first
// letter, the bit (from 0) of each second letter from A to Z. The reference running this program prints the same:
// this output is where the letter pairs' table of rdd/hsx.c comes from (docs/rdd.md#hiper-seek-indexes). The file
// starts with "rdd_hsx_pairs" and is deleted at the end.
PROCEDURE Main()
   LOCAL h := hs_Create( "rdd_hsx_pairs", , 2, .T., 1 ), c1, c2, cFile, cLine, nAt, nBit, nOnes := 0
   FOR c1 := 0 TO 25
      FOR c2 := 0 TO 25
         hs_Add( h, Chr( 65 + c1 ) + Chr( 65 + c2 ) )
      NEXT
   NEXT
   hs_Close( h )
   cFile := Read( "rdd_hsx_pairs.hsx" )
   ? "entries:", Int( ( Len( cFile ) - 512 ) / 32 )
   FOR c1 := 0 TO 25
      cLine := Chr( 65 + c1 ) + ":"
      FOR c2 := 0 TO 25
         nAt := 512 + ( c1 * 26 + c2 ) * 32
         FOR nBit := 0 TO 255
            IF Int( Asc( SubStr( cFile, nAt + Int( nBit / 8 ) + 1, 1 ) ) / 2 ^ ( 7 - nBit % 8 ) ) % 2 == 1
               cLine += " " + Str( nBit, 3 )
               nOnes++
            ENDIF
         NEXT
      NEXT
      ? cLine
   NEXT
   ? "bits set:", nOnes
   FErase( "rdd_hsx_pairs.hsx" )
RETURN

STATIC FUNCTION Read( cName )
   LOCAL h := FOpen( cName ), n := FSeek( h, 0, 2 ), c := Space( n )
   FSeek( h, 0, 0 )
   FRead( h, @c, n )
   FClose( h )
RETURN c

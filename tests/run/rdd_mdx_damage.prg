// MDX and dBASE IV DBT files another program broke, as xbase reads them (Clipper's DBFMDX crashes, loops or reads past
// its buffers on such files): a tag count past the table's 47 slots, a link of the names' tree past the tags, a block
// whose key count is past what its tag's blocks hold, a branch whose child is itself (a loop) are errors and never read
// outside the file's blocks; a memo file whose free chain loops (a moved memo's run made its own next), or whose chain
// ends far past the end of the file, takes new memos at its end; a memo whose length goes past the file, or a block
// without a memo's mark, is a read error, and a value written over a memo of such a length goes at the end, the memos
// after it kept. A key expression longer than the 220 characters a tag's header keeps is a Create error (Clipper keeps
// 221 bytes without their end, and then cannot open the file). The files start with "rmd", deleted at the end.
#include "fileio.ch"

REQUEST DBFMDX

FIELD K, NOTE

PROCEDURE Main()
   rddSetDefault( "DBFMDX" )
   ErrorBlock( {| e | Break( e ) } )
   Broken( "tag count", 28, I2Bin( 48 ) )
   Broken( "tree link", 0x200 + 32 + 16, Chr( 9 ) )
   Broken( "key count", 6 * 512, L2Bin( 500 ) )
   Make( 300 )
   ? "loop", Try( {|| PutBytes( "rmd.mdx", Root() * 512 + 8, L2Bin( Root() ) ) } ), Try( {|| Walk() } )
   Make( 5 )
   SetNote( 2, Replicate( "w", 900 ) )
   PutBytes( "rmd.dbt", 2 * 512, L2Bin( 2 ) )
   ? "chain loop", Try( {|| SetNote( 4, Replicate( "x", 700 ) ) } ), Try( {|| Notes() } ), Size()
   Make( 5 )
   PutBytes( "rmd.dbt", 0, L2Bin( 0x7FFFFFFF ) )
   ? "chain far", Try( {|| SetNote( 2, Replicate( "y", 900 ) ) } ), Try( {|| Notes() } ), Size()
   Make( 5 )
   PutBytes( "rmd.dbt", 1 * 512 + 4, L2Bin( 100000 ) )
   ? "memo length", Try( {|| Notes() } )
   ? "write over it", Try( {|| SetNote( 1, Replicate( "z", 300 ) ) } ), Try( {|| Notes() } ), Size()
   Make( 5 )
   PutBytes( "rmd.dbt", 3 * 512, L2Bin( 0 ) )
   ? "no mark", Try( {|| Notes() } )
   Make( 5 )
   ? "long key", Try( {|| LongKey() } )
   FErase( "rmd.dbf" )
   FErase( "rmd.dbt" )
   FErase( "rmd.mdx" )
RETURN

// A table of `n` records with memos and a tag of 200-byte keys (four a block).
STATIC PROCEDURE Make( n )
   LOCAL i
   FErase( "rmd.mdx" )
   dbCreate( "rmd", { { "K", "C", 200, 0 }, { "NOTE", "M", 10, 0 } } )
   USE rmd EXCLUSIVE
   FOR i := 1 TO n
      APPEND BLANK
      REPLACE K WITH StrZero( ( i * 37 ) % 101, 3 ), NOTE WITH Replicate( Chr( 64 + i % 26 ), 100 + i )
   NEXT
   INDEX ON K TAG KEY
   CLOSE
RETURN

// The file made with a few records, then `cBytes` written at `nAt` of its MDX file, then used.
STATIC PROCEDURE Broken( cWhat, nAt, cBytes )
   Make( 3 )
   PutBytes( "rmd.mdx", nAt, cBytes )
   ? cWhat, Try( {|| Walk() } )
RETURN

// A tag of a key expression of 230 characters.
STATIC PROCEDURE LongKey()
   USE rmd EXCLUSIVE
   INDEX ON &( "K" + Replicate( " + " + '""', 45 ) ) TAG LONG
   CLOSE
RETURN

// The tag's root page, from its header.
STATIC FUNCTION Root()
   LOCAL h := FOpen( "rmd.mdx" ), c := Space( 4 ), nHeader
   FSeek( h, 0x200 + 32 )
   FRead( h, @c, 4 )
   nHeader := Bin2L( c )
   FSeek( h, nHeader * 512 )
   FRead( h, @c, 4 )
   FClose( h )
RETURN Bin2L( c )

// Evaluates the block: "ok" and the text it gives, or the error's subsystem, subcode and description.
STATIC FUNCTION Try( b )
   LOCAL c := "ok", oErr, x
   BEGIN SEQUENCE
      x := Eval( b )
      IF ValType( x ) == "C"
         c += x
      ENDIF
   RECOVER USING oErr
      c := oErr:subSystem + "/" + LTrim( Str( oErr:subCode ) ) + " " + oErr:description
   END SEQUENCE
   CLOSE ALL
RETURN c

// The tag walked to its end.
STATIC PROCEDURE Walk()
   LOCAL n := 0
   USE rmd EXCLUSIVE
   SET ORDER TO 1
   GO TOP
   DO WHILE ! Eof() .AND. n < 1000
      ++n
      SKIP
   ENDDO
   CLOSE
RETURN

STATIC PROCEDURE SetNote( nRecord, c )
   USE rmd EXCLUSIVE
   GO nRecord
   REPLACE NOTE WITH c
   CLOSE
RETURN

// Every record's memo's length.
STATIC FUNCTION Notes()
   LOCAL i, c := ""
   USE rmd EXCLUSIVE
   FOR i := 1 TO LastRec()
      GO i
      c += " " + LTrim( Str( Len( NOTE ) ) )
   NEXT
   CLOSE
RETURN c

STATIC FUNCTION Size()
   LOCAL h := FOpen( "rmd.dbt" ), n := FSeek( h, 0, FS_END )
   FClose( h )
RETURN LTrim( Str( n ) )

STATIC PROCEDURE PutBytes( cFile, nAt, cBytes )
   LOCAL h := FOpen( cFile, FO_READWRITE )
   FSeek( h, nAt )
   FWrite( h, cBytes )
   FClose( h )
RETURN

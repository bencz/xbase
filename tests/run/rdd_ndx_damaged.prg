// NDX files damaged (written by hand: keys of 4 characters, 42 entries a page): a header that is none (its key length
// 0, an entry size that does not agree, a root past the file) refused at opening; a page that says more entries than
// a page holds; a child of 0, one past the file's pages; a branch that is its own child (a loop past the levels a tree
// may have); a count that reads the same leaf again and again (more pages than the file has); a header's next page
// past the file's end (the pages added go at its end). The others fail as an error and the program goes on (the output
// is xbase's, not Clipper's). The files start with "rnd", deleted at the end.
REQUEST DBFNDX

FIELD K

PROCEDURE Main()
   LOCAL i
   rddSetDefault( "DBFNDX" )
   dbCreate( "rndt", { { "K", "C", 4, 0 } } )
   USE rndt EXCLUSIVE
   FOR i := 1 TO 2
      APPEND BLANK
      REPLACE K WITH Chr( 96 + i )
   NEXT
   CLOSE ALL
   Try( "key length 0", Head( 1, 3, 0, 12 ) + Leaf( { 1, 2 } ) + Leaf( {} ), {|| Walk() } )
   Try( "entry size", Head( 1, 3, 4, 16 ) + Leaf( { 1, 2 } ) + Leaf( {} ), {|| Walk() } )
   Try( "root past the file", Head( 7, 8, 4, 12 ) + Leaf( { 1, 2 } ) + Leaf( {} ), {|| Walk() } )
   Try( "whole", Head( 1, 3, 4, 12 ) + Leaf( { 1, 2 } ) + Leaf( {} ), {|| Walk() } )
   Try( "count 43", Head( 1, 2, 4, 12 ) + L2Bin( 43 ) + Right( Leaf( { 1, 2 } ), 508 ), {|| Walk() } )
   Try( "child 0, walked", Head( 1, 3, 4, 12 ) + Branch( { 2, 0 } ) + Leaf( { 1, 2 } ), {|| Walk() } )
   Try( "child 0, bottom", Head( 1, 3, 4, 12 ) + Branch( { 2, 0 } ) + Leaf( { 1, 2 } ), {|| dbGoBottom(), RecNo() } )
   Try( "child past", Head( 1, 3, 4, 12 ) + Branch( { 9, 2 } ) + Leaf( { 1, 2 } ), {|| Walk() } )
   Try( "loop", Head( 1, 3, 4, 12 ) + Branch( { 1, 1 } ) + Leaf( { 1, 2 } ), {|| Walk() } )
   Try( "same leaf", Head( 1, 3, 4, 12 ) + Branch( AFill( Array( 43 ), 2 ) ) + Leaf( { 1, 2 } ), ;
        {|| ordKeyCount() } )
   Try( "next past", Head( 1, 1000, 4, 12 ) + Leaf( { 1, 2 } ), {|| Grow() } )
   CLOSE ALL
   AEval( Directory( "rnd*.*" ), {| a | FErase( a[ 1 ] ) } )
RETURN

// The index of bytes cFile over the table, opened, and bAction run: its result, or the error's.
STATIC PROCEDURE Try( cTitle, cFile, bAction )
   LOCAL h := FCreate( "rndi.ndx" ), x
   FWrite( h, cFile )
   FClose( h )
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      USE rndt INDEX rndi EXCLUSIVE
      x := Eval( bAction )
   RECOVER USING x
      x := x:subSystem + "/" + LTrim( Str( x:subCode ) ) + " " + x:description
   END SEQUENCE
   CLOSE ALL
   ? cTitle + ":", x
RETURN

// A header of root nRoot, next page nNext, keys of nLen characters in entries of nSize bytes, 42 a page.
STATIC FUNCTION Head( nRoot, nNext, nLen, nSize )
RETURN PadR( L2Bin( nRoot ) + L2Bin( nNext ) + L2Bin( 0 ) + I2Bin( nLen ) + I2Bin( 42 ) + I2Bin( 0 ) + ;
             I2Bin( nSize ) + Replicate( Chr( 0 ), 4 ) + "K", 512, Chr( 0 ) )

// A leaf of the records aRecs, each with its key ("a" for record 1, ...).
STATIC FUNCTION Leaf( aRecs )
   LOCAL c := L2Bin( Len( aRecs ) ), i
   FOR i := 1 TO Len( aRecs )
      c += L2Bin( 0 ) + L2Bin( aRecs[ i ] ) + PadR( Chr( 96 + aRecs[ i ] ), 4 )
   NEXT
RETURN PadR( c, 512, Chr( 0 ) )

// A branch of the children aKids, the key before each but the last its child's number as a letter.
STATIC FUNCTION Branch( aKids )
   LOCAL c := L2Bin( Len( aKids ) - 1 ), i
   FOR i := 1 TO Len( aKids )
      c += L2Bin( aKids[ i ] ) + L2Bin( 0 ) + iif( i < Len( aKids ), PadR( Chr( 96 + i ), 4 ), "" )
   NEXT
RETURN PadR( c, 512, Chr( 0 ) )

// The records in the order.
STATIC FUNCTION Walk()
   LOCAL c := ""
   GO TOP
   DO WHILE ! Eof()
      c += LTrim( Str( RecNo() ) ) + Trim( K ) + " "
      SKIP
   ENDDO
RETURN c

// 60 records more (the leaf splits): the index file's size after, its keys, the first records in order.
STATIC FUNCTION Grow()
   LOCAL i
   FOR i := 1 TO 60
      APPEND BLANK
      REPLACE K WITH Str( i, 4 )
   NEXT
   dbCommit()
RETURN LTrim( Str( Directory( "rndi.ndx" )[ 1 ][ 2 ] ) ) + " bytes, " + LTrim( Str( ordKeyCount() ) ) + " keys, " + ;
       Left( Walk(), 12 )

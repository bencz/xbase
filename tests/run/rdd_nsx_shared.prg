// NSX files another area changes while one has them open shared, and NSX files whose header or links are damaged
// (docs/rdd.md#files). Two areas share a table and its NSX file: one fills the header's 50 tag slots, the other, which
// read the file when it held two tags, adds tags (refused: no slot left; the file still opens with its 50 tags); a tag
// the other area added is replaced and removed by this one; a tag made again by the other area with a key of another
// kind and length is an error in this one, never a walk with the old key's geometry; a key's text ending in blanks is
// the same key read back. Then a header whose file length falls short of the file (new pages go after the last one,
// never over a live page), is not a whole count of pages (the file is no NSX file), and a tag whose root is no page's
// start (an error, not a page read across two). The files start with "nsxsh", deleted at the end.
#include "fileio.ch"

REQUEST DBFNSX

FIELD C, N

STATIC s_nSeed := 77

STATIC FUNCTION Rnd( n )
   s_nSeed := ( s_nSeed * 1103 + 12345 ) % 1000003
RETURN Int( s_nSeed / 7 ) % n

// Each order of the current area: its name, its entries walked and whether their keys came in order.
STATIC PROCEDURE Check( cStep )
   LOCAL i, n, k, kPrev, lOrdered, e
   ? cStep
   FOR i := 1 TO ordCount()
      ordSetFocus( i )
      BEGIN SEQUENCE WITH {| x | Break( x ) }
         n := 0
         lOrdered := .T.
         kPrev := NIL
         GO TOP
         DO WHILE ! Eof()
            k := ordKeyVal()
            IF kPrev != NIL .AND. iif( ordDescend(), k > kPrev, k < kPrev )
               lOrdered := .F.
            ENDIF
            kPrev := k
            n++
            SKIP
         ENDDO
         ?? "", ordName( i ) + ":" + LTrim( Str( n ) ) + iif( lOrdered, "", "!" )
      RECOVER USING e
         ?? "", ordName( i ) + ":error", e:subSystem, LTrim( Str( e:genCode ) ), LTrim( Str( e:subCode ) )
      END SEQUENCE
   NEXT
   ordSetFocus( 1 )
RETURN

// The little-endian number of `nLen` bytes at `nPos` of the file open as `h`, and the bytes written there.
STATIC FUNCTION GetLE( h, nPos, nLen )
   LOCAL c := Space( nLen ), n := 0, i
   FSeek( h, nPos, FS_SET )
   FRead( h, @c, nLen )
   FOR i := nLen TO 1 STEP -1
      n := n * 256 + Asc( SubStr( c, i, 1 ) )
   NEXT
RETURN n

STATIC PROCEDURE PutLE( h, nPos, nLen, n )
   LOCAL c := "", i
   FOR i := 1 TO nLen
      c += Chr( n % 256 )
      n := Int( n / 256 )
   NEXT
   FSeek( h, nPos, FS_SET )
   FWrite( h, c )
RETURN

STATIC PROCEDURE Build()
   LOCAL i
   AEval( Directory( "nsxsh*.*" ), {| f | FErase( f[ 1 ] ) } )
   dbCreate( "nsxsh", { { "C", "C", 10, 0 }, { "N", "N", 6, 0 } } )
   USE nsxsh EXCLUSIVE
   FOR i := 1 TO 300
      APPEND BLANK
      REPLACE C WITH Str( Rnd( 100000 ), 10 ), N WITH Rnd( 1000 )
   NEXT
   INDEX ON C TAG T1
   INDEX ON N TAG T2
   CLOSE
RETURN

STATIC PROCEDURE Shared()
   LOCAL i, e, nTags, cKey
   Build()
   USE nsxsh SHARED NEW ALIAS SA
   USE nsxsh SHARED NEW ALIAS SB
   ? "B adds", LTrim( Str( ordCount() ) )
   i := ordCount()
   DO WHILE i < 50
      i++
      cKey := "Right( C, " + LTrim( Str( 1 + i % 9 ) ) + " )"
      INDEX ON &( cKey ) TAG ( "B" + LTrim( Str( i ) ) )
   ENDDO
   ?? " to", LTrim( Str( ordCount() ) )
   BEGIN SEQUENCE WITH {| x | Break( x ) }
      INDEX ON C TAG B51
      ? "B51 added"
   RECOVER USING e
      ? "B51", e:subSystem, LTrim( Str( e:genCode ) ), LTrim( Str( e:subCode ) )
   END SEQUENCE
   SELECT SA
   ? "A has", LTrim( Str( ordCount() ) )
   nTags := 0
   FOR i := 1 TO 15
      BEGIN SEQUENCE WITH {| x | Break( x ) }
         INDEX ON C TAG ( "A" + LTrim( Str( i ) ) )
         nTags++
      RECOVER USING e
         IF i == 1
            ? "A1", e:subSystem, LTrim( Str( e:genCode ) ), LTrim( Str( e:subCode ) )
         ENDIF
      END SEQUENCE
   NEXT
   ? "A added", LTrim( Str( nTags ) )
   // a tag the other area added: replaced here (its slot and header page kept, its pages freed), then removed
   INDEX ON N TAG B50 DESCENDING
   ? "B50 replaced by A", ordDescend( "B50" ), IndexKey( ordNumber( "B50" ) )
   SELECT SB
   ? "B sees", ordDescend( "B50" ), IndexKey( ordNumber( "B50" ) )
   SELECT SA
   ordDestroy( "B50" )
   ? "A removed B50", LTrim( Str( ordCount() ) )
   SELECT SB
   ordSetFocus( "B50" )
   BEGIN SEQUENCE WITH {| x | Break( x ) }
      GO TOP
      ? "B walks B50", Eof()
   RECOVER USING e
      ? "B walks B50:", e:subSystem, LTrim( Str( e:genCode ) ), LTrim( Str( e:subCode ) )
   END SEQUENCE
   // T1 made again by B on a number: A's T1 (a 10-byte character key) finds no page
   ordSetFocus( "T1" )
   INDEX ON N TAG T1
   SELECT SA
   ordSetFocus( "T1" )
   BEGIN SEQUENCE WITH {| x | Break( x ) }
      GO TOP
      ? "A walks T1", ordKeyCount()
   RECOVER USING e
      ? "A walks T1:", e:subSystem, LTrim( Str( e:genCode ) ), LTrim( Str( e:subCode ) )
   END SEQUENCE
   CLOSE ALL
   USE nsxsh EXCLUSIVE
   ? "opened", LTrim( Str( ordCount() ) ), ordName( 1 ), ordName( 2 ), ordName( ordCount() )
   Check( "after sharing" )
   CLOSE
RETURN

// A tag whose key's text ends in blanks (its header keeps them, reads them back without): still this area's tag after
// the other area changes the file.
STATIC PROCEDURE Blanks()
   LOCAL e
   Build()
   USE nsxsh SHARED NEW ALIAS SA
   ordCreate( , "TB", "C  ", {|| C } )
   USE nsxsh SHARED NEW ALIAS SB
   GO 1
   RLock()
   REPLACE C WITH "zzz"
   UNLOCK
   SELECT SA
   ordSetFocus( "TB" )
   BEGIN SEQUENCE WITH {| x | Break( x ) }
      GO BOTTOM
      ? "key with blanks", ordKeyCount(), C
   RECOVER USING e
      ? "key with blanks:", e:subSystem, LTrim( Str( e:genCode ) ), LTrim( Str( e:subCode ) )
   END SEQUENCE
   CLOSE ALL
RETURN

STATIC PROCEDURE Damaged()
   LOCAL h, i, e, nHead, nEnd
   // a file length short of the file: new pages after the last one
   Build()
   h := FOpen( "nsxsh.nsx", FO_READWRITE )
   nEnd := FSeek( h, 0, FS_END )
   PutLE( h, 10, 4, 4096 )
   FClose( h )
   USE nsxsh EXCLUSIVE
   FOR i := 1 TO 300
      GO 1 + Rnd( LastRec() )
      REPLACE C WITH Str( Rnd( 100000 ), 10 ), N WITH Rnd( 1000 )
   NEXT
   Check( "short length" )
   CLOSE
   h := FOpen( "nsxsh.nsx" )
   ? "grew", FSeek( h, 0, FS_END ) > nEnd, GetLE( h, 10, 4 ) == FSeek( h, 0, FS_END )
   FClose( h )
   // a length that is no whole count of pages, then none (the file's end)
   FOR EACH i IN { 5000, 0 }
      h := FOpen( "nsxsh.nsx", FO_READWRITE )
      PutLE( h, 10, 4, i )
      FClose( h )
      BEGIN SEQUENCE WITH {| x | Break( x ) }
         USE nsxsh EXCLUSIVE
         ? "length", LTrim( Str( i ) ), "opened", LTrim( Str( ordCount() ) )
         REPLACE C WITH "x"
         Check( " " )
      RECOVER USING e
         ? "length", LTrim( Str( i ) ), e:subSystem, LTrim( Str( e:genCode ) ), LTrim( Str( e:subCode ) )
      END SEQUENCE
      CLOSE
   NEXT
   // T1's root half a page into a page that ends the file, where the bytes read are an empty root leaf's
   h := FOpen( "nsxsh.nsx", FO_READWRITE )
   nEnd := FSeek( h, 0, FS_END )
   FWrite( h, Replicate( Chr( 0 ), 512 ) + Chr( 3 ) + Chr( 2 ) + Chr( 0 ) + Chr( 0 ) + Chr( 6 ) + Chr( 0 ) + ;
      Replicate( Chr( 0 ), 1018 ) )
   nHead := GetLE( h, 26, 4 )
   PutLE( h, nHead + 2, 4, nEnd + 512 )
   PutLE( h, 10, 4, nEnd + 2048 )
   FClose( h )
   USE nsxsh EXCLUSIVE
   Check( "root off a page" )
   CLOSE
   AEval( Directory( "nsxsh*.*" ), {| f | FErase( f[ 1 ] ) } )
RETURN

PROCEDURE Main()
   rddSetDefault( "DBFNSX" )
   Shared()
   Blanks()
   Damaged()
RETURN

// SET DESCENDING in a shared table (NTX, CDX, NSX and SIx's CDX): area ta walks the order turned, area tb the same
// order as built, and tb changes keys and appends records between ta's moves. ta's walks, seeks, key numbers, counts
// and scopes stay those of tb's order the other way round, read again from the file after each change.
#include "ord.ch"

FIELD NAME

PROCEDURE Main()
   LOCAL cRdd
   FOR EACH cRdd IN { "DBFNTX", "DBFCDX", "DBFNSX", "SIXCDX" }
      Shared( cRdd )
   NEXT
   FErase( "rdddsh.dbf" )
   FErase( "rdddsh.ntx" )
   FErase( "rdddsh.cdx" )
RETURN

// The records of an area's order from its top, as numbers.
STATIC FUNCTION Walk( cAlias )
   LOCAL a := {}
   ( cAlias )->( dbGoTop() )
   DO WHILE ! ( cAlias )->( Eof() )
      AAdd( a, ( cAlias )->( RecNo() ) )
      ( cAlias )->( dbSkip() )
   ENDDO
RETURN a

STATIC FUNCTION Back( a )
   LOCAL r := {}, i
   FOR i := Len( a ) TO 1 STEP -1
      AAdd( r, a[ i ] )
   NEXT
RETURN r

STATIC FUNCTION Same( a1, a2 )
   LOCAL i
   IF Len( a1 ) != Len( a2 )
      RETURN .F.
   ENDIF
   FOR i := 1 TO Len( a1 )
      IF a1[ i ] != a2[ i ]
         RETURN .F.
      ENDIF
   NEXT
RETURN .T.

STATIC FUNCTION Text( a )
   LOCAL c := "", x
   FOR EACH x IN a
      c += LTrim( Str( x ) ) + " "
   NEXT
RETURN c

// ta against tb: the walk, each record's key number, the count, a seek of every key and (`lSoft`) soft seeks between
// them (a scope makes those no mirror: a key before tb's scope is past ta's).
STATIC PROCEDURE Check( cWhat, lSoft )
   LOCAL aA := Walk( "ta" ), aB := Walk( "tb" ), lOk := Same( aA, Back( aB ) ), n, i, c
   n := ta->( ordKeyCount() )
   lOk := lOk .AND. n == tb->( ordKeyCount() ) .AND. n == Len( aA )
   FOR i := 1 TO Len( aA )
      ta->( dbGoto( aA[ i ] ) )
      lOk := lOk .AND. ta->( ordKeyNo() ) == i
   NEXT
   FOR EACH c IN { "A", "C", "E", "G", "M", "Q", "Z", "B", "N", "@" }
      ta->( dbSeek( c ) )
      tb->( dbSeek( c, , .T. ) ) // the last of the key in tb is the first in ta
      lOk := lOk .AND. ta->( Found() ) == tb->( Found() ) .AND. ;
             ( ! ta->( Found() ) .OR. ta->( RecNo() ) == tb->( RecNo() ) )
      IF lSoft
         ta->( dbSeek( c, .T. ) )
         tb->( dbSeek( c, .T., .T. ) ) // ta stops on the greatest key before it, tb's soft LAST on the same
         lOk := lOk .AND. ( ta->( Eof() ) .AND. tb->( Eof() ) .OR. ta->( RecNo() ) == tb->( RecNo() ) )
      ENDIF
   NEXT
   ? cWhat, iif( lOk, "same", "DIFFERENT" ), Text( aA )
   IF ! lOk
      ? "  tb:", Text( aB )
   ENDIF
RETURN

STATIC PROCEDURE Change( nRecord, cKey )
   tb->( dbGoto( nRecord ) )
   tb->( RLock() )
   tb->NAME := cKey
   tb->( dbUnlock() )
RETURN

STATIC PROCEDURE Shared( cRdd )
   LOCAL aKeys := { "M", "C", "X", "A", "Q", "F", "K", "T", "B", "W" }, i
   dbCreate( "rdddsh", { { "NAME", "C", 4, 0 } }, cRdd )
   USE rdddsh VIA cRdd EXCLUSIVE
   FOR i := 1 TO Len( aKeys )
      APPEND BLANK
      REPLACE NAME WITH aKeys[ i ]
   NEXT
   IF cRdd == "DBFNTX"
      INDEX ON NAME TO rdddsh
   ELSE
      INDEX ON NAME TAG name
   ENDIF
   CLOSE
   USE rdddsh VIA cRdd SHARED ALIAS ta NEW
   USE rdddsh VIA cRdd SHARED ALIAS tb NEW
   IF cRdd == "DBFNTX"
      ta->( ordListAdd( "rdddsh" ) )
      tb->( ordListAdd( "rdddsh" ) )
   ENDIF
   ta->( ordSetFocus( 1 ) )
   tb->( ordSetFocus( 1 ) )
   ta->( ordDescend( , , .T. ) )
   ? cRdd, ta->( ordDescend() ), tb->( ordDescend() )
   Check( "as made", .T. )
   ta->( dbGoto( 5 ) )
   Change( 5, "E" )
   ta->( dbSkip() )
   ? "skip after tb moved its key", ta->( RecNo() ), ta->NAME
   Check( "key changed", .T. )
   tb->( dbAppend() )
   tb->NAME := "G"
   tb->( dbAppend() )
   tb->NAME := "Z"
   tb->( dbUnlock() )
   Check( "appended", .T. )
   Change( 3, "B" )
   Change( 9, "N" )
   Check( "two more", .T. )
   ta->( ordScope( TOPSCOPE, "N" ) )
   ta->( ordScope( BOTTOMSCOPE, "C" ) )
   tb->( ordScope( TOPSCOPE, "C" ) )
   tb->( ordScope( BOTTOMSCOPE, "N" ) )
   Check( "scoped", .F. )
   Change( 6, "D" )
   Change( 8, "O" )
   Check( "scoped, changed", .F. )
   ta->( dbSeek( "A", .T. ) )
   ? "soft seek past the scope", ta->( Eof() ), ta->( Found() )
   ta->( dbSeek( "Z", .T. ) )
   ? "soft seek before the scope", ta->( RecNo() ), ta->NAME, ta->( Found() )
   ta->( dbSeek( "F", .T. ) )
   ? "soft seek in the scope", ta->( RecNo() ), ta->NAME, ta->( Found() )
   ta->( dbGoTop() )
   ta->( dbSkip( -1 ) )
   ? "before the top", ta->( Bof() ), ta->NAME
   ta->( dbGoBottom() )
   ta->( dbSkip() )
   ? "past the bottom", ta->( Eof() )
   CLOSE ALL
RETURN

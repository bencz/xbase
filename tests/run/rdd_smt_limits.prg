// SMT memos at their limits (docs/rdd.md#files). An array holding one large array many times is measured before a
// byte is written: past a memo's 32-bit length it is refused at once (1020), never written out first; held often but
// small, it is stored and read back. Arrays nested 256 deep are stored, 257 deep refused. Free runs of more blocks than
// the header's 16 bits hold (65536 and 70000 blocks of 1 byte) are listed in pieces, none lost, and taken again. The
// files start with "smtlim", deleted at the end.
#include "dbinfo.ch"
#include "fileio.ch"
#include "set.ch"

REQUEST DBFNSX

FIELD C, M

// The little-endian number of `nLen` bytes at `nPos` of file `cFile`.
STATIC FUNCTION GetLE( cFile, nPos, nLen )
   LOCAL h := FOpen( cFile ), c := Space( nLen ), n := 0, i
   FSeek( h, nPos, FS_SET )
   FRead( h, @c, nLen )
   FClose( h )
   FOR i := nLen TO 1 STEP -1
      n := n * 256 + Asc( SubStr( c, i, 1 ) )
   NEXT
RETURN n

// The header's next block and free runs (their blocks at their first block).
STATIC PROCEDURE Runs( cStep )
   LOCAL i, n
   COMMIT
   n := GetLE( "smtlim.smt", 18, 2 )
   ? cStep, "next", LTrim( Str( GetLE( "smtlim.smt", 0, 4 ) ) ), "runs"
   FOR i := 0 TO n - 1
      ?? "", LTrim( Str( GetLE( "smtlim.smt", 20 + 6 * i, 2 ) ) ) + "@" + ;
         LTrim( Str( GetLE( "smtlim.smt", 22 + 6 * i, 4 ) ) )
   NEXT
RETURN

STATIC FUNCTION Nested( n )
   LOCAL a := {}, i
   FOR i := 2 TO n
      a := { a }
   NEXT
RETURN a

STATIC FUNCTION Depth( a )
   LOCAL n := 1
   DO WHILE Len( a ) > 0
      a := a[ 1 ]
      n++
   ENDDO
RETURN n

PROCEDURE Main()
   LOCAL a, b, e, n
   AEval( Directory( "smtlim*.*" ), {| f | FErase( f[ 1 ] ) } )
   rddSetDefault( "DBFNSX" )
   SET MBLOCKSIZE TO 1
   dbCreate( "smtlim", { { "C", "C", 5, 0 }, { "M", "M", 10, 0 } } )
   SET MBLOCKSIZE TO 64
   USE smtlim EXCLUSIVE
   ? "block", LTrim( Str( dbInfo( DBI_MEMOBLOCKSIZE ) ) )
   APPEND BLANK
   b := Array( 65535 )
   a := Array( 65535 )
   AFill( a, b )
   BEGIN SEQUENCE WITH {| x | Break( x ) }
      REPLACE M WITH a
      ? "65535 x 65535 stored"
   RECOVER USING e
      ? "65535 x 65535", e:subSystem, LTrim( Str( e:genCode ) ), LTrim( Str( e:subCode ) )
   END SEQUENCE
   b := { "abc", 1.5, .T., Date() - Date(), NIL }
   a := Array( 1000 )
   AFill( a, b )
   REPLACE M WITH a
   ? "1000 x 5", Len( M ), Len( M[ 1000 ] ), M[ 1000, 1 ], M[ 1000, 2 ], M[ 1000, 3 ], M[ 1000, 4 ]
   REPLACE M WITH Nested( 256 )
   ? "nested 256", Depth( M )
   BEGIN SEQUENCE WITH {| x | Break( x ) }
      REPLACE M WITH Nested( 257 )
      ? "nested 257 stored"
   RECOVER USING e
      ? "nested 257", e:subSystem, LTrim( Str( e:genCode ) ), LTrim( Str( e:subCode ) ), Depth( M )
   END SEQUENCE
   REPLACE M WITH ""
   Runs( "empty" )
   FOR n := 1 TO 4
      APPEND BLANK
   NEXT
   GO 1
   REPLACE M WITH Replicate( "a", 70000 )
   GO 2
   REPLACE M WITH "b"
   GO 3
   REPLACE M WITH Replicate( "c", 65536 )
   GO 4
   REPLACE M WITH "d"
   Runs( "written" )
   GO 1
   REPLACE M WITH ""
   Runs( "70000 freed" )
   GO 3
   REPLACE M WITH ""
   Runs( "65536 freed" )
   GO 5
   REPLACE M WITH Replicate( "e", 65535 )
   Runs( "65535 taken" )
   REPLACE M WITH Replicate( "f", 4466 )
   Runs( "4466 taken" )
   CLOSE
   USE smtlim EXCLUSIVE
   GO 5
   ? "read", Len( M ), Right( M, 1 )
   GO 2
   ?? "", M
   CLOSE
   AEval( Directory( "smtlim*.*" ), {| f | FErase( f[ 1 ] ) } )
RETURN

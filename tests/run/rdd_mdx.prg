// The DBFMDX driver (dBASE IV tables, memos and MDX orders), as Clipper 5.3's: the expected output is Clipper's
// running this same program. A table of every field type with memos; tags of character, number and date keys,
// descending, unique and with a FOR condition, opened with the table; navigation, SEEK in every tag, positions, keys
// changed, appended, deleted and packed, REINDEX and ZAP; DELETE TAG; a logical key; two areas sharing the table.
// The files start with "rmx", deleted at the end.
#include "ord.ch"

REQUEST DBFMDX

FIELD NAME, NUM, DT, FLAG, NOTE

PROCEDURE Main()
   LOCAL i, aNum := { 3.5, -2, 10, 0, 7.25, -2, 100, 1.5 }, bErr, oErr
   SET DATE ANSI
   SET CENTURY ON
   rddSetDefault( "DBFMDX" )
   ? "driver", rddSetDefault(), Upper( ordBagExt() )
   dbCreate( "rmx", { { "NAME", "C", 12, 0 }, { "NUM", "N", 10, 2 }, { "DT", "D", 8, 0 }, { "FLAG", "L", 1, 0 }, ;
      { "NOTE", "M", 10, 0 } } )
   USE rmx EXCLUSIVE
   FOR i := 1 TO Len( aNum )
      APPEND BLANK
      REPLACE NAME WITH { "pear", "apple", "fig", "kiwi", "plum", "apple", "date", "lime" }[ i ], NUM WITH aNum[ i ], ;
         FLAG WITH i % 2 == 0
      IF i % 3 != 0
         REPLACE DT WITH D8( "2024010" + Str( i, 1 ) )
      ENDIF
      IF i % 2 == 1
         REPLACE NOTE WITH Replicate( Chr( 64 + i ), i * 70 )
      ENDIF
   NEXT
   INDEX ON NAME TAG BYNAME
   INDEX ON NUM TAG BYNUM
   INDEX ON DT TAG BYDATE DESCENDING
   INDEX ON NAME TAG UNAME UNIQUE
   INDEX ON Upper( NAME ) TAG POS FOR NUM > 0
   bErr := ErrorBlock( {| e | Break( e ) } )
   BEGIN SEQUENCE
      INDEX ON FLAG TAG BYFLAG
   RECOVER USING oErr
      ? "logical key:", oErr:subSystem, oErr:subCode, oErr:genCode, oErr:description
   END SEQUENCE
   ErrorBlock( bErr )
   CLOSE ALL
   USE rmx EXCLUSIVE
   ? "orders", ordName( 1 ), ordName( 2 ), ordName( 3 ), ordName( 4 ), ordName( 5 ), IndexOrd()
   ? "keys", ordKey( 1 ), ordKey( 2 ), ordFor( 5 ), ordFor( 1 )
   FOR i := 1 TO 5
      Walk( i )
   NEXT
   SET ORDER TO TAG BYNAME
   ? "seek apple", dbSeek( "apple" ), Rec(), dbSeek( "app" ), Rec()
   ? "seek none", dbSeek( "banana" ), Rec(), Eof(), dbSeek( "banana", .T. ), Rec(), NAME
   SET ORDER TO TAG BYNUM
   ? "seek num", dbSeek( -2 ), Rec(), dbSeek( 7.25 ), Rec(), dbSeek( 5, .T. ), Rec(), NUM, dbSeek( 0 ), Rec()
   SET ORDER TO TAG BYDATE
   ? "seek date", dbSeek( D8( "20240104" ) ), Rec(), dbSeek( CToD( "" ) ), Rec()
   GO TOP
   ? "date top", Rec(), DToS( DT )
   SET ORDER TO TAG UNAME
   ? "unique", dbSeek( "apple" ), Rec()
   // changes keep every tag: keys changed, a record appended, one deleted and packed
   SET ORDER TO 0
   GO 3
   REPLACE NAME WITH "zucchini", NUM WITH -50
   GO 6
   REPLACE NAME WITH "banana", DT WITH D8( "20231231" )
   APPEND BLANK
   REPLACE NAME WITH "cherry", NUM WITH 2.5, DT WITH D8( "20240115" ), NOTE WITH "new memo"
   GO 1
   REPLACE NOTE WITH Replicate( "q", 500 )
   FOR i := 1 TO 5
      Walk( i )
   NEXT
   GO 4
   DELETE
   GO 7
   DELETE
   PACK
   ? "packed", LTrim( Str( LastRec() ) )
   FOR i := 1 TO 5
      Walk( i )
   NEXT
   FOR i := 1 TO LastRec()
      GO i
      ?? " " + LTrim( Str( Len( NOTE ) ) )
   NEXT
   REINDEX
   Walk( 2 )
   DELETE TAG UNAME
   ? "after delete", ordName( 1 ), ordName( 2 ), ordName( 3 ), ordName( 4 ), ordName( 5 )
   CLOSE ALL
   SET AUTOPEN OFF
   USE rmx EXCLUSIVE
   ? "autopen off", ordName( 1 )
   CLOSE ALL
   SET AUTOPEN ON
   SET AUTORDER TO 2
   USE rmx EXCLUSIVE
   ? "autorder", IndexOrd(), ordName( IndexOrd() ), Rec(), NUM
   CLOSE ALL
   SET AUTORDER TO 0
   Shared()
   USE rmx EXCLUSIVE
   ZAP
   ? "zap", LTrim( Str( LastRec() ) )
   APPEND BLANK
   REPLACE NAME WITH "only", NUM WITH 1
   Walk( 1 )
   CLOSE ALL
   FErase( "rmx.dbf" )
   FErase( "rmx.dbt" )
   FErase( "rmx.mdx" )
RETURN

// Two areas on the table, shared: a change of one seen by the other's order, an append of the other by the first's.
STATIC PROCEDURE Shared()
   USE rmx SHARED NEW ALIAS one
   USE rmx SHARED NEW ALIAS two
   SELECT one
   GO 2
   ? "shared", RLock(), dbRLock( 3 ), FLock()
   REPLACE NAME WITH "aardvark"
   dbUnlock()
   SELECT two
   SET ORDER TO TAG BYNAME
   GO TOP
   ? "seen", Rec(), NAME
   APPEND BLANK
   REPLACE NAME WITH "zebra", NUM WITH 9
   dbUnlock()
   SELECT one
   SET ORDER TO TAG BYNAME
   GO BOTTOM
   ? "appended", Rec(), NAME, LTrim( Str( LastRec() ) )
   CLOSE ALL
RETURN

// The record number, as text.
STATIC FUNCTION Rec()
RETURN LTrim( Str( RecNo() ) )

// A date from its eight figures (Clipper 5.3 has no SToD()).
STATIC FUNCTION D8( c )
RETURN CToD( Left( c, 4 ) + "." + SubStr( c, 5, 2 ) + "." + Right( c, 2 ) )

// The records in tag n's order: record numbers and keys.
STATIC PROCEDURE Walk( n )
   LOCAL c := ""
   SET ORDER TO n
   GO TOP
   DO WHILE ! Eof()
      c += " " + LTrim( Str( RecNo() ) )
      SKIP
   ENDDO
   ? ordName( n ) + ":" + c
   c := ""
   GO BOTTOM
   DO WHILE ! Bof()
      c += " " + LTrim( Str( RecNo() ) )
      SKIP -1
   ENDDO
   ?? " /" + c
RETURN

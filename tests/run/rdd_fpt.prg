// FPT memos (DBFCDX) against Clipper 5.3's bytes: after each step the file's length and a checksum of its bytes (the
// writer's signature, bytes 8-15, left out) and the memos read back are those of Clipper's run of this program. Memos
// added, grown and shrunk at the end, rewritten in the middle (the new memo placed first, in the smallest free area
// that fits, then the old blocks freed), emptied; a memo field 4 bytes wide; PACK; more free areas than the list's page
// holds; ZAP; two areas writing memos of one shared table; an FPT table opened by DBFNTX and a DBT table by DBFCDX (the
// memo format comes from the table's version byte); a file without the FlexFile mark; memos around the length written
// at once. xbase's own (docs/rdd.md): the 4-byte field (Clipper's is 10 bytes), PACK, which gives the memos kept the
// start of the file (Clipper's leaves the file as it is), and with it the steps up to ZAP, and DBFNTX reading the FPT
// table (Clipper's reads no memo there). The files start with "rdd_fpt", deleted at the end.
REQUEST DBFCDX
FIELD M, M4
PROCEDURE Main()
   LOCAL i
   rddSetDefault( "DBFCDX" )
   dbCreate( "rdd_fpt", { { "ID", "N", 3, 0 }, { "M", "M", 10, 0 }, { "M4", "M", 4, 0 } } )
   USE rdd_fpt EXCLUSIVE NEW
   ? "struct:", dbStruct()[ 2, 3 ], dbStruct()[ 3, 3 ]
   ? "rdd:", RddName(), Header(), RecSize()
   FOR i := 1 TO 5
      APPEND BLANK
   NEXT
   Put( 1, Replicate( "A", 10 ) )
   Put( 2, Replicate( "B", 100 ) )
   Put( 3, Replicate( "C", 56 ) )
   Put( 4, Replicate( "D", 200 ) )
   Put( 5, Replicate( "E", 30 ) )
   Show( "five", "rdd_fpt", 5 )
   Put( 5, Replicate( "F", 150 ) )
   Show( "grow at end", "rdd_fpt", 5 )
   Put( 5, Replicate( "G", 5 ) )
   Show( "shrink at end", "rdd_fpt", 5 )
   Put( 2, Replicate( "H", 300 ) )
   Show( "rewrite middle", "rdd_fpt", 5 )
   Put( 1, "" )
   Show( "empty 1", "rdd_fpt", 5 )
   Put( 3, Replicate( "I", 20 ) )
   Show( "reuse", "rdd_fpt", 5 )
   GO 4
   REPLACE M4 WITH "four"
   Show( "width 4", "rdd_fpt", 5 )
   Put( 1, Replicate( "J", 40 ) )
   Show( "best fit", "rdd_fpt", 5 )
   FOR i := 1 TO 5
      Put( i, "" )
   NEXT
   GO 4
   REPLACE M4 WITH ""
   Show( "all empty", "rdd_fpt", 5 )
   FOR i := 1 TO 5
      Put( i, Replicate( Chr( 64 + i ), i * 37 ) )
   NEXT
   Show( "again", "rdd_fpt", 5 )
   Put( 4, Replicate( "x", 180 ) )
   Put( 5, Replicate( "y", 10 ) )
   Put( 2, "" )
   Put( 4, Replicate( "z", 10 ) )
   Show( "exact fit marks", "rdd_fpt", 5 )
   DELETE FOR RecNo() % 2 == 0
   PACK
   Show( "pack", "rdd_fpt", 5 )
   FOR i := 1 TO 300
      APPEND BLANK
      REPLACE M WITH Replicate( "p", 20 )
   NEXT
   FOR i := 4 TO 303 STEP 2
      GO i
      REPLACE M WITH ""
   NEXT
   Show( "many free", "rdd_fpt", 5 )
   ZAP
   Show( "zap", "rdd_fpt", 5 )
   CLOSE
   USE rdd_fpt SHARED ALIAS sa NEW
   USE rdd_fpt SHARED ALIAS sb NEW
   sa->( dbAppend() )
   REPLACE sa->M WITH Replicate( "s", 70 )
   sa->( dbUnlock() )
   sb->( dbAppend() )
   REPLACE sb->M WITH Replicate( "t", 30 )
   sb->( dbUnlock() )
   sa->( dbGoTo( 1 ) )
   sa->( RLock() )
   REPLACE sa->M WITH Replicate( "u", 10 )
   sa->( dbUnlock() )
   sb->( dbGoTo( 1 ) )
   ? "shared:", Len( sb->M ), Left( sb->M, 1 ), sb->( LastRec() )
   CLOSE ALL
   USE rdd_fpt EXCLUSIVE NEW
   Show( "after shared", "rdd_fpt", 5 )
   CLOSE
   USE rdd_fpt VIA "DBFNTX" NEW
   ? "fpt by DBFNTX:", RddName(), Len( M ), Left( M, 1 )
   REPLACE M WITH "via ntx"
   CLOSE
   USE rdd_fpt NEW
   Show( "written by DBFNTX", "rdd_fpt", 5 )
   CLOSE
   dbCreate( "rdd_fpt_d", { { "M", "M", 10, 0 } }, "DBFNTX" )
   USE rdd_fpt_d VIA "DBFCDX" NEW
   APPEND BLANK
   REPLACE M WITH "dbt memo"
   ? "dbt by DBFCDX:", RddName(), M, File( "rdd_fpt_d.dbt" ), File( "rdd_fpt_d.fpt" )
   CLOSE
   FErase( "rdd_fpt.dbf" )
   FErase( "rdd_fpt.fpt" )
   FErase( "rdd_fpt_d.dbf" )
   FErase( "rdd_fpt_d.dbt" )
   Plain()
   Joined()
RETURN

// Memos around the length written with their head at once (4088 bytes of text): one byte below, at, and above it,
// grown and shrunk across it; the bytes are the reference's.
STATIC PROCEDURE Joined()
   LOCAL i, aLen := { 4087, 4088, 4089, 4100, 4088, 1, 4089, 0, 4087 }
   dbCreate( "rdd_fpt_j", { { "M", "M", 10, 0 } } )
   USE rdd_fpt_j EXCLUSIVE NEW
   FOR i := 1 TO 3
      APPEND BLANK
   NEXT
   FOR i := 1 TO Len( aLen )
      Put( ( i - 1 ) % 3 + 1, Replicate( Chr( 65 + i ), aLen[ i ] ) )
   NEXT
   Show( "joined", "rdd_fpt_j", 3 )
   CLOSE
   FErase( "rdd_fpt_j.dbf" )
   FErase( "rdd_fpt_j.fpt" )
RETURN

// A file without the FlexFile mark (FoxPro's): no free list kept, the blocks freed lost; PACK keeps it so, its header
// 512 bytes; ZAP makes it a FlexFile file, as Clipper's does.
STATIC PROCEDURE Plain()
   LOCAL i, h
   dbCreate( "rdd_fpt_p", { { "M", "M", 10, 0 } } )
   USE rdd_fpt_p EXCLUSIVE NEW
   FOR i := 1 TO 5
      APPEND BLANK
      REPLACE M WITH Replicate( Chr( 64 + i ), i * 30 )
   NEXT
   CLOSE
   h := FOpen( "rdd_fpt_p.fpt", 2 )
   FSeek( h, 512, 0 )
   FWrite( h, Replicate( Chr( 0 ), 10 ) )
   FClose( h )
   USE rdd_fpt_p EXCLUSIVE NEW
   GO 2
   REPLACE M WITH Replicate( "x", 200 )
   Show( "bigger", "rdd_fpt_p", 6 )
   GO 4
   REPLACE M WITH ""
   Show( "emptied", "rdd_fpt_p", 6 )
   GO 3
   REPLACE M WITH Replicate( "y", 20 )
   Show( "rewrite", "rdd_fpt_p", 6 )
   APPEND BLANK
   REPLACE M WITH Replicate( "z", 50 )
   Show( "append", "rdd_fpt_p", 6 )
   PACK
   Show( "pack", "rdd_fpt_p", 6 )
   GO 2
   REPLACE M WITH Replicate( "w", 10 )
   Show( "after pack", "rdd_fpt_p", 6 )
   ZAP
   Show( "zap", "rdd_fpt_p", 6 )
   APPEND BLANK
   REPLACE M WITH "after zap"
   Show( "after zap", "rdd_fpt_p", 6 )
   CLOSE
   FErase( "rdd_fpt_p.dbf" )
   FErase( "rdd_fpt_p.fpt" )
RETURN

STATIC PROCEDURE Put( n, c )
   GO n
   REPLACE M WITH c
RETURN

// The memo file's length, a checksum of its bytes (the writer's signature, bytes 8-15, left out) and the first memos.
// The table is closed while its file is read: an exclusive table's files cannot be opened again everywhere.
STATIC PROCEDURE Show( c, cTable, nMemos )
   LOCAL s, i, n := 0, cMemos := ""
   CLOSE
   s := FileBytes( cTable + ".fpt" )
   USE ( cTable ) EXCLUSIVE NEW
   s := Left( s, 8 ) + Replicate( Chr( 0 ), 8 ) + SubStr( s, 17 )
   FOR i := 1 TO Len( s )
      n := ( n * 31 + Asc( SubStr( s, i, 1 ) ) ) % 1000000007
   NEXT
   FOR i := 1 TO Min( LastRec(), nMemos )
      GO i
      cMemos += " " + LTrim( Str( Len( M ) ) ) + Left( M, 1 )
   NEXT
   ? c, Len( s ), n, cMemos
RETURN

STATIC FUNCTION FileBytes( cFile )
   LOCAL h := FOpen( cFile ), n := FSeek( h, 0, 2 ), s := Space( n )
   FSeek( h, 0, 0 )
   FRead( h, @s, n )
   FClose( h )
RETURN s

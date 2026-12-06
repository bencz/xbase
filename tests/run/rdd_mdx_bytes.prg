// MDX and dBASE IV DBT files as Clipper 5.3's DBFMDX writes them, byte for byte: each file's size and checksum, read
// with FOpen() and FRead(), are those of the files Clipper wrote running this same program (with its output sent to a
// file). MDX: trees of keys long enough that a block holds four, filled ascending, descending and at random, then
// keys changed one at a time (blocks split, emptied and left, the branches' keys following); keys of numbers of every
// kind of digits and decimals, dates, the empty date, FOR, DESCENDING and UNIQUE tags; REINDEX's layout; changes in a
// shared file. The header's date of the last change (bytes 44 to 46) is left out, and byte 246 of each tag's header,
// which Clipper sets after some changes (in a shared file, by a REINDEX after a change). DBT: memos appended, written
// over in place, moved (the old run at the free chain's head), emptied; Clipper writes leftovers of its memory between
// memos, so the header's fields, each record's memo head and text and the file's size are compared.
// The files start with "rmb", deleted at the end.
#include "fileio.ch"

REQUEST DBFMDX

FIELD K1, K2, K3, K, N, D, NOTE

PROCEDURE Main()
   rddSetDefault( "DBFMDX" )
   SET DATE ANSI
   SET CENTURY ON
   Trees()
   Changes()
   Kinds()
   Reindexed()
   Decimals()
   Shared()
   Memos()
   AEval( Directory( "rmb*.*" ), {| a | FErase( a[ 1 ] ) } )
RETURN

// Three tags of 200-byte keys, built ascending, descending and at random.
STATIC PROCEDURE Trees()
   LOCAL i
   dbCreate( "rmbt", { { "K1", "C", 200, 0 }, { "K2", "C", 200, 0 }, { "K3", "C", 200, 0 } } )
   USE rmbt EXCLUSIVE
   FOR i := 1 TO 30
      APPEND BLANK
      REPLACE K1 WITH StrZero( i, 3 ), K2 WITH StrZero( 100 - i, 3 ), K3 WITH StrZero( ( i * 17 ) % 31, 3 )
   NEXT
   INDEX ON K1 TAG A
   INDEX ON K2 TAG B
   INDEX ON K3 TAG C
   CLOSE
   Show( "rmbt.mdx" )
RETURN

// Keys changed one at a time: leaves emptied and left, branches' keys following, splits, equal keys.
STATIC PROCEDURE Changes()
   LOCAL i, aStep := { { 5, "055" }, { 3, "999" }, { 4, "999" }, { 1, "999" }, { 2, "999" }, { 6, "100" }, ;
      { 20, "100" }, { 7, "000" }, { 8, "000" }, { 9, "000" }, { 11, "000" }, { 12, "000" } }
   dbCreate( "rmbc", { { "K", "C", 200, 0 } } )
   USE rmbc EXCLUSIVE
   FOR i := 1 TO 20
      APPEND BLANK
      REPLACE K WITH StrZero( i * 10, 3 )
   NEXT
   INDEX ON K TAG A
   CLOSE
   FOR i := 1 TO Len( aStep )
      USE rmbc EXCLUSIVE
      GO aStep[ i ][ 1 ]
      REPLACE K WITH aStep[ i ][ 2 ]
      CLOSE
      IF i % 3 == 0
         Show( "rmbc.mdx" )
      ENDIF
   NEXT
   USE rmbc EXCLUSIVE
   SET ORDER TO 1
   ? "walk"
   GO TOP
   DO WHILE ! Eof()
      ?? " " + LTrim( Str( RecNo() ) )
      SKIP
   ENDDO
   CLOSE
RETURN

// Numbers of every kind of digits, dates, and the tags' options.
STATIC PROCEDURE Kinds()
   LOCAL i, a := { 0, 1, -1, 123, 99999, -9999, 7, 0.001, 12.25 }
   dbCreate( "rmbk", { { "K", "C", 10, 0 }, { "N", "N", 10, 2 }, { "I", "N", 12, 0 }, { "D", "D", 8, 0 } } )
   USE rmbk EXCLUSIVE
   FOR i := 1 TO Len( a )
      APPEND BLANK
      REPLACE K WITH Str( i % 3, 1 ), N WITH a[ i ], FIELD->I WITH a[ i ] * 1000000
      IF i % 2 == 0
         REPLACE D WITH CToD( "1999.12.31" ) + i * 400
      ENDIF
   NEXT
   INDEX ON N TAG NUM
   INDEX ON FIELD->I TAG INT
   INDEX ON N / 2 TAG HALF
   INDEX ON Int( N / 3 ) TAG THIRD
   INDEX ON N + 0.5 TAG PLUS
   INDEX ON -FIELD->I TAG NEG
   INDEX ON D TAG DT
   INDEX ON K TAG KFOR FOR N > 0
   INDEX ON K TAG KDESC DESCENDING
   INDEX ON K TAG KUNI UNIQUE
   INDEX ON K + Replicate( "x", 120 ) TAG LONG
   APPEND BLANK
   REPLACE K WITH "1", N WITH 7, D WITH CToD( "2001.01.01" )
   CLOSE
   Show( "rmbk.mdx" )
RETURN

// REINDEX makes the file anew: every tag's header, then their roots, then the keys record by record. Clipper leaves
// a copy of the old tag table in the header there (bytes 48 to 511), which is left out.
STATIC PROCEDURE Reindexed()
   LOCAL i
   dbCreate( "rmbr", { { "K", "C", 100, 0 }, { "N", "N", 6, 0 } } )
   USE rmbr EXCLUSIVE
   FOR i := 1 TO 40
      APPEND BLANK
      REPLACE K WITH StrZero( ( i * 7 ) % 41, 3 ), N WITH i
   NEXT
   INDEX ON K TAG KEY
   INDEX ON N TAG NUM
   INDEX ON K TAG KDS DESCENDING
   GO 5
   REPLACE K WITH "zzz"
   REINDEX
   CLOSE
   Show( "rmbr.mdx", 48, 511 )
   USE rmbr EXCLUSIVE
   ZAP
   APPEND BLANK
   REPLACE K WITH "one", N WITH 1
   CLOSE
   Show( "rmbr.mdx", 48, 511 )
RETURN

// Keys of numbers of mixed decimals (literals, fields, Round(), a division's SET DECIMALS) and of more than the 20
// digits a key keeps; changed and sought.
STATIC PROCEDURE Decimals()
   LOCAL i, c := ""
   dbCreate( "rmbd", { { "N", "N", 10, 3 }, { "W", "N", 30, 0 } } )
   USE rmbd EXCLUSIVE
   FOR i := 1 TO 12
      APPEND BLANK
      REPLACE N WITH ( i * 37 ) % 23 / 8 - 1, FIELD->W WITH 12345678901234567890123 * i - 7 * 10 ^ 22
   NEXT
   INDEX ON N * 1.25 TAG MUL
   INDEX ON Round( N, 1 ) TAG RND
   INDEX ON N / 4 TAG DIV
   INDEX ON N + 0.0001 TAG ADD
   INDEX ON FIELD->W TAG WIDE
   INDEX ON FIELD->W / 10 ^ 5 TAG WIDEDIV
   GO 3
   REPLACE N WITH 0.375, FIELD->W WITH 98765432109876543210987
   CLOSE
   Show( "rmbd.mdx" )
   USE rmbd EXCLUSIVE
   SET ORDER TO TAG RND
   c += " " + IIf( dbSeek( 0.4 ), "T", "F" ) + "/" + LTrim( Str( RecNo() ) )
   SET ORDER TO TAG WIDE
   c += " " + IIf( dbSeek( 98765432109876543210987 ), "T", "F" ) + "/" + LTrim( Str( RecNo() ) )
   ? "decimals" + c
   CLOSE
RETURN

// The same changes in a shared file, under its locks: keys changed and memos appended (a memo written over another in a
// shared file goes where the chain ends in xbase, over it in Clipper).
STATIC PROCEDURE Shared()
   LOCAL i
   dbCreate( "rmbs", { { "K", "C", 60, 0 }, { "N", "N", 6, 0 }, { "NOTE", "M", 10, 0 } } )
   USE rmbs EXCLUSIVE
   INDEX ON K TAG KEY
   INDEX ON N TAG NUM DESCENDING
   CLOSE
   USE rmbs SHARED
   FOR i := 1 TO 40
      APPEND BLANK
      REPLACE K WITH StrZero( ( i * 13 ) % 41, 3 ), N WITH i % 7, NOTE WITH Replicate( "m", i * 20 )
      dbUnlock()
   NEXT
   FOR i := 1 TO 40 STEP 3
      GO i
      RLock()
      REPLACE K WITH "c" + StrZero( i, 2 )
      dbUnlock()
   NEXT
   CLOSE
   Show( "rmbs.mdx" )
   ShowMemo( "rmbs", 67 )
RETURN

// Memos appended, written over, moved and emptied.
STATIC PROCEDURE Memos()
   dbCreate( "rmbm", { { "NAME", "C", 4, 0 }, { "NOTE", "M", 10, 0 } } )
   ShowMemo( "rmbm", 5 )
   USE rmbm EXCLUSIVE
   APPEND BLANK
   REPLACE NOTE WITH Replicate( "a", 1000 )
   APPEND BLANK
   REPLACE NOTE WITH Replicate( "b", 1500 )
   APPEND BLANK
   REPLACE NOTE WITH Replicate( "c", 100 )
   CLOSE
   ShowMemo( "rmbm", 5 )
   USE rmbm EXCLUSIVE
   GO 1
   REPLACE NOTE WITH Replicate( "A", 2000 )
   GO 2
   REPLACE NOTE WITH ""
   APPEND BLANK
   REPLACE NOTE WITH Replicate( "d", 600 )
   GO 3
   REPLACE NOTE WITH Replicate( "C", 300 )
   GO 1
   REPLACE NOTE WITH "short"
   CLOSE
   ShowMemo( "rmbm", 5 )
RETURN

// An MDX file's size and checksum, bytes 44 to 46 (the header's date), byte 246 of each tag's header and `nFrom` to
// `nTo` left out.
STATIC PROCEDURE Show( cFile, nFrom, nTo )
   LOCAL c := Get( cFile ), n := 0, i, aOut := {}
   FOR i := 1 TO Bin2W( SubStr( c, 29, 2 ) )
      AAdd( aOut, Bin2L( SubStr( c, 513 + i * 32, 4 ) ) * 512 + 247 )
   NEXT
   FOR i := 1 TO Len( c )
      IF ( i < 45 .OR. i > 47 ) .AND. ( nFrom == NIL .OR. i <= nFrom .OR. i > nTo + 1 ) .AND. AScan( aOut, i ) == 0
         n := Int( ( n * 31 + Asc( SubStr( c, i, 1 ) ) ) % 1000003 )
      ENDIF
   NEXT
   ? cFile, Len( c ), n
RETURN

// A dBASE IV memo file's fields: the size, the header's free chain head and block size, and for each record its
// memo's block (the table's memo field at `nAt` in the record), head and text's checksum.
STATIC PROCEDURE ShowMemo( cName, nAt )
   LOCAL c := Get( cName + ".dbt" ), t := Get( cName + ".dbf" ), i, nBlock, nLen, cOut := ""
   LOCAL nHeader := Bin2W( SubStr( t, 9, 2 ) ), nRecord := Bin2W( SubStr( t, 11, 2 ) )
   ? cName + ".dbt", Len( c ), Bin2L( Left( c, 4 ) ), Bin2W( SubStr( c, 21, 2 ) )
   FOR i := 1 TO Bin2L( SubStr( t, 5, 4 ) )
      nBlock := Val( SubStr( t, nHeader + ( i - 1 ) * nRecord + nAt + 1, 10 ) )
      IF nBlock > 0
         nLen := Bin2L( SubStr( c, nBlock * 512 + 5, 4 ) )
         cOut += " " + LTrim( Str( nBlock ) ) + ":" + LTrim( Str( nLen ) ) + ":" + ;
            LTrim( Str( Sum( SubStr( c, nBlock * 512 + 9, nLen - 8 ) ) ) )
      ELSE
         cOut += " -"
      ENDIF
   NEXT
   ?? cOut
RETURN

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

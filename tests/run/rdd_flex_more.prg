// FlexFile memo files where xbase goes past Clipper 5.3 (docs/rdd.md, Information functions and Files): values the
// format cannot hold (an array holding itself, nested too deep, too long a string or too many items in an array, a
// codeblock or a hash), numbers past Clipper's, memo bytes that are no value, FoxPro's picture type; dbFieldInfo()'s
// BLOB codes on typed memos; BLOBDirectPut() of what Clipper fails on, BLOBRootPut( NIL ), BLOBDirectExport()
// appending, the root of a shared file under its lock, the free list checked and repaired; DBFBLOB's table
// operations; DBFMEMO over DBFCDX; PACK of a table whose memo file has a root; values of every type assigned at the
// blank record after the last (kept in the area, checked as a record's); values too large for the file, measured
// before they are made; damaged array counts; memos never freed twice; an FPT file without the FlexFile mark; an
// error's handler that closes the area while a BLOB function or dbFileGet()/dbFilePut() makes or reads a file. The
// files start with "rfm", deleted at the end.
#include "blob.ch"
#include "dbinfo.ch"
#include "fileio.ch"

#xcommand TRY <x> => BEGIN SEQUENCE ; <x> ; END SEQUENCE

FIELD DATA1, NUM

PROCEDURE Main()
   ErrorBlock( {| e | ShowErr( e ) } )
   Refused()
   Numbers()
   Damaged()
   FieldCodes()
   Pointers()
   Shared()
   Repair()
   BlobTable()
   MemoOverCdx()
   PackRooted()
   AtEnd()
   Huge()
   Counts()
   Twice()
   Unmarked()
   Closing()
   Clean()
RETURN

STATIC PROCEDURE Refused()
   LOCAL a := { 1 }, b, i
   AAdd( a, a )
   b := {}
   FOR i := 1 TO 300
      b := { b }
   NEXT
   dbCreate( "rfm", { { "DATA1", "M", 10, 0 } }, "DBFCDX" )
   USE rfm VIA "DBFCDX" EXCLUSIVE
   APPEND BLANK
   DATA1 := "kept"
   TRY DATA1 := a
   TRY DATA1 := b
   TRY DATA1 := { Space( 65536 ) }
   TRY DATA1 := Array( 65536 )
   TRY DATA1 := {|| 1 }
   TRY DATA1 := { "a" => 1 }
   ? "kept", DATA1
   DATA1 := { Space( 65535 ), Array( 2 ), { "a" => 1 }, {|| 1 } }
   ? "held", Len( DATA1[ 1 ] ), Len( DATA1[ 2 ] ), ValType( DATA1[ 3 ] ), ValType( DATA1[ 4 ] )
   b := {}
   FOR i := 1 TO 255
      b := { b }
   NEXT
   DATA1 := b
   ? "deep", ValType( DATA1 )
   CLOSE
RETURN

// Integers past 32 bits and unsigned ones go as doubles; NaN and infinity are doubles too.
STATIC PROCEDURE Numbers()
   LOCAL v := { 5000000000, -5000000000, UInt64( 7 ), 4294967296, 9007199254740993 }, i
   USE rfm VIA "DBFCDX" EXCLUSIVE
   ? "numbers"
   FOR i := 1 TO Len( v )
      DATA1 := v[ i ]
      ?? "", DATA1
      DATA1 := { v[ i ] }
      ?? "", DATA1[ 1 ]
   NEXT
   CLOSE
RETURN

// A memo whose bytes are no value (an item code of none, an array cut short) is a Read error; FoxPro's picture type
// (0) is its bytes.
STATIC PROCEDURE Damaged()
   LOCAL h
   USE rfm VIA "DBFCDX" EXCLUSIVE
   DATA1 := Replicate( "x", 40 )
   APPEND BLANK
   DATA1 := Replicate( "y", 40 )
   APPEND BLANK
   DATA1 := Replicate( "z", 40 )
   CLOSE
   h := FOpen( "rfm.fpt", FO_READWRITE )
   FSeek( h, 16 * 64 )
   FWrite( h, BE( 1002 ) + BE( 3 ) + I2Bin( 1 ) + Chr( 6 ) )
   FSeek( h, 17 * 64 )
   FWrite( h, BE( 1002 ) + BE( 4 ) + I2Bin( 3 ) + Chr( 25 ) + Chr( 26 ) )
   FSeek( h, 18 * 64 )
   FWrite( h, BE( 0 ) + BE( 3 ) + "pic" )
   FClose( h )
   USE rfm VIA "DBFCDX" EXCLUSIVE
   TRY QOut( "code of none", DATA1 )
   GO 2
   TRY QOut( "cut short", DATA1 )
   GO 3
   ? "picture", DATA1, dbFieldInfo( DBS_BLOB_TYPE, 1 )
   CLOSE
RETURN

// The BLOB codes of dbFieldInfo() on FlexFile memos: the stored length, the type's letter, the block, the value;
// DBS_BLOB_OFFSET, and a field of none, are Operation not supported.
STATIC PROCEDURE FieldCodes()
   LOCAL i
   USE rfm VIA "DBFCDX" EXCLUSIVE
   ZAP
   APPEND BLANK
   DATA1 := "a text"
   APPEND BLANK
   DATA1 := { 2, "x" }
   APPEND BLANK
   DATA1 := 7
   APPEND BLANK
   FOR i := 1 TO 4
      GO i
      ? "field", dbFieldInfo( DBS_BLOB_LEN, 1 ), dbFieldInfo( DBS_BLOB_TYPE, 1 ), ;
        dbFieldInfo( DBS_BLOB_POINTER, 1 ), ValType( BLOBGet( 1 ) ), BLOBGet( 1, -4, 2 ), ;
        ValType( BLOBDirectGet( dbFieldInfo( DBS_BLOB_POINTER, 1 ) ) )
   NEXT
   TRY dbFieldInfo( DBS_BLOB_OFFSET, 1 )
   TRY dbFieldInfo( DBS_BLOB_LEN, 2 )
   CLOSE
RETURN

// BLOBDirectPut() of a codeblock is Operation not supported (Clipper's ends); BLOBRootPut( NIL ) keeps NIL (Clipper's
// root then points at the freed old one); BLOBDirectExport() appends to a file there; arguments that are none.
STATIC PROCEDURE Pointers()
   LOCAL p
   dbCreate( "rfm", {}, "DBFBLOB" )
   USE rfm VIA "DBFBLOB" EXCLUSIVE
   TRY QOut( "block", BLOBDirectPut( 0, {|| 1 } ) )
   p := BLOBDirectPut( 0, "ab" )
   ? "root nil", BLOBRootPut( 7 ), BLOBRootPut( NIL ), BLOBRootGet(), ;
     dbInfo( DBI_BLOB_DIRECT_TYPE, BLOBDirectPut( 0, NIL ) )
   FErase( "rfm.txt" )
   ? "append", BLOBDirectExport( p, "rfm.txt", BLOB_EXPORT_APPEND ), BLOBDirectExport( p, "rfm.txt", ;
     BLOB_EXPORT_APPEND ), MemoRead( "rfm.txt" )
   ? "none", dbInfo( DBI_BLOB_DIRECT_PUT ), dbInfo( DBI_BLOB_DIRECT_PUT, 5 ), dbInfo( DBI_BLOB_DIRECT_PUT, { 0 } ), ;
     dbInfo( DBI_BLOB_DIRECT_GET, p ), dbInfo( DBI_BLOB_DIRECT_GET, { "x" } ), dbInfo( DBI_BLOB_DIRECT_EXPORT, { p } )
   TRY QOut( "import", BLOBDirectImport( 0, "rfm_none.txt" ) )
   CLOSE
RETURN

// A shared file's root is replaced under the root's lock (Clipper's DBFBLOB refuses it even then), which another area
// of the program cannot take meanwhile; values by pointer need no lock. The root is read once the lock is let go
// (where locks are mandatory, Windows, its bytes cannot be read through another handle meanwhile).
STATIC PROCEDURE Shared()
   USE rfm VIA "DBFBLOB" SHARED NEW
   USE rfm VIA "DBFBLOB" SHARED NEW ALIAS rfm2
   SELECT 1
   TRY QOut( "no lock", BLOBRootPut( "x" ) )
   ? "lock", BLOBRootLock(), rfm2->( BLOBRootLock() ), BLOBRootPut( "shared root" ), BLOBRootGet()
   ? "unlock", BLOBRootUnlock(), rfm2->( BLOBRootGet() ), rfm2->( BLOBRootLock() ), rfm2->( BLOBRootUnlock() ), ;
     BLOBDirectGet( rfm2->( BLOBDirectPut( 0, "by pointer" ) ) )
   CLOSE ALL
RETURN

// A free list with an area that is none of the file's: not sound; DBI_BLOB_RECOVER writes it again without it.
STATIC PROCEDURE Repair()
   LOCAL h, p1, p2, nDir, c := Space( 4 )
   dbCreate( "rfm", {}, "DBFBLOB" )
   USE rfm VIA "DBFBLOB" EXCLUSIVE
   p1 := BLOBDirectPut( 0, "first" )
   p2 := BLOBDirectPut( 0, "second" )
   BLOBDirectPut( 0, "third" )
   BLOBDirectPut( p1, "" )
   ? "sound", dbInfo( DBI_BLOB_INTEGRITY )
   CLOSE
   h := FOpen( "rfm.dbv", FO_READWRITE )
   FSeek( h, 528 )
   FRead( h, @c, 4 )
   nDir := Bin2L( c )
   FSeek( h, nDir + 8 )
   FWrite( h, I2Bin( 11 ) + L2Bin( p1 ) + L2Bin( 13 ) + L2Bin( 900000 ) + L2Bin( 5 ) )
   FClose( h )
   USE rfm VIA "DBFBLOB" EXCLUSIVE
   ? "damaged", dbInfo( DBI_BLOB_INTEGRITY ), dbInfo( DBI_BLOB_RECOVER ), dbInfo( DBI_BLOB_INTEGRITY ), ;
     BLOBDirectPut( 0, "first" ) == p1, BLOBDirectGet( p2 )
   CLOSE
RETURN

// DBFBLOB keeps no table: it has no record, and what changes records is Operation not supported.
STATIC PROCEDURE BlobTable()
   USE rfm VIA "DBFBLOB" EXCLUSIVE
   ? "records", LastRec(), RecNo(), Eof(), FCount(), Header(), RecSize(), RddName()
   TRY dbAppend()
   TRY __dbZap()
   TRY __dbPack()
   CLOSE
   TRY dbCreate( "rfm", {}, "DBFNTX" )
RETURN

// MemoSetSuper() of another DBF driver: DBFMEMO's tables take its orders and locks, their memos stay DBV files; a name
// of no DBF driver is an argument error, which sets nothing; once one is set, a later one changes nothing.
STATIC PROCEDURE MemoOverCdx()
   TRY MemoSetSuper( "NOSUCH" )
   TRY MemoSetSuper( "SDF" )
   TRY MemoSetSuper( "DBFMEMO" )
   ? "super", MemoSetSuper( "DBFCDX" ), MemoSetSuper()
   dbCreate( "rfm", { { "NUM", "N", 3, 0 }, { "DATA1", "M", 10, 0 } }, "DBFMEMO" )
   USE rfm VIA "DBFMEMO" EXCLUSIVE
   APPEND BLANK
   NUM := 5
   DATA1 := { "over", "cdx" }
   INDEX ON NUM TAG num
   ? "over cdx", RddName(), ordBagExt(), ordName( 1 ), File( "rfm.cdx" ), File( "rfm.dbv" ), DATA1[ 2 ]
   CLOSE
   ? "super", MemoSetSuper( "DBFNTX" ), MemoSetSuper()
   FErase( "rfm.cdx" )
RETURN

// PACK of a table whose memo file has a root keeps the memos where they are, as without one (rdd_flex_pack.prg), and
// frees the memos of the records it removes.
STATIC PROCEDURE PackRooted()
   LOCAL p, nBlock
   dbCreate( "rfm", { { "DATA1", "M", 10, 0 } }, "DBFCDX" )
   USE rfm VIA "DBFCDX" EXCLUSIVE
   APPEND BLANK
   DATA1 := Replicate( "a", 100 )
   APPEND BLANK
   DATA1 := Replicate( "b", 100 )
   APPEND BLANK
   DATA1 := Replicate( "c", 100 )
   p := BLOBDirectPut( 0, "kept by pointer" )
   BLOBRootPut( { p } )
   GO 3
   nBlock := dbFieldInfo( DBS_BLOB_POINTER, 1 )
   GO 2
   DELETE
   PACK
   GO 2
   ? "packed", LastRec(), Left( DATA1, 3 ), BLOBDirectGet( BLOBRootGet()[ 1 ] ), ;
     dbFieldInfo( DBS_BLOB_POINTER, 1 ) == nBlock, dbInfo( DBI_BLOB_INTEGRITY )
   APPEND BLANK
   DATA1 := Replicate( "d", 100 )
   ? "reused", dbFieldInfo( DBS_BLOB_POINTER, 1 ) < p
   CLOSE
RETURN

// Values of every type assigned at the blank record after the last: kept in the area, checked as a record's.
STATIC PROCEDURE AtEnd()
   dbCreate( "rfm", { { "DATA1", "M", 10, 0 } }, "DBFCDX" )
   USE rfm VIA "DBFCDX"
   APPEND BLANK
   DATA1 := { 1, "a" }
   GO BOTTOM
   SKIP
   DATA1 := { 2, "b", .T. }
   ? "at end", Eof(), ValType( DATA1 ), Len( DATA1 ), DATA1[ 2 ]
   DATA1 := 12.5
   ? "at end", ValType( DATA1 ), DATA1
   TRY DATA1 := {|| 1 }
   ? "at end", ValType( DATA1 ), DATA1
   GO TOP
   ? "first", ValType( DATA1 ), DATA1[ 2 ], LastRec()
   CLOSE
RETURN

// A value whose bytes would pass what the memo file holds (an array holding one long string 65535 times, arrays
// holding one array twice, 200 deep) is refused at once, measured without its bytes being made; one held twice that
// fits is stored and read back whole. Dates past the format's 32 bits are refused too.
STATIC PROCEDURE Huge()
   LOCAL x, i
   dbCreate( "rfm", { { "DATA1", "M", 10, 0 } }, "DBFCDX" )
   USE rfm VIA "DBFCDX" EXCLUSIVE
   APPEND BLANK
   DATA1 := "kept"
   TRY DATA1 := AFill( Array( 65535 ), Space( 65535 ) )
   x := { "leaf" }
   FOR i := 1 TO 200
      x := { x, x }
   NEXT
   TRY DATA1 := x
   x := { "leaf" }
   FOR i := 1 TO 12
      x := { x, x }
   NEXT
   DATA1 := x
   x := DATA1
   FOR i := 1 TO 12
      x := x[ 2 ]
   NEXT
   ? "twice", dbFieldInfo( DBS_BLOB_LEN, 1 ), x[ 1 ]
   TRY DATA1 := Date() + 5000000000
   TRY DATA1 := { SToD( "00010101" ) - 2000000 }
   ? "kept", ValType( DATA1 )
   CLOSE
RETURN

// An array's count of items past what the bytes left after the other arrays' items can hold is a Read error at once
// (damaged bytes never make arrays of more items than the memo has bytes).
STATIC PROCEDURE Counts()
   LOCAL h, n, c
   dbCreate( "rfm", {}, "DBFBLOB" )
   USE rfm VIA "DBFBLOB" EXCLUSIVE
   CLOSE
   c := I2Bin( 1 ) + Replicate( Chr( 12 ) + Chr( 255 ) + Chr( 255 ), 200 ) + Replicate( Chr( 0 ), 66000 )
   h := FOpen( "rfm.dbv", FO_READWRITE )
   n := FSeek( h, 0, FS_END )
   FWrite( h, BE( 1002 ) + BE( Len( c ) ) + c )
   FClose( h )
   USE rfm VIA "DBFBLOB" EXCLUSIVE
   TRY QOut( "counts", BLOBDirectGet( n ) )
   CLOSE
RETURN

// A memo given back already is never freed again: a pointer kept after its memo was freed and joined to the area before
// it, a pointer into a memo's zeros, two removed records of a damaged table on one memo; the free list stays sound and
// the other memos whole.
STATIC PROCEDURE Twice()
   LOCAL p1, p2, p3, p, n, h, c := Space( 10 )
   dbCreate( "rfm", {}, "DBFBLOB" )
   USE rfm VIA "DBFBLOB" EXCLUSIVE
   p1 := BLOBDirectPut( 0, Replicate( "1", 40 ) )
   p2 := BLOBDirectPut( 0, Replicate( "2", 40 ) )
   p3 := BLOBDirectPut( 0, Replicate( "3", 40 ) )
   BLOBDirectPut( p1, "" )
   BLOBDirectPut( p2, "" )
   p := BLOBDirectPut( p2, Replicate( "n", 30 ) )
   ? "stale", dbInfo( DBI_BLOB_INTEGRITY ), BLOBDirectGet( p3 ) == Replicate( "3", 40 ), ;
     BLOBDirectGet( p ) == Replicate( "n", 30 )
   p := BLOBDirectPut( 0, Replicate( Chr( 0 ), 200 ) )
   BLOBDirectPut( p + 50, "z" )
   ? "zeros", dbInfo( DBI_BLOB_INTEGRITY ), BLOBDirectGet( p ) == Replicate( Chr( 0 ), 200 )
   CLOSE
   dbCreate( "rfm", { { "DATA1", "M", 10, 0 } }, "DBFCDX" )
   USE rfm VIA "DBFCDX" EXCLUSIVE
   APPEND BLANK
   DATA1 := Replicate( "a", 100 )
   APPEND BLANK
   DATA1 := Replicate( "b", 100 )
   APPEND BLANK
   DATA1 := Replicate( "c", 100 )
   p := Header()
   n := RecSize()
   CLOSE
   h := FOpen( "rfm.dbf", FO_READWRITE )
   FSeek( h, p + 1 )
   FRead( h, @c, 10 )
   FSeek( h, p + n + 1 )
   FWrite( h, c )
   FClose( h )
   USE rfm VIA "DBFCDX" EXCLUSIVE
   DELETE ALL FOR RecNo() < 3
   PACK
   ? "shared memo", LastRec(), DATA1 == Replicate( "c", 100 ), dbInfo( DBI_BLOB_INTEGRITY )
   APPEND BLANK
   DATA1 := Replicate( "d", 150 )
   GO 1
   ? "after", DATA1 == Replicate( "c", 100 ), dbInfo( DBI_BLOB_INTEGRITY )
   CLOSE
RETURN

// An FPT file without the FlexFile mark (FoxPro's) holds text alone: another value is a Data type error.
STATIC PROCEDURE Unmarked()
   LOCAL h
   dbCreate( "rfm", { { "DATA1", "M", 10, 0 } }, "DBFCDX" )
   h := FOpen( "rfm.fpt", FO_READWRITE )
   FSeek( h, 512 )
   FWrite( h, Replicate( Chr( 0 ), 10 ) )
   FClose( h )
   USE rfm VIA "DBFCDX" EXCLUSIVE
   APPEND BLANK
   DATA1 := "text"
   TRY DATA1 := { 1 }
   ? "unmarked", DATA1, dbInfo( DBI_BLOB_INTEGRITY )
   CLOSE
RETURN

// An error's handler that closes the area while a file is made or read for it (and lets the operation try again): the
// operation ends without the area.
STATIC PROCEDURE Closing()
   LOCAL b, p
   dbCreate( "rfm", {}, "DBFBLOB" )
   USE rfm VIA "DBFBLOB" EXCLUSIVE
   p := BLOBDirectPut( 0, "exported" )
   FErase( "rfm.txt" )
   b := ErrorBlock( {|| dbCloseArea(), MemoWrit( "rfm.txt", "imported" ), .T. } )
   ? "import", BLOBDirectImport( 0, "rfm.txt" ), Used()
   USE rfm VIA "DBFBLOB" EXCLUSIVE
   ErrorBlock( {|| dbCloseArea(), MakeDir( "rfmdir" ), .T. } )
   ? "export", BLOBDirectExport( p, "rfmdir/rfm.txt" ), Used(), MemoRead( "rfmdir/rfm.txt" )
   FErase( "rfmdir/rfm.txt" )
   DirRemove( "rfmdir" )
   ErrorBlock( b )
   dbCreate( "rfm", { { "DATA1", "M", 10, 0 } }, "DBFCDX" )
   USE rfm VIA "DBFCDX" EXCLUSIVE
   APPEND BLANK
   DATA1 := "field"
   FErase( "rfm.txt" )
   ErrorBlock( {|| dbCloseArea(), MemoWrit( "rfm.txt", "put" ), .T. } )
   ? "file put", dbFilePut( 1, "rfm.txt" ), Used()
   USE rfm VIA "DBFCDX" EXCLUSIVE
   ErrorBlock( {|| dbCloseArea(), MakeDir( "rfmdir" ), .T. } )
   ? "file get", dbFileGet( 1, "rfmdir/rfm.txt", FILEGET_OVERWRITE ), Used(), MemoRead( "rfmdir/rfm.txt" )
   FErase( "rfmdir/rfm.txt" )
   DirRemove( "rfmdir" )
   ErrorBlock( b )
RETURN

// A big-endian 32-bit number's bytes.
STATIC FUNCTION BE( n )
RETURN Chr( Int( n / 16777216 ) % 256 ) + Chr( Int( n / 65536 ) % 256 ) + Chr( Int( n / 256 ) % 256 ) + Chr( n % 256 )

STATIC PROCEDURE Clean()
   FErase( "rfm.dbf" )
   FErase( "rfm.fpt" )
   FErase( "rfm.dbv" )
   FErase( "rfm.txt" )
RETURN

STATIC FUNCTION ShowErr( e )
   ? "error", e:subsystem, e:subcode, e:genCode, e:description, e:filename, e:canDefault, e:canRetry
   BREAK
RETURN NIL

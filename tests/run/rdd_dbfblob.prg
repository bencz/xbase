// DBFBLOB, Clipper 5.3's driver of a DBV file alone (no table): values by pointer (BLOBDirectPut(), BLOBDirectGet(),
// BLOBDirectExport(), BLOBDirectImport()), the root (BLOBRootPut(), BLOBRootGet(), its lock), what dbInfo() tells of
// them, and the files byte for byte as Clipper writes them: blocks of one byte, free areas taken only when what they
// leave holds more than a free area's header, hundreds of random changes exclusive and shared. Each file's size and
// checksum, and the FlexFile part of its header (0x200 to 0x21F), are those of the files Clipper wrote running this
// same program (its output sent to a file). The files start with "rbl", deleted at the end.
#include "blob.ch"
#include "dbinfo.ch"
#include "fileio.ch"

REQUEST DBFBLOB

STATIC s_nSeed

PROCEDURE Main()
   Pointers()
   Reuse()
   Randomly( "rblr1", .F. )
   Randomly( "rblr2", .T. )
   FErase( "rbl.dbv" )
   FErase( "rbl.txt" )
   FErase( "rblr1.dbv" )
   FErase( "rblr2.dbv" )
RETURN

// Values by pointer and the root, in a new file, then in the file opened again.
STATIC PROCEDURE Pointers()
   LOCAL p1, p2, p3, p4, a
   dbCreate( "rbl", {}, "DBFBLOB" )
   ? "made", File( "rbl.dbv" ), File( "rbl.dbf" )
   USE rbl VIA "DBFBLOB" EXCLUSIVE
   ? "used", Used(), Alias(), dbInfo( DBI_MEMOBLOCKSIZE ), Lower( dbInfo( DBI_MEMOEXT ) ), Show( BLOBRootGet() )
   p1 := BLOBDirectPut( 0, "hello" )
   p2 := BLOBDirectPut( 0, { 2, "a", .T. } )
   p3 := BLOBDirectPut( 0, 12345 )
   p4 := BLOBDirectPut( 0, CToD( "01/02/2003" ) )
   ? "pointers", p1, p2, p3, p4, BLOBDirectPut( 0, "" )
   ? "values", Show( BLOBDirectGet( p1 ) ), Show( BLOBDirectGet( p2 ) ), Show( BLOBDirectGet( p3 ) ), ;
     Show( BLOBDirectGet( p4 ) ), Show( BLOBDirectGet( 0 ) )
   ? "parts", Show( BLOBDirectGet( p1, 2, 3 ) ), Show( BLOBDirectGet( p1, -2 ) ), Show( BLOBDirectGet( p1, 0, 2 ) ), ;
     Show( BLOBDirectGet( p1, 9 ) ), Show( BLOBDirectGet( p1, 2, 0 ) ), Show( BLOBDirectGet( p1, 2, -1 ) ), ;
     Show( BLOBDirectGet( p1, -9 ) ), Show( BLOBDirectGet( p3, 2, 1 ) )
   ? "lengths", dbInfo( DBI_BLOB_DIRECT_LEN, p1 ), dbInfo( DBI_BLOB_DIRECT_LEN, p2 ), ;
     dbInfo( DBI_BLOB_DIRECT_LEN, p3 ), dbInfo( DBI_BLOB_DIRECT_LEN, p4 ), dbInfo( DBI_BLOB_DIRECT_LEN, 0 )
   ? "types", dbInfo( DBI_BLOB_DIRECT_TYPE, p1 ), dbInfo( DBI_BLOB_DIRECT_TYPE, p2 ), ;
     dbInfo( DBI_BLOB_DIRECT_TYPE, p3 ), dbInfo( DBI_BLOB_DIRECT_TYPE, p4 ), dbInfo( DBI_BLOB_DIRECT_TYPE, 0 ), ;
     dbInfo( DBI_BLOB_DIRECT_TYPE, BLOBDirectPut( 0, NIL ) ), dbInfo( DBI_BLOB_DIRECT_TYPE, BLOBDirectPut( 0, .F. ) )
   ? "root", BLOBRootPut( { p1, p2, p3, p4 } ), Show( BLOBRootGet() ), BLOBRootLock(), BLOBRootUnlock()
   p1 := BLOBDirectPut( p1, "replaced value" )
   ? "replaced", p1, Show( BLOBDirectGet( p1 ) )
   ? "export", BLOBDirectExport( p1, "rbl.txt" ), MemoRead( "rbl.txt" ), ;
     BLOBDirectExport( p2, "rbl.txt", BLOB_EXPORT_OVERWRITE ), Hex( MemoRead( "rbl.txt" ) )
   BLOBDirectExport( p1, "rbl.txt" )
   p4 := BLOBDirectImport( p4, "rbl.txt" )
   ? "import", p4, Show( BLOBDirectGet( p4 ) ), dbInfo( DBI_BLOB_INTEGRITY ), dbInfo( DBI_BLOB_OFFSET, p4 )
   ? "root again", BLOBRootPut( "root two" ), Show( BLOBRootGet() ), BLOBRootPut( "" ), Show( BLOBRootGet() ), ;
     BLOBRootPut( { p1, p2, p3, p4 } )
   CLOSE
   Show2( "rbl" )
   USE rbl VIA "DBFBLOB" EXCLUSIVE
   a := BLOBRootGet()
   ? "opened again", Show( a ), Show( BLOBDirectGet( a[ 1 ] ) ), Show( BLOBDirectGet( a[ 3 ] ) )
   CLOSE
RETURN

// A free area is taken whole, or when what it leaves holds more than a free area's header (8 bytes); else the value
// goes at the end.
STATIC PROCEDURE Reuse()
   LOCAL aFree := { 13, 16, 17, 21 }, aSize := { 0, 1, 4, 5, 8, 9, 13 }, f, i, p, q, c := ""
   FOR f := 1 TO Len( aFree )
      FOR i := 1 TO Len( aSize )
         dbCreate( "rbl", {}, "DBFBLOB" )
         USE rbl VIA "DBFBLOB" EXCLUSIVE
         BLOBDirectPut( 0, "abc" )
         p := BLOBDirectPut( 0, Replicate( "y", aFree[ f ] - 8 ) )
         BLOBDirectPut( 0, "ijklmnop" )
         BLOBDirectPut( p, "" )
         q := BLOBDirectPut( 0, IIf( aSize[ i ] == 0, NIL, Replicate( "x", aSize[ i ] ) ) )
         c += IIf( p == q, "T", "e" )
         CLOSE
      NEXT
   NEXT
   ? "reuse", c
RETURN

STATIC FUNCTION Rand( n )
   s_nSeed := ( s_nSeed * 109 + 89 ) % 1021
RETURN Int( s_nSeed % n )

// A value of a random type and size.
STATIC FUNCTION AValue()
   LOCAL k := Rand( 6 ), a, i, n
   DO CASE
   CASE k == 0
      RETURN Replicate( Chr( 65 + Rand( 26 ) ), Rand( 120 ) )
   CASE k == 1
      a := {}
      n := Rand( 5 )
      FOR i := 1 TO n
         AAdd( a, Replicate( "z", Rand( 30 ) ) )
      NEXT
      AAdd( a, Rand( 300 ) - 150 )
      RETURN a
   CASE k == 2
      RETURN Rand( 70000 ) - 1000
   CASE k == 3
      RETURN Rand( 2 ) == 1
   CASE k == 4
      RETURN NIL
   ENDCASE
RETURN Replicate( "q", 200 + Rand( 400 ) )

// Values put, replaced and freed at random (the same each run), and the root (exclusive only: Clipper takes no root
// in a shared file).
STATIC PROCEDURE Randomly( cName, lShared )
   LOCAL p := Array( 24 ), i, k, nSum := 0, cTypes := ""
   s_nSeed := 7
   AFill( p, 0 )
   dbCreate( cName, {}, "DBFBLOB" )
   IF lShared
      USE ( cName ) VIA "DBFBLOB" SHARED
   ELSE
      USE ( cName ) VIA "DBFBLOB" EXCLUSIVE
   ENDIF
   FOR i := 1 TO 600
      k := Rand( Len( p ) ) + 1
      IF Rand( 9 ) == 0
         IF lShared
            AValue()
         ELSE
            BLOBRootPut( AValue() )
         ENDIF
      ELSEIF Rand( 5 ) == 0
         p[ k ] := BLOBDirectPut( p[ k ], "" )
      ELSE
         p[ k ] := BLOBDirectPut( p[ k ], AValue() )
      ENDIF
   NEXT
   FOR i := 1 TO Len( p )
      nSum += p[ i ]
      cTypes += ValType( BLOBDirectGet( p[ i ] ) )
   NEXT
   ? cName, nSum, cTypes, ValType( BLOBRootGet() )
   CLOSE
   Show2( cName )
RETURN

STATIC FUNCTION Show( x )
   LOCAL c, i
   DO CASE
   CASE ValType( x ) == "N"
      RETURN "[" + Str( x ) + "]"
   CASE ValType( x ) $ "CM"
      RETURN '"' + x + '"' + LTrim( Str( Len( x ) ) )
   CASE ValType( x ) == "A"
      c := "{"
      FOR i := 1 TO Len( x )
         c += Show( x[ i ] ) + IIf( i < Len( x ), ",", "" )
      NEXT
      RETURN c + "}"
   CASE ValType( x ) == "D"
      RETURN "d" + DToS( x )
   CASE ValType( x ) == "L"
      RETURN IIf( x, ".T.", ".F." )
   ENDCASE
RETURN ValType( x )

// The file's size, checksum, and the FlexFile part of its header.
STATIC PROCEDURE Show2( cName )
   LOCAL c := FileBytes( cName + ".dbv" )
   ? cName, Len( c ), Sum( c ), Hex( SubStr( c, 513, 32 ) )
RETURN

STATIC FUNCTION Hex( c )
   LOCAL r := "", i, n
   FOR i := 1 TO Len( c )
      n := Asc( SubStr( c, i, 1 ) )
      r += SubStr( "0123456789ABCDEF", Int( n / 16 ) + 1, 1 ) + SubStr( "0123456789ABCDEF", n % 16 + 1, 1 )
   NEXT
RETURN r

STATIC FUNCTION Sum( c )
   LOCAL n := 0, i
   FOR i := 1 TO Len( c )
      n := Int( ( n * 31 + Asc( SubStr( c, i, 1 ) ) ) % 1000003 )
   NEXT
RETURN n

// The file's bytes.
STATIC FUNCTION FileBytes( cFile )
   LOCAL h, n, c
   h := FOpen( cFile )
   n := FSeek( h, 0, FS_END )
   c := Space( n )
   FSeek( h, 0, FS_SET )
   FRead( h, @c, n )
   FClose( h )
RETURN c

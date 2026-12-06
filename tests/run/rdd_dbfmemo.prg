// DBFMEMO, Clipper 5.3's driver of tables whose memos are DBV files (FPT's format), over the driver MemoSetSuper()
// names (DBFNTX until one is): the files it makes (the table's version byte DBT's, the memo file .dbv, of SET
// MBLOCKSIZE's blocks), values of every type in its memo fields, values by pointer and the root, its orders (NTX), and
// the memo file byte for byte as Clipper writes it (size, checksum and the FlexFile part of the header of the file
// Clipper wrote running this same program, its output sent to a file). The files start with "rdm", deleted at the
// end.
#include "blob.ch"
#include "dbinfo.ch"
#include "fileio.ch"

REQUEST DBFMEMO

FIELD NUM, DATA1

PROCEDURE Main()
   LOCAL p, a, h, c
   ? "super", MemoSetSuper(), MemoSetSuper( "DBFNTX" ), MemoSetSuper()
   RddSetDefault( "DBFMEMO" )
   Set( _SET_MBLOCKSIZE, 32 )
   dbCreate( "rdm", { { "NUM", "N", 5, 0 }, { "DATA1", "M", 10, 0 } } )
   Set( _SET_MBLOCKSIZE, 64 )
   ? "files", File( "rdm.dbf" ), File( "rdm.dbv" ), File( "rdm.dbt" ), File( "rdm.fpt" )
   h := FOpen( "rdm.dbf" )
   c := " "
   FRead( h, @c, 1 )
   FClose( h )
   ? "version", Asc( c )
   USE rdm EXCLUSIVE
   ? "memo file", Lower( dbInfo( DBI_MEMOEXT ) ), dbInfo( DBI_MEMOBLOCKSIZE ), Lower( ordBagExt() )
   APPEND BLANK
   NUM := 3
   DATA1 := "a memo"
   APPEND BLANK
   NUM := 1
   DATA1 := { 2, "x", NIL, { .T. }, CToD( "02/03/2004" ) }
   APPEND BLANK
   NUM := 2
   DATA1 := 3.5
   APPEND BLANK
   NUM := 4
   DATA1 := .F.
   INDEX ON NUM TO rdm
   p := BLOBDirectPut( 0, Replicate( "d", 40 ) )
   ? "pointer", p, Show( BLOBDirectGet( p ) ), BLOBRootPut( { p } ), Show( BLOBRootGet() )
   DATA1 := Replicate( "z", 70 )
   CLOSE
   USE rdm INDEX rdm EXCLUSIVE
   DO WHILE !Eof()
      ? NUM, Show( DATA1 )
      SKIP
   ENDDO
   a := BLOBRootGet()
   ? "root", Show( a ), Show( BLOBDirectGet( a[ 1 ] ) )
   CLOSE
   c := FileBytes( "rdm.dbv" )
   ? "rdm.dbv", Len( c ), Sum( c ), Hex( SubStr( c, 513, 32 ) )
   FErase( "rdm.dbf" )
   FErase( "rdm.dbv" )
   FErase( "rdm.ntx" )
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

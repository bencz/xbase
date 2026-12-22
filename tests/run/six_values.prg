// SIx 3's functions of values, names and drivers (docs/rdd.md#six-functions): sxChar, sxNum, sxDate and sxLog (each
// type, by reference too), sx_SlimFast, sx_DToP and sx_PToD (the packed bytes, the empty date, short and bad input, the
// last day), sx_Version, sx_Error, sx_FNameParser (directories, extensions, blanks), rdd_Count, rdd_Name and rdd_Info
// (by area, by name, the default, none), sx_AutoOpen and sx_AutoShare (Set()'s settings), sx_StrXCheck (the production
// file opened as the table's header says: not when the header says none, whatever SET AUTOPEN; a file the header names
// that is missing is an Open error, and the USE fails, the area left without a table, also when the error is defaulted;
// sx_KillTag( .T. ) of the production file clears the header's flag), sx_SetTurbo and sx_TurboArea, and the INI file of
// a table (_sx_IniInit, sx_IniHeader, _sxOpenInit; kept with the table: none for another table opened in the area, none
// after the file is gone). Checked against the reference; where xbase differs on purpose: sx_Version() tells xbase's
// version (no build date and time are kept), sxChar() and sx_SlimFast() take letters through SET CODEPAGE,
// sx_AutoShare() sets Clipper's number (1 or 0), rdd_Info() of an area tells its driver (the reference's gives {}), the
// INI's sections are kept by the runtime (no PUBLIC variable), and an area whose table has no INI file has no sections
// (the reference keeps those read before).
#include "dbinfo.ch"
#include "set.ch"

REQUEST DBFCDX

FIELD NAME

PROCEDURE Main()
   LOCAL a, b, c, d, n
   ? "sxchar", sxChar( 5, "ab" ), sxChar( , "ab" ), sxChar( 3, 12 ), sxChar( 12, 12 ), sxChar( , 12 ), ;
      sxChar( 3, SToD( "20240102" ) ), sxChar( , .T. ), sxChar( 4, NIL ), sxChar( , NIL ), sxChar( 2, "  xyz" ), ;
      sxChar( , {} ), sxChar( "a", 5 ), sxChar( -1, "ab" ), sxChar( 0, "ab" ), sxChar( 3.7, "abcdef" ), sxChar()
   ? "sxnum", sxNum( 5 ), sxNum( "12.5" ), sxNum( "abc" ), sxNum( SToD( "19000101" ) ), sxNum( SToD( "" ) ), ;
      sxNum( .T. ), sxNum( .F. ), sxNum( NIL ), sxNum( {} ), sxNum( " 7" ), sxNum()
   ? "sxdate", sxDate( SToD( "20240102" ) ), sxDate( "01/02/24" ), sxDate( 2 ), sxDate( NIL ), sxDate( .T. ), ;
      sxDate( "x" ), sxDate( 2460000 ), sxDate( 0 )
   ? "sxlog", sxLog( .T. ), sxLog( "T" ), sxLog( "y" ), sxLog( ".T." ), sxLog( ".y." ), sxLog( "yes" ), ;
      sxLog( " T" ), sxLog( "TRUE" ), sxLog( 0 ), sxLog( 2 ), sxLog( -0.5 ), sxLog( NIL ), sxLog( Date() ), ;
      sxLog( "t " ), sxLog( "" ), sxLog( "F" )
   a := 12
   b := "x"
   c := "1.5"
   d := "T"
   n := 1
   sxChar( 4, @a )
   sxDate( @b )
   sxNum( @c )
   sxLog( @d )
   sxLog( @n )
   ? "byref", "[" + a + "]", b, c, d, n
   ? "slim", "[" + sx_SlimFast( "  a  b   'x   y'  c " ) + "]", sx_SlimFast( "abc" ), "[" + sx_SlimFast( "" ) + "]", ;
      "[" + sx_SlimFast( 5 ) + "]", sx_SlimFast( 'a  "b   c"  d' ), "[" + sx_SlimFast( "a  'b  " ) + "]", ;
      sx_SlimFast( [x  "y  '  z"  w] )
   ? "dtop", Bytes( sx_DToP( SToD( "20240315" ) ) ), Bytes( sx_DToP( SToD( "" ) ) ), Bytes( sx_DToP() ), ;
      Bytes( sx_DToP( "20240315" ) ), Bytes( sx_DToP( SToD( "99991231" ) ) ), Bytes( sx_DToP( SToD( "00010101" ) ) )
   ? "ptod", sx_PToD( sx_DToP( SToD( "20240315" ) ) ), sx_PToD( sx_DToP( SToD( "00010101" ) ) ), sx_PToD( "" ), ;
      sx_PToD( "ab" ), sx_PToD( Chr( 0 ) + Chr( 0 ) + Chr( 0 ) ), sx_PToD( 5 ), ;
      sx_PToD( Chr( 255 ) + Chr( 255 ) + Chr( 255 ) ), sx_PToD( sx_DToP( SToD( "99991231" ) ) + "zz" ), ;
      sx_PToD( Chr( 15 ) + Chr( 208 ) + Chr( 63 ) ), sx_PToD( Chr( 15 ) + Chr( 208 ) + Chr( 93 ) )
   ? "version", sx_Version() == SubStr( Version(), 7 ), sx_Version( 3 ) == Version(), sx_Version( 1 ), ;
      "[" + sx_Version( 2 ) + "]", sx_Version( 4 ) == sx_Version(), sx_Version( "x" ) == sx_Version()
   ? "error", sx_Error(), sx_Error( 5 )
   ? "fname", sx_FNameParser( "/a/b/c.dbf" ), sx_FNameParser( "/a/b/c.dbf", .T. ), ;
      sx_FNameParser( "/a/b/c.dbf", .T., .T. ), sx_FNameParser( "/a/b/c.dbf", , .T. ), sx_FNameParser( "c" ), ;
      "[" + sx_FNameParser( "" ) + "]", "[" + sx_FNameParser( 5 ) + "]", sx_FNameParser( "a.b.c" ), ;
      "[" + sx_FNameParser( "  c d .x y ", .T., .T. ) + "]", "[" + sx_FNameParser( "dir/" ) + "]", ;
      "[" + sx_FNameParser( "dir/x", .T. ) + "]"
   Set( _SET_FILECASE, "UPPER" )
   ? "fname case", sx_FNameParser( "dir/Name.Ext", .T., .T. )
   Set( _SET_FILECASE, "MIXED" )
   ? "fname blanks", "[" + sx_FNameParser( "  /a/b/Foo.Dbf  ", .T., .T. ) + "]", ;
      "[" + sx_FNameParser( "  /a/b/Foo.Dbf  ", .T. ) + "]", "[" + sx_FNameParser( "  Foo.Dbf  " ) + "]"
   Drivers()
   Strict()
   Turbo()
   Ini()
   AEval( Directory( "sixv*.*" ), {| a | FErase( a[ 1 ] ) } )
RETURN

// The bytes of a string as numbers.
STATIC FUNCTION Bytes( c )
   LOCAL cOut := "", i
   FOR i := 1 TO Len( c )
      cOut += IIf( i > 1, ",", "" ) + LTrim( Str( Asc( SubStr( c, i, 1 ) ) ) )
   NEXT
RETURN "<" + cOut + ">"

STATIC PROCEDURE ShowArray( cTitle, a )
   LOCAL x
   ?? " " + cTitle + "{"
   FOR EACH x IN a
      ?? " " + IIf( ValType( x ) == "L", IIf( x, ".T.", ".F." ), x )
   NEXT
   ?? " }"
RETURN

STATIC PROCEDURE Drivers()
   LOCAL aList := rddList()
   ? "rdd", rdd_Count() == Len( aList ), rdd_Name( 1 ) == aList[ 1 ], rdd_Name( Len( aList ) ) == ATail( aList ), ;
      "[" + rdd_Name( 0 ) + "]", "[" + rdd_Name( Len( aList ) + 1 ) + "]", "[" + rdd_Name( "x" ) + "]", ;
      "[" + rdd_Name() + "]"
   ? "rddinfo"
   ShowArray( "default", rdd_Info() )
   ShowArray( "ntx", rdd_Info( " dbfntx " ) )
   ShowArray( "cdx", rdd_Info( "DBFCDX" ) )
   ShowArray( "none", rdd_Info( "zz" ) )
   ShowArray( "area", rdd_Info( 1 ) )
   dbCreate( "sixv", { { "NAME", "C", 10, 0 } }, "DBFCDX" )
   USE sixv VIA "DBFCDX" EXCLUSIVE
   ShowArray( "area", rdd_Info( Select() ) )
   ShowArray( "logical", rdd_Info( .T. ) )
   CLOSE ALL
   ? "autoopen", sx_AutoOpen(), sx_AutoOpen( .F. ), sx_AutoOpen(), Set( _SET_AUTOPEN ), sx_AutoOpen( .T. ), ;
      sx_AutoOpen( , "DBFNTX" ), sx_AutoOpen( 5 ), sx_AutoOpen()
   ? "autoshare", sx_AutoShare(), sx_AutoShare( .T. ), sx_AutoShare(), Set( _SET_AUTOSHARE ), sx_AutoShare( 0 ), ;
      Set( _SET_AUTOSHARE ), Set( _SET_AUTOSHARE, 2 ), sx_AutoShare(), sx_AutoShare( .F. ), Set( _SET_AUTOSHARE )
   Try( "autoopen of no driver", {|| sx_AutoOpen( .T., "NODRIVER" ) } )
RETURN

// Byte 28 of the table's header, its flags (0x01: a production order file).
STATIC FUNCTION HeaderFlag()
   LOCAL h := FOpen( "sixv.dbf" ), c := " "
   FSeek( h, 28 )
   FRead( h, @c, 1 )
   FClose( h )
RETURN Asc( c )

STATIC PROCEDURE Strict()
   LOCAL h, bError
   AEval( Directory( "sixv*.*" ), {| a | FErase( a[ 1 ] ) } )
   dbCreate( "sixv", { { "NAME", "C", 10, 0 } }, "DBFCDX" )
   USE sixv VIA "DBFCDX" EXCLUSIVE
   APPEND BLANK
   REPLACE NAME WITH "a"
   INDEX ON NAME TAG NAME
   CLOSE ALL
   ? "strict", sx_StrXCheck(), sx_StrXCheck( .T. ), sx_StrXCheck(), sx_StrXCheck( 1 ), sx_StrXCheck( , "DBFNTX" )
   SET AUTOPEN OFF
   USE sixv VIA "DBFCDX"
   ? "flag set, autopen off", ordCount()
   CLOSE ALL
   SET AUTOPEN ON
   // the header's flag cleared: byte 28 of the table
   h := FOpen( "sixv.dbf", 2 )
   FSeek( h, 28 )
   FWrite( h, Chr( 0 ) )
   FClose( h )
   USE sixv VIA "DBFCDX"
   ? "flag clear", ordCount()
   CLOSE ALL
   sx_StrXCheck( .F. )
   USE sixv VIA "DBFCDX"
   ? "not strict, flag clear", ordCount()
   CLOSE ALL
   h := FOpen( "sixv.dbf", 2 )
   FSeek( h, 28 )
   FWrite( h, Chr( 1 ) )
   FClose( h )
   FErase( "sixv.cdx" )
   USE sixv VIA "DBFCDX"
   ? "not strict, file missing", ordCount(), Used()
   CLOSE ALL
   sx_StrXCheck( .T. )
   Try( "strict, file missing", {|| dbUseArea( .F., "DBFCDX", "sixv" ) } )
   ? "after the error", Used(), Alias()
   bError := ErrorBlock( {|| .F. } )
   USE sixv VIA "DBFCDX"
   ErrorBlock( bError )
   ? "error defaulted", Used(), Alias()
   CLOSE ALL
   // sx_KillTag( .T. ) of the production file: the header tells of none, so the table opens strictly
   sx_StrXCheck( .F. )
   USE sixv VIA "DBFCDX" EXCLUSIVE
   INDEX ON NAME TAG NAME
   ? "kill production", sx_KillTag( .T. ), ordCount(), File( "sixv.cdx" ), HeaderFlag()
   CLOSE ALL
   sx_StrXCheck( .T. )
   USE sixv VIA "DBFCDX"
   ? "strict, opened", Used(), ordCount()
   CLOSE ALL
   sx_StrXCheck( .F. )
   Try( "strictxcheck of no driver", {|| sx_StrXCheck( .T., "NODRIVER" ) } )
RETURN

STATIC PROCEDURE Turbo()
   ? "turbo", sx_SetTurbo(), sx_SetTurbo( .T. ), sx_SetTurbo(), sx_SetTurbo( .F. ), sx_SetTurbo( NIL ), ;
      sx_SetTurbo( 1 ), sx_SetTurbo( , "DBFNTX" )
   Try( "turbo of no driver", {|| sx_SetTurbo( .T., "NODRIVER" ) } )
   ? "turboarea closed", sx_TurboArea(), sx_TurboArea( .T. )
   USE sixv VIA "DBFCDX"
   ? "turboarea", sx_TurboArea(), sx_TurboArea( .T. ), sx_TurboArea(), sx_SetTurbo( .F. ), sx_TurboArea(), ;
      sx_TurboArea( NIL ), sx_TurboArea(), sx_SetTurbo( .T. ), sx_TurboArea(), sx_TurboArea( .F. ), sx_TurboArea(), ;
      sx_TurboArea( 1 ), sx_TurboArea()
   sx_SetTurbo( .F. )
   CLOSE ALL
RETURN

STATIC PROCEDURE Ini()
   LOCAL h := FCreate( "sixv.ini" )
   FWrite( h, "top=1" + Chr( 10 ) + "[SXKeyWords]" + Chr( 10 ) + "Shared = yes" + Chr( 10 ) + " alias=ZZ " + ;
          Chr( 10 ) + "; comment" + Chr( 10 ) + "# other" + Chr( 10 ) + "[Other]" + Chr( 13 ) + Chr( 10 ) + ;
          "a=1" + Chr( 10 ) + "B = two words " + Chr( 10 ) + "a=3" + Chr( 10 ) + "noeq" + Chr( 10 ) + ;
          "c==x" + Chr( 10 ) + "[empty]" + Chr( 10 ) )
   FClose( h )
   ? "ini before", Len( sx_IniHeader( "OTHER" ) ), _sx_IniInit()
   USE sixv VIA "DBFCDX" EXCLUSIVE
   ? "ini", _sx_IniInit( Select() )
   ShowPairs( "SXKEYWORDS", sx_IniHeader( "SXKEYWORDS" ) )
   ShowPairs( "sxkeywords", sx_IniHeader( "sxkeywords" ) )
   ShowPairs( "Other", sx_IniHeader( "Other" ) )
   ShowPairs( "empty", sx_IniHeader( "EMPTY" ) )
   ShowPairs( "main", sx_IniHeader( "MAIN" ) )
   ShowPairs( "none", sx_IniHeader( "zz" ) )
   ShowPairs( "not a name", sx_IniHeader( 5 ) )
   ShowPairs( "other area", sx_IniHeader( "OTHER", 9 ) )
   sx_IniHeader( "OTHER" )[ 1 ][ 2 ] := "changed"
   ShowPairs( "a copy", sx_IniHeader( "OTHER" ) )
   ? "openinit", _sxOpenInit( Select(), .T., .T., "QQ" ), Alias()
   USE
   ShowPairs( "after close", sx_IniHeader( "Other", 1 ) )
   Try( "ini of a closed area", {|| _sx_IniInit( 1 ) } )
   USE sixv VIA "DBFCDX" EXCLUSIVE
   _sx_IniInit( Select() )
   ? "read again", Len( sx_IniHeader( "OTHER" ) )
   CLOSE ALL
   dbCreate( "sixw", { { "NAME", "C", 10, 0 } }, "DBFCDX" )
   USE sixw VIA "DBFCDX"
   ? "another table in the area", Select(), Len( sx_IniHeader( "OTHER" ) ), Len( sx_IniHeader( "OTHER", 1 ) )
   CLOSE ALL
   USE sixv VIA "DBFCDX" EXCLUSIVE
   _sx_IniInit( Select() )
   FErase( "sixv.ini" )
   ? "no file", Len( sx_IniHeader( "OTHER" ) ), _sx_IniInit( Select() ), Len( sx_IniHeader( "OTHER" ) )
   CLOSE ALL
RETURN

STATIC PROCEDURE ShowPairs( cTitle, a )
   LOCAL x
   ? cTitle + ":"
   FOR EACH x IN a
      ?? " " + x[ 1 ] + "=[" + x[ 2 ] + "]"
   NEXT
RETURN

// Shows what a call gives, or its error.
STATIC PROCEDURE Try( cTitle, bCall )
   LOCAL x, oError
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      x := Eval( bCall )
      ? cTitle + ":", x
   RECOVER USING oError
      ? cTitle + ": error " + oError:subSystem + "/" + LTrim( Str( oError:subCode ) ) + " " + oError:operation
   END SEQUENCE
RETURN

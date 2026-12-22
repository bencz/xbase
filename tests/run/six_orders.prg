// SIx 3's order functions (docs/rdd.md#six-functions) on CDX and NTX: an order named by name, by position, by name in
// a file named or of a position, by position in a file named or of a position, one rule for every function (a name in
// the file of a position too), with a file named another way (in upper case, as DOS programs name them, or through
// "./": the same file, not opened twice), and by what names none (another type, a file position below 1, a name of
// none); every function without a table and
// without orders; the files' functions (sx_IndexCount, sx_IndexName, sx_IndexType, sx_FileOrder, sx_SetFileOrd,
// sx_TagCount, sx_Tags, sx_TagInfo, sx_SetTag, sx_KillTag), the keys' (sx_KeyCount, sx_KeyNo, sx_KeyData, sx_KeyGoto in
// an order that is not controlling, sx_KeySkip, sx_KeyAdd and sx_KeyDrop of a custom order), seeks (sx_SeekLast,
// sx_WildSeek, sx_FindRec, sx_SkipUnique), scopes (sx_SetScope, sx_ClrScope) and sx_Descend. Checked against the
// reference; where xbase differs on purpose: sx_SetScope() and sx_ClrScope() act on the controlling order (the
// reference's take their first argument as the order), sx_TagInfo( cBag ) lists that file's orders (the reference's
// fails), sx_KeyDrop() removes the entry of the key it is given, sx_IndexType( cBag ) names a file open or none,
// sx_FileOrder() names itself in its error, a position of no order names none (no .T. from sx_KillTag( 9 )), and a
// name with a file's position is looked for in that file by every function (the reference's sx_TagOrder( "NUM", 2 )
// looks anywhere).
#include "ord.ch"

REQUEST DBFCDX

FIELD NAME, N

PROCEDURE Main()
   NoTable()
   Cdx()
   Ntx()
   AEval( Directory( "sixo*.*" ), {| a | FErase( a[ 1 ] ) } )
RETURN

STATIC PROCEDURE NoTable()
   CLOSE ALL
   Show( "no table", { sx_TagOrder(), sx_TagNo(), sx_Freeze(), sx_Warm(), sx_Chill(), sx_Thermometer(), ;
                       sx_ClrScope(), sx_SetScope( 0 ), sx_IndexCount(), sx_IndexName(), sx_IndexType(), ;
                       sx_Descend(), sx_KeyAdd(), sx_KeyDrop(), sx_KeyData(), sx_KeySkip(), sx_KeyCount(), ;
                       sx_KeyNo(), sx_KeyGoto( , , 1 ), sx_SkipUnique(), sx_SeekLast( "a" ), sx_TagUnique(), ;
                       sx_WildSeek( "a*" ), sx_TagInfo(), sx_TagCount(), sx_Tags(), sx_SetTag( 1 ), sx_KillTag( 1 ), ;
                       sx_ClearOrder( 1 ), sx_SetFileOrd( 1 ), sx_KeysIncluded() } )
   Try( "sx_FileOrder", {|| sx_FileOrder() } )
   Try( "sx_FindRec", {|| sx_FindRec( 1 ) } )
RETURN

STATIC PROCEDURE Fill( cDriver )
   LOCAL i
   AEval( Directory( "sixo*.*" ), {| a | FErase( a[ 1 ] ) } )
   dbCreate( "sixo", { { "NAME", "C", 10, 0 }, { "N", "N", 5, 1 } }, cDriver )
   USE sixo VIA cDriver EXCLUSIVE
   FOR i := 1 TO 10
      APPEND BLANK
      REPLACE NAME WITH Chr( 64 + ( 11 - i ) ) + "x" + Str( i % 10, 1 ), N WITH i * 1.5
   NEXT
RETURN

STATIC PROCEDURE Cdx()
   Fill( "DBFCDX" )
   ? "CDX"
   Show( "no order", { sx_TagOrder(), sx_TagNo(), sx_Freeze(), sx_Warm(), sx_Chill(), sx_Thermometer(), ;
                       sx_IndexCount(), sx_IndexName(), sx_IndexType(), sx_Descend(), sx_KeyAdd(), sx_KeyDrop(), ;
                       sx_KeyData(), sx_KeyCount(), sx_KeyNo(), sx_TagUnique(), sx_TagCount(), sx_Tags(), ;
                       sx_SetTag( 1 ), sx_KillTag( 1 ), sx_FileOrder(), sx_SetFileOrd( 1 ), sx_ClrScope(), ;
                       sx_SetScope( 0, "x" ) } )
   Show( "no order moves", { sx_KeyGoto( , , 3 ), RecNo(), sx_SkipUnique(), RecNo(), sx_WildSeek( "A*" ), Eof(), ;
                             sx_FindRec( 2 ), Eof() } )
   Try( "seeklast without order", {|| sx_SeekLast( "A" ) } )
   GO 3
   Show( "keyskip", { sx_KeySkip( 2 ), RecNo(), sx_KeySkip( -10 ), RecNo(), Bof(), sx_KeySkip( 100 ), Eof(), ;
                      sx_KeySkip(), Eof() } )
   INDEX ON NAME TAG NAME TO sixoa
   INDEX ON N TAG NUM TO sixoa ADDITIVE
   INDEX ON NAME TAG UN TO sixob UNIQUE DESCENDING ADDITIVE
   INDEX ON Left( NAME, 1 ) TAG FN TO sixob FOR N > 5 ADDITIVE
   Show( "orders", { ordCount(), ordSetFocus(), sx_IndexCount() } )
   Show( "tagorder", { sx_TagOrder(), sx_TagOrder( "NUM" ), sx_TagOrder( "num", "sixoa" ), ;
                       sx_TagOrder( "NUM", "sixob" ), sx_TagOrder( "FN", "SIXOB.CDX" ), sx_TagOrder( 2 ), ;
                       sx_TagOrder( 1, 2 ), sx_TagOrder( 2, 2 ), sx_TagOrder( 3, 2 ), sx_TagOrder( 1, 0 ), ;
                       sx_TagOrder( 1, 3 ), sx_TagOrder( 5 ), sx_TagOrder( 0 ), sx_TagOrder( "FN", 2 ), ;
                       sx_TagOrder( 1, "sixob" ), sx_TagOrder( 2, -1 ), sx_TagOrder( .T. ), sx_TagOrder( "" ), ;
                       sx_TagOrder( "ZZ" ), sx_TagOrder( 2.9 ) } )
   Show( "tagno", { sx_TagNo(), sx_TagNo( "NUM" ), sx_TagNo( "FN" ), sx_TagNo( "FN", "sixob" ), sx_TagNo( 4 ), ;
                    sx_TagNo( 2, 2 ), sx_TagNo( 1, 1 ), sx_TagNo( "ZZ" ), sx_TagNo( 0 ) } )
   // one rule: a name in the file of a position (NUM is in the first file), for every function
   Show( "name in file", { sx_TagOrder( "NUM", 2 ), sx_TagOrder( "NUM", 1 ), sx_TagNo( "NUM", 2 ), ;
                           sx_TagUnique( "UN", 1 ), sx_TagUnique( "UN", 2 ), sx_KeyCount( "FN", 1 ), ;
                           sx_KeyCount( "FN", 2 ), sx_KeyData( "NUM", 2 ), sx_TagOrder( "NUM", 0 ), ;
                           sx_TagOrder( "NUM", .T. ), sx_TagOrder( 2, "" ), sx_TagOrder( "FN", "" ) } )
   // a file named otherwise (another way to its directory, its name in upper case) is the file open
   Show( "spelling", { dbOrderInfo( DBOI_NUMBER, "./sixob.cdx", "FN" ), sx_TagCount( "./SIXOA" ), ;
                       sx_Tags( "./sixob" ), ordCount( "./SIXOB.CDX" ), ordCount() } )
   ordListAdd( "./sixoa" )
   ordListAdd( "SIXOB" )
   Show( "added again", { ordCount() } )
   Show( "indexname", { sx_IndexName(), sx_IndexName( "NUM" ), sx_IndexName( 3 ), sx_IndexName( 1, 2 ), ;
                        sx_IndexName( 1, 0 ), sx_IndexName( "x" ) } )
   Show( "indextype", { sx_IndexType(), sx_IndexType( "sixoa" ), sx_IndexType( "NUM", "sixoa" ), sx_IndexType( 3 ), ;
                        sx_IndexType( "zz" ), sx_IndexType( 9 ), DBOI_TYPE_COMPOUND } )
   Show( "fileorder", { sx_FileOrder(), sx_SetFileOrd( 2 ), ordSetFocus(), sx_FileOrder(), sx_SetFileOrd(), ;
                        ordSetFocus(), sx_SetFileOrd( 9 ), ordSetFocus(), sx_FileOrder() } )
   Show( "tagcount", { sx_TagCount(), sx_TagCount( 1 ), sx_TagCount( 2 ), sx_TagCount( "sixob" ), ;
                       sx_TagCount( "SIXOA" ), sx_TagCount( 3 ), sx_TagCount( 0 ), sx_TagCount( "zz" ) } )
   Show( "tags", { sx_Tags(), sx_Tags( 2 ), sx_Tags( "sixoa" ), sx_Tags( 5 ) } )
   Show( "taginfo", { sx_TagInfo(), sx_TagInfo( "sixob" ), sx_TagInfo( "zz" ) } )
   Show( "settag", { sx_SetTag( "NUM" ), ordSetFocus(), sx_SetTag( 1, "sixob" ), ordSetFocus(), ;
                     sx_SetTag( 2, 2 ), ordSetFocus(), sx_SetTag( "FN", 2 ), ordSetFocus(), sx_SetTag( "" ), ;
                     ordSetFocus(), sx_SetTag( 9 ), ordSetFocus(), sx_SetTag( "NAME" ), sx_SetTag( 0 ), ordSetFocus(), ;
                     sx_SetTag( .T. ), sx_SetTag( "NAME", "sixz" ), sx_SetTag( 3, "sixoa" ), sx_SetTag( "NUM", 2 ), ;
                     sx_SetTag( "NUM", 1 ), ordSetFocus(), sx_SetTag( NIL ), ordSetFocus() } )
   Show( "tagunique", { sx_TagUnique(), sx_TagUnique( 3 ), sx_TagUnique( "UN" ), sx_TagUnique( 9 ), ;
                        sx_TagUnique( 1, 0 ) } )
   ordSetFocus( "NAME" )
   Show( "descend", { sx_Descend(), ordDescend(), sx_Descend( "NUM" ), ordDescend( "NUM" ), sx_Descend( "NUM" ), ;
                      ordDescend( "NUM" ), sx_Descend( "ZZ" ) } )
   GO TOP
   Show( "descending top", { NAME } )
   sx_Descend()
   GO TOP
   Show( "keycount", { sx_KeyCount(), sx_KeyCount( "FN" ), sx_KeyCount( 4 ), sx_KeyCount( 2, 2 ), ;
                       sx_KeyCount( "ZZ" ), sx_KeyCount( 1, -1 ), sx_KeyNo(), sx_KeyNo( "NUM" ), sx_KeyNo( "ZZ" ), ;
                       sx_KeyNo( 0 ), RecNo() } )
   Show( "keydata", { sx_KeyData(), sx_KeyData( "NUM" ), sx_KeyData( 2 ), sx_KeyData( "FN" ), sx_KeyData( "ZZ" ), ;
                      sx_KeyData( 1, 0 ) } )
   Show( "keygoto", { sx_KeyGoto( , , 3 ), RecNo(), sx_KeyGoto( "NUM", , 2 ), RecNo(), ordSetFocus(), ;
                      sx_KeyGoto( , , 0 ), RecNo(), sx_KeyGoto(), sx_KeyGoto( , , 99 ), Eof(), sx_KeyGoto( 1, 9, 1 ) } )
   Show( "seeklast", { sx_SeekLast( "Ax" ), RecNo(), Found(), sx_SeekLast( "Q" ), Eof(), sx_SeekLast( "Q", .T. ), ;
                       RecNo(), Eof(), sx_SeekLast(), RecNo(), sx_SeekLast( 5 ) } )
   Set( _SET_SOFTSEEK, .T. )
   Show( "seeklast softseek", { sx_SeekLast( "Q" ), Eof() } )
   Set( _SET_SOFTSEEK, .F. )
   GO TOP
   Show( "skipunique", { sx_SkipUnique(), RecNo(), sx_SkipUnique( -1 ), RecNo(), Bof() } )
   Show( "wildseek", { sx_WildSeek( "D*" ), RecNo(), sx_WildSeek( "*x?" ), RecNo(), sx_WildSeek( "*x?", .T. ), ;
                       RecNo(), sx_WildSeek( "Z*" ), Eof(), sx_WildSeek( "" ), Eof(), sx_WildSeek( 1 ), Eof() } )
   Show( "wildmatch", { sx_WildMatch( "a*", "abc" ), sx_WildMatch( "a?c", "abc" ), sx_WildMatch( "", "x" ), ;
                        sx_WildMatch( "*", "" ), sx_WildMatch( "b", "abc" ), sx_WildMatch( "ab", "abc" ), ;
                        sx_WildMatch( 1, "a" ), sx_WildMatch( "a" ), sx_WildMatch( "A*", "abc" ), ;
                        sx_WildMatch( "*c", "abc" ), sx_WildMatch( "?", "" ) } )
   Show( "scope", { sx_SetScope( 0, "C" ), sx_SetScope( 1, "F" ), sx_SetScope( 0 ), sx_SetScope( 1 ), ordKeyCount(), ;
                    sx_SetScope( 0, NIL ), sx_SetScope( 0 ), sx_ClrScope( 1 ), sx_SetScope( 1 ), sx_SetScope( 0 ), ;
                    sx_ClrScope(), sx_SetScope( 0 ), sx_SetScope( 2, "x" ), ordScope( 0 ), ordScope( 1 ), ;
                    sx_ClrScope( 5 ), ordScope( 1 ), sx_SetScope( "a", "B" ), ordScope( 0 ), sx_ClrScope( 0 ), ;
                    ordScope( 0 ), ordKeyCount() } )
   Show( "findrec", { sx_FindRec( 3 ), RecNo(), sx_FindRec( 99 ), Eof() } )
   GO 2
   INDEX ON NAME TAG CU TO sixoc CUSTOM ADDITIVE
   GO 2
   Show( "keyadd", { sx_KeyAdd( "CU" ), sx_KeyAdd( "CU", , "ZZZ" ), sx_KeyCount( "CU" ), sx_KeyDrop( "CU" ), ;
                     sx_KeyCount( "CU" ), sx_KeyDrop( "CU", , "ZZZ" ), sx_KeyCount( "CU" ), ;
                     sx_KeyDrop( "CU", , "QQQ" ), sx_KeyAdd( 1, 3 ), sx_KeyCount( 1, 3 ), sx_KeyAdd( "ZZ" ), ;
                     sx_KeyAdd( 1, 0 ) } )
   Try( "keyadd not custom", {|| sx_KeyAdd( "NAME" ) } )
   Try( "keydrop not custom", {|| sx_KeyDrop( "NAME" ) } )
   Show( "clearorder", { sx_ClearOrder( "sixoc" ), ordCount(), sx_ClearOrder( "sixoc" ) } )
   ordSetFocus( "NAME" )
   Show( "killtag", { sx_KillTag( "UN", 2 ), ordCount(), sx_KillTag( 9 ), sx_KillTag( "NUM", "sixob" ), ordCount(), ;
                      sx_KillTag( 1, "sixob" ), ordCount(), File( "sixob.cdx" ), sx_KillTag( .T., 1 ), ordCount(), ;
                      File( "sixoa.cdx" ), sx_KillTag( .F. ), sx_KillTag( .T. ), sx_KillTag( NIL ) } )
   CLOSE ALL
RETURN

STATIC PROCEDURE Ntx()
   Fill( "DBFNTX" )
   ? "NTX"
   INDEX ON NAME TO sixon1
   INDEX ON N TO sixon2 ADDITIVE
   Show( "files", { sx_IndexType(), sx_IndexType( "sixon2" ), sx_IndexCount(), sx_TagNo(), sx_TagNo( 2 ), ;
                    sx_TagOrder( 1, 2 ), sx_TagOrder( 2, 2 ), sx_FileOrder(), sx_IndexName(), sx_TagCount(), ;
                    sx_Tags( 2 ), sx_TagInfo( "sixon1" ), DBOI_TYPE_NONCOMPACT } )
   Show( "modes", { sx_Thermometer(), sx_Freeze(), sx_Thermometer(), sx_Chill(), sx_Thermometer(), sx_Warm(), ;
                    sx_Thermometer() } )
   Show( "killtag", { sx_KillTag( "SIXON1" ), ordCount(), File( "sixon1.ntx" ), sx_KillTag( .T. ), ordCount(), ;
                      File( "sixon2.ntx" ) } )
   CLOSE ALL
RETURN

// Shows a line of values.
STATIC PROCEDURE Show( cTitle, aValues )
   LOCAL x
   ? cTitle + ":"
   FOR EACH x IN aValues
      ?? " " + Shown( x )
   NEXT
RETURN

// A value as text: strings quoted, arrays with their elements.
STATIC FUNCTION Shown( x )
   LOCAL c := "", y
   DO CASE
   CASE ValType( x ) == "C"
      RETURN '"' + x + '"'
   CASE ValType( x ) == "N"
      RETURN LTrim( Str( x ) )
   CASE ValType( x ) == "L"
      RETURN IIf( x, ".T.", ".F." )
   CASE ValType( x ) == "D"
      RETURN "d" + DToS( x )
   CASE ValType( x ) == "A"
      FOR EACH y IN x
         c += IIf( Empty( c ), "", "," ) + Shown( y )
      NEXT
      RETURN "{" + c + "}"
   ENDCASE
RETURN ValType( x )

// Shows what a call gives, or its error.
STATIC PROCEDURE Try( cTitle, bCall )
   LOCAL x, oError
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      x := Eval( bCall )
      Show( cTitle, { x } )
   RECOVER USING oError
      ? cTitle + ": error " + oError:subSystem + "/" + LTrim( Str( oError:subCode ) ) + " " + oError:operation
   END SEQUENCE
RETURN

// The TO FILE files, checked against Clipper 5.3. Their names: TEXT TO FILE adds .prn to a name without an extension,
// LIST and DISPLAY add .txt, TYPE adds none; a name with an extension keeps it. Names are shown in lower case (DOS
// makes them upper case; xbase gives an added extension the name's case: docs/runtime.md#files). Their bytes: TEXT TO
// FILE writes the lines as the console shows them (each new line first) and a Ctrl-Z, with SET CONSOLE on or off and
// beside the alternate file; TYPE ... TO FILE is a COPY FILE after the typing, the file's bytes as they are (its own
// name: COPY FILE's Create error 5). Each new line is shown as <eol> (CR LF on DOS, the system's in xbase). The files
// start with "zqo" or "zqs" and are deleted at the end.
#define NL Chr( 10 )

PROCEDURE Main()
   LOCAL aFiles, i, bError
   SET CONSOLE OFF
   MemoWrit( "zqssrc.txt", "typed" + Chr( 13 ) + Chr( 10 ) + "two" + Chr( 9 ) + "end" )
   dbCreate( "zqstab", { { "F", "C", 5, 0 } } )
   USE zqstab
   APPEND BLANK
   TEXT TO FILE zqoa
text one
text two
   ENDTEXT
   TEXT TO FILE zqob.xyz
text three
   ENDTEXT
   TYPE zqssrc.txt TO FILE zqoc
   TYPE zqssrc.txt TO FILE zqod.lst
   LIST FIELD->F TO FILE zqoe
   LIST FIELD->F TO FILE zqof.out
   DISPLAY FIELD->F TO FILE zqog
   DISPLAY FIELD->F TO FILE zqoh.dsp
   USE
   SET ALTERNATE TO zqoalt
   SET ALTERNATE ON
   TEXT TO FILE zqoi
text four
   ENDTEXT
   SET ALTERNATE OFF
   SET ALTERNATE TO
   bError := ErrorBlock( {| e | OutStd( "error", e:genCode, e:subCode, e:osCode, Lower( e:filename ), NL ), ;
      Break( e ) } )
   BEGIN SEQUENCE
      TYPE zqssrc.txt TO FILE zqssrc.txt
   END SEQUENCE
   ErrorBlock( bError )
   SET CONSOLE ON
   aFiles := Directory( "zqo*.*" )
   ASort( aFiles, , , {| x, y | Lower( x[ 1 ] ) < Lower( y[ 1 ] ) } )
   FOR i := 1 TO Len( aFiles )
      OutStd( Lower( aFiles[ i ][ 1 ] ), Bytes( aFiles[ i ][ 1 ] ), NL )
      FErase( aFiles[ i ][ 1 ] )
   NEXT
   OutStd( "zqssrc.txt", Bytes( "zqssrc.txt" ), NL )
   FErase( "zqssrc.txt" )
   FErase( "zqstab.dbf" )
RETURN

// The file's bytes: <eol> for each new line, <n> for another control character.
STATIC FUNCTION Bytes( cFile )
   LOCAL nHandle := FOpen( cFile ), nSize, cText, cShown := "", i, c
   nSize := FSeek( nHandle, 0, 2 )
   FSeek( nHandle, 0, 0 )
   cText := Space( nSize )
   FRead( nHandle, @cText, nSize )
   FClose( nHandle )
   cText := StrTran( StrTran( cText, Chr( 13 ) + Chr( 10 ), Chr( 1 ) ), Chr( 10 ), Chr( 1 ) )
   FOR i := 1 TO Len( cText )
      c := SubStr( cText, i, 1 )
      cShown += IIf( c == Chr( 1 ), "<eol>", IIf( Asc( c ) < 32, "<" + LTrim( Str( Asc( c ) ) ) + ">", c ) )
   NEXT
RETURN cShown

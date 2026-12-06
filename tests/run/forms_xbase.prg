// What xbase does beyond CA-Clipper 5.3 or where it does better (docs/rdd.md#report-form-and-label-form,
// docs/runtime.md#clippers-internal-functions): a report's record longer than a page keeps all its lines (Clipper's
// drops the last), a form file that is not one is an error (Clipper's prints a report of nothing), a HEADING that is
// not text is none (Clipper's fails), a subgroup without a group (Clipper's fails), the texts in another language,
// SET VIDEOMODE kept for Set(), Word()'s value, CALL, SET PROCEDURE TO a file. The files start with "fx_" and are
// deleted at the end.
#include "set.ch"

PROCEDURE Main()
   LOCAL n, h
   SET PRINTER TO fx_safe.txt
   dbCreate( "fx_t", { { "NAME", "C", 10, 0 }, { "QTY", "N", 4, 0 } } )
   USE fx_t NEW EXCLUSIVE
   AddRec( "Alice", 3 )
   AddRec( "Bob", 1 )
   AddRec( "Carol", 7 )

   // records of 3 lines (NAME 2 wide) on pages with 1 to 3 lines for records; of 5 lines (1 wide)
   FOR n := 7 TO 9
      FrmWrite( "fx_u.frm", "", { { "NAME", "N", 2, 0, .F. }, { "QTY", "Q", 3, 0, .T. } }, 20, n, 0, 0 )
      REPORT FORM fx_u TO FILE fx_out NOCONSOLE
      Show( "records longer than the page, lines " + LTrim( Str( n ) ), "fx_out.prn" )
   NEXT
   FrmWrite( "fx_u.frm", "", { { "NAME", "N", 1, 0, .F. } }, 20, 8, 0, 0 )
   GO TOP
   REPORT FORM fx_u TO FILE fx_out NOCONSOLE NEXT 2
   Show( "a column one wide", "fx_out.prn" )

   // a subgroup without a group
   FrmWrite( "fx_s.frm", "", { { "NAME", "N", 6, 0, .F. }, { "QTY", "Q", 3, 0, .T. } }, 20, 58, 0, 0, "QTY > 2", "Big" )
   REPORT FORM fx_s TO FILE fx_out NOCONSOLE
   Show( "a subgroup alone", "fx_out.prn" )

   // a HEADING that is no text, in another language
   FrmWrite( "fx_h.frm", "Title", { { "NAME", "Name", 10, 0, .F. }, { "QTY", "Qty", 4, 0, .T. } }, 50, 58, 2, 0 )
   REPORT FORM fx_h HEADING 12 TO FILE fx_out NOCONSOLE FOR .F.
   Show( "heading 12", "fx_out.prn" )
   SET LANGUAGE TO PT
   REPORT FORM fx_h HEADING "Cabecalho" TO FILE fx_out NOCONSOLE
   Show( "in Portuguese", "fx_out.prn" )
   OutStd( NationMsg( 1 ) + "|" + NationMsg( 2 ) + "|" + NationMsg( 8 ) + "|" + NationMsg( 11 ) + "|" + ;
           NationMsg( 12 ) + "|" + NationMsg( 13 ) + Chr( 10 ) )
   OutStd( "s " + IIf( IsAffirm( "s" ), "yes", "" ) + IIf( IsNegative( "s" ), "no", "" ) + ", y " + ;
           IIf( IsAffirm( "y" ), "yes", "" ) + IIf( IsNegative( "y" ), "no", "" ) + Chr( 10 ) )
   SET LANGUAGE TO ES
   OutStd( NationMsg( 2 ) + "|" + NationMsg( 3 ) + "|" + NationMsg( 13 ) + "|" + _NatMsgVer() + Chr( 10 ) )
   SET LANGUAGE TO EN
   OutStd( _NatMsgVer() + "|" + _NatSortVer() + Chr( 10 ) )

   // form files that are not ones
   ErrorBlock( {| e | ErrorShown( e ), Break( e ) } )
   FWrite( h := FCreate( "fx_bad.frm" ), Replicate( "x", 1990 ) )
   FClose( h )
   FWrite( h := FCreate( "fx_short.lbl" ), Replicate( "x", 100 ) )
   FClose( h )
   FClose( FCreate( "fx_empty.frm" ) )
   BEGIN SEQUENCE
      REPORT FORM fx_bad TO FILE fx_out NOCONSOLE
   END SEQUENCE
   BEGIN SEQUENCE
      REPORT FORM fx_empty TO FILE fx_out NOCONSOLE
   END SEQUENCE
   BEGIN SEQUENCE
      LABEL FORM fx_short TO FILE fx_out NOCONSOLE
   END SEQUENCE

   // forms past RL's limits (sizes of three digits, columns of two, 24 columns, labels of 1 to 16 lines, texts inside
   // their area), damaged one number at a time; the forms before the damage print
   Damaged( "page width", 1964 + 10, 1000 )
   Damaged( "lines per page", 1964 + 12, 65535 )
   Damaged( "left margin", 1964 + 14, 1000 )
   Damaged( "right margin", 1964 + 16, 1000 )
   Damaged( "columns", 1964 + 18, 25 )
   Damaged( "column width", 1664 + 12, 100 )
   Damaged( "decimals", 1664 + 12 + 6, 100 )
   Damaged( "a text's number", 1664 + 12 + 8, 55 )
   Damaged( "a text's offset", 114 + 2, 1440 )
   Damaged( "a text's length", 4 + 2, 1500 )
   Damaged( "none", 0, 2 )
   Labeled( "height 0", 0, 10, 1 )
   Labeled( "height 17", 17, 10, 1 )
   Labeled( "width 65535 across 65535", 2, 65535, 65535 )
   Labeled( "across 1000", 2, 10, 1000 )
   Labeled( "16 lines, 999 wide, 999 across", 16, 999, 999 )

   // SET VIDEOMODE, _SetVideoMode(), Word(), CALL, SET PROCEDURE TO
   OutStd( "videomode " + ValType( Set( _SET_VIDEOMODE ) ) + Chr( 10 ) )
   SET VIDEOMODE TO 3
   OutStd( "videomode " + LTrim( Str( Set( _SET_VIDEOMODE ) ) ) + Chr( 10 ) )
   _SetVideoMode( 18 )
   Set( _SET_VIDEOMODE, "x" )
   OutStd( "videomode " + LTrim( Str( Set( _SET_VIDEOMODE ) ) ) + Chr( 10 ) )
   OutStd( "Word " + LTrim( Str( Word( 3.7 ) ) ) + " " + LTrim( Str( Word( -3.7 ) ) ) + " " + ;
           LTrim( Str( Word( 30000 ) ) ) + Chr( 10 ) )
   SET PROCEDURE TO fx_procs
   CALL Called WITH Word( 30000 ), "Some text"
   CALL Called()
   CALL Called() WITH 1
   CLOSE ALL
   SET PRINTER TO
   AEval( Directory( "fx_*.*" ), {| a | FErase( a[ 1 ] ) } )
RETURN

// A report form of one column with the 16-bit number at nAt (from 0) made nValue, run.
STATIC PROCEDURE Damaged( cWhat, nAt, nValue )
   LOCAL h
   FrmWrite( "fx_d.frm", "", { { "NAME", "N", 6, 0, .F. } }, 20, 58, 0, 0 )
   h := FOpen( "fx_d.frm", 2 )
   FSeek( h, nAt )
   FWrite( h, I2Bin( nValue ) )
   FClose( h )
   OutStd( cWhat + ": " )
   BEGIN SEQUENCE
      REPORT FORM fx_d TO FILE fx_out NOCONSOLE NEXT 1
      OutStd( "printed" + Chr( 10 ) )
   END SEQUENCE
RETURN

// A label form of nHeight lines nWidth wide, nAcross across, run for no record.
STATIC PROCEDURE Labeled( cWhat, nHeight, nWidth, nAcross )
   LOCAL h := FCreate( "fx_d.lbl" )
   FWrite( h, Chr( 2 ) + Space( 60 ) + I2Bin( nHeight ) + I2Bin( nWidth ) + I2Bin( 0 ) + I2Bin( 0 ) + I2Bin( 1 ) + ;
              I2Bin( nAcross ) + PadR( "NAME", 60 ) + Space( 15 * 60 ) + Chr( 2 ) )
   FClose( h )
   OutStd( cWhat + ": " )
   BEGIN SEQUENCE
      LABEL FORM fx_d TO FILE fx_out NOCONSOLE FOR .F.
      OutStd( "printed " + LTrim( Str( Len( MemoRead( "fx_out.prn" ) ) ) ) + " bytes" + Chr( 10 ) )
   END SEQUENCE
RETURN

PROCEDURE Called( x, y )
   OutStd( "called " + ValType( x ) + ValType( y ) + IIf( ValType( x ) == "N", Str( x, 6 ), "" ) + Chr( 10 ) )
RETURN

STATIC PROCEDURE ErrorShown( e )
   OutStd( "error " + LTrim( Str( e:genCode ) ) + " " + e:subSystem + " " + e:description + " " + ;
      SubStr( e:filename, RAt( "fx_", e:filename ) ) + Chr( 10 ) )
RETURN

// A report form of columns, without groups but a subgroup (cSub, its heading cSubHead) when given, its title cTitle.
STATIC PROCEDURE FrmWrite( cFile, cTitle, aCols, nWidth, nLines, nLeft, nRight, cSub, cSubHead )
   LOCAL aTexts := { cTitle, IIf( cSub == NIL, "", cSub ), IIf( cSubHead == NIL, "", cSubHead ) }
   LOCAL cCols := Replicate( Chr( 0 ), 12 ), cLengths := "", cOffsets := "", cArea := "", i, h
   FOR i := 1 TO Len( aCols )
      AAdd( aTexts, aCols[ i ][ 1 ] )
      AAdd( aTexts, aCols[ i ][ 2 ] )
      cCols += I2Bin( aCols[ i ][ 3 ] ) + Replicate( Chr( 0 ), 3 ) + IIf( aCols[ i ][ 5 ], "Y", "N" ) + ;
               I2Bin( aCols[ i ][ 4 ] ) + I2Bin( Len( aTexts ) - 2 ) + I2Bin( Len( aTexts ) - 1 )
   NEXT
   FOR i := 1 TO Len( aTexts )
      cLengths += I2Bin( Len( aTexts[ i ] ) + 1 )
      cOffsets += I2Bin( Len( cArea ) )
      cArea += aTexts[ i ] + Chr( 0 )
   NEXT
   h := FCreate( cFile )
   FWrite( h, I2Bin( 2 ) + I2Bin( Len( cArea ) ) + PadR( cLengths, 110, Chr( 0 ) ) + PadR( cOffsets, 110, Chr( 0 ) ) + ;
              PadR( cArea, 1440, Chr( 0 ) ) + PadR( cCols, 300, Chr( 0 ) ) + I2Bin( 0 ) + ;
              I2Bin( 65535 ) + I2Bin( 1 ) + I2Bin( 65535 ) + I2Bin( 2 ) + I2Bin( nWidth ) + I2Bin( nLines ) + ;
              I2Bin( nLeft ) + I2Bin( nRight ) + ;
              I2Bin( Len( aCols ) ) + "NNN" + Chr( 0 ) + I2Bin( 2 ) )
   FClose( h )
RETURN

// The file's lines, each with \n for its end (CR LF or LF); today's date as <date>.
STATIC PROCEDURE Show( cTitle, cFile )
   LOCAL aLines := __Split( StrTran( StrTran( MemoRead( cFile ), DToC( Date() ), "<date>" ), Chr( 13 ) + Chr( 10 ), ;
                                     Chr( 10 ) ), Chr( 10 ) ), i
   OutStd( "== " + cTitle + Chr( 10 ) )
   FOR i := 1 TO Len( aLines ) - 1
      OutStd( aLines[ i ] + "\n" + Chr( 10 ) )
   NEXT
RETURN

STATIC PROCEDURE AddRec( cName, nQty )
   APPEND BLANK
   REPLACE NAME WITH cName, QTY WITH nQty
RETURN

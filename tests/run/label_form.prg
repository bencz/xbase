// LABEL FORM (docs/rdd.md#report-form-and-label-form), checked byte for byte against CA-Clipper 5.3: label forms
// written here as dBASE III and RL write them, run TO FILE and TO PRINTER (a file), each output shown with its control
// characters ("\n" a line's end, CR LF or the system's): rows of labels across, the last row not full, values of every
// type, empty values dropped and blank lines kept, comma lists, cut values, the form's margin and SET MARGIN, the
// lines and blanks between labels, scopes, SAMPLE's rows answered with KEYBOARD, the alternate file, the open error.
// The files start with "lf_" and are deleted at the end.
PROCEDURE Main()
   FIELD QTY
   SET PRINTER TO lf_safe.txt
   MakeDbf( "lf_sales" )

   LblWrite( "lf_l1.lbl", 5, 12, 0, 1, 2, 2, { "NAME", "CITY", "", "Trim(NAME)+', '+CITY", "IIf(QTY>3,'big','')" } )
   LABEL FORM lf_l1 TO FILE lf_out NOCONSOLE
   Show( "two across, a blank line, empty values", "lf_out.prn" )
   LblWrite( "lf_l2.lbl", 3, 8, 4, 0, 1, 3, { "NAME, CITY", "  QTY  ", "DT" } )
   GO TOP
   LABEL FORM lf_l2 TO FILE lf_out NOCONSOLE
   Show( "three across, a list, a number, a date", "lf_out.prn" )
   LblWrite( "lf_l3.lbl", 2, 10, 0, 2, 0, 1, { "NAME", "OK" } )
   SET PRINTER TO lf_l3.txt
   LABEL FORM lf_l3 TO PRINTER NOCONSOLE FOR QTY > 3
   SET PRINTER TO lf_safe.txt
   Show( "a logical value, to the printer", "lf_l3.txt" )

   LblWrite( "lf_l5.lbl", 2, 6, 1, 1, 2, 2, { "NAME", "CITY" } )
   GO TOP
   LABEL FORM lf_l5 TO FILE lf_out NOCONSOLE NEXT 5
   Show( "the last row not full", "lf_out.prn" )
   GO TOP
   LABEL FORM lf_l5 TO FILE lf_out NOCONSOLE NEXT 3
   Show( "the second row not full", "lf_out.prn" )
   LblWrite( "lf_l6.lbl", 9, 12, 0, 0, 1, 1, { "AMOUNT", "-AMOUNT", "QTY*1.5", "DT", "OK", "NIL", "AMOUNT/3", "QTY", ;
                                                "{1}" } )
   GO TOP
   LABEL FORM lf_l6 TO FILE lf_out NOCONSOLE NEXT 2
   Show( "values of every type", "lf_out.prn" )
   LblWrite( "lf_l7.lbl", 4, 10, 0, 1, 1, 3, { "NAME", "IIf(QTY>3,CITY,'')", "'x'", "IIf(QTY>3,'',' ')" } )
   GO TOP
   LABEL FORM lf_l7 TO FILE lf_out NOCONSOLE
   Show( "empty values dropped", "lf_out.prn" )
   LblWrite( "lf_l8.lbl", 3, 5, 2, 0, 0, 2, { "NAME", "", "CITY" } )
   GO TOP
   LABEL FORM lf_l8 TO FILE lf_out NOCONSOLE NEXT 3
   Show( "no blanks between, values cut", "lf_out.prn" )
   LblWrite( "lf_l12.lbl", 3, 8, 0, 0, 1, 1, { "NAME", "'a;b'", "CITY" } )
   GO TOP
   LABEL FORM lf_l12 TO FILE lf_out NOCONSOLE NEXT 1
   Show( "a semicolon", "lf_out.prn" )

   // SET MARGIN: the printer's and the file's lines, SET MARGIN itself after
   LblWrite( "lf_l9.lbl", 2, 8, 1, 0, 1, 2, { "NAME", "CITY" } )
   SET MARGIN TO 3
   SET PRINTER TO lf_l9.txt
   GO TOP
   LABEL FORM lf_l9 TO PRINTER TO FILE lf_out NOCONSOLE NEXT 3
   SET PRINTER TO lf_safe.txt
   OutStd( "margin after: " + LTrim( Str( Set( 25 ) ) ) + Chr( 10 ) )
   Show( "margin: printer", "lf_l9.txt" )
   Show( "margin: file", "lf_out.prn" )
   GO TOP
   LABEL FORM lf_l9 TO FILE lf_out NOCONSOLE NEXT 3
   SET MARGIN TO
   Show( "margin: file alone", "lf_out.prn" )

   // no label at all; SAMPLE with KEYBOARD's answers
   LblWrite( "lf_l10.lbl", 2, 8, 2, 1, 1, 2, { "NAME", "CITY" } )
   LABEL FORM lf_l10 TO FILE lf_out NOCONSOLE FOR .F.
   Show( "no label", "lf_out.prn" )
   GO TOP
   KEYBOARD "YN"
   LABEL FORM lf_l10 SAMPLE TO FILE lf_out NOCONSOLE NEXT 2
   Show( "samples: yes, no", "lf_out.prn" )
   GO TOP
   KEYBOARD "xzn"
   LABEL FORM lf_l2 SAMPLE TO FILE lf_out NOCONSOLE NEXT 1
   Show( "samples: other keys, then no", "lf_out.prn" )

   // the console, to the alternate file
   SET ALTERNATE TO lf_alt.txt
   SET ALTERNATE ON
   SET CONSOLE OFF
   GO 2
   LABEL FORM lf_l10 NEXT 3
   SET CONSOLE ON
   SET ALTERNATE OFF
   SET ALTERNATE TO
   Show( "alternate", "lf_alt.txt" )

   ErrorBlock( {| e | ErrorShown( e ), Break( e ) } )
   BEGIN SEQUENCE
      LABEL FORM lf_nosuch TO FILE lf_out NOCONSOLE
   END SEQUENCE

   CLOSE ALL
   SET PRINTER TO
   AEval( Directory( "lf_*.*" ), {| a | FErase( a[ 1 ] ) } )
RETURN

STATIC PROCEDURE ErrorShown( e )
   OutStd( "error " + LTrim( Str( e:genCode ) ) + " " + e:subSystem + " " + e:description + " os " + ;
      LTrim( Str( e:osCode ) ) + IIf( e:canRetry, " retry", "" ) + IIf( e:canDefault, " default", "" ) + Chr( 10 ) )
RETURN

// A label form as RL writes it: the remark, the label's numbers, its 16 lines.
STATIC PROCEDURE LblWrite( cFile, nHeight, nWidth, nMargin, nLines, nSpaces, nAcross, aLines )
   LOCAL cOut := Chr( 2 ) + PadR( "remark", 60 ) + I2Bin( nHeight ) + I2Bin( nWidth ) + I2Bin( nMargin ) + ;
                 I2Bin( nLines ) + I2Bin( nSpaces ) + I2Bin( nAcross ), i, h
   FOR i := 1 TO 16
      cOut += PadR( IIf( i <= Len( aLines ), aLines[ i ], "" ), 60 )
   NEXT
   h := FCreate( cFile )
   FWrite( h, cOut + Chr( 2 ) )
   FClose( h )
RETURN

// The file's bytes as lines: a line's end (CR LF or LF) as \n, a lone CR as \r, a form feed as \f; what follows the
// last line's end after a bar.
STATIC PROCEDURE Show( cTitle, cFile )
   LOCAL c := StrTran( MemoRead( cFile ), Chr( 13 ) + Chr( 10 ), Chr( 10 ) ), i, ch, cLine := ""
   OutStd( "== " + cTitle + Chr( 10 ) )
   FOR i := 1 TO Len( c )
      ch := SubStr( c, i, 1 )
      DO CASE
      CASE ch == Chr( 13 )
         cLine += "\r"
      CASE ch == Chr( 12 )
         cLine += "\f"
      CASE ch == Chr( 10 )
         OutStd( cLine + "\n" + Chr( 10 ) )
         cLine := ""
      OTHERWISE
         cLine += ch
      ENDCASE
   NEXT
   IF ! cLine == ""
      OutStd( cLine + "|" + Chr( 10 ) )
   ENDIF
RETURN

STATIC PROCEDURE MakeDbf( cName )
   dbCreate( cName, { { "NAME", "C", 10, 0 }, { "CITY", "C", 8, 0 }, { "AMOUNT", "N", 8, 2 }, ;
                      { "QTY", "N", 4, 0 }, { "DT", "D", 8, 0 }, { "OK", "L", 1, 0 } } )
   USE ( cName ) NEW EXCLUSIVE
   AddRec( "Alice", "Boston", 10.5, 3, CToD( "01/02/95" ), .T. )
   AddRec( "Bob", "Boston", 20.25, 1, CToD( "02/03/95" ), .F. )
   AddRec( "Carol", "Chicago", 5, 7, CToD( "03/04/95" ), .T. )
   AddRec( "Dave", "Chicago", 100, 2, CToD( "04/05/95" ), .F. )
   AddRec( "Eve", "Chicago", 0.75, 9, CToD( "05/06/95" ), .T. )
   AddRec( "Frank", "Denver", 33.33, 4, CToD( "06/07/95" ), .T. )
RETURN

STATIC PROCEDURE AddRec( cName, cCity, nAmount, nQty, dDt, lOk )
   APPEND BLANK
   REPLACE NAME WITH cName, CITY WITH cCity, AMOUNT WITH nAmount, QTY WITH nQty, DT WITH dDt, OK WITH lOk
RETURN

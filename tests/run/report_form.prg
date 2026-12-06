// REPORT FORM (docs/rdd.md#report-form-and-label-form), checked byte for byte against CA-Clipper 5.3: report forms
// written here as dBASE III and RL write them, run TO FILE and TO PRINTER (a file), each output shown with its control
// characters ("\n" a line's end, CR LF or the system's; "\r" a lone CR; "\f" a form feed; today's date as <date>):
// page headings (the page's number, HEADING, the date, the title wrapped and centered), columns' headings, every type
// of column, text wrapped in a column and at ";", numbers past a column's width, groups and subgroups with their
// totals, the totals, SUMMARY, PLAIN, double spacing, a page after each group, the form's options, NOEJECT, scopes,
// pages of every length around the groups' blocks and the totals, SET PRINTER ON, SET MARGIN, the alternate file, the
// open error. The files start with "rf_" and are deleted at the end.
PROCEDURE Main()
   LOCAL n, cFile, aCols
   FIELD QTY
   SET PRINTER TO rf_safe.txt
   MakeDbf( "rf_sales" )

   // a group with totals, a title of two lines, a left margin
   FrmWrite( "rf_r1.frm", "Sales;Report", "CITY", "City", NIL, NIL, ;
      { { "NAME", "Name", 10, 0, .F. }, { "AMOUNT", "Amount;USD", 10, 2, .T. }, { "QTY", "Qty", 5, 0, .T. } }, ;
      80, 58, 8, 0, .F., .F., .F., 0 )
   REPORT FORM rf_r1 TO FILE rf_r1out NOCONSOLE
   Show( "r1 to file", "rf_r1out.prn" )
   SET PRINTER TO rf_r1prn.txt
   REPORT FORM rf_r1 TO PRINTER NOCONSOLE
   SET PRINTER TO rf_safe.txt
   Show( "r1 to printer", "rf_r1prn.txt" )

   // no group, no title, no totals; text, date and logical columns
   FrmWrite( "rf_r2.frm", "", NIL, NIL, NIL, NIL, ;
      { { "NAME", "Name", 10, 0, .F. }, { "CITY", "City", 8, 0, .F. }, { "DT", "Date", 8, 0, .F. }, ;
        { "OK", "Ok", 3, 0, .F. } }, 40, 58, 0, 0, .F., .F., .F., 0 )
   REPORT FORM rf_r2 TO FILE rf_out NOCONSOLE
   Show( "r2", "rf_out.prn" )

   // a group and a subgroup with totals; SUMMARY
   FrmWrite( "rf_r3.frm", "Groups", "CITY", "City", "OK", "Ok", ;
      { { "NAME", "Name", 10, 0, .F. }, { "AMOUNT", "Amount", 9, 2, .T. }, { "QTY", "Qty", 4, 0, .T. } }, ;
      60, 58, 2, 0, .F., .F., .F., 0 )
   REPORT FORM rf_r3 TO FILE rf_out NOCONSOLE
   Show( "r3", "rf_out.prn" )
   REPORT FORM rf_r3 SUMMARY TO FILE rf_out NOCONSOLE
   Show( "r3 summary", "rf_out.prn" )
   FrmWrite( "rf_r6.frm", "Sum", "CITY", "City", NIL, NIL, ;
      { { "NAME", "Name", 10, 0, .F. }, { "AMOUNT", "Amount", 9, 2, .T. } }, 50, 58, 0, 0, .F., .T., .F., 0 )
   REPORT FORM rf_r6 TO FILE rf_out NOCONSOLE
   Show( "the form's summary", "rf_out.prn" )

   // pages of 12 lines with a HEADING, to the printer; PLAIN (with HEADING too)
   FrmWrite( "rf_r4.frm", "Small;Pages", "CITY", "City", NIL, NIL, ;
      { { "NAME", "Name", 10, 0, .F. }, { "AMOUNT", "Amount", 9, 2, .T. } }, 50, 12, 3, 0, .F., .F., .F., 0 )
   SET PRINTER TO rf_r4.txt
   REPORT FORM rf_r4 HEADING "Extra head" TO PRINTER NOCONSOLE
   SET PRINTER TO rf_safe.txt
   Show( "r4", "rf_r4.txt" )
   REPORT FORM rf_r4 PLAIN TO FILE rf_out NOCONSOLE
   Show( "r4 plain", "rf_out.prn" )
   REPORT FORM rf_r4 PLAIN HEADING "Ignored" TO FILE rf_out NOCONSOLE
   Show( "r4 plain heading", "rf_out.prn" )

   // double spacing; a page after each group, to the printer and to a file
   FrmWrite( "rf_r7.frm", "Double", "CITY", "City", NIL, NIL, ;
      { { "NAME", "Name", 10, 0, .F. }, { "QTY", "Qty", 4, 0, .T. } }, 50, 58, 0, 0, .T., .F., .F., 0 )
   REPORT FORM rf_r7 TO FILE rf_out NOCONSOLE
   Show( "double", "rf_out.prn" )
   FrmWrite( "rf_r8.frm", "Eject", "CITY", "City", NIL, NIL, ;
      { { "NAME", "Name", 10, 0, .F. }, { "QTY", "Qty", 4, 0, .T. } }, 50, 58, 0, 0, .F., .F., .T., 0 )
   SET PRINTER TO rf_r8.txt
   REPORT FORM rf_r8 TO PRINTER NOCONSOLE
   SET PRINTER TO rf_safe.txt
   Show( "group eject", "rf_r8.txt" )
   REPORT FORM rf_r8 TO FILE rf_out NOCONSOLE
   Show( "group eject to a file", "rf_out.prn" )

   // the options: no eject before, one after, plain pages (of 8 lines); NOEJECT
   aCols := { { "NAME", "Name", 10, 0, .F. }, { "QTY", "Qty", 4, 0, .T. } }
   FrmWrite( "rf_o1.frm", "Opt1", NIL, NIL, NIL, NIL, aCols, 50, 58, 0, 0, .F., .F., .F., 1 )
   FrmWrite( "rf_o2.frm", "Opt2", NIL, NIL, NIL, NIL, aCols, 50, 58, 0, 0, .F., .F., .F., 2 )
   FrmWrite( "rf_o4.frm", "Opt4", NIL, NIL, NIL, NIL, aCols, 50, 8, 0, 0, .F., .F., .F., 4 )
   SET PRINTER TO rf_r9.txt
   REPORT FORM rf_o1 TO PRINTER NOCONSOLE
   REPORT FORM rf_o2 TO PRINTER NOCONSOLE
   REPORT FORM rf_o4 TO PRINTER NOCONSOLE
   REPORT FORM rf_o2 TO PRINTER NOCONSOLE NOEJECT
   SET PRINTER TO rf_safe.txt
   Show( "options", "rf_r9.txt" )

   // narrow columns: text wrapped, numbers past the width, headings cut; an empty text, headings ending in ";"
   FrmWrite( "rf_r10.frm", "Narrow", NIL, NIL, NIL, NIL, ;
      { { "NAME", "Customer name", 3, 0, .F. }, { "AMOUNT", "Amt", 4, 2, .T. }, ;
        { "QTY", "Quantity;Of;Items", 2, 0, .T. }, { "DT", "D", 4, 0, .F. }, { "OK", "Logical value", 1, 0, .F. } }, ;
      40, 58, 0, 0, .F., .F., .F., 0 )
   REPORT FORM rf_r10 TO FILE rf_out NOCONSOLE
   Show( "narrow", "rf_out.prn" )
   FrmWrite( "rf_r11.frm", "", NIL, NIL, NIL, NIL, ;
      { { "IIf( QTY > 3, '', NAME )", "Name;", 6, 0, .F. }, { "QTY", NIL, 3, 0, .F. }, { "CITY", ";;C", 7, 0, .F. } }, ;
      40, 58, 0, 0, .F., .F., .F., 0 )
   REPORT FORM rf_r11 TO FILE rf_out NOCONSOLE
   Show( "empty texts and headings", "rf_out.prn" )

   // scopes
   REPORT FORM rf_r2 TO FILE rf_out NOCONSOLE FOR QTY > 3
   Show( "for", "rf_out.prn" )
   GO 2
   REPORT FORM rf_r2 TO FILE rf_out NOCONSOLE WHILE QTY < 8
   Show( "while", "rf_out.prn" )
   GO 2
   REPORT FORM rf_r2 TO FILE rf_out NOCONSOLE NEXT 2
   Show( "next", "rf_out.prn" )
   REPORT FORM rf_r2 TO FILE rf_out NOCONSOLE RECORD 5
   Show( "record", "rf_out.prn" )
   GO 4
   REPORT FORM rf_r2 TO FILE rf_out NOCONSOLE REST
   Show( "rest", "rf_out.prn" )
   OutStd( "after: " + LTrim( Str( RecNo() ) ) + IIf( Eof(), " eof", "" ) + Chr( 10 ) )
   REPORT FORM rf_r2 TO FILE rf_out NOCONSOLE FOR .F.
   Show( "none", "rf_out.prn" )
   REPORT FORM rf_r1 TO FILE rf_out NOCONSOLE FOR .F.
   Show( "none with totals", "rf_out.prn" )

   // titles: six parts, wider than the page, empty parts, blanks around, longer than a part, wrapped
   Titled( "One;Two;Three;Four;Five;Six", 30, 1, 2 )
   Titled( "A title that is much wider than the page width is", 20, 0, 0 )
   Titled( "A;;C", 30, 0, 0 )
   Titled( "A;B;;", 30, 0, 0 )
   Titled( "  lead;trail  ", 30, 0, 0 )
   Titled( Replicate( "w", 300 ), 70, 0, 0 )
   Titled( "one two three four five six seven eight nine ten;x", 20, 0, 0 )

   // expressions: ";" in a text, a computed number, a function
   FrmWrite( "rf_r13.frm", "Expr", NIL, NIL, NIL, NIL, ;
      { { "Trim(NAME) + ';' + CITY", "Both", 12, 0, .F. }, { "AMOUNT * 2", "Double", 10, 1, .T. }, ;
        { "RecNo()", "Rec", 3, 0, .F. }, { "'the quick brown fox jumps'", "Text", 8, 0, .F. }, ;
        { "-AMOUNT", "Neg", 7, 2, .T. } }, 70, 58, 0, 0, .F., .F., .F., 0 )
   GO TOP
   REPORT FORM rf_r13 TO FILE rf_out NOCONSOLE NEXT 3
   Show( "expressions", "rf_out.prn" )

   // SET MARGIN on the printer (not in the file), NOEJECT
   SET MARGIN TO 4
   SET PRINTER TO rf_r14.txt
   GO TOP
   REPORT FORM rf_r2 TO PRINTER TO FILE rf_out NOCONSOLE NEXT 2
   SET PRINTER TO rf_safe.txt
   SET MARGIN TO
   Show( "margin: printer", "rf_r14.txt" )
   Show( "margin: file", "rf_out.prn" )

   // groups of other types
   FrmWrite( "rf_r20.frm", "", "QTY > 3", "Big", "DT", "Day", ;
      { { "NAME", "Name", 10, 0, .F. }, { "QTY", "Qty", 4, 0, .T. } }, 50, 58, 0, 0, .F., .F., .F., 0 )
   REPORT FORM rf_r20 TO FILE rf_out NOCONSOLE
   Show( "logical and date groups", "rf_out.prn" )
   FrmWrite( "rf_r21.frm", "", "QTY", "Q", NIL, NIL, { { "NAME", "Name", 10, 0, .F. } }, ;
      50, 58, 0, 0, .F., .F., .F., 0 )
   REPORT FORM rf_r21 TO FILE rf_out NOCONSOLE
   Show( "numeric group, no totals", "rf_out.prn" )

   // pages of 9 to 15 lines: a group's block, a record, the totals at a page's end
   FOR n := 9 TO 15
      cFile := "rf_p" + LTrim( Str( n ) )
      FrmWrite( cFile + ".frm", "T", "CITY", "C", NIL, NIL, ;
         { { "NAME", "N", 6, 0, .F. }, { "QTY", "Q", 3, 0, .T. } }, 20, n, 0, 0, .F., .F., .F., 0 )
      REPORT FORM ( cFile ) TO FILE rf_out NOCONSOLE
      Show( "lines " + LTrim( Str( n ) ), "rf_out.prn" )
      FErase( cFile + ".frm" )
   NEXT
   FOR n := 9 TO 12
      cFile := "rf_d" + LTrim( Str( n ) )
      FrmWrite( cFile + ".frm", "", NIL, NIL, NIL, NIL, ;
         { { "NAME", "N", 6, 0, .F. }, { "QTY", "Q", 3, 0, .T. } }, 20, n, 0, 0, .T., .F., .F., 0 )
      REPORT FORM ( cFile ) TO FILE rf_out NOCONSOLE
      Show( "double, lines " + LTrim( Str( n ) ), "rf_out.prn" )
      FErase( cFile + ".frm" )
   NEXT
   FrmWrite( "rf_e9.frm", "", NIL, NIL, NIL, NIL, { { "NAME", "N", 6, 0, .F. } }, 20, 9, 0, 0, .F., .F., .F., 0 )
   REPORT FORM rf_e9 TO FILE rf_out NOCONSOLE
   Show( "the last record fills the page", "rf_out.prn" )
   FrmWrite( "rf_e9.frm", "", NIL, NIL, NIL, NIL, { { "NAME", "N", 6, 0, .F. }, { "QTY", "Q", 3, 0, .T. } }, ;
      20, 9, 0, 0, .F., .F., .F., 0 )
   REPORT FORM rf_e9 TO FILE rf_out NOCONSOLE
   Show( "the last record fills the page, totals", "rf_out.prn" )
   GO TOP
   REPORT FORM rf_e9 TO FILE rf_out NOCONSOLE NEXT 3
   Show( "one line left for the totals", "rf_out.prn" )
   FrmWrite( "rf_e9.frm", "", "CITY", "C", NIL, NIL, { { "NAME", "N", 6, 0, .F. } }, 20, 9, 0, 0, .F., .F., .F., 0 )
   REPORT FORM rf_e9 TO FILE rf_out NOCONSOLE
   Show( "groups without totals", "rf_out.prn" )
   FrmWrite( "rf_e9.frm", "", "CITY", "C", NIL, NIL, { { "NAME", "N", 6, 0, .F. }, { "QTY", "Q", 3, 0, .T. } }, ;
      20, 58, 0, 0, .T., .F., .F., 0 )
   REPORT FORM rf_e9 TO FILE rf_out NOCONSOLE
   Show( "double spacing and groups", "rf_out.prn" )
   FrmWrite( "rf_e9.frm", "", "CITY", "C", NIL, NIL, { { "NAME", "N", 6, 0, .F. }, { "QTY", "Q", 3, 0, .T. } }, ;
      20, 9, 0, 0, .F., .T., .F., 0 )
   REPORT FORM rf_e9 TO FILE rf_out NOCONSOLE
   Show( "summary, pages", "rf_out.prn" )
   FOR n := 13 TO 16
      FrmWrite( "rf_e9.frm", "", "CITY", "C", "OK", "K", { { "NAME", "N", 6, 0, .F. }, { "QTY", "Q", 3, 0, .T. } }, ;
         20, n, 0, 0, .F., .F., .F., 0 )
      GO 4
      REPORT FORM rf_e9 TO FILE rf_out NOCONSOLE REST
      Show( "two groups ending, lines " + LTrim( Str( n ) ), "rf_out.prn" )
   NEXT

   // HEADING: short, wrapped, cut, empty, blanks around and inside, too wide for the room, on every page
   FrmWrite( "rf_h.frm", "Title", NIL, NIL, NIL, NIL, { { "NAME", "Name", 10, 0, .F. } }, 50, 58, 3, 2, .F., .F., ;
      .F., 0 )
   Headed( "rf_h", "X" )
   Headed( "rf_h", "A heading of thirty characters" )
   Headed( "rf_h", Replicate( "abcdefghij", 6 ) )
   Headed( "rf_h", "two words " + Replicate( "x", 40 ) + " more words here" )
   Headed( "rf_h", "" )
   FrmWrite( "rf_h.frm", "", NIL, NIL, NIL, NIL, { { "NAME", "Name", 10, 0, .F. } }, 60, 58, 0, 5, .F., .F., .F., 0 )
   Headed( "rf_h", Replicate( "z", 40 ) )
   Headed( "rf_h", "   x" )
   Headed( "rf_h", "ab  cd" + Space( 30 ) + "ef" )
   FrmWrite( "rf_h.frm", "", NIL, NIL, NIL, NIL, { { "NAME", "Name", 10, 0, .F. } }, 33, 58, 4, 0, .F., .F., .F., 0 )
   Headed( "rf_h", "a b c d e f g h" )
   FrmWrite( "rf_h.frm", "", NIL, NIL, NIL, NIL, { { "NAME", "Name", 10, 0, .F. } }, 80, 58, 0, 0, .F., .F., .F., 0 )
   Headed( "rf_h", "  padded  " )
   FrmWrite( "rf_h.frm", "", NIL, NIL, NIL, NIL, { { "NAME", "Name", 10, 0, .F. } }, 40, 10, 0, 0, .F., .F., .F., 0 )
   REPORT FORM rf_h HEADING "first second third" TO FILE rf_out NOCONSOLE
   Show( "heading on every page", "rf_out.prn" )

   // SET PRINTER ON beside TO FILE: no form feed; TO PRINTER and TO FILE at once
   FrmWrite( "rf_r8.frm", "Eject", "CITY", "City", NIL, NIL, ;
      { { "NAME", "Name", 10, 0, .F. }, { "QTY", "Qty", 4, 0, .T. } }, 50, 58, 0, 0, .F., .F., .T., 2 )
   SET PRINTER TO rf_on.txt
   SET PRINTER ON
   REPORT FORM rf_r8 TO FILE rf_out NOCONSOLE
   SET PRINTER OFF
   SET PRINTER TO rf_safe.txt
   Show( "printer on: file", "rf_out.prn" )
   Show( "printer on: printer", "rf_on.txt" )
   SET PRINTER TO rf_both.txt
   REPORT FORM rf_r8 TO PRINTER TO FILE rf_out NOCONSOLE
   SET PRINTER TO rf_safe.txt
   Show( "both: file", "rf_out.prn" )
   Show( "both: printer", "rf_both.txt" )

   // the console, to the alternate file; a TO FILE name with its extension
   SET ALTERNATE TO rf_alt.txt
   SET ALTERNATE ON
   SET CONSOLE OFF
   GO TOP
   REPORT FORM rf_r8 NEXT 2
   SET CONSOLE ON
   SET ALTERNATE OFF
   SET ALTERNATE TO
   Show( "alternate", "rf_alt.txt" )
   GO TOP
   REPORT FORM rf_r8 TO FILE rf_out.dat NOCONSOLE NEXT 1
   Show( "an extension given", "rf_out.dat" )

   // HEADING in parts at ";"; titles wrapped at the width less the right margin, centered between the margins
   FrmWrite( "rf_h.frm", "Title", NIL, NIL, NIL, NIL, { { "NAME", "Name", 10, 0, .F. } }, 50, 58, 3, 2, .F., .F., ;
      .F., 0 )
   Headed( "rf_h", "Line1;Line2" )
   Headed( "rf_h", "  first part;  the second part, long enough to wrap;;last" )
   Titled( "aaaa bbbb cccc dddd eeee", 20, 5, 0 )
   Titled( "aaaa bbbb cccc dddd eeee ffff gggg", 30, 3, 6 )

   // PLAIN to the printer: no form feed, not before, between groups or after, whatever the form says
   SET PRINTER TO rf_pl.txt
   GO TOP
   REPORT FORM rf_r8 PLAIN TO PRINTER NOCONSOLE
   SET PRINTER TO rf_safe.txt
   Show( "plain to the printer", "rf_pl.txt" )

   // a summary without totals whose last group heading fills the page
   FrmWrite( "rf_e9.frm", "T", "CITY", "C", NIL, NIL, { { "NAME", "N", 6, 0, .F. } }, 20, 13, 0, 0, .F., .F., .F., 0 )
   SET PRINTER TO rf_su.txt
   REPORT FORM rf_e9 SUMMARY TO PRINTER NOCONSOLE
   SET PRINTER TO rf_safe.txt
   Show( "summary filling the last page", "rf_su.txt" )

   // keys compared as Clipper's does: a key that starts with the one before is no new group with SET EXACT off (!=),
   // but its heading shows (==)
   FrmWrite( "rf_e9.frm", "", "IIf( RecNo() == 1, 'Bo', Trim( CITY ) )", "C", NIL, NIL, ;
      { { "NAME", "N", 6, 0, .F. }, { "QTY", "Q", 3, 0, .T. } }, 20, 58, 0, 0, .F., .F., .F., 0 )
   GO TOP
   REPORT FORM rf_e9 TO FILE rf_out NOCONSOLE NEXT 3
   Show( "keys, exact off", "rf_out.prn" )
   SET EXACT ON
   GO TOP
   REPORT FORM rf_e9 TO FILE rf_out NOCONSOLE NEXT 3
   SET EXACT OFF
   Show( "keys, exact on", "rf_out.prn" )
   FrmWrite( "rf_e9.frm", "", "IIf( RecNo() == 2, 'Bo', Trim( CITY ) )", "C", NIL, NIL, ;
      { { "NAME", "N", 6, 0, .F. }, { "QTY", "Q", 3, 0, .T. } }, 20, 58, 0, 0, .F., .F., .F., 0 )
   GO TOP
   REPORT FORM rf_e9 TO FILE rf_out NOCONSOLE NEXT 3
   Show( "keys, the start of the one before, exact off", "rf_out.prn" )

   // a plain form (its option) of 8 lines: its pages after the first have 1000 lines
   SELECT 0
   dbCreate( "rf_many", { { "NAME", "C", 4, 0 } } )
   USE rf_many EXCLUSIVE
   FOR n := 1 TO 15
      APPEND BLANK
      REPLACE NAME WITH "N" + LTrim( Str( n ) )
   NEXT
   FrmWrite( "rf_o4.frm", "Opt4", NIL, NIL, NIL, NIL, { { "NAME", "Name", 4, 0, .F. } }, 50, 8, 0, 0, .F., .F., .F., 4 )
   SET PRINTER TO rf_o4.txt
   REPORT FORM rf_o4 TO PRINTER NOCONSOLE
   SET PRINTER TO rf_safe.txt
   Show( "plain form, 15 records on pages of 8", "rf_o4.txt" )
   USE
   SELECT 1

   // errors: a form that is not there, an expression that is not valid
   ErrorBlock( {| e | ErrorShown( e ), Break( e ) } )
   BEGIN SEQUENCE
      REPORT FORM rf_nosuch TO FILE rf_out NOCONSOLE
   END SEQUENCE
   FrmWrite( "rf_bad.frm", "", NIL, NIL, NIL, NIL, { { "NAME +", "Name", 10, 0, .F. } }, 50, 58, 0, 0, .F., .F., ;
      .F., 0 )
   BEGIN SEQUENCE
      REPORT FORM rf_bad TO FILE rf_out NOCONSOLE
   END SEQUENCE

   CLOSE ALL
   SET PRINTER TO
   AEval( Directory( "rf_*.*" ), {| a | FErase( a[ 1 ] ) } )
RETURN

STATIC PROCEDURE Titled( cTitle, nWidth, nLeft, nRight )
   FrmWrite( "rf_t.frm", cTitle, NIL, NIL, NIL, NIL, { { "NAME", "Name", 10, 0, .F. } }, nWidth, 58, nLeft, nRight, ;
      .F., .F., .F., 0 )
   REPORT FORM rf_t TO FILE rf_out NOCONSOLE FOR .F.
   Show( "title " + Left( cTitle, 20 ), "rf_out.prn" )
RETURN

STATIC PROCEDURE Headed( cForm, cHeading )
   REPORT FORM ( cForm ) HEADING cHeading TO FILE rf_out NOCONSOLE FOR .F.
   Show( "heading " + Left( cHeading, 20 ), "rf_out.prn" )
RETURN

STATIC PROCEDURE ErrorShown( e )
   OutStd( "error " + LTrim( Str( e:genCode ) ) + " " + e:subSystem + " " + e:description + " os " + ;
      LTrim( Str( e:osCode ) ) + IIf( e:canRetry, " retry", "" ) + IIf( e:canDefault, " default", "" ) + Chr( 10 ) )
RETURN

// A report form as RL writes it: the texts' tables and area, the columns' blocks, the report's numbers.
STATIC FUNCTION FrmWrite( cFile, cTitle, cGroup, cGroupHead, cSub, cSubHead, aCols, nWidth, nLines, nLeft, nRight, ;
                          lDouble, lSummary, lGroupEject, nOptions )
   LOCAL aTexts := {}, cCols, cReport, cLengths := "", cOffsets := "", cArea := "", i, h
   cCols := Replicate( Chr( 0 ), 12 )
   FOR i := 1 TO Len( aCols )
      cCols += I2Bin( aCols[ i ][ 3 ] ) + Replicate( Chr( 0 ), 3 ) + IIf( aCols[ i ][ 5 ], "Y", "N" ) + ;
               I2Bin( aCols[ i ][ 4 ] ) + I2Bin( TextNumber( aTexts, aCols[ i ][ 1 ] ) ) + ;
               I2Bin( TextNumber( aTexts, aCols[ i ][ 2 ] ) )
   NEXT
   cReport := I2Bin( TextNumber( aTexts, cTitle ) ) + I2Bin( TextNumber( aTexts, cGroup ) ) + ;
              I2Bin( TextNumber( aTexts, cSub ) ) + I2Bin( TextNumber( aTexts, cGroupHead ) ) + ;
              I2Bin( TextNumber( aTexts, cSubHead ) ) + I2Bin( nWidth ) + I2Bin( nLines ) + I2Bin( nLeft ) + ;
              I2Bin( nRight ) + I2Bin( Len( aCols ) ) + IIf( lDouble, "Y", "N" ) + IIf( lSummary, "Y", "N" ) + ;
              IIf( lGroupEject, "Y", "N" ) + Chr( nOptions )
   FOR i := 1 TO Len( aTexts )
      cLengths += I2Bin( Len( aTexts[ i ] ) + 1 )
      cOffsets += I2Bin( Len( cArea ) )
      cArea += aTexts[ i ] + Chr( 0 )
   NEXT
   h := FCreate( cFile )
   FWrite( h, I2Bin( 2 ) + I2Bin( Len( cArea ) ) + PadR( cLengths, 110, Chr( 0 ) ) + PadR( cOffsets, 110, Chr( 0 ) ) + ;
              PadR( cArea, 1440, Chr( 0 ) ) + PadR( cCols, 300, Chr( 0 ) ) + cReport + I2Bin( 2 ) )
   FClose( h )
RETURN NIL

STATIC FUNCTION TextNumber( aTexts, cText )
   IF cText == NIL
      RETURN 65535
   ENDIF
   AAdd( aTexts, cText )
RETURN Len( aTexts ) - 1

// The file's bytes as lines: a line's end (CR LF or LF) as \n, a lone CR as \r, a form feed as \f; today's date as
// <date>; what follows the last line's end after a bar.
STATIC PROCEDURE Show( cTitle, cFile )
   LOCAL c := StrTran( MemoRead( cFile ), DToC( Date() ), "<date>" ), i, ch, cLine := ""
   OutStd( "== " + cTitle + Chr( 10 ) )
   c := StrTran( c, Chr( 13 ) + Chr( 10 ), Chr( 10 ) )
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

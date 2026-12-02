// The printer (docs/terminal.md#the-printer) printing to files, checked byte for byte against CA-Clipper 5.3: SET
// PRINTER TO (.prn added; ADDITIVE), ? and ?? with SET PRINTER ON (CR LF, SET MARGIN), @ SAY with SET DEVICE TO
// PRINTER (new lines, blanks, a carriage return back, a page ejected for a row above), EJECT, PRow(), PCol(), SetPRC(),
// DevPos(), DevOut(), and the TO PRINTER clauses. The files start with "printer_" and are deleted at the end.
PROCEDURE Main()
   Say( { "start", PRow(), PCol(), Set( 24 ), Set( 23 ), Set( 20 ), Set( 25 ) } )
   SET PRINTER TO printer_1
   SET DEVICE TO PRINTER
   @ 2, 5 SAY "abc"
   Say( { "after say", PRow(), PCol(), Set( 20 ) } )
   @ 2, 10 SAY "def"
   @ 4, 0 SAY 12.5 PICTURE "999.99"
   @ 4, 3 SAY "x"
   Say( { "back col", PRow(), PCol() } )
   @ 1, 0 SAY "up"
   Say( { "up", PRow(), PCol() } )
   EJECT
   Say( { "eject", PRow(), PCol() } )
   SetPRC( 5, 7 )
   Say( { "setprc", PRow(), PCol() } )
   @ 6, 0 SAY "after setprc"
   @ 6, 14 SAY .T.
   SET DEVICE TO SCREEN
   SET PRINTER ON
   SET CONSOLE OFF
   ? "qout line"
   ?? "qqout"
   Say( { "qout", PRow(), PCol() } )
   SET MARGIN TO 3
   ? "with margin"
   SET MARGIN TO
   SET PRINTER OFF
   SET CONSOLE ON
   SET PRINTER TO
   Say( { "closed", PRow(), PCol(), Set( 24 ) } )
   Bytes( "printer_1.prn" )

   SET PRINTER TO printer_2.lst
   SET PRINTER ON
   SET CONSOLE OFF
   ? "first"
   SET PRINTER OFF
   SET MARGIN TO 4
   SET DEVICE TO PRINTER
   @ PRow() + 1, 0 SAY "m0"
   @ PRow(), 6 SAY "m6"
   DevPos( PRow() + 2, 1 )
   DevOut( "dv" )
   SET MARGIN TO
   SET DEVICE TO SCREEN
   SET CONSOLE ON
   Say( { "pos", PRow(), PCol() } )
   SET PRINTER TO
   SET PRINTER TO printer_2.lst ADDITIVE
   SET PRINTER ON
   SET CONSOLE OFF
   ?? "add"
   SET CONSOLE ON
   SET PRINTER OFF
   SET PRINTER TO
   Bytes( "printer_2.lst" )

   SET PRINTER TO printer_3
   SET DEVICE TO PRINTER
   @ 0, 0 SAY "zero"
   @ 0, 2 SAY "Z"
   SET DEVICE TO SCREEN
   SetPRC( 0, 0 )
   SET CONSOLE OFF
   TEXT TO PRINTER
line of text
   ENDTEXT
   SET CONSOLE ON
   SET PRINTER TO
   Bytes( "printer_3.prn" )
   FErase( "printer_1.prn" )
   FErase( "printer_2.lst" )
   FErase( "printer_3.prn" )
RETURN

// A line of values, on the standard output (not the console, which the printer may share).
STATIC PROCEDURE Say( aValues )
   LOCAL k, cLine := ""
   FOR k := 1 TO Len( aValues )
      cLine += " " + Shown( aValues[ k ] )
   NEXT
   OutStd( SubStr( cLine, 2 ) + Chr( 10 ) )
RETURN

STATIC FUNCTION Shown( x )
   DO CASE
   CASE ValType( x ) == "N"
      RETURN LTrim( Str( x ) )
   CASE ValType( x ) == "L"
      RETURN IIF( x, ".T.", ".F." )
   ENDCASE
RETURN "[" + x + "]"

// A file's bytes with the control characters shown (<CR> <LF> <FF>).
STATIC PROCEDURE Bytes( cFile )
   LOCAL cText := MemoRead( cFile ), k, c, cShown := ""
   FOR k := 1 TO Len( cText )
      c := SubStr( cText, k, 1 )
      DO CASE
      CASE c == Chr( 13 )
         cShown += "<CR>"
      CASE c == Chr( 10 )
         cShown += "<LF>"
      CASE c == Chr( 12 )
         cShown += "<FF>"
      OTHERWISE
         cShown += c
      ENDCASE
   NEXT
   OutStd( cFile + ": " + cShown + Chr( 10 ) )
RETURN

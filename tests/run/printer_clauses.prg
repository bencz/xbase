// The TO PRINTER clauses (docs/terminal.md#the-printer): LIST and TYPE print what they show, beside a TO FILE file
// when the command has both, once when SET PRINTER is on too; the printer here is a file. The files start with
// "printer_clauses" and are deleted at the end.
PROCEDURE Main()
   LOCAL n
   dbCreate( "printer_clauses", { { "NAME", "C", 4, 0 } } )
   USE printer_clauses NEW
   FOR n := 1 TO 2
      APPEND BLANK
      FIELD->NAME := "r" + Str( n, 1 )
   NEXT
   SET PRINTER TO printer_clauses
   SET CONSOLE OFF
   LIST FIELD->NAME TO PRINTER
   SET PRINTER ON
   LIST FIELD->NAME OFF TO PRINTER // once on the printer
   SET PRINTER OFF
   MemoWrit( "printer_clauses_typed.txt", "typed" )
   TYPE printer_clauses_typed.txt TO PRINTER TO FILE printer_clauses_copy
   SET CONSOLE ON
   SET PRINTER TO
   CLOSE
   ? Shown( MemoRead( "printer_clauses.prn" ) )
   ? Shown( MemoRead( "printer_clauses_copy.txt" ) )
   AEval( Directory( "printer_clauses*" ), {| a | FErase( a[ 1 ] ) } )
RETURN

STATIC FUNCTION Shown( c )
RETURN StrTran( StrTran( StrTran( c, Chr( 13 ), "<CR>" ), Chr( 10 ), "<LF>" ), Chr( 26 ), "<EOF>" )

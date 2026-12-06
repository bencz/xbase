// Clipper 5.3's commands of reports, labels, procedure files and dropped settings (std.ch): REPORT FORM and LABEL
// FORM with their clauses, CALL (a name, with and without parentheses and WITH; a variable named call left alone),
// DO <proc>.PRG, SET PROCEDURE, CLOSE PROCEDURE, TEXTBLOCK, SET VIDEOMODE, the dBASE settings that do nothing.
PROCEDURE Main()
   LOCAL call := 1
   call++
   call := call + 1
   REPORT FORM sales HEADING "Head" PLAIN NOEJECT SUMMARY NOCONSOLE TO PRINTER TO FILE out FOR qty > 3 WHILE .T. ;
      NEXT 10 RECORD 4 REST ALL
   REPORT FORM ( cForm )
   LABEL FORM sales SAMPLE NOCONSOLE TO PRINTER TO FILE ( cOut ) FOR qty > 3 WHILE .T. NEXT 10 RECORD 4 REST ALL
   LABEL FORM labels
   CALL Proc
   CALL Proc WITH Word( 30000 ), "Some text"
   CALL Proc() WITH a, b
   DO Proc.PRG
   DO Proc.prg WITH a, 2
   SET PROCEDURE TO procs
   SET PROCEDURE TO
   CLOSE PROCEDURE
   TEXTBLOCK any text ( "quoted" and more
   SET VIDEOMODE TO 18
   SET ECHO ON
   SET HEADING OFF
   SET MENU ON
   SET SAFETY OFF
   SET STATUS ON
   SET STEP ON
RETURN

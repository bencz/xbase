// RUN in a pseudo-terminal (vt_run.script): the terminal is given back to the system while the command runs (its
// output shows at the cursor, its input as a shell has it) and taken again after it, the program's screen kept; the
// rows the program writes after it are drawn whole, so the terminal shows them as the model has them even where the
// command's output scrolled the terminal.
PROCEDURE Main()
   LOCAL n

   CLS
   @ 0, 0 SAY "before" COLOR "W+/B"
   SetPos( 2, 0 )
   RUN echo from the command
   @ 4, 0 SAY "after"
   Inkey( 0 )
   CLS
   FOR n := 0 TO MaxRow()
      @ n, 0 SAY "row " + LTrim( Str( n ) )
   NEXT
   SetPos( MaxRow(), 0 )
   RUN printf 'a\nb\nc\n'
   FOR n := 0 TO MaxRow()
      @ n, 0 SAY "row " + LTrim( Str( n ) )
   NEXT
   @ 0, 10 SAY "done"
   Inkey( 0 )
RETURN

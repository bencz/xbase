// A driver written in xBase that starts with the line output (term_lines.rt): the console's text goes to the standard
// output as written (its Show() sees nothing written otherwise yet), the standard output's in order with it; the
// first @ SAY has it take the whole screen, after which the console's text goes on the screen alone and the standard
// output's on the screen at the cursor, shown at once (forced) even while DispBegin() holds the updates.
// WindowResizable() reaches it, set before the terminal opened (.T., by the library's INIT procedure) and then (.F.),
// and its input's form feed is a snapshot between the keys "a" and "b".
#define NL Chr( 10 )

PROCEDURE Main()
   ? "one"
   ?? "two"
   OutStd( "|out|" )
   @ 2, 0 SAY "full"
   ? "three"
   DispBegin()
   OutStd( "held" )
   DispEnd()
   WindowResizable( .F. )
   OutStd( NL + "keys", Inkey( 0 ), Inkey( 0 ), Inkey( 0.05 ), NL )
RETURN

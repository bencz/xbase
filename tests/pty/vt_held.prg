// The standard error's text while DispBegin() holds the updates (vt_held.script): OutErr() shows on the screen at
// once, with what was held (Clipper's goes straight to the screen); so does an error's report, and the terminal keeps
// it when the program ends.
PROCEDURE Main()
   LOCAL x := "a"

   CLS
   @ 0, 0 SAY "start"
   DispBegin()
   @ 1, 0 SAY "held"
   SetPos( 2, 0 )
   OutErr( "message" )
   Inkey( 0 )
   x := x + 1
RETURN

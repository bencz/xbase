// The standard output's and error's text while the VT driver has the whole terminal (vt_streams.script): OutStd() and
// OutErr() write on the screen at the cursor, as the console does (the screen scrolls at the bottom), so the terminal
// and the model stay one and an @ SAY after them lands where it should; an error the default handler asks about
// (Alert(): Quit) and that ends the program shows its report on the screen, which the terminal keeps, the shell's
// prompt after it.
PROCEDURE Main()
   LOCAL n, x := "a"

   CLS
   FOR n := 0 TO MaxRow()
      @ n, 0 SAY "row " + LTrim( Str( n ) )
   NEXT
   SetPos( MaxRow(), 0 )
   OutStd( "std" + Chr( 10 ) )
   OutErr( "err" + Chr( 10 ) )
   @ 3, 10 SAY "x"
   Inkey( 0 )
   x := x + 1
RETURN

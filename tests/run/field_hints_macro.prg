// A module that sends a message which is a macro (here an assignment) has no instance variable hints (infer-hints):
// the variable read as a number in the loop, an integer everywhere else in the module, holds the double the macro
// assignment stores. -O2 prints as -O0.
#define NL Chr( 10 )

PROCEDURE Main()
   LOCAL o := TAcc():New(), aKept := {}, i, n := 0, cMsg := "nBal"
   AAdd( aKept, o )
   o:nBal := 1
   o:&cMsg := 2.5
   FOR i := 1 TO 3
      n += o:nBal * i
      o:nBal += 1
   NEXT
   OutStd( "macro", n, o:nBal, NL )
   RETURN

CLASS TAcc
   VAR nBal INIT 0
ENDCLASS

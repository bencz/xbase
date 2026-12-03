// The default error handler in a terminal (vt_error.script), as Clipper's: Alert() asks Quit, Retry and Default for an
// open error (Default goes on), Quit and Retry for a variable that does not exist (Quit reports it and ends the program
// with exit code 1).
MEMVAR nope
PROCEDURE Main()
   LOCAL x
   SetColor( "W/N" )
   CLS
   @ 2, 2 SAY "before"
   USE NOFILE
   @ 3, 2 SAY "after use " + Alias() + IIf( NetErr(), "T", "F" )
   x := nope
   @ 4, 2 SAY "after var"
RETURN

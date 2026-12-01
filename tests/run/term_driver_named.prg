// A driver written in C (term_driver_named.c) registered under the name "dump", replacing the runtime's Dump driver
// (letter case aside), which //TERM:DUMP (term_driver_named.args) then chooses; none registered as the default. The
// screen takes the size it tells.
INIT PROCEDURE Early()
   OutStd( "program INIT", MaxRow() + 1, MaxCol() + 1, Chr( 10 ) )
RETURN

PROCEDURE Main()
   CLS
   @ 1, 2 SAY "hello"
   ? "line"
   SET WINDOW TITLE TO "title"
RETURN

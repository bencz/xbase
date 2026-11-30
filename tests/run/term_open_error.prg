// A driver whose Open() raises an error (term_open_error.rt): the error is reported and the program ends (exit code 1)
// before its own INIT procedures and its start function run.
INIT PROCEDURE ProgramInit()
   OutStd( "program INIT ran", Chr( 10 ) )
RETURN

PROCEDURE Main()
   OutStd( "Main ran", Chr( 10 ) )
RETURN

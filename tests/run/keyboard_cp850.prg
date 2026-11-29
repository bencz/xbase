// The keys of the standard input (keyboard_cp850.in) read in CP850: a UTF-8 character as its byte there, and the start
// of one the input ends inside of as the byte itself, once the input has ended.
PROCEDURE Main()
   SET CODEPAGE TO CP850
   OutStd( Inkey(), Inkey(), Inkey(), Inkey(), Chr( 10 ) )
RETURN

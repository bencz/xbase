// A program whose library (myvt) registered a driver as VT after gt registered its own: the runtime opens that one.
PROCEDURE Main()
   OutStd( "in use", TerminalInUse():Name(), TerminalInUse():lMine, Chr( 10 ) )
RETURN

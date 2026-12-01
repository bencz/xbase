// The test library MYVT: a terminal driver registered under gt's VT name after gt registered its own, which it
// replaces; it opens without a terminal.
INIT PROCEDURE MyVtRegistration()
   OutStd( "registered", MyVt():New( "VT" ):Register(), Chr( 10 ) )
RETURN

CLASS MyVt INHERIT TerminalDriver
   EXPORTED:
   VAR lMine INIT .T.
ENDCLASS

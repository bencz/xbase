// The //EOL: runtime option: the line end SET EOL starts with (CRLF, LF or CR; another value leaves the system's).
#include "set.ch"
PROCEDURE Main()
   OutStd( StrTran( StrTran( Set( _SET_EOL ), Chr( 13 ), "<CR>" ), Chr( 10 ), "<LF>" ), Chr( 10 ) )
RETURN

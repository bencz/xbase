// The console's destinations (run with the Dump driver): SET ALTERNATE TO a file (.txt added to a name without an
// extension, made anew; ADDITIVE appends, over the Ctrl-Z that ends it, and makes one that is not there), ON and OFF,
// what goes there (? and ??, the echo of ACCEPT and WAIT, also with SET CONSOLE OFF; not @ SAY, DevOut() or OutStd()),
// a new line as the system's, a Ctrl-Z at its end when it closes (SET ALTERNATE TO, CLOSE ALTERNATE, another file);
// Set() of _SET_CONSOLE, _SET_ALTERNATE and _SET_ALTFILE (with ADDITIVE as its third argument); SET CONSOLE OFF keeping
// the output and the wait states' prompts and echo off the screen; a file that cannot be made (Create error 2013, which
// may be retried or left). The files shown with each new line as <eol>.
#include "error.ch"

#define NL Chr( 10 )

PROCEDURE Main()
   LOCAL x, b, nTries := 0
   AEval( { "alt4.txt", "new1.txt" }, {| c | FErase( c ) } ) // made by ADDITIVE: none from an earlier run
   CLS
   OutStd( "sets", Set( _SET_CONSOLE ), Set( _SET_ALTERNATE ), "[" + Set( _SET_ALTFILE ) + "]", NL )
   SET ALTERNATE TO alt1
   OutStd( "after to", Set( _SET_ALTERNATE ), "[" + Set( _SET_ALTFILE ) + "]", File( "alt1.txt" ), NL )
   ? "not in file"
   SET ALTERNATE ON
   ? "a", 1
   ?? "b"
   QQOut( "c", .T. )
   SET CONSOLE OFF
   ? "hidden"
   SET CONSOLE ON
   @ 10, 10 SAY "say"
   DevOut( "dev" )
   OutStd( "" )
   SET ALTERNATE OFF
   ? "off"
   SET ALTERNATE ON
   ? "on again"
   KEYBOARD "xy" + Chr( 8 ) + "z" + Chr( 13 )
   ACCEPT "acc:" TO x
   ?? "|" // the carriage return of Enter's echo apart from the new line that follows
   KEYBOARD "q"
   WAIT "w:"
   CLOSE ALTERNATE
   OutStd( "closed", Set( _SET_ALTERNATE ), "[" + Set( _SET_ALTFILE ) + "]", NL )
   Show( "alt1.txt" )
   SET ALTERNATE TO alt1 ADDITIVE
   SET ALTERNATE ON
   ? "more"
   SET ALTERNATE TO
   Show( "alt1.txt" )
   SET ALTERNATE TO alt2.dat
   ?? "x"
   SET ALTERNATE TO alt3
   ?? "y"
   SET ALTERNATE TO
   OutStd( "files", File( "alt2.dat" ), File( "alt2.dat.txt" ), File( "alt3.txt" ), NL )
   Show( "alt2.dat" )
   Show( "alt3.txt" )
   OutStd( "set fn", "[" + Set( _SET_ALTFILE, "alt4", .T. ) + "]", Set( _SET_ALTFILE ), Set( _SET_ALTERNATE ), NL )
   ?? "z"
   Set( _SET_ALTFILE, "" )
   Show( "alt4.txt" )
   SET ALTERNATE TO new1 ADDITIVE
   ?? "n"
   SET ALTERNATE TO
   Show( "new1.txt" )
   SET CONSOLE OFF
   KEYBOARD "k"
   WAIT "hiddenwait"
   SET CONSOLE ON
   OutStd( "con", Set( _SET_CONSOLE, "OFF" ), Set( _SET_CONSOLE ), Set( _SET_CONSOLE, .T. ), Set( _SET_CONSOLE ), NL )
   b := ErrorBlock( {| e | OutStd( "error", e:genCode, e:subCode, e:description, e:filename, e:canRetry, ;
      e:canDefault, NL ), ++nTries < 2 } )
   SET ALTERNATE TO nodir/x/y
   OutStd( "tries", nTries, "[" + Set( _SET_ALTFILE ) + "]", NL )
   ErrorBlock( b )
   Set( _SET_ALTFILE, "pa" + Chr( 0 ) + "x" )
   OutStd( "name to a NUL", Set( _SET_ALTFILE, "" ), File( "pa.txt" ), NL )
   SET ALTERNATE TO alt5
   ?? "left open"
RETURN

EXIT PROCEDURE ShowLast()
   SET ALTERNATE TO
   Show( "alt5.txt" )
RETURN

PROCEDURE Show( cFile )
   LOCAL h := FOpen( cFile ), c := Space( 1000 ), n, i, cShown := ""
   n := FRead( h, @c, Len( c ) )
   FClose( h )
   c := StrTran( StrTran( Left( c, n ), Chr( 13 ) + Chr( 10 ), Chr( 1 ) ), Chr( 10 ), Chr( 1 ) )
   FOR i := 1 TO Len( c )
      cShown += IIf( Asc( SubStr( c, i, 1 ) ) == 1, "<eol>", ;
         IIf( Asc( SubStr( c, i, 1 ) ) < 32, "<" + LTrim( Str( Asc( SubStr( c, i, 1 ) ) ) ) + ">", SubStr( c, i, 1 ) ) )
   NEXT
   OutStd( cFile, cShown, NL )
RETURN

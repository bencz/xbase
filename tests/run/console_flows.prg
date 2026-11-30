// The TO FILE files are each flow's own: a TYPE ... TO FILE inside a LIST ... TO FILE (in a function the list calls)
// takes the output until it ends, then the list's file takes it again; another thread's TO FILE file, opened while the
// main flow's is, gets that thread's output only, the main flow's its own; one a thread leaves open is closed (its
// Ctrl-Z written) when the thread ends. A TO FILE file that is the alternate file, or the file TYPE types, is the
// Create error (sharing violation 32) and is left as it was; TYPE of the alternate file ends at the end it had. The
// files shown with each new line as <eol>.
#define NL Chr( 10 )

FIELD name

PROCEDURE Main()
   LOCAL t, b, chOpened := Channel( 1 ), chWritten := Channel( 1 )
   SET CONSOLE OFF
   MemoWrit( "inner.src", "IN" )
   dbCreate( "names", { { "NAME", "C", 4, 0 } } )
   USE names
   APPEND BLANK
   REPLACE name WITH "one"
   APPEND BLANK
   REPLACE name WITH "two"
   LIST name, Inner() OFF TO FILE outer
   Show( "outer.txt" )
   Show( "inner.txt" )

   __TextSave( "main" )
   t := ThreadStart( {|| __TextSave( "thread" ), chOpened:SendAsync( .T. ):Wait(), chWritten:ReceiveAsync():Wait(), ;
      QQOut( "T" ), __TextRestore() } )
   chOpened:ReceiveAsync():Wait() // the thread's file is open, the newest: the main flow writes to its own
   ?? "M1"
   chWritten:SendAsync( .T. ):Wait()
   t:Join()
   ?? "M2"
   __TextRestore()
   Show( "main.txt" )
   Show( "thread.txt" )
   t := ThreadStart( {|| __TextSave( "left" ), QQOut( "L" ) } )
   t:Join()
   Show( "left.txt" )

   b := ErrorBlock( {| e | OutStd( "error", e:genCode, e:subCode, e:osCode, e:description, e:filename, NL ), .F. } )
   SET ALTERNATE TO alt
   SET ALTERNATE ON
   ?? "A"
   OutStd( "to the alternate:", __TextSave( "alt" ), NL )
   ?? "B"
   TYPE alt.txt
   SET ALTERNATE TO
   Show( "alt.txt" )
   TYPE inner.src TO FILE inner.src
   OutStd( "inner.src", MemoRead( "inner.src" ), NL )
   ErrorBlock( b )
RETURN

// Types a file to a TO FILE file of its own, inside the list's.
FUNCTION Inner()
   TYPE inner.src TO FILE inner
RETURN "x"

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

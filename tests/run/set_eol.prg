// SET EOL (Set( _SET_EOL ), xbase's own setting 202; SET EOL TO <x> and SET EOL <x>): the line end COPY TO ... SDF and
// DELIMITED write, the system's by default ("" goes back to it), a string's first bytes (15 at most), taken when the
// file is made; other values leave it; the alternate file keeps the system's. Reading (APPEND FROM) ends a line at
// it too, besides CR, LF and their pairs; a CR or LF that continues a line end begun before it does not end a line.
// Threads and tasks start with their creator's.
#include "set.ch"
#define NL Chr( 10 )
PROCEDURE Main()
   LOCAL cSystem := Set( _SET_EOL ), oThread
   OutStd( "system", cSystem == IIf( "Windows" $ OS(), Chr( 13 ) + Chr( 10 ), Chr( 10 ) ), NL )
   dbCreate( "EOLT", { { "A", "C", 3, 0 } } )
   USE EOLT
   APPEND BLANK
   REPLACE A WITH "x"
   APPEND BLANK
   REPLACE A WITH "y"
   SET EOL TO Chr( 13 ) + Chr( 10 )
   COPY TO EOLSDF SDF
   OutStd( "crlf", Shown( MemoRead( "EOLSDF.TXT" ) ), NL )
   OutStd( "was", Shown( Set( _SET_EOL, "|" ) ), NL )
   COPY TO EOLDEL DELIMITED
   OutStd( "bar", Shown( MemoRead( "EOLDEL.TXT" ) ), NL )
   COPY TO EOLSDF SDF
   OutStd( "bar sdf", Shown( MemoRead( "EOLSDF.TXT" ) ), NL )
   oThread := ThreadStart( {|| Set( _SET_EOL ) } )
   OutStd( "thread", Shown( oThread:Join() ), NL )
   OutStd( "task", Shown( TaskRun( {|| Set( _SET_EOL ) } ):Result ), NL )
   SET ALTERNATE TO EOLALT
   SET CONSOLE OFF
   SET ALTERNATE ON
   ? "alt"
   SET ALTERNATE OFF
   SET ALTERNATE TO
   SET CONSOLE ON
   OutStd( "alternate keeps", !( "|" $ MemoRead( "EOLALT.TXT" ) ), NL )
   Load( "EOLSDF", "own file, own end" )
   Load( "x  " + Chr( 10 ) + "y  " + Chr( 13 ) + Chr( 10 ) + "z  " + Chr( 13 ), "cr/lf file, own end" )
   Load( "x  |y  ", "no end after the last" )
   SET EOL "##"
   Load( "x  #y  ##z  ###w  ##", "two bytes" )
   Set( _SET_EOL, "|" + Chr( 13 ) + Chr( 10 ) )
   Load( "x  |" + Chr( 13 ) + Chr( 10 ) + "y  " + Chr( 13 ) + Chr( 10 ) + "z|" + Chr( 13 ) + "w  |" + Chr( 13 ) + ;
         Chr( 10 ), "with cr lf" )
   Set( _SET_EOL, Chr( 13 ) + Chr( 13 ) )
   Load( "x  " + Chr( 13 ) + Chr( 13 ) + "y  " + Chr( 13 ) + Chr( 13 ), "cr cr" )
   Set( _SET_EOL, 12 )
   OutStd( "number", Shown( Set( _SET_EOL ) ), NL )
   Set( _SET_EOL, Replicate( "-", 20 ) )
   OutStd( "long", Len( Set( _SET_EOL ) ), NL )
   Set( _SET_EOL, "" )
   OutStd( "back", Set( _SET_EOL ) == cSystem, NL )
   Load( "x  |y  " + Chr( 10 ), "system's end" )
   USE
   FErase( "EOLT.DBF" )
   FErase( "EOLSDF.TXT" )
   FErase( "EOLDEL.TXT" )
   FErase( "EOLALT.TXT" )
   FErase( "EOLIN.TXT" )
RETURN

STATIC PROCEDURE Load( cText, cWhat )
   FIELD A
   LOCAL cRecords := ""
   IF !( cText == "EOLSDF" )
      MemoWrit( "EOLIN.TXT", cText )
      cText := "EOLIN"
   ENDIF
   ZAP
   APPEND FROM ( cText ) SDF
   GO TOP
   DO WHILE !Eof()
      cRecords += "[" + Shown( A ) + "]"
      SKIP
   ENDDO
   OutStd( cWhat, LastRec(), cRecords, NL )
RETURN

STATIC FUNCTION Shown( c )
RETURN StrTran( StrTran( c, Chr( 13 ), "<CR>" ), Chr( 10 ), "<LF>" )

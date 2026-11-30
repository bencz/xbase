// The settings GET, READ and the menus read (checked against CA-Clipper 5.3 but for what is marked xbase's): their
// values at the start; a logical, or ON/OFF, sets them (another value leaves them); _SET_DELIMCHARS takes two
// characters, one twice, and leaves an empty string (xbase's: it returns the value before the call, and takes UTF-8
// characters whole); _SET_MESSAGE a number from 0, cut to an integer (xbase's: a negative one leaves it); their SET
// commands; SET TALK, which does nothing. xbase's own: WindowTitle(), WindowResizable() and SET WINDOW.
#define NL Chr( 10 )

PROCEDURE Main()
   LOCAL i, x
   FOR i := 26 TO 37
      OutStd( i, Set( i ), NL )
   NEXT
   x := Set( 26, "ON" )
   OutStd( "bell", x, Set( 26 ), NL )
   x := Set( 26, 5 )
   OutStd( "bell 5", x, Set( 26 ), NL )
   Set( 26, .F. )
   x := Set( 34, "[]" )
   OutStd( "d1", x, Set( 34 ), NL )
   x := Set( 34, 5 )
   OutStd( "d2", x, Set( 34 ), NL )
   x := Set( 34, "abc" )
   OutStd( "d3", x, Set( 34 ), NL )
   x := Set( 34, "" )
   OutStd( "d4", x, Set( 34 ), NL )
   x := Set( 34, "q" )
   OutStd( "d5", x, Set( 34 ), NL )
   x := Set( 34, "«»x" )
   OutStd( "d6", x, Set( 34 ), NL )
   x := Set( 34, "é" )
   OutStd( "d7", x, Set( 34 ), NL )
   x := Set( 36, 3 )
   OutStd( "m1", x, Set( 36 ), NL )
   x := Set( 36, 2.7 )
   OutStd( "m3", x, Set( 36 ), NL )
   x := Set( 36, -2 )
   OutStd( "m4", x, Set( 36 ), NL )
   SET DELIMITERS TO
   OutStd( "delimiters to", Set( 34 ), NL )
   SET DELIMITERS TO "<>"
   SET DELIMITERS ON
   OutStd( "delimiters", Set( 34 ), Set( 33 ), NL )
   SET DELIMITERS TO DEFAULT
   SET DELIMITERS OFF
   SET MESSAGE TO 5 CENTER
   OutStd( "message center", Set( 36 ), Set( 37 ), NL )
   SET MESSAGE TO
   OutStd( "message to", Set( 36 ), Set( 37 ), NL )
   SET BELL ON
   SET CONFIRM ON
   SET ESCAPE OFF
   SET INTENSITY ( .F. )
   SET SCOREBOARD OFF
   SET WRAP ON
   SET TALK OFF
   OutStd( "commands", Set( 26 ), Set( 27 ), Set( 28 ), Set( 31 ), Set( 32 ), Set( 35 ), NL )
   OutStd( "window", "[" + WindowTitle() + "]", WindowResizable(), NL )
   SET WINDOW TITLE TO "DOSUI"
   SET WINDOW RESIZABLE ON
   OutStd( "window set", WindowTitle( "other" ), WindowTitle(), WindowResizable( .F. ), WindowResizable(), ;
      WindowResizable( "x" ), NL )
RETURN

// A Get's state while it is edited, as Clipper's (checked against CA-Clipper 5.3), shown by a SET KEY block through
// GetActive(): buffer, pos, clear, minus, decPos, changed, typeOut. A SET KEY assigns the buffer and lays it out again;
// the decimal point lays the number out again; a move drops the clearing; @E, a number without picture, @K, dates.
#define NL Chr( 10 )
PROCEDURE Main()
   CLS
   SetKey( Asc( "q" ), {|| B() } )
   T( 0, "999.99", "12qq.q5q" )
   T( 42, "999999", "q7q8q" )
   T( 0, "9999", "-q1q2q" )
   T( 1234, "9999", Chr( 6 ) + "q" + Chr( 8 ) + "q" )
   T( 5, "999.99", ".q7q" )
   T( 0, "@E 9,999.99", "1234q,q5q" )
   T( 0, NIL, "12q.q3q" )
   T( "abcdef", "@K", Chr( 4 ) + "q" + "x" + "q" )
   T( "ab", NIL, Chr( 4 ) + Chr( 4 ) + "q" + Chr( 19 ) + Chr( 19 ) + Chr( 19 ) + "q" )
   T( CToD( "" ), NIL, "q12q" )
   T( .F., NIL, "q" )
   T( 3, "999", Chr( 22 ) + "q4q" + Chr( 22 ) )
RETURN

PROCEDURE T( xVal, cPic, cKeys )
   LOCAL GetList := {}, x := xVal
   KEYBOARD cKeys + Chr( 13 ) + Chr( 13 )
   IF cPic == NIL
      @ 5, 5 GET x
   ELSE
      @ 5, 5 GET x PICTURE cPic
   ENDIF
   READ
   OutStd( "=>", x, NL )
   CLEAR TYPEAHEAD
RETURN

PROCEDURE B()
   LOCAL o := GetActive()
   OutStd( "[" + o:buffer + "]", o:pos, o:clear, o:minus, o:decPos, o:changed, o:typeOut, Col(), NL )
RETURN

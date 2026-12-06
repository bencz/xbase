// READ's rules found by the review, checked against CA-Clipper 5.3: a RANGE that failed fails again on a second
// Enter; a minus sign before a zero integer part ("-.5", "-0.5"); a date under SET DATE ANSI; CLEAR ALL keeps the
// PUBLIC GetList; a SET KEY block run from an ACCEPT in a VALID is given "" for the variable, as in any ACCEPT. xbase's
// own, where Clipper's hangs: an @E date under SET DATE ANSI; a GET with no editable position whose VALID fails reads
// keys (Esc leaves it); a VALID that returns no logical lets the GET be left.
#define NL Chr( 10 )

PROCEDURE Main()
   LOCAL GetList := {}, z := 3, n := 0, m := 0, d := CToD( "" ), e := CToD( "" ), x := "", c := "ab"
   CLS
   @ 2, 1 GET z PICTURE "999" RANGE 1, 10
   KEYBOARD "50" + Chr( 13 ) + Chr( 13 ) + "5" + Chr( 13 )
   READ
   OutStd( "range", z, NL )
   @ 2, 1 GET n PICTURE "999.99"
   KEYBOARD "-.5" + Chr( 13 )
   READ
   OutStd( "neg", n, NL )
   @ 2, 1 GET m PICTURE "999.99"
   KEYBOARD "-0.5" + Chr( 13 )
   READ
   OutStd( "neg0", m, NL )
   SET DATE ANSI
   SET CENTURY ON
   @ 2, 1 GET e
   KEYBOARD "20200102" + Chr( 13 )
   READ
   OutStd( "date ansi", DToS( e ), NL )
   @ 2, 1 GET d PICTURE "@E"
   KEYBOARD "01022020" + Chr( 13 )
   READ
   OutStd( "date E", DToS( d ), NL )
   SET DATE AMERICAN
   SET CENTURY OFF
   Sub()
   OutStd( "after clear all", Type( "GetList" ), NL )
   @ 2, 1 GET x PICTURE "@R --" VALID .F.
   KEYBOARD Chr( 27 )
   READ
   OutStd( "no editable position", LastKey(), NL )
   @ 2, 1 GET c VALID "yes"
   KEYBOARD "Z" + Chr( 13 )
   READ
   OutStd( "valid not logical", c, NL )
   SetKey( Asc( "q" ), {| p, l, v | OutStd( "set key in accept:", v, NL ) } )
   @ 2, 1 GET c VALID Asked()
   KEYBOARD Chr( 13 ) + "q" + Chr( 13 )
   READ
   SetKey( Asc( "q" ), NIL )
RETURN

PROCEDURE Sub()
   MEMVAR GetList // CLEAR ALL's CLEAR GETS empties the PUBLIC one
   CLEAR ALL
RETURN

FUNCTION Asked()
   LOCAL cText
   ACCEPT TO cText
RETURN .T.

// The keyboard's queue, as Clipper keeps it (each line checked against CA-Clipper 5.3): KEYBOARD's keys (as many as
// given, a new KEYBOARD or CLEAR TYPEAHEAD dropping those waiting) taken by Inkey() and looked at by NextKey(),
// LastKey() unchanged by a look or by a 0; a 0 of KEYBOARD's dropped by a look that does not wait, passed over by one
// that waits; Inkey() waiting its time; SET TYPEAHEAD's sizes (0, else 50 to 4096) dropping the keys waiting; an
// event mask, which KEYBOARD's keys pass; SET EVENTMASK; SetKey() and SET KEY, whose blocks WAIT, ACCEPT and INPUT
// run (with the caller's name and line) but Inkey() does not; SET FUNCTION; the character WAIT gives for each code;
// what ACCEPT keeps of each code and its Backspace and Left; INPUT's macro; and what WAIT, ACCEPT and INPUT show.
#include "inkey.ch"
#define NL Chr( 10 )
PROCEDURE Main()
   LOCAL i, x, c
   OutStd( "start", NextKey(), LastKey(), Set( _SET_EVENTMASK ), Set( _SET_TYPEAHEAD ), NL )
   KEYBOARD "abc"
   OutStd( "abc", NextKey(), LastKey(), Inkey(), Inkey(), NextKey(), LastKey(), Inkey(), Inkey(), LastKey(), NL )
   OutStd( "ta", Set( _SET_TYPEAHEAD, 5 ), Set( _SET_TYPEAHEAD ), Set( _SET_TYPEAHEAD, 0 ), Set( _SET_TYPEAHEAD ), ;
      Set( _SET_TYPEAHEAD, 20 ), Set( _SET_TYPEAHEAD ), Set( _SET_TYPEAHEAD, "x" ), Set( _SET_TYPEAHEAD ), ;
      Set( _SET_TYPEAHEAD, 17.6 ), Set( _SET_TYPEAHEAD ), Set( _SET_TYPEAHEAD, 100 ), Set( _SET_TYPEAHEAD ), ;
      Set( _SET_TYPEAHEAD, 4096 ), Set( _SET_TYPEAHEAD ), Set( _SET_TYPEAHEAD, 49 ), Set( _SET_TYPEAHEAD ), ;
      Set( _SET_TYPEAHEAD, 51.7 ), Set( _SET_TYPEAHEAD ), Set( _SET_TYPEAHEAD, 50 ), NL )
   KEYBOARD Replicate( "x", 60 )
   i := 0
   DO WHILE Inkey() != 0
      i++
   ENDDO
   OutStd( "long", i, NL )
   Set( _SET_TYPEAHEAD, 0 )
   KEYBOARD "zz"
   OutStd( "ta0", NextKey(), Inkey(), Inkey(), Inkey(), NL )
   Set( _SET_TYPEAHEAD, 50 )
   KEYBOARD "q"
   KEYBOARD "rs"
   OutStd( "two", Inkey(), Inkey(), Inkey(), NL )
   KEYBOARD "q"
   CLEAR TYPEAHEAD
   OutStd( "clear", Inkey(), NL )
   KEYBOARD "ab"
   Set( _SET_TYPEAHEAD, 60 )
   OutStd( "taclear", Inkey(), NL )
   Set( _SET_TYPEAHEAD, 50 )
   KEYBOARD Chr(0)+"A"+Chr(13)+Chr(255)+Chr(128)
   OutStd( "bytes", Inkey(), Inkey(), Inkey(), Inkey(), Inkey(), Inkey(), NL )
   KEYBOARD "xy"
   Inkey()
   KEYBOARD Chr( 0 )
   OutStd( "chr0", LastKey(), NextKey(), Inkey(), LastKey(), NextKey(), NL )
   KEYBOARD Chr( 0 ) + "m"
   OutStd( "chr0m", NextKey(), Inkey(), LastKey(), Inkey(), LastKey(), NL )
   x := Seconds()
   OutStd( "wait", Inkey( 0.5 ), LastKey(), Seconds() - x >= 0.4, Seconds() - x < 1.5, NL )
   KEYBOARD "k"
   OutStd( "mask", Inkey( 0.3, INKEY_LDOWN ), NextKey(), Inkey(), NL )
   KEYBOARD "k"
   OutStd( "nextmask", NextKey( INKEY_LDOWN ), NextKey(), Inkey(), NL )
   OutStd( "em", Set( _SET_EVENTMASK, INKEY_ALL ), Set( _SET_EVENTMASK ), Set( _SET_EVENTMASK, 0 ), ;
      Set( _SET_EVENTMASK, "x" ), Set( _SET_EVENTMASK, 128 ), NL )
   OutStd( "setkey", SetKey( K_F2 ), ValType( SetKey( K_F2, {|| 1 } ) ), ValType( SetKey( K_F2 ) ), ;
      ValType( SetKey( K_F2, NIL ) ), ValType( SetKey( K_F2 ) ), NL )
   OutStd( "setkeyv", ValType( SetKey( "a" ) ), ValType( SetKey( 300, "x" ) ), ValType( SetKey( 300 ) ), ;
      ValType( SetKey( K_F1 ) ), NL )
   SetKey( Asc( "a" ), {| p, l, v | OutStd( "called", p, l, v, LastKey(), NextKey(), NL ) } )
   KEYBOARD "abq"
   OutStd( "inkey a", Inkey(), NL )
   KEYBOARD "az"
   WAIT TO x
   OutStd( "wait to", x, LastKey(), NL )
   KEYBOARD "pa" + "q" + Chr( 13 )
   ACCEPT TO x
   OutStd( "accept", x, LastKey(), NL )
   SetKey( Asc( "a" ), {|| __Keyboard( "W" ) } )
   KEYBOARD "a"
   WAIT TO x
   OutStd( "wait kb", x, LastKey(), NL )
   SetKey( Asc( "a" ), NIL )
   c := ""
   FOR i := 1 TO 32
      KEYBOARD Chr( i )
      c += Str( Asc( __Wait( "" ) ), 4 )
   NEXT
   FOR i := 126 TO 129
      KEYBOARD Chr( i )
      c += Str( Asc( __Wait( "" ) ), 4 )
   NEXT
   KEYBOARD Chr( 255 )
   c += Str( Asc( __Wait( "" ) ), 4 )
   OutStd( "waits", c, NL )
   c := ""
   FOR i := 1 TO 31
      KEYBOARD "a" + Chr( i ) + "b" + Chr( 13 )
      IF i == 13
         KEYBOARD "a" + Chr( 13 )
      ENDIF
      x := __Accept( "" )
      c += Str( i, 3 ) + ":" + Str( Len( x ), 1 ) + IIf( Len( x ) > 1, Str( Asc( SubStr( x, 2 ) ), 3 ), "   " )
   NEXT
   FOR i := 127 TO 129
      KEYBOARD "a" + Chr( i ) + "b" + Chr( 13 )
      x := __Accept( "" )
      c += Str( i, 3 ) + ":" + Str( Len( x ), 1 )
   NEXT
   OutStd( c, NL )
   KEYBOARD "1+2" + Chr( 13 )
   INPUT "in" TO x
   OutStd( "input", x, NL )
   KEYBOARD Chr( 13 )
   x := 7
   INPUT "in" TO x
   OutStd( "input empty", x, NL )
   KEYBOARD "ab" + Chr( 8 ) + "c" + Chr( 27 ) + "d" + Chr( 13 )
   ACCEPT TO x
   OutStd( "accept bs esc", x, Len( x ), __AcceptStr(), NL )
   KEYBOARD "x" + Chr( 13 )
   OutStd( "accnum", __Accept( 12 ), NL )
   KEYBOARD "x"
   OutStd( "wait str", ValType( __Wait( 123 ) ), NL )
   OutStd( "kb", __Keyboard(), NL )
   KEYBOARD "abc"
   __Keyboard( NIL )
   OutStd( "afternil", Inkey(), NL )
   SET FUNCTION 3 TO "xyz"
   OutStd( "fn", ValType( SetKey( K_F3 ) ), NL )
   SET KEY K_F3 TO
   OutStd( "fn cleared", ValType( SetKey( K_F3 ) ), NL )
   SET KEY 66 TO KeyProc
   KEYBOARD "Bk"
   WAIT "" TO x
   OutStd( "set key", x, NL )
   CLS
   ? "line1"
   KEYBOARD "xy" + Chr( 8 ) + "z" + Chr( 13 )
   ACCEPT "Name: " TO x
   KEYBOARD "q"
   WAIT
   KEYBOARD "q"
   WAIT "custom"
   KEYBOARD Chr( 1 )
   WAIT "ctl"
   KEYBOARD "5*2" + Chr( 13 )
   INPUT "Expr? " TO x
   ?? "after"
   OutStd( "row/col", Row(), Col(), x, NL )
   Dump()
   KEYBOARD Chr( 0 )
   x := Seconds()
   OutStd( "w1", Inkey( 0.5 ), Seconds() - x > 0.3, NL )
   KEYBOARD Chr( 0 ) + "m"
   x := Seconds()
   OutStd( "w2", Inkey( 0.5 ), Seconds() - x > 0.3, NL )
   KEYBOARD Chr( 0 ) + Chr( 0 ) + "m"
   OutStd( "w3", Inkey(), Inkey(), Inkey(), NL )
   KEYBOARD "a" + Chr( 0 ) + "m"
   OutStd( "w4", Inkey(), NextKey(), NextKey(), Inkey(), NL )
   KEYBOARD Chr( 0 ) + Chr( 0 ) + "m"
   OutStd( "w5", NextKey(), NextKey(), NextKey(), Inkey(), NL )
RETURN

PROCEDURE KeyProc( p, l, v )
   OutStd( "keyproc", p, l, v, NL )
RETURN

PROCEDURE Dump()
   LOCAL r, s, t, i
   FOR r := 0 TO 8
      s := SaveScreen( r, 0, r, 79 )
      t := ""
      FOR i := 1 TO 160 STEP 2
         t += IIf( Asc( SubStr( s, i, 1 ) ) < 32, "^", SubStr( s, i, 1 ) )
      NEXT
      OutStd( Str( r, 2 ) + "|" + RTrim( t ), NL )
   NEXT
RETURN

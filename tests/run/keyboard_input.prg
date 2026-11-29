// The keys of the standard input (keyboard_input.in, read with the Dump driver) and xbase's own forms: a line's end
// (CR, LF, CR LF) as Enter, a 0 byte as no key; in UTF-8 each byte a key, which WAIT gives back whole and ACCEPT's
// Backspace takes back whole; in CP850 a UTF-8 character as its byte there (none when it has none), a byte of no UTF-8
// character as itself; a typeahead of 0 reading the input a byte at a time, one of 50 losing nothing past it; keys an
// event mask leaves out (left by NextKey(), dropped by Inkey()); the input's end (Inkey() waits its time, a KEYBOARD
// from another thread ends a wait, and so does a QUIT). KEYBOARD with numbers and arrays; WAIT passing over function
// keys; SET FUNCTION; SetKey() and SET TYPEAHEAD's limits; F1 running Help() while the program never set F1's block;
// WAIT's prompt in another language.
#include "inkey.ch"

#define NL Chr( 10 )

PROCEDURE Main()
   LOCAL i, x, c, n, t

   Set( _SET_TYPEAHEAD, 0 )
   c := ""
   FOR i := 1 TO 12
      c += " " + LTrim( Str( Inkey() ) )
   NEXT
   OutStd( "lines" + c + NL )
   WAIT "wait:" TO x
   OutStd( "wait", Len( x ), x == "é", NL )
   ACCEPT "accept:" TO x
   OutStd( "accept", x, Len( x ), NL )
   SET CODEPAGE TO CP850
   c := ""
   FOR i := 1 TO 6
      c += " " + LTrim( Str( Inkey() ) )
   NEXT
   OutStd( "cp850" + c + NL )
   SET CODEPAGE TO UTF8
   Set( _SET_TYPEAHEAD, 50 )
   n := 0
   DO WHILE n < 60 .AND. Inkey() == Asc( "x" )
      n++
   ENDDO
   OutStd( "typeahead 50", n, LastKey(), NL )
   OutStd( "masked", NextKey( INKEY_LDOWN ), NextKey(), Inkey( 0.1, INKEY_LDOWN ), Inkey(), LastKey(), NL )
   t := Seconds()
   OutStd( "ended", Inkey( 0.3 ), NextKey(), Seconds() - t >= 0.25, NL )

   t := ThreadStart( {|| Inkey( 0.2 ), __Keyboard( "T" ) } )
   OutStd( "from a thread", Inkey( 0 ), NL )
   t:Join()

   __Keyboard( { 65, "bc", K_F2, K_F11, 1.9, NIL, "" } )
   c := ""
   FOR i := 1 TO 7
      c += " " + LTrim( Str( Inkey() ) )
   NEXT
   OutStd( "numbers" + c + NL )
   __Keyboard( K_F3 )
   OutStd( "number", Inkey(), NL )
   __Keyboard( { K_F2, K_ALT_A, "y" } )
   OutStd( "wait keys", Asc( __Wait( "" ) ), LastKey(), Asc( __Wait( "" ) ), NL )
   SET FUNCTION 2 TO "hi" + Chr( 13 )
   __Keyboard( K_F2 )
   ACCEPT TO x
   OutStd( "set function", x, NL )
   SET FUNCTION 11 TO "s"
   SET FUNCTION 41 TO "n"
   OutStd( "functions", ValType( SetKey( K_SH_F1 ) ), ValType( SetKey( -40 ) ), NL )
   SET FUNCTION 2 TO
   OutStd( "function cleared", ValType( SetKey( K_F2 ) ), NL )
   OutStd( "setkey 1.5", ValType( SetKey( 300.7, {|| NIL } ) ), ValType( SetKey( 300 ) ), NL )
   OutStd( "typeahead", Set( _SET_TYPEAHEAD, 5000 ), Set( _SET_TYPEAHEAD, -1 ), Set( _SET_TYPEAHEAD, 50 ), NL )
   OutStd( "eventmask", Set( _SET_EVENTMASK, -1 ), Set( _SET_EVENTMASK ), NL )

   OutStd( "f1", ValType( SetKey( K_F1 ) ), NL )
   KEYBOARD Chr( K_F1 ) + "z"
   WAIT "" TO x
   OutStd( "after help", x, NL )
   SetKey( K_F1, NIL )
   OutStd( "f1 cleared", ValType( SetKey( K_F1 ) ), NL )
   KEYBOARD Chr( K_F1 )
   OutStd( "f1 now", Asc( __Wait( "" ) ), NL )

   SET LANGUAGE TO PT
   KEYBOARD "k"
   WAIT
   SET LANGUAGE TO EN

   ThreadStart( {|| Inkey( 0.2 ), __Quit() } )
   Inkey( 0 )
   OutStd( "not reached", NL )
RETURN

PROCEDURE Help( cProc, nLine, cVar )
   OutStd( "help", cProc, nLine, "[" + cVar + "]", NL )
RETURN

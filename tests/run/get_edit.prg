// GET editing, as Clipper's (each line checked against CA-Clipper 5.3): strings typed over and inserted, Backspace,
// Del, Ctrl+Y, Ctrl+T, Ctrl+U, Esc; @!, templates (A, N, X, !), @R, @K; a GET filled up is left; numbers cleared by
// the first character, typed from the left, the decimal point, the sign, @E, letters refused, Backspace; dates (one
// that is no date kept until Esc); logicals (L and Y templates). Updated(), LastKey() and the cursor after READ.
#define NL Chr( 10 )
#define K_INS 22
#define K_DEL 7
#define K_BS 8
#define K_LEFT 19
#define K_RIGHT 4
#define K_HOME 1
#define K_END 6
#define K_CTRL_Y 25
#define K_CTRL_T 20
#define K_CTRL_U 21
#define K_ESC 27
#define K_ENTER 13
PROCEDURE Main()
   CLS
   T( "C plain", Space( 6 ), NIL, "abc" + Chr( K_ENTER ) )
   T( "C over", "abcdef", NIL, "XY" + Chr( K_ENTER ) )
   T( "C ins", "abcdef", NIL, Chr( K_INS ) + "XY" + Chr( K_INS ) + Chr( K_ENTER ) )
   T( "C bs", "abcdef", NIL, Chr( K_END ) + Chr( K_BS ) + Chr( K_BS ) + Chr( K_ENTER ) )
   T( "C del", "abcdef", NIL, Chr( K_RIGHT ) + Chr( K_DEL ) + Chr( K_ENTER ) )
   T( "C ctrly", "abcdef", NIL, Chr( K_RIGHT ) + Chr( K_RIGHT ) + Chr( K_CTRL_Y ) + Chr( K_ENTER ) )
   T( "C ctrlt", "ab cd ef", NIL, Chr( K_RIGHT ) + Chr( K_CTRL_T ) + Chr( K_ENTER ) )
   T( "C ctrlu", "abcdef", NIL, "XYZ" + Chr( K_CTRL_U ) + "Q" + Chr( K_ENTER ) )
   T( "C upper", Space( 4 ), "@!", "abcd" )
   T( "C tmpl", Space( 5 ), "!!AXN", "a1b2c" + Chr( K_ENTER ) )
   T( "C tmpl2", Space( 5 ), "AAAAA", "a1b2cde" + Chr( K_ENTER ) )
   T( "C R", Space( 6 ), "@R 999-999", "123456" )
   T( "C K", "abcdef", "@K", "xy" + Chr( K_ENTER ) )
   T( "C K2", "abcdef", "@K", Chr( K_RIGHT ) + "xy" + Chr( K_ENTER ) )
   T( "C fill", Space( 3 ), NIL, "abcdef" )
   T( "N 0", 0, "999999", "123" + Chr( K_ENTER ) )
   T( "N val", 42, "999999", "7" + Chr( K_ENTER ) )
   T( "N right", 42, "999999", Chr( K_RIGHT ) + "7" + Chr( K_ENTER ) )
   T( "N dec", 0, "999.99", "12.5" + Chr( K_ENTER ) )
   T( "N dec2", 1.25, "999.99", "3" + Chr( K_ENTER ) )
   T( "N minus", 0, "9999", "-12" + Chr( K_ENTER ) )
   T( "N minus2", 5, "9999", "-" + Chr( K_ENTER ) )
   T( "N nopic", 123, NIL, "45" + Chr( K_ENTER ) )
   T( "N nopic2", 1.5, NIL, "2" + Chr( K_ENTER ) )
   T( "N letters", 0, "9999", "1a2" + Chr( K_ENTER ) )
   T( "N comma", 0, "@E 9,999.99", "1234,5" + Chr( K_ENTER ) )
   T( "N bs", 1234, "9999", Chr( K_END ) + Chr( K_BS ) + Chr( K_ENTER ) )
   T( "D", CToD( "" ), NIL, "12251999" )
   T( "D bad", CToD( "" ), NIL, "13451999" + Chr( K_ESC ) )
   T( "D part", CToD( "01/02/2003" ), NIL, "05" + Chr( K_ENTER ) )
   T( "L", .F., NIL, "y" )
   T( "L2", .T., NIL, "n" + Chr( K_ENTER ) )
   T( "L3", .F., NIL, "x" + Chr( K_ENTER ) )
   T( "L Y", .F., "Y", "t" + Chr( K_ENTER ) )
   T( "L Y2", .F., "Y", "y" )
   T( "C esc", "abcdef", NIL, "XY" + Chr( K_ESC ) )
RETURN

PROCEDURE T( cName, xVal, cPic, cKeys )
   LOCAL GetList := {}, x := xVal, lUpd
   KEYBOARD cKeys
   SetPos( 5, 5 )
   IF cPic == NIL
      @ 5, 5 GET x
   ELSE
      @ 5, 5 GET x PICTURE cPic
   ENDIF
   READ
   lUpd := Updated()
   OutStd( cName + ":", ValType( x ), x, "[" + Transform( x, "" ) + "]", "upd", lUpd, "last", LastKey(), "next", ;
      NextKey(), Row(), Col(), NL )
   CLEAR TYPEAHEAD
RETURN

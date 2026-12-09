// The reference's ReadStats(), ShowGetMsg(), EraseGetMsg(), ShowMsg() and IsQuick(). ReadStats() outside a READ is NIL;
// in one, the state by the reference's numbers, items 1 to 5, 10 and 11 set by a value of their type (the others, and a
// value of another type, change nothing); 3 set ends the READ as ReadKill() does. EraseGetMsg() gives the message row
// back as it was under the READ's messages, ShowGetMsg() shows the active GET's message again, or another row's of an
// aMsg { lShown, nRow, nLeft, nRight, cColor }; both leave the cursor where it is. ShowMsg() is .F. IsQuick() runs an
// item by its shortcut as IsShortcut() does, but looks only into enabled submenus. Outside a READ the message functions
// do nothing; a READ in a VALID has its own state, and the outer one's (its message row too) comes back after it.
#include "inkey.ch"
#include "button.ch"

#define NL Chr( 10 )

MEMVAR a, b, c

PROCEDURE Main()
   LOCAL GetList := {}, oTop, oFile, oSub, oItem, nId := 0
   PRIVATE a := "aa", b := "bb", c := "cc"
   CLS
   OutStd( "outside", ReadStats( 1 ), ReadStats( 8 ), EraseGetMsg(), ShowGetMsg( , { .T., 24, 0, 30, "W/N" } ), ;
      ShowGetMsg( GetNew( 1, 1, {|| "x" }, "x" ), { .T., 24, 0, 30, "W/N" } ), NL )
   Dump( 24, 24 )
   @ 22, 0 SAY "under the message row"
   @ 2, 2 GET a MESSAGE "first message" VALID Probe()
   @ 3, 2 GET b MESSAGE "second"
   KEYBOARD "X" + Chr( K_ENTER ) + Chr( K_ENTER ) + Chr( K_ENTER )
   OutStd( "read", ReadModal( GetList, 1, NIL, 22, 0, 30, "W+/B" ), a, b, NL )
   Dump( 22, 23 )
   GetList := {}
   @ 5, 2 GET a
   @ 6, 2 GET c WHEN Kill()
   @ 7, 2 GET b
   KEYBOARD Chr( K_ENTER ) + "Z" + Chr( K_ENTER )
   READ
   OutStd( "killed", a, b, c, NL )

   oTop := TopBar( 0, 0, 40 )
   oFile := Popup()
   oFile:addItem( MenuItem( "&New", {|| OutStd( "NEW", NL ) }, K_CTRL_N, , 101 ) )
   oSub := Popup()
   oSub:addItem( MenuItem( "&Deep", {|| OutStd( "DEEP", NL ) }, K_F5, , 201 ) )
   oFile:addItem( oItem := MenuItem( "&More", oSub, , , 102 ) )
   oTop:addItem( MenuItem( "&File", oFile, , , 1 ) )
   OutStd( "quick", IsQuick( oTop, K_CTRL_N, @nId ), nId, IsQuick( oTop, K_F5, @nId ), nId, NL )
   oItem:enabled := .F.
   nId := 0
   OutStd( "disabled", IsQuick( oTop, K_F5, @nId ), nId, IsShortcut( oTop, K_F5, @nId ), nId, NL )
   RETURN

STATIC FUNCTION Probe()
   LOCAL nRow := Row(), nCol := Col(), oInner
   OutStd( "stats", ReadStats( 1 ), ValType( ReadStats( 2 ) ), ReadStats( 3 ), ReadStats( 4 ), ReadStats( 5 ), ;
      ReadStats( 6 ), ReadStats( 7 ), ReadStats( 8 ):name, ReadStats( 9 ), ReadStats( 10 ), ReadStats( 11 ) > 0, ;
      ReadStats( 12 ), ReadStats( 13 ), ReadStats( 14 ), ValType( ReadStats( 15 ) ), ReadStats( 16 ), ReadStats( 17 ), ;
      ReadStats( "x" ), NL )
   OutStd( "set", ReadStats( 1, "no" ), ReadStats( 1 ), ReadStats( 14, 5 ), ReadStats( 14 ), ;
      ReadStats( 8, NIL ) != NIL, ;
      ReadStats( 10, "ELSEWHERE" ), ReadStats( 10 ), ReadStats( 10, "MAIN" ), NL )
   Dump( 22, 22 )
   EraseGetMsg()
   Dump( 22, 22 )
   ShowGetMsg()
   ShowGetMsg( , { .T., 23, 0, 30, "W/N" } )
   ShowGetMsg( , { .F., 24, 0, 30, "W/N" } )
   Dump( 22, 24 )
   OutStd( "showmsg", ShowMsg(), ShowMsg( {}, .T. ), "cursor kept", Row() == nRow .AND. Col() == nCol, NL )
   oInner := GetNew( 10, 2, {| x | iif( x == NIL, c, c := x ) }, "c" )
   oInner:preBlock := {|| Inner() }
   OutStd( "inner read", ReadModal( { oInner } ), NL )
   OutStd( "outer again", ReadStats( 14 ), ReadStats( 9 ), ValType( ReadStats( 15 ) ), NL )
   EraseGetMsg()
   Dump( 22, 22 )
   ShowGetMsg()
   Dump( 22, 22 )
   RETURN .T.

STATIC FUNCTION Inner()
   OutStd( "inner", ReadStats( 14 ), ReadStats( 9 ), ReadStats( 15 ), NL )
   RETURN .T.

STATIC FUNCTION Kill()
   OutStd( "kill", ReadStats( 3 ), ReadStats( 3, .T. ), ReadStats( 3 ), NL )
   RETURN .T.

STATIC PROCEDURE Dump( nFrom, nTo )
   LOCAL r, s, t, i
   FOR r := nFrom TO nTo
      s := SaveScreen( r, 0, r, 39 )
      t := ""
      FOR i := 1 TO 80 STEP 2
         t += SubStr( s, i, 1 )
      NEXT
      OutStd( Str( r, 2 ) + "|" + RTrim( t ), NL )
   NEXT
   RETURN

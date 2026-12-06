// A SET KEY block in each wait state, as Clipper's (checked against CA-Clipper 5.3): it gets the name and the line of
// the wait state's caller and the variable the wait state assigns: the menu's in a MENU TO, "" in Browse(), dbEdit(),
// AChoice(), MemoEdit(), WAIT and ACCEPT, also within a READ (whose ReadVar() the block sees); ReadVar() after a MENU TO
// is the active GET's again within a READ, and stays the menu's outside one. The keys come from KEYBOARD.
#include "inkey.ch"
#define NL Chr( 10 )
MEMVAR nMenu, cAccepted
PROCEDURE Main()
   LOCAL cVar := "abc", GetList := {}
   PUBLIC nMenu := 1, cAccepted := ""
   FErase( "setkey_wait.dbf" )
   dbCreate( "setkey_wait", { { "NAME", "C", 6, 0 } } )
   USE setkey_wait NEW
   APPEND BLANK
   SetKey( K_CTRL_K, {| p, l, v | OutStd( "key", p, l, "[" + v + "]", "[" + ReadVar() + "]", NL ) } )
   SetKey( K_CTRL_B, {|| Inner() } )
   CLS
   KEYBOARD Chr( K_CTRL_B )
   @ 10, 10 GET cVar
   READ
   OutStd( "read done", cVar, NL )
   KEYBOARD Chr( K_CTRL_K ) + Chr( K_ENTER )
   @ 1, 1 PROMPT "one"
   MENU TO nMenu
   OutStd( "menu", nMenu, ReadVar(), NL )
   KEYBOARD Chr( K_CTRL_K ) + Chr( K_ESC )
   MemoEdit( "x", 2, 2, 5, 20 )
   __ScreenDump()
   CLOSE
   FErase( "setkey_wait.dbf" )
RETURN

// Run from the READ's SET KEY block: each wait state given Ctrl+K, then the key that ends it.
STATIC PROCEDURE Inner()
   LOCAL bKey := SetKey( K_CTRL_B, NIL )
   KEYBOARD Chr( K_CTRL_K ) + Chr( K_ESC )
   OutStd( "browse", Browse( 2, 5, 8, 60 ), NL )
   OutStd( "dbedit", dbEdit( 2, 5, 8, 60, , "Udf" ), NL )
   KEYBOARD Chr( K_CTRL_K ) + Chr( K_ESC )
   OutStd( "achoice", AChoice( 2, 5, 8, 20, { "a", "b" } ), NL )
   KEYBOARD Chr( K_CTRL_K ) + Chr( K_ENTER )
   @ 1, 1 PROMPT "one"
   @ 2, 1 PROMPT "two"
   MENU TO nMenu
   OutStd( "menu", nMenu, ReadVar(), NL )
   KEYBOARD Chr( K_CTRL_K ) + Chr( K_ESC )
   MemoEdit( "x", 2, 2, 5, 20 )
   OutStd( "memoedit", NL )
   KEYBOARD Chr( K_CTRL_K ) + "y"
   WAIT
   OutStd( "wait", NL )
   KEYBOARD Chr( K_CTRL_K ) + "a" + Chr( K_ENTER )
   ACCEPT TO cAccepted
   OutStd( "accept", cAccepted, NL )
   SetKey( K_CTRL_B, bKey )
   KEYBOARD Chr( K_ENTER )
RETURN

// dbEdit()'s user function: the keys put when it is first called idle (so that they come while dbEdit() waits).
FUNCTION Udf( nMode )
   IF nMode == 0
      KEYBOARD Chr( K_CTRL_K ) + Chr( K_ESC )
      RETURN 1
   ENDIF
RETURN 0

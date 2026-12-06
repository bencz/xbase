// Clipper 5.3's menus, as Clipper's (checked against CA-Clipper 5.3, screen by screen): MenuItem, PopUp and TopBar,
// their layout, colors, hitTest(), accelerators, shortcuts and the items that can be selected; IsShortcut();
// MenuModal() with the keys (Up, Down, Left, Right, Enter, Esc, accelerators, a shortcut, keys it ignores), the block
// run with the menus closed, its id returned, the message row. Where xbase differs: MenuModal() given an item past
// the top bar's returns 0 (Clipper's fails).
#define NL Chr( 10 )
#include "button.ch"
#include "box.ch"
#include "inkey.ch"
STATIC soTop
PROCEDURE Main()
   ErrorBlock( {| e | Break( e ) } )
   TestMenuclasses()
   TestMenumodal()
RETURN

STATIC PROCEDURE TestMenuclasses()
   LOCAL oTop, oFile, oEdit, oSub, o, i, n
   T( "defcb", {|| CheckBox( 1, 1 ):colorSpec } )
   T( "deflb", {|| ListBox( 1, 1, 5, 5 ):colorSpec } )
   T( "deftb", {|| TopBar( 1, 1, 5 ):colorSpec } )
   T( "defsb", {|| ScrollBar( 1, 5, 2 ):colorSpec } )
   SetColor( "W/N,N/W,N/BG,GR+/B,W+/B" )
   CLS
   @ 1, 0 SAY Replicate( ".", 80 )
   FOR i := 2 TO 12
      @ i, 0 SAY Replicate( ":", 40 )
   NEXT
   oTop := TopBar( 0, 2, 60 )
   oFile := Popup()
   T( "mi", {|| oFile:addItem( MenuItem( "&New", {|| OutStd( "NEW" + NL ), 11 }, K_CTRL_N, "Create", 101 ) ) } )
   T( "mi", {|| oFile:addItem( o := MenuItem( "&Open...", {|| OutStd( "OPEN" + NL ), 12 }, , "Open a file", 102 ) ) } )
   T( "dis", {|| o:enabled := .F. } )
   T( "mi", {|| oFile:addItem( MenuItem( MENU_SEPARATOR ) ) } )
   T( "mi", {|| oFile:addItem( MenuItem( "E&xit", {|| OutStd( "EXIT" + NL ), 13 }, K_ALT_X, "Leave", 103 ) ) } )
   oSub := Popup()
   T( "mi", {|| oSub:addItem( MenuItem( "&Deep", {|| OutStd( "DEEP" + NL ), 21 }, , "deep", 201 ) ) } )
   T( "mi", {|| oSub:addItem( MenuItem( "D&eeper", {|| OutStd( "DEEPER" + NL ), 22 }, , "deeper", 202 ) ) } )
   oEdit := Popup()
   T( "mi", {|| oEdit:addItem( o := MenuItem( "&Wrap", {|| OutStd( "WRAP" + NL ), 31 }, K_F2, "Wrap lines", 301 ) ) } )
   T( "chk", {|| o:checked := .T. } )
   T( "mi", {|| oEdit:addItem( MenuItem( "&More", oSub, , "More things", 302 ) ) } )
   T( "mi", {|| oEdit:addItem( MenuItem( "Long caption item", {|| 33 }, K_CTRL_F10, , 303 ) ) } )
   T( "mi", {|| oTop:addItem( MenuItem( "&File", oFile, , "File menu", 1 ) ) } )
   T( "mi", {|| oTop:addItem( MenuItem( "&Edit", oEdit, , "Edit menu", 2 ) ) } )
   T( "mi", {|| oTop:addItem( o := MenuItem( "&Help", {|| OutStd( "HELP" + NL ), 3 }, , "Help me", 3 ) ) } )
   V( oFile, { "top", "left", "bottom", "right", "width", "itemCount", "current", "colorSpec" } )
   V( oEdit, { "top", "left", "bottom", "right", "width", "itemCount", "current" } )
   V( oTop, { "row", "left", "right", "itemCount", "current", "colorSpec" } )
   V( oFile:getItem( 3 ), { "data", "enabled", "id", "shortcut", "message" } )
   T( "isPopup", {|| oTop:getItem( 1 ):isPopUp() } )
   T( "isPopup", {|| oTop:getItem( 3 ):isPopUp() } )
   T( "display", {|| oTop:display() } )
   V( oTop, { "current" } )
   Snap()
   T( "select2", {|| oTop:select( 2 ) } )
   T( "display", {|| oTop:display() } )
   V( oTop, { "current" } )
   V( oEdit, { "top", "left", "bottom", "right", "width", "current" } )
   Snap()
   FOR i := 0 TO 25
      OutStd( LTrim( Str( i ) ) + ":" + Show( oTop:hitTest( 0, i ) ) + " " )
   NEXT
   OutStd( Show( oTop:hitTest( 1, 3 ) ) + NL )
   T( "accel altE", {|| oTop:getAccel( K_ALT_E ) } )
   T( "accel e", {|| oTop:getAccel( Asc( "e" ) ) } )
   T( "accel altH", {|| oTop:getAccel( K_ALT_H ) } )
   T( "first", {|| oTop:getFirst() } )
   T( "last", {|| oTop:getLast() } )
   T( "next", {|| oTop:getNext() } )
   T( "prev", {|| oTop:getPrev() } )
   T( "open", {|| oFile:open() } )
   V( oFile, { "top", "left", "bottom", "right", "width", "itemCount", "current" } )
   Snap()
   T( "close", {|| oFile:close() } )
   oFile:top := 1
   oFile:left := 2
   T( "open2", {|| oFile:open() } )
   V( oFile, { "top", "left", "bottom", "right", "width", "current" } )
   T( "isOpen", {|| oFile:isOpen() } )
   Snap()
   T( "pfirst", {|| oFile:getFirst() } )
   T( "plast", {|| oFile:getLast() } )
   T( "pnext", {|| oFile:getNext() } )
   T( "pprev", {|| oFile:getPrev() } )
   T( "psel", {|| oFile:select( 4 ) } )
   T( "display", {|| oFile:display() } )
   V( oFile, { "current" } )
   T( "pnext", {|| oFile:getNext() } )
   T( "pprev", {|| oFile:getPrev() } )
   Snap()
   FOR i := 0 TO 8
      OutStd( LTrim( Str( i ) ) + ":" + Show( oFile:hitTest( i, 2 ) ) + Show( oFile:hitTest( i, ;
            3 ) ) + Show( oFile:hitTest( i, 10 ) ) + Show( oFile:hitTest( i, 16 ) ) + Show( oFile:hitTest( i, ;
            17 ) ) + Show( oFile:hitTest( i, 18 ) ) + " " )
   NEXT
   OutStd( NL )
   T( "paccel x", {|| oFile:getAccel( Asc( "x" ) ) } )
   T( "paccel X", {|| oFile:getAccel( Asc( "X" ) ) } )
   T( "paccel altX", {|| oFile:getAccel( K_ALT_X ) } )
   T( "paccel o", {|| oFile:getAccel( Asc( "o" ) ) } )
   T( "pshort altX", {|| oFile:getShortct( K_ALT_X ) } )
   T( "pshort ctrlN", {|| oFile:getShortct( K_CTRL_N ) } )
   T( "close", {|| oFile:close() } )
   V( oFile, { "current" } )
   T( "isOpen", {|| oFile:isOpen() } )
   Snap()
   oEdit:top := 3
   oEdit:left := 10
   T( "open3", {|| oEdit:open() } )
   V( oEdit, { "top", "left", "bottom", "right", "width", "current" } )
   T( "esel", {|| oEdit:select( 2 ) } )
   T( "display", {|| oEdit:display() } )
   Snap()
   T( "close", {|| oEdit:close() } )
   T( "isShortcut F2", {|| IsShortcut( oTop, K_F2 ) } )
   T( "isShortcut ctrlN", {|| IsShortcut( oTop, K_CTRL_N ) } )
   T( "isShortcut a", {|| IsShortcut( oTop, Asc( "a" ) ) } )
   Snap()
   SetColor( "" )
RETURN

STATIC PROCEDURE TestMenumodal()
   LOCAL oTop, oFile, oEdit, oSub, o, i, n
   SetColor( "W/N,N/W,N/BG,GR+/B,W+/B" )
   CLS
   FOR i := 1 TO 12
      @ i, 0 SAY Replicate( ":", 40 )
   NEXT
   oTop := TopBar( 0, 2, 60 )
   soTop := oTop
   oFile := Popup()
   oFile:addItem( MenuItem( "&New", {|| OutStd( "NEW" + NL ), Snap(), 11 }, K_CTRL_N, "Create", 101 ) )
   oFile:addItem( o := MenuItem( "&Open...", {|| OutStd( "OPEN" + NL ), 12 }, , "Open a file", 102 ) )
   o:enabled := .F.
   oFile:addItem( MenuItem( MENU_SEPARATOR ) )
   oFile:addItem( MenuItem( "E&xit", {|| OutStd( "EXIT" + NL ), 13 }, K_ALT_X, "Leave", 103 ) )
   oSub := Popup()
   oSub:addItem( MenuItem( "&Deep", {|| OutStd( "DEEP" + NL ), Snap(), 21 }, , "deep", 201 ) )
   oSub:addItem( MenuItem( "D&eeper", {|| OutStd( "DEEPER" + NL ), 22 }, , "deeper", 202 ) )
   oEdit := Popup()
   oEdit:addItem( o := MenuItem( "&Wrap", {|| OutStd( "WRAP" + NL ), 31 }, K_F2, "Wrap lines", 301 ) )
   o:checked := .T.
   oEdit:addItem( MenuItem( "&More", oSub, , "More things", 302 ) )
   oEdit:addItem( MenuItem( "Long caption item", {|| 33 }, K_CTRL_F10, , 303 ) )
   oTop:addItem( MenuItem( "&File", oFile, , "File menu", 1 ) )
   oTop:addItem( MenuItem( "&Edit", oEdit, , "Edit menu", 2 ) )
   oTop:addItem( MenuItem( "&Help", {|| OutStd( "HELP" + NL ), 3 }, K_CTRL_Q, "Help me", 3 ) )
   oTop:display()
   SetKey( K_F9, {|| OutStd( "F9 " + ProcName( 2 ) + NL ), Snap() } )
   M( "enter", Chr( K_ENTER ) )
   M( "esc", Chr( K_ESC ) )
   M( "down enter", Chr( K_DOWN ) + Chr( K_ENTER ) )
   M( "F9 esc", Chr( K_F9 ) + Chr( K_ESC ) + Chr( K_ESC ) )
   M( "down down enter", Chr( K_DOWN ) + Chr( K_DOWN ) + Chr( K_ENTER ) )
   M( "right enter", Chr( K_RIGHT ) + Chr( K_ENTER ) )
   M( "right right enter", Chr( K_RIGHT ) + Chr( K_RIGHT ) + Chr( K_ENTER ) )
   M( "left enter", Chr( K_LEFT ) + Chr( K_ENTER ) )
   M( "x", "x" )
   M( "home end", Chr( K_DOWN ) + Chr( K_END ) + Chr( K_HOME ) + Chr( K_ENTER ) )
   M( "space", " " + Chr( K_ESC ) + Chr( K_ESC ) )
   M( "tab", Chr( K_TAB ) + Chr( K_ESC ) + Chr( K_ESC ) )
   M( "ctrlD", Chr( K_CTRL_D ) + Chr( K_ENTER ) )
   M( "n1", Chr( K_ENTER ), 0 )
   M( "n2", Chr( K_ENTER ), 5 )
   M( "n3", Chr( K_ENTER ), 3 )
   M( "esc down", Chr( K_DOWN ) + Chr( K_ESC ) + Chr( K_DOWN ) + Chr( K_ENTER ) )
   SetColor( "" )
RETURN

STATIC PROCEDURE M( cLabel, cKeys, nSel )
   CLEAR TYPEAHEAD
   KEYBOARD cKeys + Chr( K_CTRL_Q ) + "z"
   OutStd( cLabel + NL )
   T( " menumodal", {|| MenuModal( soTop, IIf( nSel == NIL, 1, nSel ), 22, 5, 50, "W+/R" ) } )
   V( soTop, { "current" } )
   OutStd( " left:" )
   DO WHILE NextKey() != 0
      OutStd( " " + LTrim( Str( Inkey() ) ) )
   ENDDO
   OutStd( NL )
   CLEAR TYPEAHEAD
   Snap()
   RETURN
// The value of a block, or the error it raises.
STATIC PROCEDURE T( cLabel, b )
   LOCAL x, e
   BEGIN SEQUENCE
      x := Eval( b )
      OutStd( cLabel + "=" + Show( x ) + NL )
   RECOVER USING e
      OutStd( cLabel + " ERR " + e:subsystem + "/" + LTrim( Str( e:subCode ) ) + " " + e:description + " " + ;
              e:operation + NL )
   END SEQUENCE
RETURN

// An object's variables, by name.
STATIC PROCEDURE V( o, aVars )
   LOCAL i, x, e, c := ""
   FOR i := 1 TO Len( aVars )
      BEGIN SEQUENCE
         x := Eval( &( "{| o | o:" + aVars[ i ] + " }" ), o )
         c += " " + aVars[ i ] + "=" + Show( x )
      RECOVER USING e
         c += " " + aVars[ i ] + "=ERR"
      END SEQUENCE
   NEXT
   OutStd( c + NL )
RETURN

STATIC FUNCTION Show( x )
   LOCAL c := ValType( x ), i, r
   DO CASE
   CASE c == "C"
      r := '"'
      FOR i := 1 TO Len( x )
         IF Asc( SubStr( x, i, 1 ) ) > 126 .OR. Asc( SubStr( x, i, 1 ) ) < 32
            r += "<" + LTrim( Str( Asc( SubStr( x, i, 1 ) ) ) ) + ">"
         ELSE
            r += SubStr( x, i, 1 )
         ENDIF
      NEXT
      RETURN r + '"'
   CASE c == "N"
      RETURN LTrim( Str( x ) )
   CASE c == "L"
      RETURN IIf( x, ".T.", ".F." )
   CASE c == "U"
      RETURN "NIL"
   CASE c == "A"
      r := "{"
      FOR i := 1 TO Len( x )
         r += IIf( i > 1, ",", "" ) + Show( x[ i ] )
      NEXT
      RETURN r + "}"
   CASE c == "O"
      RETURN "<O " + x:ClassName() + ">"
   ENDCASE
RETURN "<" + c + ">"

STATIC PROCEDURE Snap()
   __ScreenDump()
RETURN

// A READ of a browse's GET (@ ... GET ... TBROWSE), a check box and a list box, with the mouse, and a menu with a
// submenu, as Clipper's (checked against CA-Clipper 5.3, screen by screen, the keys typed one at a time): the browse's
// keys, Tab, a click on the browse's cell (to its GET and that cell), on a list's item, on the check box's caption and
// on its box, the menu's accelerator, Down, Right opening the submenu beside its item, Enter choosing in it, PgDn.
#include "inkey.ch"
#include "button.ch"
MEMVAR GetList
PROCEDURE Main()
   LOCAL aData := { "Alpha", "Bravo", "Charlie", "Delta", "Echo", "Foxtrot", "Golf" }, nAt := 1
   LOCAL oBrowse, lM := .F., cL := "Two", xB, oTop, oFile, oSub, nRet := 0
   SET EVENTMASK TO INKEY_ALL
   SetColor( "W/N,N/W,N/BG,GR+/B,W+/B" )
   CLS
   oTop := TopBar( 0, 0, 79 )
   oSub := PopUp()
   oSub:addItem( MenuItem( "&Deep", {|| nRet := 21 }, , "Deep item", 21 ) )
   oSub:addItem( MenuItem( "D&eeper", {|| nRet := 22 }, , "Deeper item", 22 ) )
   oFile := PopUp()
   oFile:addItem( MenuItem( "&Open", {|| nRet := 11 }, , "Open it", 11 ) )
   oFile:addItem( MenuItem( "&More", oSub, , "More things", 12 ) )
   oTop:addItem( MenuItem( "&File", oFile, , "File menu", 1 ) )
   oTop:addItem( MenuItem( "&Help", {|| nRet := 2 }, , "Help", 2 ) )
   oTop:display()
   oBrowse := TBrowseNew()
   oBrowse:addColumn( TBColumnNew( "Name", {|| aData[ nAt ] } ) )
   oBrowse:goTopBlock := {|| nAt := 1 }
   oBrowse:goBottomBlock := {|| nAt := Len( aData ) }
   oBrowse:skipBlock := {| n | Skipper( n, @nAt, Len( aData ) ) }
   @ 2, 2, 8, 20 GET xB TBROWSE oBrowse MESSAGE "Browse it"
   @ 10, 2 GET lM CHECKBOX CAPTION "&Check" MESSAGE "Check it"
   @ 12, 30, 17, 45 GET cL LISTBOX { "One", "Two", "Three", "Four" } CAPTION "&List" MESSAGE "List it"
   READ MENU oTop MSG AT 23, 0, 79 MSG COLOR "W+/R"
   @ 19, 0 SAY "at=" + Str( nAt, 2 ) + " lM=" + IIf( lM, "T", "F" ) + " cL=" + cL + " ret=" + Str( nRet, 3 )
   Inkey( 0 )
RETURN

STATIC FUNCTION Skipper( n, nAt, nLen )
   LOCAL nWas := nAt
   nAt := Max( 1, Min( nLen, nAt + n ) )
RETURN nAt - nWas

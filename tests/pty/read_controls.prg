// A READ of controls' GETs with a menu and a message row, as Clipper's (checked against CA-Clipper 5.3, screen by
// screen, the keys typed one at a time): a GET with a caption, a check box (Space), a radio group (Down), a list box
// with a scroll bar (Down, a first letter), a push button (Enter: its state block), the GETs' messages, Alt with a
// caption's accelerator moving to its GET, a menu's accelerator and its items (Down, Enter: the block run, the message
// row put back), the menu's accelerator of an item without a submenu, a shortcut, PgDn ending the READ; the values.
#include "inkey.ch"
#include "button.ch"
MEMVAR GetList
PROCEDURE Main()
   LOCAL cName := "John      ", lMarried := .T., nColor := 2, cList := "Three", lOk := .F., nPushed := 0
   LOCAL oTop, oFile, lUpd
   SET EVENTMASK TO INKEY_ALL
   SetColor( "W/N,N/W,N/BG,GR+/B,W+/B" )
   CLS
   oTop := TopBar( 0, 0, 79 )
   oFile := PopUp()
   oFile:addItem( MenuItem( "&Clear", {|| cName := Space( 10 ) }, K_CTRL_K, "Clear the name", 11 ) )
   oFile:addItem( MenuItem( "&Info", {|| DevPos( 20, 0 ), DevOut( "info" ) }, , "Show info", 12 ) )
   oTop:addItem( MenuItem( "&File", oFile, , "File menu", 1 ) )
   oTop:addItem( MenuItem( "&Help", {|| DevPos( 21, 0 ), DevOut( "help" ) }, , "Help", 2 ) )
   oTop:display()
   @ 2, 10 GET cName CAPTION "&Name" MESSAGE "Your name"
   @ 4, 10 GET lMarried CHECKBOX CAPTION "&Married" MESSAGE "Are you married?"
   @ 6, 10, 10, 30 GET nColor RADIOGROUP { RadioButto( 7, 12, "&Red" ), RadioButto( 8, 12, "&Green" ), ;
      RadioButto( 9, 12, "&Blue" ) } CAPTION "&Color" MESSAGE "Pick a color"
   @ 6, 45, 12, 60 GET cList LISTBOX { "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight" } ;
      CAPTION "&List" MESSAGE "Pick an item" SCROLLBAR
   @ 14, 10 GET lOk PUSHBUTTON CAPTION "&OK" MESSAGE "Press it" STATE {|| nPushed++ }
   lUpd := ReadModal( GetList, NIL, oTop, 23, 0, 79, "W+/R" )
   @ 16, 0 SAY "name=" + cName + " married=" + IIf( lMarried, "T", "F" ) + " color=" + Str( nColor, 2 ) + ;
      " list=" + cList + " ok=" + IIf( lOk, "T", "F" ) + " pushed=" + Str( nPushed, 2 ) + ;
      " upd=" + IIf( lUpd, "T", "F" )
   @ 17, 0 SAY "lastkey=" + Str( LastKey(), 5 ) + " row=" + Str( Row(), 3 ) + " col=" + Str( Col(), 3 )
   Inkey( 0 )
RETURN

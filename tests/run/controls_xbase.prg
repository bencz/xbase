// Where xbase's controls do better than Clipper 5.3's (docs/terminal.md#controls): a list box takes items with data
// of any type and setData() changes it, scroll() works without a scroll bar, a radio group shows a button inserted,
// styles of other lengths than Clipper's show (Clipper's hangs), ApplyDefau() leaves a pair whose default is no pair
// of SetColor() nor a string (Clipper's fails), MenuModal() returns 0 for an item past the top bar's and runs no
// disabled item; a READ of an empty list whose VALID fails waits for a key (Clipper's loops).
#include "button.ch"
#include "inkey.ch"
#define NL Chr( 10 )
MEMVAR GetList
PROCEDURE Main()
   LOCAL o, oTop, oFile, nValid := 0, xList := 0
   SetColor( "W/N,N/W,,,W+/B" )
   CLS
   o := ListBox( 1, 1, 5, 12 )
   o:addItem( "One", 1 )
   o:addItem( "Two", Date() )
   o:addItem( "Three", { 3 } )
   o:addItem( "Four" )
   o:setData( 4, "four" )
   OutStd( o:itemCount, ValType( o:getData( 1 ) ), ValType( o:getData( 2 ) ), ValType( o:getData( 3 ) ), ;
           o:getData( 4 ), NL )
   OutStd( o:select( "four" ), o:value, o:textValue, NL )
   o:scroll( HTSCROLLUNITINC )
   OutStd( "topItem", o:topItem, NL )
   o := RadioGroup( 7, 1, 11, 20 )
   o:addItem( RadioButto( 8, 3, "&One" ) )
   o:addItem( RadioButto( 9, 3, "&Two" ) )
   o:insItem( 2, RadioButto( 10, 3, "&Ins" ) )
   o:select( 3 )
   o:display()
   OutStd( o:itemCount, o:buffer, o:textValue, NL )
   o := CheckBox( 13, 1, "Short" )
   o:style := "[X]"
   o:display()
   o := PushButton( 14, 1, "Nine" )
   o:style := "<<<<>>>>>"
   o:display()
   OutStd( ApplyDefau( "R/G,B/W", 9, NIL ), ApplyDefau( "R/G,/", .T., "GR+/B" ), NL )
   oTop := TopBar( 0, 0, 40 )
   oTop:addItem( MenuItem( "&File", {|| 1 } ) )
   OutStd( MenuModal( oTop, 5 ), NL )
   oFile := PopUp()
   oFile:addItem( o := MenuItem( "&One", {|| OutStd( "one", NL ) }, , , 11 ) )
   o:enabled := .F.
   oFile:addItem( MenuItem( "&Two", {|| OutStd( "two", NL ) }, , , 12 ) )
   oTop:addItem( MenuItem( "&Edit", oFile ) )
   KEYBOARD { Asc( "o" ), Asc( "t" ) }
   OutStd( MenuModal( oTop, 2 ), NL )
   GetList := {}
   @ 16, 1, 19, 10 GET xList LISTBOX {} VALID nValid++ > 0
   KEYBOARD Chr( K_ENTER )
   READ
   OutStd( "valid", nValid, NL )
RETURN

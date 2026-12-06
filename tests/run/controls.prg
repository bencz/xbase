// Clipper 5.3's controls in text mode, as Clipper's (checked against CA-Clipper 5.3, screen by screen and value by
// value): CheckBox, PushButton, RadioButto, RadioGroup, ListBox (a drop-down one too) and ScrollBar: their variables
// at the start and as methods change them, display() in each state and colors, the focus and state blocks and their
// order, hitTest() over their areas, accelerators, a list's items, selections, search and scrolling, a scroll bar's
// thumb, the values a variable refuses (the class's argument error), the cursor hidden while a control has the focus.
// Where xbase differs: delItem() keeps the scroll bar's total the items' count (Clipper's makes it the count less the
// rows shown).
#define NL Chr( 10 )
#include "button.ch"
#include "box.ch"
#include "inkey.ch"
MEMVAR nF, nS
PROCEDURE Main()
   ErrorBlock( {| e | Break( e ) } )
   TestListscroll()
   TestCheckbox()
   TestPushbutton()
   TestRadiobutton()
   TestRadiogroup()
   TestListbox()
   TestScrollbar()
   TestDetails()
   TestCursors()
   TestShortbars()
RETURN

STATIC PROCEDURE TestListscroll()
   LOCAL o, i, a
   SetColor( "W/N,N/W,,,W+/B" )
   CLS
   o := ListBox( 1, 1, 5, 12 )
   FOR i := 1 TO 9
      a := "Item " + LTrim( Str( i ) )
      T( "add", {|| o:addItem( a ) } )
   NEXT
   T( "vs", {|| o:vScroll := ScrollBar( 2, 4, 12 ) } )
   T( "display", {|| o:display() } )
   Snap()
   CLS
   T( "vs", {|| o:vScroll := ScrollBar( 2, 4, 12 ) } )
   T( "cap", {|| o:caption := "&Cap" } )
   T( "display", {|| o:display() } )
   Snap()
   CLS
   o := ListBox( 1, 1, 6, 12 )
   FOR i := 1 TO 9
      a := "Item " + LTrim( Str( i ) )
      T( "add", {|| o:addItem( a ) } )
   NEXT
   T( "vs", {|| o:vScroll := ScrollBar( 2, 5, 12 ) } )
   T( "display", {|| o:display() } )
   Snap()
   T( "scroll", {|| o:scroll( HTSCROLLUNITINC ) } )
   V( o:vScroll, { "total", "current", "thumbPos" } )
   Snap()
   T( "sel7", {|| o:select( 7 ) } )
   V( o:vScroll, { "total", "current", "thumbPos" } )
   Snap()
   T( "sel1", {|| o:select( 1 ) } )
   V( o:vScroll, { "total", "current", "thumbPos" } )
   Snap()
   SetColor( "" )
RETURN

STATIC PROCEDURE TestCheckbox()
   LOCAL o, o2, i
   PUBLIC nF := 0, nS := 0
   SetColor( "W/N,N/W,,,W+/B" )
   CLS
   o := CheckBox( 2, 3, "&Married" )
   V( o, { "row", "col", "capRow", "capCol", "buffer", "hasFocus", "colorSpec" } )
   o:display()
   T( "rc", {|| Str( Row() ) + Str( Col() ) } )
   o:fBlock := {|| nF++, OutStd( "fblock hasFocus=" + Show( o:hasFocus ) + NL ) }
   o:sBlock := {|| nS++, OutStd( "sblock buffer=" + Show( o:buffer ) + NL ) }
   T( "setFocus", {|| o:setFocus() == o } )
   T( "rc", {|| Str( Row() ) + Str( Col() ) } )
   T( "setFocus2", {|| o:setFocus() == o } )
   T( "select", {|| o:select() == o } )
   T( "rc", {|| Str( Row() ) + Str( Col() ) } )
   Snap()
   T( "select.T.", {|| o:select( .T. ) } )
   T( "select.F.", {|| o:select( .F. ) } )
   T( "select.F.", {|| o:select( .F. ) } )
   T( "select5", {|| o:select( 5 ) } )
   V( o, { "buffer" } )
   T( "killFocus", {|| o:killFocus() == o } )
   T( "killFocus2", {|| o:killFocus() == o } )
   T( "rc", {|| Str( Row() ) + Str( Col() ) } )
   T( "select-nofocus", {|| o:select() } )
   V( o, { "buffer" } )
   Snap()
   FOR i := 0 TO 14
      OutStd( "ht" + LTrim( Str( i ) ) + "=" + Show( o:hitTest( 2, i ) ) + " " )
   NEXT
   OutStd( Show( o:hitTest( 1, 4 ) ) + Show( o:hitTest( 3, 4 ) ) + NL )
   o2 := CheckBox( 5, 3, "No accel" )
   o2:colorSpec := "R/G,B/W,GR+/BG,W+/R"
   o2:display()
   o2:caption := "Last&"
   o2:capRow := 6
   o2:capCol := 1
   o2:display()
   o2:setFocus()
   o2:style := "<YN>"
   o2:select()
   o2:display()
   o2 := CheckBox( 8, 3, "a&b&c" )
   o2:display()
   T( "ht cap", {|| o2:hitTest( 8, 7 ) } )
   T( "ht cap end", {|| o2:hitTest( 8, 11 ) } )
   o2 := CheckBox( 10, 3 )
   o2:display()
   V( o2, { "caption", "capCol", "capRow" } )
   o2 := CheckBox( 11, 3, "&&x" )
   o2:display()
   o2:display()
   o2 := CheckBox( 13, 3, "s" )
   o2:style := ""
   T( "emptystyle", {|| o2:display() } )
   Snap()
   T( "new0", {|| CheckBox() } )
   T( "new1", {|| CheckBox( 1 ) } )
   T( "newC", {|| CheckBox( "1", 2 ) } )
   T( "newcap", {|| CheckBox( 1, 2, 5 ) } )
   T( "asgbuf", {|| o:buffer := .T. } )
   T( "asgrow", {|| o:row := "x" } )
   T( "asgcap", {|| o:caption := 5 } )
   T( "asghas", {|| o:hasFocus := .T. } )
   T( "asgtypeout", {|| o:typeOut := .T. } )
   T( "bitmaps", {|| o:bitmaps } )
   OutStd( "nF=" + Show( nF ) + " nS=" + Show( nS ) + NL )
   SetColor( "" )
RETURN

STATIC PROCEDURE TestPushbutton()
   LOCAL o, o2, i
   PUBLIC nF := 0, nS := 0
   SetColor( "W/N,N/W,,,W+/B" )
   CLS
   o := CheckBox( 1, 1, "x" )
   o:buffer := .T.
   V( o, { "buffer" } )
   o := PushButton( 2, 3, "&Push" )
   o:colorSpec := "R/G,B/W,GR+/BG,W+/R"
   V( o, { "row", "col", "buffer", "hasFocus", "colorSpec", "style", "caption" } )
   o:display()
   o:fBlock := {|| nF++, OutStd( "fblock hasFocus=" + Show( o:hasFocus ) + NL ) }
   o:sBlock := {|| nS++, OutStd( "sblock buffer=" + Show( o:buffer ) + NL ) }
   o2 := PushButton( 3, 3, "&Push" )
   o2:colorSpec := "R/G,B/W,GR+/BG,W+/R"
   o2:display()
   o2:setFocus()
   T( "select", {|| o:select() } )
   V( o, { "buffer" } )
   T( "setFocus", {|| o:setFocus() == o } )
   T( "rc", {|| Str( Row() ) + Str( Col() ) } )
   o:sBlock := {|| nS++, OutStd( "sblock buffer=" + Show( o:buffer ) + NL ), Snap() }
   T( "select", {|| o:select() } )
   V( o, { "buffer" } )
   KEYBOARD " "
   T( "selectspace", {|| o:select( K_SPACE ) } )
   T( "nextkey", {|| NextKey() } )
   o:sBlock := {|| nS++, OutStd( "sblock buffer=" + Show( o:buffer ) + NL ) }
   FOR i := 0 TO 12
      OutStd( "ht" + LTrim( Str( i ) ) + "=" + Show( o:hitTest( 2, i ) ) + " " )
   NEXT
   OutStd( NL )
   o2 := PushButton( 5, 3, "Box &it" )
   o2:style := B_SINGLE
   o2:display()
   FOR i := 4 TO 8
      OutStd( "hb" + LTrim( Str( i ) ) + "=" + Show( o2:hitTest( i, 3 ) ) + Show( o2:hitTest( i, ;
            4 ) ) + Show( o2:hitTest( i, 12 ) ) + Show( o2:hitTest( i, 13 ) ) + " " )
   NEXT
   OutStd( NL )
   o2:setFocus()
   o2 := PushButton( 5, 20, "No delims" )
   o2:style := ""
   o2:display()
   o2 := PushButton( 5, 40 )
   o2:display()
   V( o2, { "caption" } )
   Snap()
   T( "killFocus", {|| o:killFocus() == o } )
   T( "new0", {|| PushButton() } )
   T( "new1", {|| PushButton( 1 ) } )
   T( "asgbuf", {|| o:buffer := .T. } )
   V( o, { "buffer" } )
   T( "asgrow", {|| o:row := "x" } )
   OutStd( "nF=" + Show( nF ) + " nS=" + Show( nS ) + NL )
   Snap()

   SetColor( "" )
RETURN

STATIC PROCEDURE TestRadiobutton()
   LOCAL o, o2, i
   PUBLIC nF := 0, nS := 0
   CLS
   o := RadioButto( 2, 3, "&Alpha" )
   o:colorSpec := "R/G,B/W,GR+/BG,W+/R,N/BG,BG+/R,GR+/B"
   V( o, { "row", "col", "buffer", "hasFocus", "colorSpec", "style", "caption", "capRow", "capCol" } )
   o:display()
   o2 := RadioButto( 3, 3, "&Alpha" )
   o2:colorSpec := "R/G,B/W,GR+/BG,W+/R,N/BG,BG+/R,GR+/B"
   o2:select()
   o2:display()
   o2 := RadioButto( 4, 3, "&Alpha" )
   o2:colorSpec := "R/G,B/W,GR+/BG,W+/R,N/BG,BG+/R,GR+/B"
   o2:setFocus()
   o2 := RadioButto( 5, 3, "&Alpha" )
   o2:colorSpec := "R/G,B/W,GR+/BG,W+/R,N/BG,BG+/R,GR+/B"
   o2:setFocus()
   o2:select()
   T( "isAccel a", {|| o:isAccel( Asc( "a" ) ) } )
   T( "isAccel A", {|| o:isAccel( Asc( "A" ) ) } )
   T( "isAccel altA", {|| o:isAccel( K_ALT_A ) } )
   T( "isAccel l", {|| o:isAccel( Asc( "l" ) ) } )
   T( "isAccel C", {|| o:isAccel( "a" ) } )
   FOR i := 0 TO 14
      OutStd( "ht" + LTrim( Str( i ) ) + "=" + Show( o:hitTest( 2, i ) ) + " " )
   NEXT
   OutStd( NL )
   Snap()
   SetColor( "" )
RETURN

STATIC PROCEDURE TestRadiogroup()
   LOCAL o, o2, i
   PUBLIC nF := 0, nS := 0
   SetColor( "W/N,N/W,,,W+/B" )
   CLS
   o := RadioGroup( 2, 2, 7, 20 )
   o:colorSpec := "N/BG,BG+/R,GR+/B"
   o:caption := "&Group"
   OutStd( "a" + NL )
   T( "fb0", {|| o:fBlock := {|| NIL } } )
   T( "fb1", {|| o:fBlock := {|| nF++, OutStd( "rg fblock" + NL ) } } )
   OutStd( "b" + NL )
   T( "add1", {|| o:addItem( RadioButto( 3, 4, "&One" ) ) } )
   T( "add2", {|| o:addItem( RadioButto( 4, 4, "T&wo" ) ) } )
   T( "add3", {|| o:addItem( RadioButto( 5, 4, "Three" ) ) } )
   V( o, { "buffer", "itemCount", "typeOut" } )
   V( o, { "value" } )
   V( o, { "textValue" } )
   T( "display", {|| o:display() } )
   Snap()
   T( "setFocus", {|| o:setFocus() } )
   V( o, { "buffer", "value", "textValue", "hasFocus" } )
   Snap()
   @ 6, 3 SAY "xxxxxxxxxxxxxxxxxxxxxx"
   T( "display", {|| o:display() } )
   Snap()
   T( "sel2", {|| o:select( 2 ) } )
   V( o, { "buffer", "value", "textValue" } )
   Snap()
   T( "next", {|| o:nextItem() } )
   V( o, { "buffer", "value", "textValue" } )
   T( "next", {|| o:nextItem() } )
   V( o, { "buffer", "value", "textValue" } )
   T( "prev", {|| o:prevItem() } )
   V( o, { "buffer", "value", "textValue" } )
   T( "prev", {|| o:prevItem() } )
   T( "prev", {|| o:prevItem() } )
   V( o, { "buffer", "value", "textValue" } )
   T( "getAccel o", {|| o:getAccel( Asc( "o" ) ) } )
   T( "getAccel W", {|| o:getAccel( Asc( "W" ) ) } )
   T( "getAccel altO", {|| o:getAccel( K_ALT_O ) } )
   T( "getAccel t", {|| o:getAccel( Asc( "t" ) ) } )
   FOR i := 1 TO 8
      OutStd( "hg" + LTrim( Str( i ) ) + "=" + Show( o:hitTest( i, 2 ) ) + Show( o:hitTest( i, ;
            4 ) ) + Show( o:hitTest( i, 8 ) ) + Show( o:hitTest( i, 12 ) ) + Show( o:hitTest( i, ;
            20 ) ) + Show( o:hitTest( i, 21 ) ) + " " )
   NEXT
   OutStd( NL )
   T( "selThree", {|| o:select( "Three" ) } )
   V( o, { "buffer", "value", "textValue" } )
   T( "sel9", {|| o:select( 9 ) } )
   V( o, { "buffer", "value", "textValue" } )
   T( "sel0", {|| o:select( 0 ) } )
   V( o, { "buffer", "value", "textValue" } )
   T( "kill", {|| o:killFocus() } )
   V( o, { "buffer", "value", "textValue", "hasFocus" } )
   Snap()
   T( "setStyle", {|| o:setStyle( "<X->" ) } )
   T( "setColor", {|| o:setColor( "W/R,W/B,W/G,W/BG,R/W,G/W,B/W" ) } )
   T( "display", {|| o:display() } )
   V( o:getItem( 1 ), { "style", "colorSpec" } )
   T( "getItem9", {|| o:getItem( 9 ) } )
   SetColor( "" )
RETURN

STATIC PROCEDURE TestListbox()
   LOCAL o, o2, i, a
   PUBLIC nF := 0, nS := 0
   SetColor( "W/N,N/W,,,W+/B" )
   CLS
   @ 0, 0 SAY Replicate( ".", 80 )
   FOR i := 1 TO 12
      @ i, 0 SAY Replicate( ".", 30 )
   NEXT
   o := ListBox( 2, 2, 7, 14 )
   T( "cs", {|| o:colorSpec := "W/R,W/B,W/G,GR+/BG,N/BG,BG+/R,GR+/B" } )
   T( "cap", {|| o:caption := "&List" } )
   T( "fb", {|| o:fBlock := {|| nF++, OutStd( "fblock hasFocus=" + Show( o:hasFocus ) + NL ) } } )
   T( "sb", {|| o:sBlock := {|| nS++, OutStd( "sblock buffer=" + Show( o:buffer ) + NL ) } } )
   V( o, { "buffer", "value", "textValue", "itemCount", "typeOut", "topItem", "capRow", "capCol" } )
   Snap()
   FOR i := 1 TO 8
      a := "Item " + LTrim( Str( i ) )
      T( "add", {|| o:addItem( a, "d" + LTrim( Str( i ) ) ) } )
   NEXT
   V( o, { "buffer", "value", "textValue", "itemCount", "typeOut", "topItem" } )
   T( "display1", {|| o:display() } )
   Snap()
   T( "setFocus", {|| o:setFocus() } )
   V( o, { "buffer", "value", "textValue", "topItem", "hasFocus" } )
   Snap()
   T( "sel3", {|| o:select( 3 ) } )
   V( o, { "buffer", "value", "textValue", "topItem" } )
   Snap()
   T( "next", {|| o:nextItem() } )
   T( "next", {|| o:nextItem() } )
   T( "next", {|| o:nextItem() } )
   T( "next", {|| o:nextItem() } )
   V( o, { "buffer", "value", "textValue", "topItem" } )
   Snap()
   T( "next", {|| o:nextItem() } )
   T( "next", {|| o:nextItem() } )
   T( "next", {|| o:nextItem() } )
   V( o, { "buffer", "value", "textValue", "topItem" } )
   T( "prev", {|| o:prevItem() } )
   V( o, { "buffer", "value", "textValue", "topItem" } )
   T( "sel1", {|| o:select( 1 ) } )
   V( o, { "buffer", "value", "textValue", "topItem" } )
   Snap()
   T( "prev", {|| o:prevItem() } )
   V( o, { "buffer", "value", "textValue", "topItem" } )
   T( "selItem 5", {|| o:select( "Item 5" ) } )
   V( o, { "buffer", "value", "textValue", "topItem" } )
   T( "sel0", {|| o:select( 0 ) } )
   V( o, { "buffer", "value", "textValue", "topItem" } )
   T( "sel99", {|| o:select( 99 ) } )
   V( o, { "buffer", "value", "textValue", "topItem" } )
   FOR i := 1 TO 8
      OutStd( "ht" + LTrim( Str( i ) ) + "=" + Show( o:hitTest( i, 1 ) ) + Show( o:hitTest( i, ;
            2 ) ) + Show( o:hitTest( i, 3 ) ) + Show( o:hitTest( i, 13 ) ) + Show( o:hitTest( i, ;
            14 ) ) + Show( o:hitTest( i, 15 ) ) + " " )
   NEXT
   OutStd( NL )
   T( "find Item 2", {|| o:findText( "Item 2" ) } )
   T( "find item 2", {|| o:findText( "item 2" ) } )
   T( "find item 2 nocase", {|| o:findText( "item 2", 1, .F. ) } )
   T( "find Item", {|| o:findText( "Item" ) } )
   T( "find Item from 4", {|| o:findText( "Item", 4 ) } )
   T( "find Item exact", {|| o:findText( "Item", 1, .T., .T. ) } )
   T( "find I", {|| o:findText( "I", 9 ) } )
   T( "getData3", {|| o:getData( 3 ) } )
   T( "getItem3", {|| o:getItem( 3 ) } )
   T( "getText3", {|| o:getText( 3 ) } )
   T( "getText9", {|| o:getText( 9 ) } )
   T( "setText", {|| o:setText( 3, "Third" ) } )
   T( "setData", {|| o:setData( 3, "d3" ) } )
   T( "setItem", {|| o:setItem( 4, { "Fourth", "d4" } ) } )
   T( "ins", {|| o:insItem( 1, "First", "d0" ) } )
   V( o, { "buffer", "value", "textValue", "topItem", "itemCount" } )
   T( "display", {|| o:display() } )
   Snap()
   T( "del", {|| o:delItem( 9 ) } )
   V( o, { "buffer", "value", "textValue", "topItem", "itemCount" } )
   V( o, { "buffer", "value", "textValue", "topItem" } )
   V( o, { "buffer", "value", "textValue", "topItem" } )
   V( o, { "buffer", "value", "textValue", "topItem" } )
   Snap()
   T( "kill", {|| o:killFocus() } )
   Snap()
   T( "vs", {|| o:vScroll := ScrollBar( 3, 6, 14, NIL, SCROLL_VERTICAL ) } )
   T( "display", {|| o:display() } )
   V( o:vScroll, { "start", "end", "offset", "total", "current", "thumbPos", "barLength" } )
   Snap()
   OutStd( "nF=" + Show( nF ) + " nS=" + Show( nS ) + NL )
   SetColor( "" )
RETURN

STATIC PROCEDURE TestScrollbar()
   LOCAL o, i, a
   PUBLIC nS := 0
   SetColor( "W/N,N/W,,,W+/B" )
   CLS
   o := ScrollBar( 2, 11, 40, {|| nS++, OutStd( "sblock" + NL ) } )
   T( "cs", {|| o:colorSpec := "W/R,GR+/B" } )
   T( "display", {|| o:display() } )
   V( o, { "start", "end", "offset", "total", "current", "thumbPos", "barLength", "orient" } )
   FOR i := 1 TO 12
      OutStd( "ht" + LTrim( Str( i ) ) + "=" + Show( o:hitTest( i, 40 ) ) + " " )
   NEXT
   OutStd( Show( o:hitTest( 5, 39 ) ) + Show( o:hitTest( 5, 41 ) ) + NL )
   T( "total", {|| o:total := 20 } )
   T( "current", {|| o:current := 10 } )
   V( o, { "total", "current", "thumbPos", "barLength" } )
   T( "update", {|| o:update() } )
   V( o, { "total", "current", "thumbPos", "barLength" } )
   T( "display", {|| o:display() } )
   V( o, { "total", "current", "thumbPos", "barLength" } )
   Snap()
   FOR i := 1 TO 21
      o:current := i
      o:update()
      OutStd( LTrim( Str( i ) ) + ":" + LTrim( Str( o:thumbPos ) ) + " " )
   NEXT
   OutStd( NL )
   o:total := 3
   FOR i := 1 TO 4
      o:current := i
      o:update()
      OutStd( LTrim( Str( i ) ) + ":" + LTrim( Str( o:thumbPos ) ) + " " )
   NEXT
   OutStd( NL )
   o:total := 100
   FOR i := 1 TO 100 STEP 9
      o:current := i
      o:update()
      OutStd( LTrim( Str( i ) ) + ":" + LTrim( Str( o:thumbPos ) ) + " " )
   NEXT
   OutStd( NL )
   T( "thumbPos", {|| o:thumbPos := 5 } )
   V( o, { "total", "current", "thumbPos", "barLength" } )
   T( "update", {|| o:update() } )
   V( o, { "total", "current", "thumbPos", "barLength" } )
   Snap()
   o := ScrollBar( 5, 30, 20, NIL, SCROLL_HORIZONTAL )
   T( "display", {|| o:display() } )
   V( o, { "start", "end", "offset", "total", "current", "thumbPos", "barLength", "orient", "colorSpec" } )
   FOR i := 4 TO 31
      OutStd( LTrim( Str( i ) ) + ":" + Show( o:hitTest( 20, i ) ) + " " )
   NEXT
   OutStd( NL )
   T( "start", {|| o:start := 10 } )
   V( o, { "start", "end", "barLength", "thumbPos" } )
   T( "end", {|| o:end := 15 } )
   V( o, { "start", "end", "barLength", "thumbPos" } )
   T( "display", {|| o:display() } )
   T( "style", {|| o:style := "<.#>" } )
   T( "display", {|| o:display() } )
   Snap()
   T( "new0", {|| ScrollBar() } )
   T( "new3", {|| ScrollBar( 1, 2, 3 ) } )
   T( "newstr", {|| ScrollBar( "1", 2, 3 ) } )
   T( "new3o", {|| ScrollBar( 1, 2, 3, NIL, 3 ) } )
   OutStd( "nS=" + Show( nS ) + NL )

   CLS
   o := ListBox( 2, 2, 7, 14, .T. )
   T( "cs", {|| o:colorSpec := "W/R,W/B,W/G,GR+/BG,N/BG,BG+/R,GR+/B,R/W" } )
   T( "cap", {|| o:caption := "Long &caption" } )
   V( o, { "capRow", "capCol", "isOpen", "dropDown", "topItem" } )
   FOR i := 1 TO 8
      a := "Item " + LTrim( Str( i ) )
      T( "add", {|| o:addItem( a ) } )
   NEXT
   V( o, { "buffer", "value", "textValue", "itemCount", "typeOut", "topItem" } )
   T( "display", {|| o:display() } )
   Snap()
   T( "sel5", {|| o:select( 5 ) } )
   V( o, { "buffer", "value", "textValue", "topItem", "isOpen" } )
   Snap()
   T( "open", {|| o:open() } )
   V( o, { "buffer", "value", "textValue", "topItem", "isOpen" } )
   Snap()
   T( "setFocus", {|| o:setFocus() } )
   Snap()
   FOR i := 1 TO 9
      OutStd( "ht" + LTrim( Str( i ) ) + "=" + Show( o:hitTest( i, 0 ) ) + Show( o:hitTest( i, ;
            2 ) ) + Show( o:hitTest( i, 3 ) ) + Show( o:hitTest( i, 13 ) ) + Show( o:hitTest( i, ;
            14 ) ) + Show( o:hitTest( i, 15 ) ) + " " )
   NEXT
   OutStd( NL )
   T( "next", {|| o:nextItem() } )
   T( "next", {|| o:nextItem() } )
   V( o, { "buffer", "value", "textValue", "topItem", "isOpen" } )
   Snap()
   T( "close", {|| o:close() } )
   V( o, { "buffer", "value", "textValue", "topItem", "isOpen" } )
   Snap()
   T( "display", {|| o:display() } )
   Snap()
   T( "sel d", {|| o:select( "Item 2" ) } )
   V( o, { "buffer", "value", "textValue", "topItem", "isOpen" } )
   V( o, { "buffer", "value", "textValue", "topItem", "isOpen" } )
   T( "killFocus", {|| o:killFocus() } )
   Snap()
   T( "caprow", {|| o:capRow := 10 } )
   T( "capcol", {|| o:capCol := 20 } )
   T( "display", {|| o:display() } )
   Snap()
   SetColor( "" )
RETURN

STATIC PROCEDURE TestDetails()
   LOCAL o, i, a
   SetColor( "W/N,N/W,,,W+/B" )
   CLS
   o := CheckBox( 1, 1, "Chk" )
   T( "sb", {|| o:sBlock := {|| OutStd( "cb sblock" + NL ), Snap() } } )
   T( "fb", {|| o:fBlock := {|| OutStd( "cb fblock" + NL ), Snap() } } )
   T( "setFocus", {|| o:setFocus() } )
   T( "select", {|| o:select() } )
   T( "message", {|| o:message := NIL } )
   T( "message5", {|| o:message := 5 } )
   T( "cargo", {|| o:cargo := 5 } )
   T( "fb5", {|| o:fBlock := 5 } )
   T( "style5", {|| o:style := 5 } )
   T( "colorSpec5", {|| o:colorSpec := 5 } )
   T( "colorSpec1", {|| o:colorSpec := "W/R" } )
   V( o, { "colorSpec" } )
   T( "capRowC", {|| o:capRow := "1" } )
   T( "bitmaps", {|| o:bitmaps := "x" } )
   CLS
   o := RadioGroup( 1, 1, 6, 20 )
   T( "add", {|| o:addItem( RadioButto( 2, 2, "&One" ) ) } )
   T( "add", {|| o:addItem( RadioButto( 3, 2, "T&wo" ) ) } )
   T( "add", {|| o:addItem( RadioButto( 4, 2, "Two" ) ) } )
   T( "next", {|| o:nextItem() } )
   V( o, { "buffer", "value", "textValue" } )
   T( "sel T&wo", {|| o:select( "T&wo" ) } )
   V( o, { "buffer", "value", "textValue" } )
   T( "sel Two", {|| o:select( "Two" ) } )
   V( o, { "buffer", "value", "textValue" } )
   T( "sel xx", {|| o:select( "xx" ) } )
   V( o, { "buffer", "value", "textValue" } )
   T( "buf", {|| o:buffer := 1 } )
   V( o, { "buffer", "value", "textValue" } )
   T( "bufC", {|| o:buffer := "x" } )
   V( o, { "buffer", "value", "textValue" } )
   T( "top", {|| o:top := "x" } )
   T( "itemCount", {|| o:itemCount := 7 } )
   V( o, { "itemCount" } )
   o := RadioGroup( 1, 1, 6, 20 )
   T( "add", {|| o:addItem( RadioButto( 2, 2, "&One" ) ) } )
   T( "add", {|| o:addItem( RadioButto( 3, 2, "T&wo" ) ) } )
   T( "prev", {|| o:prevItem() } )
   V( o, { "buffer", "value", "textValue" } )
   o := RadioButto( 8, 2, "&One" )
   T( "rbsb", {|| o:sBlock := {|| OutStd( "rb sblock" + NL ) } } )
   T( "rbsel", {|| o:select() } )
   T( "rbsel.T.", {|| o:select( .T. ) } )
   V( o, { "buffer" } )

   CLS
   o := ListBox( 1, 1, 6, 12, .T. )
   FOR i := 1 TO 6
      a := "Item " + LTrim( Str( i ) )
      T( "add", {|| o:addItem( a ) } )
   NEXT
   V( o, { "buffer", "value", "textValue" } )
   T( "sel Item 3", {|| o:select( "Item 3" ) } )
   V( o, { "buffer", "value", "textValue" } )
   T( "sel Item 4", {|| o:select( "Item 4" ) } )
   V( o, { "buffer", "value", "textValue" } )
   T( "sel99", {|| o:select( 99 ) } )
   V( o, { "buffer", "value", "textValue" } )
   T( "sel2", {|| o:select( 2 ) } )
   T( "sel-1", {|| o:select( -1 ) } )
   V( o, { "buffer", "value", "textValue" } )
   T( "display", {|| o:display() } )
   FOR i := 0 TO 13
      OutStd( LTrim( Str( i ) ) + ":" + Show( o:hitTest( 1, i ) ) + " " )
   NEXT
   OutStd( Show( o:hitTest( 2, 3 ) ) + NL )
   Snap()
   T( "bufasg", {|| o:buffer := 4 } )
   V( o, { "buffer", "value", "textValue" } )
   T( "csasg7", {|| o:colorSpec := "W/R,W/B,W/G,GR+/BG,N/BG,BG+/R,GR+/B" } )
   T( "csasg9", {|| o:colorSpec := "W/R,W/B,W/G,GR+/BG,N/BG,BG+/R,GR+/B,R/W,W/W" } )
   T( "csasg8", {|| o:colorSpec := "W/R,W/B,W/G,GR+/BG,N/BG,BG+/R,GR+/B,R/W" } )
   V( o, { "colorSpec" } )

   CLS
   o := ListBox( 1, 1, 5, 12 )
   T( "next0", {|| o:nextItem() } )
   T( "sb", {|| o:sBlock := {|| OutStd( "lb sblock" + NL ), Snap() } } )
   FOR i := 1 TO 9
      a := "Item " + LTrim( Str( i ) )
      T( "add", {|| o:addItem( a ) } )
   NEXT
   T( "next", {|| o:nextItem() } )
   V( o, { "buffer", "value", "textValue", "topItem" } )
   T( "prev", {|| o:prevItem() } )
   V( o, { "buffer", "value", "textValue", "topItem" } )
   T( "vs", {|| o:vScroll := ScrollBar( 2, 4, 12 ) } )
   T( "scroll", {|| o:scroll( HTSCROLLUNITINC ) } )
   V( o, { "buffer", "topItem" } )
   V( o:vScroll, { "total", "current", "thumbPos" } )
   Snap()
   T( "scrollb", {|| o:scroll( HTSCROLLBLOCKINC ) } )
   V( o, { "buffer", "topItem" } )
   T( "scrollb", {|| o:scroll( HTSCROLLBLOCKINC ) } )
   V( o, { "buffer", "topItem" } )
   V( o:vScroll, { "total", "current", "thumbPos" } )
   T( "scrolld", {|| o:scroll( HTSCROLLBLOCKDEC ) } )
   V( o, { "buffer", "topItem" } )
   V( o:vScroll, { "total", "current", "thumbPos" } )
   T( "sel9", {|| o:select( 9 ) } )
   V( o:vScroll, { "total", "current", "thumbPos" } )
   T( "del9", {|| o:delItem( 9 ) } )
   V( o, { "buffer", "value", "textValue", "topItem", "itemCount" } )
   V( o:vScroll, { "total", "current", "thumbPos" } )
   T( "display", {|| o:display() } )
   Snap()
   FOR i := 0 TO 6
      OutStd( LTrim( Str( i ) ) + ":" + Show( o:hitTest( i, 12 ) ) + Show( o:hitTest( i, 5 ) ) + " " )
   NEXT
   OutStd( NL )

   CLS
   o := PushButton( 1, 1, "Push" )
   T( "sb", {|| o:sBlock := {|| OutStd( "pb sblock" + NL ), Snap() } } )
   T( "fb", {|| o:fBlock := {|| OutStd( "pb fblock" + NL ), Snap() } } )
   T( "setFocus", {|| o:setFocus() } )
   T( "select", {|| o:select() } )
   T( "killFocus", {|| o:killFocus() } )
   Snap()
   SetColor( "" )
RETURN

STATIC PROCEDURE TestCursors()
   LOCAL o
   CLS
   T( "start", {|| SetCursor() } )
   o := CheckBox( 1, 1, "x" )
   o:display()
   T( "cb display", {|| SetCursor() } )
   o:setFocus()
   T( "cb focus", {|| SetCursor() } )
   o:killFocus()
   T( "cb kill", {|| SetCursor() } )
   SetCursor( 2 )
   o:setFocus()
   T( "cb focus2", {|| SetCursor() } )
   o:killFocus()
   T( "cb kill2", {|| SetCursor() } )
   SetCursor( 1 )
   o := ListBox( 3, 1, 8, 10 )
   o:addItem( "a" )
   o:display()
   T( "lb display", {|| SetCursor() } )
   o:setFocus()
   T( "lb focus", {|| SetCursor() } )
   o:killFocus()
   T( "lb kill", {|| SetCursor() } )
   o := RadioGroup( 10, 1, 14, 20 )
   o:addItem( RadioButto( 11, 2, "r" ) )
   o:display()
   T( "rg display", {|| SetCursor() } )
   o:setFocus()
   T( "rg focus", {|| SetCursor() } )
   o:killFocus()
   T( "rg kill", {|| SetCursor() } )
   o := PushButton( 16, 1, "p" )
   o:display()
   T( "pb display", {|| SetCursor() } )
   o:setFocus()
   T( "pb focus", {|| SetCursor() } )
   o:killFocus()
   T( "pb kill", {|| SetCursor() } )
   o := ListBox( 3, 30, 8, 40, .T. )
   o:addItem( "a" )
   o:display()
   T( "dd display", {|| SetCursor() } )
   o:open()
   T( "dd open", {|| SetCursor() } )
   o:close()
   T( "dd close", {|| SetCursor() } )
   o := TopBar( 0, 0, 79 )
   o:display()
   T( "tb display", {|| SetCursor() } )
   SetColor( "" )
RETURN

STATIC PROCEDURE TestShortbars()
   LOCAL o
   CLS
   o := ScrollBar( 2, 4, 10 )
   T( "d1", {|| o:display() } )
   V( o, { "barLength", "thumbPos" } )
   o := ScrollBar( 2, 3, 12 )
   T( "d0", {|| o:display() } )
   V( o, { "barLength", "thumbPos" } )
   o := ScrollBar( 2, 5, 14 )
   T( "d2", {|| o:display() } )
   o := ScrollBar( 1, 20, 16, NIL, 2 )
   o:total := 3
   o:current := 2
   T( "h", {|| o:display() } )
   V( o, { "barLength", "thumbPos" } )
   Snap()
   SetColor( "" )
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

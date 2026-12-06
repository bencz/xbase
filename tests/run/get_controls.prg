// The GETs of Clipper 5.3's controls and GETs' captions, as Clipper's (checked against CA-Clipper 5.3): _CheckBox_(),
// _PushButt_(), _ListBox_() (items as texts or arrays, its caption to its left, a scroll bar) and _RadioGrp_() at the
// cursor, the @ ... GET ... CHECKBOX, RADIOGROUP, LISTBOX (DROPDOWN, SCROLLBAR) and PUSHBUTTON forms, a GET's CAPTION
// (where it shows, its colors, hitTest()), __CapLength(), a Get's colors from GetNew() and from @ ... GET.
#define NL Chr( 10 )
#include "button.ch"
#include "box.ch"
#include "inkey.ch"
MEMVAR GetList
PROCEDURE Main()
   ErrorBlock( {| e | Break( e ) } )
   TestCreation()
   TestCaptions()
   TestGetcolors()
   TestCaprows()
   TestDefcolor()
RETURN

STATIC PROCEDURE TestCreation()
   LOCAL o, g, lM := .T., nC := 2, cC := "Green", nL := 3, cL := "Four", lB := .F., aRb
   SetColor( "W/N,N/W,N/BG,GR+/B,W+/B" )
   CLS
   SetPos( 1, 3 )
   T( "cb", {|| o := _CheckBox_( .T., "&Married", "msg", NIL, {|| NIL }, NIL, NIL, NIL ) } )
   V( o, { "row", "col", "buffer", "caption", "capRow", "capCol", "message", "colorSpec", "fBlock", "sBlock" } )
   SetPos( 2, 3 )
   T( "cb2", {|| o := _CheckBox_( "x", NIL, NIL, "R/G,B/W,GR+/BG,W+/R", NIL, NIL, "<YN>" ) } )
   V( o, { "row", "col", "buffer", "caption", "capRow", "capCol", "message", "colorSpec", "style" } )
   SetPos( 3, 5 )
   T( "pb", {|| o := _PushButt_( "&OK", "msg", NIL, NIL, NIL, "[]" ) } )
   V( o, { "row", "col", "buffer", "caption", "message", "colorSpec", "style", "sizeX", "sizeY", "capXOff", "bitmap" } )
   SetPos( 4, 5 )
   T( "lb", {|| o := _ListBox_( 4, 5, 9, 20, 3, { "One", "Two", "Three", "Four", "Five", "Six" }, "&List", "msg", ;
         NIL, NIL, NIL, .F., .F. ) } )
   V( o, { "top", "left", "bottom", "right", "buffer", "value", "textValue", "caption", "capRow", "capCol", ;
         "message", "itemCount", "topItem", "dropDown", "vScroll", "colorSpec" } )
   T( "lb2", {|| o := _ListBox_( 4, 25, 9, 40, "Four", { { "One", "1" }, { "Two", "2" }, "Three", { "Four" } }, ;
         "Long &caption", NIL, NIL, NIL, NIL, .T., .T. ) } )
   V( o, { "top", "left", "bottom", "right", "buffer", "value", "textValue", "caption", "capRow", "capCol", ;
         "itemCount", "topItem", "dropDown", "vScroll" } )
   T( "lb2data", {|| o:getItem( 1 ) } )
   T( "lb2data4", {|| o:getItem( 4 ) } )
   T( "lb3", {|| o := _ListBox_( 4, 45, 9, 60, NIL, { "One", "Two" }, NIL, NIL, NIL, NIL, NIL, .F., .T. ) } )
   V( o, { "buffer", "value", "textValue", "itemCount", "topItem", "vScroll" } )
   IF o:vScroll != NIL
      V( o:vScroll, { "start", "end", "offset", "orient", "total", "current" } )
   ENDIF
   aRb := { RadioButto( 12, 4, "&Red" ), RadioButto( 13, 4, "&Green" ), RadioButto( 14, 4, "&Blue" ) }
   T( "rg", {|| o := _RadioGrp_( 11, 2, 15, 20, 2, aRb, "&Color", "msg", NIL, NIL, NIL ) } )
   V( o, { "top", "left", "bottom", "right", "buffer", "value", "textValue", "caption", "capRow", "capCol", ;
         "message", "itemCount", "colorSpec" } )
   aRb := { RadioButto( 12, 24, "&Red" ), RadioButto( 13, 24, "&Green" ), RadioButto( 14, 24, "&Blue" ) }
   T( "rg2", {|| o := _RadioGrp_( 11, 22, 15, 40, "Green", aRb, NIL, NIL, NIL, NIL, "<X->" ) } )
   V( o, { "buffer", "value", "textValue", "caption", "capRow", "capCol", "itemCount", "colorSpec" } )
   V( o:getItem( 1 ), { "style", "buffer" } )
   Snap()
   CLS
   GetList := {}
   @ 1, 3 GET lM CHECKBOX CAPTION "&Married" MESSAGE "Married?"
   g := ATail( GetList )
   V( g, { "row", "col", "name", "buffer", "type", "caption", "capRow", "capCol", "message", "reader", "picture", ;
         "hasFocus" } )
   V( g:control, { "row", "col", "buffer", "caption", "capRow", "capCol", "message" } )
   @ 3, 3, 7, 20 GET nC RADIOGROUP { RadioButto( 4, 5, "&Red" ), RadioButto( 5, 5, "&Green" ), RadioButto( 6, 5, ;
         "&Blue" ) } CAPTION "&Color"
   g := ATail( GetList )
   V( g, { "row", "col", "name", "buffer", "type", "caption", "message" } )
   V( g:control, { "buffer", "value", "textValue", "capRow", "capCol" } )
   @ 3, 30, 8, 45 GET cL LISTBOX { "One", "Two", "Three", "Four", "Five", "Six" } CAPTION "&List" SCROLLBAR
   g := ATail( GetList )
   V( g, { "row", "col", "name", "buffer", "type", "caption" } )
   V( g:control, { "buffer", "value", "textValue", "capRow", "capCol", "topItem" } )
   @ 10, 3 GET lB PUSHBUTTON CAPTION "&OK" STYLE "[]"
   g := ATail( GetList )
   V( g, { "row", "col", "name", "buffer", "type", "caption" } )
   V( g:control, { "row", "col", "buffer", "style" } )
   @ 12, 3 SAY "Name" GET cC CAPTION "&Name:"
   g := ATail( GetList )
   V( g, { "row", "col", "name", "buffer", "caption", "capRow", "capCol" } )
   T( "ht", {|| Str( g:hitTest( 12, 8 ) ) + Str( g:hitTest( 12, 2 ) ) + Str( g:hitTest( 12, ;
         0 ) ) + Str( g:hitTest( 12, 9 ) ) + Str( g:hitTest( 12, 14 ) ) + Str( g:hitTest( 12, 15 ) ) } )
   T( "caplen", {|| __CapLength( "&Name:" ) } )
   Snap()
   SetColor( "" )
RETURN

STATIC PROCEDURE TestCaptions()
   LOCAL g, cC := "Green", n := 5, cL := "Two", lM := .F.
   SetColor( "W/N,N/W,N/BG,GR+/B,W+/B" )
   CLS
   GetList := {}
   T( "caplen1", {|| __CapLength( '"&Name:"' ) } )
   T( "caplen2", {|| __CapLength( "Name" ) } )
   T( "caplen3", {|| __CapLength( "" ) } )
   T( "caplen4", {|| __CapLength( "a&&b" ) } )
   @ 2, 20 GET cC CAPTION "&Name:"
   g := ATail( GetList )
   V( g, { "row", "col", "caption", "capRow", "capCol" } )
   @ 4, 20 GET n CAPTION "Number"
   g := ATail( GetList )
   V( g, { "row", "col", "caption", "capRow", "capCol" } )
   T( "display", {|| g:display() } )
   g:capCol := 5
   g:capRow := 6
   T( "display2", {|| g:display() } )
   T( "setfocus", {|| g:setFocus() } )
   T( "display3", {|| g:display() } )
   Snap()
   T( "killfocus", {|| g:killFocus() } )
   T( "ht", {|| Str( g:hitTest( 6, 5 ) ) + Str( g:hitTest( 6, 10 ) ) + Str( g:hitTest( 6, ;
         11 ) ) + Str( g:hitTest( 4, 20 ) ) + Str( g:hitTest( 4, 29 ) ) + Str( g:hitTest( 4, ;
         30 ) ) + Str( g:hitTest( 4, 19 ) ) } )
   @ 8, 30, 14, 45 GET cL LISTBOX { "One", "Two", "Three", "Four", "Five", "Six" } CAPTION "&Drop" DROPDOWN SCROLLBAR
   g := ATail( GetList )
   V( g:control, { "buffer", "value", "capRow", "capCol", "topItem", "isOpen" } )
   V( g:control:vScroll, { "start", "end", "offset" } )
   T( "ht g", {|| Str( g:hitTest( 8, 30 ) ) + Str( g:hitTest( 8, 45 ) ) + Str( g:hitTest( 8, ;
         25 ) ) + Str( g:hitTest( 9, 30 ) ) } )
   @ 16, 3 GET lM CHECKBOX CAPTION "&Check"
   g := ATail( GetList )
   T( "ht c", {|| Str( g:hitTest( 16, 3 ) ) + Str( g:hitTest( 16, 8 ) ) + Str( g:hitTest( 16, 20 ) ) } )
   T( "gdisplay", {|| g:display() } )
   T( "gsetfocus", {|| g:setFocus() } )
   V( g, { "hasFocus", "buffer", "pos", "type" } )
   Snap()
   T( "gkill", {|| g:killFocus() } )
   Snap()
   SetColor( "" )
RETURN

STATIC PROCEDURE TestGetcolors()
   LOCAL g, cC := "Green"
   SetColor( "W/N,N/W,N/BG,GR+/B,W+/B" )
   CLS
   GetList := {}
   @ 2, 20 GET cC CAPTION "&Name:"
   g := ATail( GetList )
   V( g, { "colorSpec" } )
   g:colorSpec := "R/G,B/W,GR+/BG,W+/R"
   g:display()
   SetColor( "" )
   g := GetNew( 4, 20, {|| "x" }, "x" )
   V( g, { "colorSpec" } )
   SetColor( "W/N,N/W,N/BG,GR+/B,W+/B" )
   SET INTENSITY OFF
   @ 6, 20 GET cC CAPTION "&Name:"
   SET INTENSITY ON
   Snap()
   SetColor( "" )
RETURN

STATIC PROCEDURE TestCaprows()
   LOCAL g, x := "abc", a := { "q" }
   CLS
   GetList := {}
   @ 1, 5 GET x
   V( ATail( GetList ), { "caption", "capRow", "capCol" } )
   @ 2, 5 GET a[ 1 ]
   V( ATail( GetList ), { "caption", "capRow", "capCol" } )
   @ 3, 5 SAY "x" GET x
   V( ATail( GetList ), { "caption", "capRow", "capCol" } )
   @ 4, 5 GET x CAPTION x
   V( ATail( GetList ), { "caption", "capRow", "capCol" } )
   SetColor( "" )
RETURN

STATIC PROCEDURE TestDefcolor()
   T( "start", {|| IsDefColor() } )
   T( "getnew", {|| GetNew( 1, 1, {|| "x" }, "x" ):colorSpec } )
   SetColor( "" )
   T( "empty", {|| IsDefColor() } )
   T( "getnew", {|| GetNew( 1, 1, {|| "x" }, "x" ):colorSpec } )
   SetColor( "W/N,N/W,N/N,N/N,N/W" )
   T( "same", {|| IsDefColor() } )
   T( "getnew", {|| GetNew( 1, 1, {|| "x" }, "x" ):colorSpec } )
   SetColor( "W/N" )
   T( "wn", {|| IsDefColor() } )
   SetColor( "R/G" )
   T( "rg", {|| IsDefColor() } )
   T( "getnew", {|| GetNew( 1, 1, {|| "x" }, "x" ):colorSpec } )
   SetColor( "W/N,N/W,N/N,N/N,N/W" )
   T( "back", {|| IsDefColor() } )
   T( "cb", {|| CheckBox( 1, 1 ):colorSpec } )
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

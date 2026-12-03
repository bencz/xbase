// TBrowse and TBColumn, as Clipper's (checked against CA-Clipper 5.3, screen by screen): the layout (the columns in the
// middle, their widths, headings and footings of several lines, the separator rows, the column separators, a border),
// the cells (a number on the right, a logical in the middle, a width given, a picture), the colors (colorSpec,
// defColor, colorBlock, the selected cell), freeze and the pans, the moves (up, down, pages, the top and the bottom,
// moves asked before a stabilize, hitTop and hitBottom, few rows), rows past the data, TBrowseDB on a table and on an
// empty one, the defaults and setStyle().
#define NL Chr( 10 )
STATIC aData, nAt := 1
PROCEDURE Main()
   SetColor( "W/B,N/W,,,GR+/B" )
   CLS
   Layout()
   Separators()
   Frozen()
   Moves()
   Edges()
   Cells()
   PastData()
   Tables()
   Changes()
   Columns()
   Small()
   Defaults()
RETURN

STATIC PROCEDURE Layout()
   LOCAL o, i
   aData := {}
   FOR i := 1 TO 30
      AAdd( aData, { "Name" + LTrim( Str( i ) ), i * 10.5, CToD( "01/02/1999" ) + i, i % 2 == 0 } )
   NEXT
   nAt := 1
   o := ArrayBrowse( 2, 2, 12, 60 )
   o:addColumn( TBColumnNew( "Name", {|| aData[ nAt, 1 ] } ) )
   o:addColumn( TBColumnNew( "Amount", {|| aData[ nAt, 2 ] } ) )
   o:addColumn( TBColumnNew( "Date", {|| aData[ nAt, 3 ] } ) )
   o:addColumn( TBColumnNew( "Ok", {|| aData[ nAt, 4 ] } ) )
   o:forceStable()
   Shot( "p1", o )
   o:headSep := Chr( 196 )
   o:colSep := Chr( 179 )
   o:configure()
   o:forceStable()
   Shot( "p2", o )
   CLS
   o:headSep := Chr( 205 ) + Chr( 209 ) + Chr( 205 )
   o:colSep := " " + Chr( 179 ) + " "
   o:footSep := Chr( 196 ) + Chr( 193 ) + Chr( 196 )
   o:getColumn( 1 ):footing := "Total"
   o:getColumn( 2 ):heading := "Two;Lines"
   o:getColumn( 2 ):picture := "@E 9,999.99"
   o:configure()
   o:forceStable()
   Shot( "p3", o )
RETURN

STATIC PROCEDURE Separators()
   LOCAL o, i
   aData := {}
   FOR i := 1 TO 30
      AAdd( aData, { "Name" + LTrim( Str( i ) ), i * 10.5 - 100, CToD( "01/02/1999" ) + i, i % 2 == 0 } )
   NEXT
   nAt := 1
   CLS
   o := ArrayBrowse( 2, 2, 12, 60 )
   o:colorSpec := "W/B,N/W,GR+/B,R+/B,BG/B"
   o:addColumn( TBColumnNew( "Name", {|| aData[ nAt, 1 ] } ) )
   o:addColumn( TBColumnNew( "Amount", {|| aData[ nAt, 2 ] } ) )
   o:addColumn( TBColumnNew( "Date", {|| aData[ nAt, 3 ] } ) )
   o:addColumn( TBColumnNew( "Ok", {|| aData[ nAt, 4 ] } ) )
   o:headSep := Chr( 205 ) + Chr( 209 ) + Chr( 205 )
   o:colSep := Chr( 179 )
   o:footSep := Chr( 196 ) + Chr( 193 )
   o:getColumn( 2 ):colorBlock := {| n | IIf( n < 0, { 4, 2 }, { 1, 2 } ) }
   o:getColumn( 3 ):defColor := { 3, 5, 4, 1 }
   o:getColumn( 4 ):colSep := " : "
   o:getColumn( 4 ):footing := "F;oot"
   o:getColumn( 1 ):heading := "N;a;m;e"
   o:configure()
   o:forceStable()
   Shot( "s1", o )
   o:right()
   o:forceStable()
   Shot( "s2", o )
   o:down()
   o:forceStable()
   Shot( "s3", o )
RETURN

STATIC PROCEDURE Frozen()
   LOCAL o, i
   aData := {}
   FOR i := 1 TO 30
      AAdd( aData, { "Name" + LTrim( Str( i ) ), i * 10.5 - 100, CToD( "01/02/1999" ) + i, ;
                     Replicate( Chr( 64 + i ), 20 ) } )
   NEXT
   nAt := 1
   CLS
   o := ArrayBrowse( 2, 2, 12, 40 )
   o:addColumn( TBColumnNew( "Name", {|| aData[ nAt, 1 ] } ) )
   o:addColumn( TBColumnNew( "Long1", {|| aData[ nAt, 4 ] } ) )
   o:addColumn( TBColumnNew( "Amount", {|| aData[ nAt, 2 ] } ) )
   o:addColumn( TBColumnNew( "Long2", {|| aData[ nAt, 4 ] } ) )
   o:addColumn( TBColumnNew( "Date", {|| aData[ nAt, 3 ] } ) )
   o:colSep := "|"
   o:freeze := 1
   o:goTop()
   o:forceStable()
   Shot( "f1", o )
   FOR i := 1 TO 4
      o:right()
      o:forceStable()
      Shot( "f" + Str( i + 1, 1 ), o )
   NEXT
   o:panHome()
   o:forceStable()
   Shot( "f6", o )
   o:panEnd()
   o:forceStable()
   Shot( "f7", o )
RETURN

STATIC PROCEDURE Moves()
   LOCAL o, i
   aData := {}
   FOR i := 1 TO 30
      AAdd( aData, { "R" + StrZero( i, 2 ) } )
   NEXT
   nAt := 1
   CLS
   o := ArrayBrowse( 2, 2, 11, 20 )
   o:addColumn( TBColumnNew( "Col", {|| aData[ nAt, 1 ] } ) )
   o:forceStable()
   Out( "init", o )
   FOR i := 1 TO 9
      o:down()
   NEXT
   o:forceStable()
   Shot( "down9", o )
   o:down()
   o:forceStable()
   Out( "down10", o )
   o:pageDown()
   o:forceStable()
   Out( "pgdn", o )
   o:up()
   o:up()
   o:forceStable()
   Shot( "up2", o )
   o:goBottom()
   o:forceStable()
   Out( "gobot", o )
   o:down()
   o:forceStable()
   Out( "downbot", o )
   o:pageDown()
   o:forceStable()
   Out( "pgdnbot", o )
   o:up()
   o:pageUp()
   o:forceStable()
   Shot( "pgup", o )
   o:goTop()
   o:forceStable()
   Out( "gotop", o )
   o:up()
   o:forceStable()
   Out( "uptop", o )
   o:down()
   o:down()
   o:pageUp()
   o:forceStable()
   Out( "pguptop", o )
   o:rowPos := 5
   o:refreshAll()
   o:forceStable()
   Shot( "rowpos5", o )
   ASize( aData, 5 )
   nAt := 1
   o:goTop()
   o:forceStable()
   Shot( "five", o )
   o:goBottom()
   o:forceStable()
   Out( "fivebot", o )
   o:down()
   o:forceStable()
   Out( "fivedown", o )
   o:goTop()
   o:pageDown()
   o:forceStable()
   Out( "fivepgdn", o )
RETURN

STATIC PROCEDURE Edges()
   LOCAL o, i
   aData := {}
   FOR i := 1 TO 30
      AAdd( aData, { "R" + StrZero( i, 2 ) } )
   NEXT
   nAt := 1
   CLS
   o := ArrayBrowse( 2, 2, 11, 20 )
   o:addColumn( TBColumnNew( "Col", {|| aData[ nAt, 1 ] } ) )
   Place( o, 19, 2 )
   o:pageDown()
   Out( "a", o )
   Place( o, 22, 9 )
   o:pageDown()
   Out( "c", o )
   Place( o, 13, 5 )
   FOR i := 1 TO 7
      o:down()
   NEXT
   Out( "e", o )
   Place( o, 3, 5 )
   o:pageUp()
   Out( "f", o )
   Place( o, 3, 2 )
   FOR i := 1 TO 6
      o:up()
   NEXT
   Out( "i", o )
   Place( o, 22, 5 )
   FOR i := 1 TO 7
      o:down()
   NEXT
   Out( "u1", o )
   Place( o, 1, 5 )
   FOR i := 1 TO 6
      o:up()
   NEXT
   Out( "u2", o )
   Place( o, 1, 1 )
   o:down()
   o:pageDown()
   Out( "u3", o )
   Place( o, 20, 5 )
   o:pageDown()
   o:up()
   Shot( "u9", o )
   ASize( aData, 5 )
   Place( o, 1, 1 )
   FOR i := 1 TO 7
      o:down()
   NEXT
   Out( "u6", o )
   Place( o, 1, 3 )
   o:down()
   o:down()
   o:down()
   Out( "u11", o )
RETURN

// The browse with record nTop at its top row and the cursor at row nRow.
STATIC PROCEDURE Place( o, nTop, nRow )
   LOCAL i
   o:goTop()
   o:forceStable()
   FOR i := 1 TO IIf( nTop == 1, nRow - 1, nTop + 7 )
      o:down()
      o:forceStable()
   NEXT
   IF nTop > 1
      FOR i := 1 TO 9 - nRow
         o:up()
         o:forceStable()
      NEXT
   ENDIF
RETURN

STATIC PROCEDURE Cells()
   LOCAL o, i, c
   aData := {}
   FOR i := 1 TO 30
      AAdd( aData, { "N" + LTrim( Str( i ) ), i * 3, CToD( "01/02/1999" ) + i, i % 2 == 0, NIL } )
   NEXT
   nAt := 1
   SetColor( "W/B,N/W" )
   CLS
   o := ArrayBrowse( 1, 1, 9, 70 )
   o:addColumn( TBColumnNew( "Character head", {|| aData[ nAt, 1 ] } ) )
   o:addColumn( TBColumnNew( "Numeric heading", {|| aData[ nAt, 2 ] } ) )
   o:addColumn( TBColumnNew( "Date heading", {|| aData[ nAt, 3 ] } ) )
   o:addColumn( TBColumnNew( "Logical", {|| aData[ nAt, 4 ] } ) )
   o:addColumn( TBColumnNew( "Nil", {|| aData[ nAt, 5 ] } ) )
   c := TBColumnNew( "W", {|| aData[ nAt, 1 ] } )
   c:width := 2
   o:addColumn( c )
   c := TBColumnNew( "Wide", {|| aData[ nAt, 2 ] } )
   c:width := 8
   o:addColumn( c )
   o:getColumn( 1 ):footing := "a;b;c"
   o:getColumn( 2 ):footing := "x"
   o:getColumn( 3 ):headSep := "=+"
   o:headSep := "-"
   o:footSep := "~"
   o:configure()
   o:forceStable()
   Shot( "q1", o )
   CLS
   o := ArrayBrowse( 1, 1, 9, 70 )
   o:addColumn( TBColumnNew( "", {|| aData[ nAt, 1 ] } ) )
   o:addColumn( TBColumnNew( , {|| aData[ nAt, 2 ] } ) )
   o:headSep := "-"
   o:freeze := 1
   o:forceStable()
   Shot( "q2", o )
   CLS
   o := ArrayBrowse( 1, 1, 9, 50 )
   o:border := "12345678"
   o:addColumn( TBColumnNew( "A", {|| aData[ nAt, 1 ] } ) )
   o:addColumn( TBColumnNew( "B", {|| aData[ nAt, 2 ] } ) )
   o:colorSpec := "W/B,N/W,R/B"
   o:forceStable()
   Shot( "q3", o )
RETURN

STATIC PROCEDURE PastData()
   LOCAL o, c, i
   aData := { { "a1" }, { "a2" }, { "a3" } }
   nAt := 1
   SetColor( "W/B,N/W,GR+/B" )
   CLS
   FOR i := 0 TO 6
      @ i, 0 SAY Replicate( "#", 80 )
   NEXT
   o := ArrayBrowse( 1, 1, 6, 30 )
   o:addColumn( TBColumnNew( "A", {|| aData[ nAt, 1 ] } ) )
   c := TBColumnNew( "B", {|| aData[ nAt, 1 ] } )
   c:colorBlock := {|| { 3, 2 } }
   o:addColumn( c )
   o:colSep := "|"
   o:forceStable()
   Shot( "past", o )
RETURN

STATIC PROCEDURE Tables()
   LOCAL o, c, i
   DBCreate( "TBR1", { { "NAME", "C", 6, 0 }, { "QTY", "N", 5, 1 }, { "OK", "L", 1, 0 } } )
   USE TBR1
   FOR i := 1 TO 12
      APPEND BLANK
      REPLACE NAME WITH "n" + LTrim( Str( i ) ), QTY WITH i * 1.5, OK WITH i % 3 == 0
   NEXT
   GO 5
   SetColor( "W/B,N/W,GR+/B,R+/B" )
   CLS
   o := TBrowseDB( 1, 1, 8, 50 )
   c := TBColumnNew( "Name heading", {|| TBR1->NAME } )
   c:colorBlock := {|| { 3, 4 } }
   o:addColumn( c )
   c := TBColumnNew( "Quantity", {|| TBR1->QTY } )
   c:colorBlock := {|| { 4, 3 } }
   o:addColumn( c )
   c := TBColumnNew( "Okay", {|| TBR1->OK } )
   c:colorBlock := {|| { 3, 4 } }
   o:addColumn( c )
   o:forceStable()
   Shot( "d1", o )
   o:goBottom()
   o:forceStable()
   Shot( "d2", o )
   o:down()
   o:forceStable()
   Out( "d3", o )
   USE
   DBCreate( "TBR2", { { "NAME", "C", 6, 0 } } )
   USE TBR2
   CLS
   o := TBrowseDB( 1, 1, 8, 50 )
   o:addColumn( TBColumnNew( "Name", {|| TBR2->NAME } ) )
   o:forceStable()
   Shot( "e1", o )
   o:down()
   o:forceStable()
   Out( "e2", o )
   USE
   FErase( "TBR1.DBF" )
   FErase( "TBR2.DBF" )
RETURN

// Rows past the data while the browse scrolls, and data that shrinks or grows under it.
STATIC PROCEDURE Changes()
   LOCAL o, i
   aData := {}
   FOR i := 1 TO 15
      AAdd( aData, { "R" + StrZero( i, 2 ) } )
   NEXT
   nAt := 10
   SetColor( "W/B,N/W" )
   CLS
   o := ArrayBrowse( 1, 1, 10, 20 )
   o:addColumn( TBColumnNew( "Col", {|| aData[ nAt, 1 ] } ) )
   o:forceStable()
   o:up()
   FOR i := 1 TO 9
      o:down()
   NEXT
   Shot( "mid", o )
   aData := {}
   FOR i := 1 TO 30
      AAdd( aData, { "R" + StrZero( i, 2 ) } )
   NEXT
   nAt := 1
   o:goTop()
   o:forceStable()
   ASize( aData, 12 )
   nAt := 5
   o:refreshAll()
   o:up()
   Shot( "shrunk", o )
   ASize( aData, 3 )
   nAt := 1
   o:goTop()
   o:forceStable()
   AAdd( aData, { "R04" } )
   AAdd( aData, { "R05" } )
   o:down()
   o:down()
   o:down()
   Shot( "grown", o )
RETURN

// The cursor's column out of view, the pans (the columns shown move by one, the cursor brought among them), and
// freeze's limits (as many as there are columns, and only when they fit).
STATIC PROCEDURE Columns()
   LOCAL o, i
   aData := {}
   FOR i := 1 TO 20
      AAdd( aData, { "R" + StrZero( i, 2 ) } )
   NEXT
   nAt := 1
   CLS
   o := ArrayBrowse( 1, 1, 8, 31 )
   FOR i := 1 TO 5
      o:addColumn( TBColumnNew( "C" + Str( i, 1 ), {|| PadR( aData[ nAt, 1 ], 12 ) } ) )
   NEXT
   o:colPos := 5
   Shot( "col5", o )
   o := ArrayBrowse( 1, 1, 8, 31 )
   FOR i := 1 TO 5
      o:addColumn( TBColumnNew( "C" + Str( i, 1 ), {|| PadR( aData[ nAt, 1 ], 12 ) } ) )
   NEXT
   o:forceStable()
   o:panRight()
   Shot( "panright", o )
   o:panRight()
   o:panRight()
   o:panRight()
   Out( "panright4", o )
   o:panLeft()
   Out( "panleft", o )
   o:panLeft()
   o:panLeft()
   Shot( "panleft3", o )
   o:freeze := 9
   Out( "freeze9", o )
   OutStd( "freeze", o:freeze, NL )
   o:freeze := 1
   OutStd( "freeze", o:freeze, NL )
   o:freeze := 3
   OutStd( "freeze", o:freeze, NL )
   o:freeze := 0
   o:setKey( 999, {|| 1 } )
   OutStd( "setkey", Eval( o:setKey( 999, {|| 2 } ) ), Eval( o:setKey( 999 ) ), ValType( o:setKey( 999, NIL ) ), ;
           ValType( o:setKey( 999 ) ), NL )
   o := TBrowseNew( 1, 1, 5, 20 )
   o:goTopBlock := {|| OutStd( "gotop ran", NL ) }
   o:goTop()
   o:forceStable()
RETURN

// Rectangles too small for the headings, the separators and the footings.
STATIC PROCEDURE Small()
   LOCAL o, c, n
   aData := { { "R01" }, { "R02" }, { "R03" } }
   FOR n := 1 TO 5
      nAt := 1
      CLS
      o := ArrayBrowse( 1, 1, n, 30 )
      c := TBColumnNew( "Head1;Head2", {|| aData[ nAt, 1 ] } )
      c:footing := "Foot"
      o:addColumn( c )
      o:headSep := "="
      o:footSep := "-"
      o:forceStable()
      Shot( "small" + Str( n, 1 ), o )
   NEXT
RETURN

STATIC PROCEDURE Defaults()
   LOCAL o, c
   SetColor( "W/B,N/W" )
   o := TBrowseNew( 1, 2, 10, 40 )
   c := TBColumnNew( "H", {|| 1 } )
   Value( "autoLite", o:autoLite )
   Value( "border", o:border )
   Value( "colCount", o:colCount )
   Value( "colorSpec", o:colorSpec )
   Value( "colPos", o:colPos )
   Value( "colSep", o:colSep )
   Value( "footSep", o:footSep )
   Value( "freeze", o:freeze )
   Value( "goTopBlock", o:goTopBlock )
   Value( "headSep", o:headSep )
   Value( "hitTop", o:hitTop )
   Value( "leftVisible", o:leftVisible )
   Value( "mColPos", o:mColPos )
   Value( "message", o:message )
   Value( "rowCount", o:rowCount )
   Value( "rowPos", o:rowPos )
   Value( "skipBlock", o:skipBlock )
   Value( "stable", o:stable )
   Value( "setStyle1", o:setStyle( 1 ) )
   Value( "setStyle5", o:setStyle( 5 ) )
   Value( "setStyle7set", o:setStyle( 7, .T. ) )
   Value( "setStyle7", o:setStyle( 7 ) )
   Value( "c:colorBlock", c:colorBlock )
   Value( "c:colSep", c:colSep )
   Value( "c:defColor", c:defColor )
   Value( "c:footing", c:footing )
   Value( "c:heading", c:heading )
   Value( "c:width", c:width )
   Value( "c:setStyle1", c:setStyle( 1 ) )
   Value( "c:setStyle4", c:setStyle( 4 ) )
   Value( "colWidth0", o:colWidth( 1 ) )
   o:addColumn( c )
   Value( "colWidth1", o:colWidth( 1 ) )
   Value( "rowCount1", o:rowCount )
RETURN

STATIC FUNCTION ArrayBrowse( nTop, nLeft, nBottom, nRight )
   LOCAL o := TBrowseNew( nTop, nLeft, nBottom, nRight )
   o:goTopBlock := {|| nAt := 1 }
   o:goBottomBlock := {|| nAt := Len( aData ) }
   o:skipBlock := {| n | Skipper( n ) }
RETURN o

STATIC FUNCTION Skipper( n )
   LOCAL nOld := nAt
   nAt := Max( 1, Min( Len( aData ), nAt + n ) )
RETURN nAt - nOld

// The browse's state after a stabilize, then the screen (written as the input's form feed asks).
STATIC PROCEDURE Shot( cCase, o )
   Out( cCase, o )
   @ 22, 0 SAY cCase
   Inkey( 0 )
RETURN

STATIC PROCEDURE Out( cCase, o )
   o:forceStable()
   OutStd( cCase, o:rowPos, nAt, RecNo(), o:colPos, o:rowCount, o:leftVisible, o:rightVisible, o:hitTop, ;
           o:hitBottom, Row(), Col(), NL )
RETURN

STATIC PROCEDURE Value( cName, x )
   LOCAL c := ValType( x )
   DO CASE
   CASE ValType( x ) == "C"
      c += " [" + x + "]"
   CASE ValType( x ) == "N"
      c += Str( x )
   CASE ValType( x ) == "L"
      c += IIf( x, " T", " F" )
   CASE ValType( x ) == "A"
      c += Str( Len( x ) )
      AEval( x, {| e | c += " " + IIf( ValType( e ) == "N", LTrim( Str( e ) ), ValType( e ) ) } )
   ENDCASE
   OutStd( cName, c, NL )
RETURN

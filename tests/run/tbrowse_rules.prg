// TBrowse's separator rows, hit flags and cursor, as Clipper's (checked against CA-Clipper 5.3): a separator row
// given by the columns only, or by the browse and some columns (each column's part from its column separator, the
// first and the last reaching the edges), the cells with pictures; what clears hitTop and hitBottom (the move methods,
// deHilite(), refreshCurrent(), invalidate(), refreshAll(); not rowPos, colPos nor hilite()); stabilize() on a stable
// browse puts the cursor back in the cell, forceStable() leaves it; colorRect()'s colors go when the row is read again;
// every column frozen (from the left edge; leftVisible past the last column, rightVisible the last); refreshAll() with
// the data source moved up keeps the cursor's row (the rows read from the top, the data source then at that row).
#define NL Chr( 10 )
STATIC s_a := { 7, 1234, -3 }, s_n := 1
PROCEDURE Main()
   LOCAL o, c
   CLS
   o := NewBrowse( 1, 0, 6, 79 )
   c := TBColumnNew( "Head", {|| s_a[ s_n ] } )
   c:picture := "999"
   c:headSep := "*"
   o:addColumn( c )
   c := TBColumnNew( "Num", {|| s_a[ s_n ] } )
   c:headSep := "#"
   c:colSep := "!"
   o:addColumn( c )
   c := TBColumnNew( "Pic", {|| s_a[ s_n ] } )
   c:picture := "@Z 9999"
   o:addColumn( c )
   c := TBColumnNew( "Chr", {|| "ab" } )
   c:picture := "@!"
   o:addColumn( c )
   c := TBColumnNew( "Logical", {|| s_n == 2 } )
   c:picture := "Y"
   o:addColumn( c )
   c := TBColumnNew( "NumWide", {|| s_a[ s_n ] } )
   c:width := 9
   o:addColumn( c )
   o:forceStable()
   o := NewBrowse( 9, 0, 14, 79 )
   o:headSep := "=+="
   o:footSep := "-"
   c := TBColumnNew( "A", {|| s_a[ s_n ] } )
   c:headSep := "*"
   c:footSep := "~"
   c:footing := "f"
   o:addColumn( c )
   o:addColumn( TBColumnNew( "B", {|| s_a[ s_n ] } ) )
   c := TBColumnNew( "C", {|| s_a[ s_n ] } )
   c:headSep := "#"
   o:addColumn( c )
   o:forceStable()
   o := NewBrowse( 16, 0, 21, 79 )
   o:colSep := " | "
   c := TBColumnNew( "A", {|| s_a[ s_n ] } )
   c:headSep := "*"
   o:addColumn( c )
   o:addColumn( TBColumnNew( "B", {|| s_a[ s_n ] } ) )
   c := TBColumnNew( "C", {|| s_a[ s_n ] } )
   c:headSep := "#"
   c:footSep := "~"
   o:addColumn( c )
   o:forceStable()
   __ScreenDump()
   CLS
   o := NewBrowse( 1, 0, 6, 40 )
   o:addColumn( TBColumnNew( "A", {|| s_a[ s_n ] } ) )
   o:forceStable()
   o:goBottom()
   o:forceStable()
   o:down()
   o:forceStable()
   OutStd( "bottom", o:hitBottom, o:hitTop, o:stable, NL )
   OutStd( "stabilize", o:stabilize(), o:hitBottom, NL )
   o:hilite()
   OutStd( "hilite", o:hitBottom, NL )
   o:deHilite()
   OutStd( "dehilite", o:hitBottom, NL )
   Bottom( o )
   o:refreshCurrent()
   OutStd( "refreshcurrent", o:hitBottom, o:stable, NL )
   Bottom( o )
   o:invalidate()
   OutStd( "invalidate", o:hitBottom, NL )
   Bottom( o )
   o:colPos := 1
   OutStd( "colpos", o:hitBottom, NL )
   o:rowPos := 1
   OutStd( "rowpos", o:hitBottom, NL )
   o:right()
   OutStd( "right", o:hitBottom, NL )
   Bottom( o )
   o:left()
   OutStd( "left", o:hitBottom, NL )
   Bottom( o )
   o:home()
   OutStd( "home", o:hitBottom, NL )
   Bottom( o )
   o:end()
   OutStd( "end", o:hitBottom, NL )
   Bottom( o )
   o:panLeft()
   OutStd( "panleft", o:hitBottom, NL )
   Bottom( o )
   o:panRight()
   OutStd( "panright", o:hitBottom, NL )
   Bottom( o )
   o:refreshAll()
   OutStd( "refreshall", o:hitBottom, NL )
   o:forceStable()
   o:goTop()
   o:forceStable()
   o:up()
   o:forceStable()
   OutStd( "top", o:hitTop, o:hitBottom, NL )
   o:panHome()
   OutStd( "panhome", o:hitTop, NL )
   SetPos( 20, 5 )
   OutStd( "stabilize", o:stabilize(), Row(), Col(), NL )
   SetPos( 20, 5 )
   o:forceStable()
   OutStd( "forcestable", Row(), Col(), NL )
   o:colorRect( { 1, 1, 2, 1 }, { 2, 1 } )
   o:forceStable()
   __ScreenDump()
   o:refreshCurrent()
   o:forceStable()
   __ScreenDump()
   o:refreshAll()
   o:forceStable()
   __ScreenDump()
   CLS
   o := NewBrowse( 1, 0, 6, 40 )
   o:addColumn( TBColumnNew( "A", {|| s_a[ s_n ] } ) )
   o:addColumn( TBColumnNew( "B", {|| s_a[ s_n ] * 2 } ) )
   o:freeze := 9
   o:forceStable()
   OutStd( "frozen", o:freeze, o:leftVisible, o:rightVisible, o:colPos, Row(), Col(), NL )
   __ScreenDump()
   o:right()
   o:forceStable()
   OutStd( "right", o:colPos, o:leftVisible, o:rightVisible, Row(), Col(), NL )
   o:panRight()
   o:panEnd()
   o:home()
   o:forceStable()
   OutStd( "home", o:colPos, o:leftVisible, o:rightVisible, Row(), Col(), NL )
   o:panHome()
   o:forceStable()
   OutStd( "panhome", o:colPos, Row(), Col(), o:hitTest( 2, 3 ), o:hitTest( 2, 15 ), NL )
   o:freeze := 0
   o:forceStable()
   OutStd( "unfrozen", o:freeze, o:leftVisible, o:rightVisible, Row(), Col(), NL )
   CLS
   o := NewBrowse( 1, 5, 6, 60 )
   o:colSep := " | "
   o:addColumn( TBColumnNew( "A", {|| s_a[ s_n ] } ) )
   o:addColumn( TBColumnNew( "B", {|| s_a[ s_n ] * 2 } ) )
   o:addColumn( TBColumnNew( "C", {|| s_a[ s_n ] * 3 } ) )
   o:freeze := 1
   o:forceStable()
   o:freeze := 3
   o:forceStable()
   OutStd( "frozen3", o:freeze, o:leftVisible, o:rightVisible, Row(), Col(), NL )
   o:goTop()
   o:down()
   o:down()
   o:forceStable()
   s_n := 1
   o:refreshAll()
   o:forceStable()
   OutStd( "refreshall", o:rowPos, s_n, Row(), Col(), NL )
   __ScreenDump()
RETURN

// A browse of s_a's rows.
STATIC FUNCTION NewBrowse( nTop, nLeft, nBottom, nRight )
   LOCAL o := TBrowseNew( nTop, nLeft, nBottom, nRight )
   o:skipBlock := {| k | Skipped( k ) }
   o:goTopBlock := {|| s_n := 1 }
   o:goBottomBlock := {|| s_n := Len( s_a ) }
RETURN o

STATIC FUNCTION Skipped( k )
   LOCAL nWas := s_n
   s_n := Max( 1, Min( Len( s_a ), s_n + k ) )
RETURN s_n - nWas

// A move past the last row: hitBottom set.
STATIC PROCEDURE Bottom( o )
   o:forceStable()
   o:goBottom()
   o:forceStable()
   o:down()
   o:forceStable()
RETURN

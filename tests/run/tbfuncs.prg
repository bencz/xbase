// Clipper 5.3's functions over a browse, as Clipper's (checked against CA-Clipper 5.3): TBCreate() (the information
// array, the browse's settings), TBAddCol() (the column array grown, NIL keeping the column's own settings),
// TBInsCol(), TBDelCol() (positions out of range changing nothing), TBDisplay(), TBSkip() (the filter, the ends),
// TBFBlock(), TBSBlock(), TBBBlock(), TBGoTop(), TBGoBot(), TBModal() (the key that ends it), TApplyKey(), TBEditCell()
// (a GET of the cell, the table changed), TBClose() (the screen put back), a browse of an array. The keys come from
// KEYBOARD.
#include "browsys.ch"
#include "inkey.ch"
#include "tbrowse.ch"
#define NL Chr( 10 )
FIELD NAME, QTY
PROCEDURE Main()
   LOCAL i, a, o, aCol, n, aItems
   SetColor( "W/N,N/W,,,GR+/B" )
   FErase( "tbfunc_t.dbf" )
   dbCreate( "tbfunc_t", { { "NAME", "C", 10, 0 }, { "QTY", "N", 5, 0 } } )
   USE tbfunc_t NEW
   FOR i := 1 TO 12
      APPEND BLANK
      REPLACE NAME WITH "row" + LTrim( Str( i ) ), QTY WITH i * 3
   NEXT
   GO TOP
   CLS
   @ 0, 0 SAY Replicate( "-", 80 )
   @ 13, 0 SAY Replicate( "=", 80 )
   a := TBCreate( "tbfunc_t", 2, 2, 12, 60, "W/B,GR+/R", , .F., .F. )
   OutStd( "create", Len( a ), ValType( a[ TBR_BROWSE ] ), a[ TBR_REFERENCE ], a[ TBR_POSITION ], ;
           Len( a[ TBR_COLINFO ] ), ValType( a[ TBR_FILTERBLOCK ] ), a[ TBR_SEEKBLOCK ], a[ TBR_BBLOCK ], NL )
   o := a[ TBR_BROWSE ]
   OutStd( "browse", o:autoLite, o:headSep, o:colSep, o:colorSpec, o:nTop, o:nBottom, NL )
   aCol := { "NAME", , , , , , NIL }
   TBAddCol( a, aCol )
   OutStd( "addcol", Len( aCol ), Len( a[ TBR_COLINFO ] ), a[ TBR_COLINFO ][ 1 ], o:colCount, ;
           o:getColumn( 1 ):heading, NL )
   TBAddCol( a, { "QTY", , "!", , "total", "~", "Qty", , 8, "9999", , , .T. } )
   OutStd( "addcol2", o:getColumn( 2 ):heading, o:getColumn( 2 ):width, o:getColumn( 2 ):picture, ;
           o:getColumn( 2 ):footing, NL )
   TBInsCol( a, { "NAME", , , , , , "Ins" }, 0 )
   TBInsCol( a, { "NAME", , , , , , "Bad" }, 9 )
   OutStd( "inscol", Len( a[ TBR_COLINFO ] ), o:colCount, NL )
   TBDelCol( a, 7 )
   OutStd( "delcol", Len( a[ TBR_COLINFO ] ), o:colCount, NL )
   OutStd( "display", ValType( TBDisplay( a ) ), RecNo(), a[ TBR_POSITION ], NL )
   __ScreenDump()
   OutStd( "skip", TBSkip( a, 3 ), RecNo(), a[ TBR_POSITION ], TBSkip( a, -10 ), RecNo(), TBSkip( a, 0 ), ;
           TBSkip( a, 100 ), RecNo(), NL )
   OutStd( "fblock", ValType( TBFBlock( a, {|| QTY <= 21 } ) ), ValType( TBFBlock( a ) ), NL )
   GO TOP
   OutStd( "skipf", TBSkip( a, 100 ), RecNo(), TBSkip( a, 1 ), RecNo(), NL )
   OutStd( "sblock", TBSBlock( a, {|| dbGoto( 3 ) } ), ValType( TBSBlock( a ) ), NL )
   TBGoTop( a )
   OutStd( "gotop", RecNo(), NL )
   TBGoBot( a )
   OutStd( "gobot", RecNo(), NL )
   TBBBlock( a, {|| dbGoto( 5 ) } )
   TBGoBot( a )
   OutStd( "gobotb", RecNo(), NL )
   TBFBlock( a, {|| .T. } )
   TBSBlock( a, {|| dbGoTop() } )
   TBBBlock( a, {|| dbGoBottom() } )
   GO 2
   OutStd( "display2", ValType( TBDisplay( a, .T. ) ), RecNo(), NL )
   __ScreenDump()
   KEYBOARD Chr( K_DOWN ) + Chr( K_DOWN ) + Chr( K_RIGHT ) + Chr( K_PGDN ) + Chr( K_ESC )
   n := TBModal( o )
   OutStd( "modal", n, RecNo(), o:rowPos, o:colPos, o:autoLite, NL )
   OutStd( "tapplykey", TApplyKey( K_UP, o ), TApplyKey( K_ESC, o ), TApplyKey( Asc( "x" ), o ), NL )
   o:forceStable()
   OutStd( "after", RecNo(), o:rowPos, NL )
   __ScreenDump()
   TBClose( a )
   __ScreenDump()
   a := TBCreate( "tbfunc_t", 3, 5, 11, 50, , "+-+|+-+|", .T., .T. )
   o := a[ TBR_BROWSE ]
   TBAddCol( a, { "NAME", , , , , , "Name", , , , ;
                  {|| __Keyboard( "Zx" + Chr( K_ENTER ) + Chr( K_DOWN ) + Chr( K_ESC ) ), .T. }, , .T. } )
   TBAddCol( a, { "QTY", , , , , , "Qty" } )
   GO TOP
   TBDisplay( a )
   KEYBOARD Chr( K_DOWN ) + "Z"
   n := TBModal( o )
   OutStd( "modal2", n, RecNo(), NAME, QTY, LastRec(), o:rowPos, o:colPos, NL )
   __ScreenDump()
   OutStd( "editcell", TBEditCell( o, Asc( "a" ) ), TBEditCell( o, K_DOWN ), NL )
   TBClose( a )
   CLOSE
   FErase( "tbfunc_t.dbf" )
   aItems := { "one", "two", "three", "four" }
   a := TBCreate( aItems, 15, 2, 22, 30 )
   TBAddCol( a, { NIL, , , , , , "Item" } )
   OutStd( "array", Len( a[ TBR_COLINFO ] ), NL )
   OutStd( "askip", TBSkip( a, 2 ), a[ TBR_POSITION ], TBSkip( a, -5 ), a[ TBR_POSITION ], NL )
RETURN

// Browse() after a cell is edited, as Clipper's (checked against CA-Clipper 5.3): a value the controlling order's FOR
// condition no longer holds for sends the table to its first record, one it still holds for keeps the record, as no
// order does; the keys typed ahead (KEYBOARD), the record and the value after it.
#include "inkey.ch"
#define NL Chr( 10 )
FIELD NAME, QTY
PROCEDURE Main()
   LOCAL i
   SetColor( "W/N,N/W,,,GR+/B" )
   FErase( "brord.dbf" )
   FErase( "brord.ntx" )
   dbCreate( "brord", { { "NAME", "C", 6, 0 }, { "QTY", "N", 3, 0 } } )
   USE brord NEW
   FOR i := 1 TO 6
      APPEND BLANK
      REPLACE NAME WITH "it" + LTrim( Str( i ) ), QTY WITH i * 10
   NEXT
   INDEX ON NAME TO brord FOR QTY < 50
   OutStd( "for", ordFor( IndexOrd() ), IndexOrd(), NL )
   GO TOP
   CLS
   KEYBOARD Chr( K_DOWN ) + Chr( K_DOWN ) + Chr( K_RIGHT ) + Chr( K_ENTER ) + "99" + Chr( K_ENTER ) + Chr( K_ESC )
   OutStd( "left out", Browse( 2, 5, 14, 60 ), RecNo(), QTY, NL )
   GO TOP
   KEYBOARD Chr( K_DOWN ) + Chr( K_RIGHT ) + Chr( K_ENTER ) + "7" + Chr( K_ENTER ) + Chr( K_ESC )
   OutStd( "kept", Browse( 2, 5, 14, 60 ), RecNo(), QTY, NL )
   SET INDEX TO
   GO 3
   KEYBOARD Chr( K_RIGHT ) + Chr( K_ENTER ) + "5" + Chr( K_ENTER ) + Chr( K_ESC )
   OutStd( "no order", Browse( 2, 5, 14, 60 ), RecNo(), QTY, NL )
   CLOSE
   FErase( "brord.dbf" )
   FErase( "brord.ntx" )
RETURN

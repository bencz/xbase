// Browse(), as Clipper's (checked against CA-Clipper 5.3, screen by screen, the keys typed one at a time): the frame
// and the status row, the moves, a cell edited from Enter and from a character typed (UTF-8 too), Del deleting a
// record, Down past the last record adding one (its row in the enhanced color), Up leaving the adding, Esc putting the
// screen back, an empty table (adding at once); the records after it.
FIELD NAME, QTY, OK
PROCEDURE Main()
   LOCAL i, x
   SetColor( "W/N,N/W,,,GR+/B" )
   FErase( "browse_t.dbf" )
   dbCreate( "browse_t", { { "NAME", "C", 10, 0 }, { "QTY", "N", 5, 0 }, { "OK", "L", 1, 0 } } )
   USE browse_t NEW
   FOR i := 1 TO 6
      APPEND BLANK
      REPLACE NAME WITH "item" + LTrim( Str( i ) ), QTY WITH i * 10, OK WITH i % 2 == 0
   NEXT
   GO TOP
   CLS
   @ 0, 0 SAY Replicate( "x", 80 )
   x := Browse( 2, 5, 14, 60 )
   @ 16, 0 SAY "b1 " + IIf( x, "T", "F" )
   GO TOP
   DO WHILE !Eof()
      @ 16 + RecNo(), 0 SAY Str( RecNo(), 2 ) + " " + NAME + Str( QTY ) + IIf( OK, " T", " F" ) + ;
                             IIf( Deleted(), " deleted", "" )
      SKIP
   ENDDO
   Inkey( 0 )
   ZAP
   CLS
   x := Browse( 2, 5, 14, 60 )
   @ 16, 0 SAY "b2 " + IIf( x, "T", "F" ) + Str( LastRec() ) + " " + NAME + Str( QTY )
   Inkey( 0 )
   CLOSE
   FErase( "browse_t.dbf" )
RETURN

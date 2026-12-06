// Browse() leaving the adding of a record with Up, as Clipper's (checked against CA-Clipper 5.3, screen by screen, the
// keys typed one at a time): the record not written (the rows as they were), written and shown (the cursor on it),
// written with a value the filter hides (no record passed over, unlike dbEdit()'s: the cursor goes up to the first
// row, <bof>); the records after it.
FIELD NAME, QTY
PROCEDURE Main()
   LOCAL i
   SetColor( "W/N,N/W,,,GR+/B" )
   FErase( "browse_adding.dbf" )
   dbCreate( "browse_adding", { { "NAME", "C", 8, 0 }, { "QTY", "N", 5, 0 } } )
   USE browse_adding NEW
   FOR i := 1 TO 4
      APPEND BLANK
      REPLACE NAME WITH "item" + LTrim( Str( i ) ), QTY WITH i * 10
   NEXT
   SET FILTER TO QTY < 100
   GO TOP
   CLS
   Browse( 2, 5, 14, 60 )
   SET FILTER TO
   GO TOP
   DO WHILE !Eof()
      @ 16 + RecNo(), 0 SAY Str( RecNo(), 2 ) + " " + NAME + Str( QTY )
      SKIP
   ENDDO
   Inkey( 0 )
   CLOSE
   FErase( "browse_adding.dbf" )
RETURN

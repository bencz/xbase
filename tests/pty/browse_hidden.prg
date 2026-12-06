// Browse() over a table whose every record the filter hides, as Clipper's (checked against CA-Clipper 5.3, screen by
// screen, the keys typed one at a time): <new> in the status (no record under the cursor), Del doing nothing, Enter
// starting the adding of a record (a Down), a character editing its cell, Up leaving it (the record written, hidden:
// <new> again at the end, Eof() false, Bof() true); the records after it.
FIELD NAME, QTY
PROCEDURE Main()
   LOCAL i
   SetColor( "W/N,N/W,,,GR+/B" )
   FErase( "browse_hidden.dbf" )
   dbCreate( "browse_hidden", { { "NAME", "C", 8, 0 }, { "QTY", "N", 5, 0 } } )
   USE browse_hidden NEW
   FOR i := 1 TO 3
      APPEND BLANK
      REPLACE NAME WITH "item" + LTrim( Str( i ) ), QTY WITH i * 10
   NEXT
   SET FILTER TO QTY > 100
   GO TOP
   CLS
   Browse( 2, 5, 14, 60 )
   @ 16, 0 SAY "after " + Str( RecNo(), 3 ) + IIf( Eof(), " eof", "" ) + IIf( Bof(), " bof", "" )
   SET FILTER TO
   GO TOP
   DO WHILE !Eof()
      @ 16 + RecNo(), 0 SAY Str( RecNo(), 2 ) + " " + NAME + Str( QTY ) + IIf( Deleted(), " del", "" )
      SKIP
   ENDDO
   Inkey( 0 )
   CLOSE
   FErase( "browse_hidden.dbf" )
RETURN

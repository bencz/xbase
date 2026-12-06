// The display widths of the work area's numbers, as Clipper's (checked against CA-Clipper 5.3): RecNo() 7 columns, with
// no table, on a record, past the end and through a macro; LastRec(), RecCount(), FCount(), Header() and RecSize() 10;
// an expression of RecNo() the default width, Transform() keeping its own.
#define NL Chr( 10 )
PROCEDURE Main()
   LOCAL i
   OutStd( "none", "[" + Str( RecNo() ) + "]", "[" + Str( LastRec() ) + "]", "[" + Str( RecCount() ) + "]", ;
           "[" + Str( FCount() ) + "]", "[" + Str( Header() ) + "]", "[" + Str( RecSize() ) + "]", NL )
   OutStd( "none", RecNo(), LastRec(), RecCount(), FCount(), Header(), RecSize(), NL )
   FErase( "recno_w.dbf" )
   dbCreate( "recno_w", { { "NAME", "C", 12, 0 }, { "AMT", "N", 8, 2 } } )
   USE recno_w NEW
   FOR i := 1 TO 3
      APPEND BLANK
   NEXT
   GO 2
   OutStd( "open", "[" + Str( RecNo() ) + "]", "[" + Str( LastRec() ) + "]", "[" + Str( RecCount() ) + "]", ;
           "[" + Str( FCount() ) + "]", "[" + Str( Header() ) + "]", "[" + Str( RecSize() ) + "]", NL )
   OutStd( "open", RecNo(), LastRec(), RecCount(), FCount(), Header(), RecSize(), NL )
   OutStd( "expr", RecNo() + 1, RecNo() * 2, Str( RecNo() + 0 ), Transform( RecNo(), "" ), &( "RecNo()" ), NL )
   GO BOTTOM
   SKIP
   OutStd( "eof", RecNo(), NL )
   CLOSE
   FErase( "recno_w.dbf" )
RETURN

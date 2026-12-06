// A relation's child at the parent's ends, as Clipper's (checked against CA-Clipper 5.3): the parent at its end
// (Eof()) sends the child to its end; the end a backward skip leaves with Eof() false (every record hidden) does not:
// the relation's expression takes the child where it says; a forward skip from there sends it to its end. A child
// without an order sent to its end by a relation (also to a record it has not) has Bof() false, where a GO there gives
// both; one with an order has both. The tables are "rdd_relation_end*.dbf" (an index of one), deleted at the end.
#define NL Chr( 10 )
FIELD QTY
PROCEDURE Main()
   LOCAL i
   dbCreate( "rdd_relation_end_c", { { "QTY", "N", 3, 0 } } )
   dbCreate( "rdd_relation_end_s", { { "QTY", "N", 3, 0 } } )
   dbCreate( "rdd_relation_end", { { "QTY", "N", 3, 0 } } )
   USE rdd_relation_end_c NEW
   FOR i := 1 TO 6
      APPEND BLANK
      REPLACE QTY WITH i * 10
   NEXT
   USE rdd_relation_end_s NEW
   APPEND BLANK
   APPEND BLANK
   USE rdd_relation_end NEW
   FOR i := 1 TO 4
      APPEND BLANK
      REPLACE QTY WITH i
   NEXT
   SET FILTER TO QTY > 10
   SET RELATION TO RecNo() INTO rdd_relation_end_c
   GO TOP
   Child( "go top", "rdd_relation_end_c" )
   SKIP -1
   Child( "skip -1", "rdd_relation_end_c" )
   SKIP 0
   Child( "skip 0", "rdd_relation_end_c" )
   SKIP
   Child( "skip", "rdd_relation_end_c" )
   SET FILTER TO
   SET RELATION TO RecNo() INTO rdd_relation_end_s
   GO 3
   Child( "no such record", "rdd_relation_end_s" )
   GO 2
   Child( "record 2", "rdd_relation_end_s" )
   GO 99
   Child( "parent at end", "rdd_relation_end_s" )
   SELECT rdd_relation_end_s
   GO 5
   OutStd( "go 5", RecNo(), Eof(), Bof(), NL )
   SELECT rdd_relation_end_c
   INDEX ON QTY TO rdd_relation_end_c
   SELECT rdd_relation_end
   SET RELATION TO QTY * 10 INTO rdd_relation_end_c
   GO BOTTOM
   Child( "ordered", "rdd_relation_end_c" )
   SKIP
   Child( "ordered, parent at end", "rdd_relation_end_c" )
   SET FILTER TO QTY > 10
   GO TOP
   SKIP -1
   Child( "ordered, hidden end", "rdd_relation_end_c" )
   CLOSE ALL
   FErase( "rdd_relation_end_c" + IndexExt() )
   FErase( "rdd_relation_end.dbf" )
   FErase( "rdd_relation_end_c.dbf" )
   FErase( "rdd_relation_end_s.dbf" )
RETURN

STATIC PROCEDURE Child( cWhat, cAlias )
   OutStd( cWhat, ( cAlias )->( RecNo() ), ( cAlias )->( Eof() ), ( cAlias )->( Bof() ), ( cAlias )->QTY, NL )
RETURN

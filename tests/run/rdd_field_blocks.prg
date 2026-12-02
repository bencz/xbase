// FieldBlock() and FieldWBlock() (docs/rdd.md#field-references), checked against CA-Clipper 5.3: a block for any
// name, the field of the area current when it runs or of a given area, BASE/1003 for a field the area does not have,
// NIL for an argument of another type; the names Clipper documents dbClearRel(), dbClearFil(), dbClearInd(),
// dbSelectAr(), dbSetRelat(), dbCreateInd() by. The files start with "rdd_field_blocks" and are deleted at the end.
PROCEDURE Main()
   LOCAL b, o
   ErrorBlock( {| e | Break( e ) } )
   ? "nodb", ValType( FieldBlock( "NAME" ) )
   dbCreate( "rdd_field_blocks_t", { { "NAME", "C", 5, 0 }, { "AGE", "N", 3, 0 } } )
   dbCreate( "rdd_field_blocks_u", { { "NAME", "C", 5, 0 } } )
   USE rdd_field_blocks_t ALIAS t NEW
   APPEND BLANK
   REPLACE NAME WITH "aa", AGE WITH 7
   USE rdd_field_blocks_u ALIAS u NEW
   APPEND BLANK
   REPLACE NAME WITH "bb"
   SELECT t
   b := FieldBlock( "NAME" )
   ? "fb", ValType( b ), Eval( b )
   SELECT u
   ? "fb other", Eval( b )
   Eval( b, "cc" )
   ? "fb set", u->NAME, Eval( b, "dd" ), u->NAME
   ? "missing", ValType( FieldBlock( "NOPE" ) )
   ? "missing-other", ValType( FieldBlock( "AGE" ) )
   b := FieldBlock( "name" )
   ? "lower", ValType( b ), Eval( b )
   SELECT t
   b := FieldBlock( "AGE" )
   SELECT u
   BEGIN SEQUENCE
      ? "eval missing", Eval( b )
   RECOVER USING o
      ? "err", o:subsystem, o:subCode, o:description, o:operation
   END SEQUENCE
   ? "badarg", ValType( FieldBlock( 12 ) ), ValType( FieldBlock() )
   b := FieldWBlock( "AGE", 1 )
   ? "fwb", ValType( b ), Eval( b ), Select()
   ? "fwb set", Eval( b, 9 ), t->AGE, Select()
   ? "fwb missing", ValType( FieldWBlock( "AGE", 2 ) ), ValType( FieldWBlock( "AGE", 9 ) )
   ? "fwb badarea", ValType( FieldWBlock( "AGE", "T" ) ), ValType( FieldWBlock( "AGE" ) )
   ? "-- short names"
   SELECT t
   dbSetRelat( "u", {|| RecNo() }, "RecNo()" )
   ? dbRelation( 1 ), dbRSelect( 1 )
   dbClearRel()
   ? "[" + dbRelation( 1 ) + "]"
   SET FILTER TO AGE > 100
   dbClearFil()
   ? "[" + dbFilter() + "]"
   dbCreateInd( "rdd_field_blocks_i", "NAME", {|| NAME } )
   ? IndexKey( 1 )
   dbClearInd()
   ? "[" + IndexKey( 1 ) + "]"
   dbSelectAr( "u" )
   ? Alias()
   CLOSE ALL
   AEval( Directory( "rdd_field_blocks_*" ), {| a | FErase( a[ 1 ] ) } )
RETURN

// HiPer-SEEK indexes of a table: hs_Index() (an entry per record, its deleted mark, the record kept, the key
// expression kept in the file), hs_Add() and hs_Replace() of the current record, hs_Verify() of its key, the error of
// no table; hs_Filter() and the record map it leaves (the records shown, with SET DELETED, SET FILTER, dbClearFilter(),
// PACK; its words, its verifying expression, an index opened by name), which the reference has no driver for; the
// codepage's case under filter 3. The files start with "rdd_hsx_table_" and are deleted at the end.
#include "set.ch"

PROCEDURE Main()
   FIELD NAME, NOTE
   LOCAL h, n, bErr, cName

   bErr := ErrorBlock( {| e | QOut( "error:", e:subSystem, e:genCode, e:subCode, e:operation, e:description ), ;
      Break( e ) } )
   BEGIN SEQUENCE
      ? hs_Index( "rdd_hsx_table_x", "NAME" )
   END SEQUENCE
   BEGIN SEQUENCE
      ? hs_Filter( "rdd_hsx_table_none", "x" ) // the file is opened first: none, no error
      ? hs_Filter( "rdd_hsx_table_none" )
   END SEQUENCE
   ErrorBlock( bErr )

   dbCreate( "rdd_hsx_table", { { "NAME", "C", 30, 0 }, { "NOTE", "C", 20, 0 } } )
   USE rdd_hsx_table
   AddRecord( "John Smith", "boss" )
   AddRecord( "Mary Jones", "x" )
   AddRecord( "Smithers", "y" )
   DELETE
   AddRecord( "Jo Smit", "z" )
   AddRecord( "Anna Smithson", "jones" )
   AddRecord( "Peter Jones Smith", "x" )
   GO 2
   ? "index:", h := hs_Index( "rdd_hsx_table", "NAME", 2, 1, 8, .T., 1 ), RecNo(), hs_KeyCount( h ), ;
      hs_IfDel( h, 3 ), hs_IfDel( h, 2 )
   Matches( h, "smith" )
   Matches( h, "JONES" )
   ? "verify the key:", hs_Verify( h, , "mary", 1 ), hs_Verify( h, , "jones", 2 ), hs_Verify( h, , "smith" )
   AddRecord( "Bob Smith", "new" )
   ? "add the record:", hs_Add( h ), RecNo(), hs_KeyCount( h )
   GO 4
   REPLACE NAME WITH "Joe Smithy"
   ? "replace the record:", hs_Replace( h, , RecNo() ), hs_Verify( h, , "smithy" )
   Matches( h, "smith" )
   DELETE
   ? "replace, deleted:", hs_Replace( h, , 4 ), hs_IfDel( h, 4 ), hs_Replace( h, , 4, .F. ), hs_IfDel( h, 4 )
   RECALL

   ? "filter:", hs_Filter( h, "smith" ), RecNo(), dbFilter() == ""
   Shown()
   SET DELETED ON
   Shown()
   SET DELETED OFF
   ? "filter, two words (either):", hs_Filter( h, " jones  mary " )
   Shown()
   ? "filter, verified by NOTE:", hs_Filter( h, "jones", "NOTE" ), hs_Filter( h, "jones", {|| NOTE } )
   Shown()
   ? "filter, verified by nothing:", hs_Filter( h, "smit", 5 ), hs_Filter( h, "smit", "NAME" )
   Shown()
   ? "filter, hs_Set()'s value:", hs_Set( h, "joe smi" ), hs_Filter( h ), hs_Filter( h, NIL, "NAME" )
   Shown()
   ? "filter, none found:", hs_Filter( h, "zebra" ), hs_Filter( h, "   " )
   Shown()
   ? "filter, bad verifier (no map left):", hs_Filter( h, "smith", "NAME +" )
   Shown()
   n := hs_Create( "rdd_hsx_table_e" )
   ? "filter, no entry (no map left):", hs_Filter( h, "smith" ), hs_Filter( n, "smith" ), hs_Close( n )
   Shown()
   ? "filter, by name:", hs_Close( h ), hs_Filter( "rdd_hsx_table", "smith jones" ), ;
      hs_Filter( "rdd_hsx_table", "jones", , , 1 ), hs_Filter( "rdd_hsx_table", "x", , , 2 )
   SET FILTER TO NOTE != "x"
   ? "SET FILTER drops it:"
   Shown()
   ? "with SET FILTER:", hs_Filter( "rdd_hsx_table", "smith" ), dbFilter()
   Shown()
   dbClearFilter()
   ? "dbClearFilter() drops it:"
   Shown()
   ? "PACK drops it:", hs_Filter( "rdd_hsx_table", "smith" )
   CLOSE
   USE rdd_hsx_table EXCLUSIVE
   ? "", hs_Filter( "rdd_hsx_table", "smith" )
   PACK
   Shown()

   ? "index, block key:", h := hs_Index( "rdd_hsx_table_b", {|| NOTE }, 1, 1 ), hs_KeyCount( h ), hs_Add( h ), ;
      hs_Close( h ), h := hs_Open( "rdd_hsx_table_b" ), hs_Add( h ), hs_Close( h )
   ? "index, bad key:", hs_Index( "rdd_hsx_table_b", "NAME +" ), hs_Index( "rdd_hsx_table_b", 5 ), ;
      hs_Close( hs_Index( "rdd_hsx_table_b", {|| 5 }, , 1 ) ), hs_Index( "", "NAME" )
   dbCreate( "rdd_hsx_table_o", { { "NAME", "C", 10, 0 } } )
   USE rdd_hsx_table_o NEW
   APPEND BLANK
   REPLACE NAME WITH "zebra"
   SELECT 1
   h := hs_Index( "rdd_hsx_table_b", {|| cName := NAME, dbSelectArea( 2 ), cName }, 1, 1 )
   ? "index, a key that selects another area:", Select(), hs_KeyCount( h ), hs_Set( h, "zebra" ), hs_Next( h ), ;
      hs_Set( h, "smith" ), hs_Next( h ), hs_Close( h )
   SELECT 2
   USE
   SELECT 1
   ? "ZAP drops it:", hs_Filter( "rdd_hsx_table", "smith" )
   ZAP
   AddRecord( "Zed", "z" )
   Shown()
   ZAP
   ? "index, no record:", h := hs_Index( "rdd_hsx_table_b", "NAME", , 1 ), hs_KeyCount( h ), hs_Close( h ), ;
      h := hs_Index( "rdd_hsx_table_b", 5, , 1 ), hs_Close( h )
   CLOSE
   Midway()

   h := hs_Create( "rdd_hsx_table_c", , , .T., 3 )
   hs_Add( h, "gr" + Chr( 129 ) + "n" )
   hs_Add( h, "GR" + Chr( 154 ) + "N" )
   ? "codepage's case:", hs_Set( h, "gr" + Chr( 129 ) ), hs_Next( h ), hs_Next( h ), hs_Next( h )
   SET CODEPAGE TO "CP850"
   ? "under CP850:", hs_Set( h, "gr" + Chr( 129 ) ), hs_Next( h ), hs_Next( h ), hs_Next( h ), ;
      hs_Verify( h, "GR" + Chr( 154 ) + "N", "r" + Chr( 129 ) )
   ? "the case-blind form too:", hs_Verify( {|| "GR" + Chr( 154 ) + "N" }, Chr( 129 ), .T. )
   hs_Close( h )
   SET CODEPAGE TO "UTF8"

   FErase( "rdd_hsx_table.dbf" )
   FErase( "rdd_hsx_table.hsx" )
   FErase( "rdd_hsx_table_b.hsx" )
   FErase( "rdd_hsx_table_c.hsx" )
   FErase( "rdd_hsx_table_e.hsx" )
   FErase( "rdd_hsx_table_o.dbf" )
   FErase( "rdd_hsx_table_p.dbf" )
   FErase( "rdd_hsx_table_n.ntx" )
   FErase( "rdd_hsx_table_r.hsx" )
RETURN

// Code that hs_Filter() and hs_Index() run changing what they work on: a verifying expression that clears or sets
// the filter, or packs the table (-25, no map left); a relation's move that closes the index hs_Index() makes (-18).
STATIC PROCEDURE Midway()
   FIELD NAME
   LOCAL h, cName
   USE rdd_hsx_table EXCLUSIVE
   AddRecord( "John Smith", "a" )
   AddRecord( "Mary Smith", "b" )
   AddRecord( "Ann Jones", "c" )
   h := hs_Index( "rdd_hsx_table_r", "NAME", , 1 )
   ? "verifier clears the filter:", hs_Filter( h, "smith", {|| dbClearFilter(), NAME } ), dbFilter()
   Shown()
   ? "verifier sets a filter:", hs_Filter( h, "smith", {|| dbSetFilter( {|| .T. }, ".T." ), NAME } ), dbFilter()
   Shown()
   dbClearFilter()
   ? "verifier packs:", hs_Filter( h, "smith", {|| __dbPack(), NAME } ), hs_Filter( h, "smith" )
   Shown()
   hs_Close( h )
   INDEX ON NAME TO rdd_hsx_table_n
   dbCreate( "rdd_hsx_table_p", { { "K", "C", 5, 0 } } )
   USE rdd_hsx_table_p NEW
   APPEND BLANK
   APPEND BLANK
   GO TOP
   dbSetRelation( "rdd_hsx_table", {|| hs_Close( 0 ), "x" }, "x", .T. )
   SELECT rdd_hsx_table
   ? "a relation's move closes the index:", ;
      hs_Index( "rdd_hsx_table_r", {|| cName := NAME, rdd_hsx_table_p->( dbSkip() ), cName } ), ;
      hs_Close( 0 )
   CLOSE ALL
RETURN

STATIC PROCEDURE AddRecord( cName, cNote )
   FIELD NAME, NOTE
   APPEND BLANK
   REPLACE NAME WITH cName, NOTE WITH cNote
RETURN

// The records the area shows, from the top; the current one is kept.
STATIC PROCEDURE Shown()
   LOCAL nRec := RecNo(), cList := ""
   GO TOP
   DO WHILE ! Eof()
      cList += " " + LTrim( Str( RecNo() ) )
      SKIP
   ENDDO
   GO nRec
   ?? " shown:" + cList
RETURN

// The entries hs_Next() finds for a value.
STATIC PROCEDURE Matches( h, cValue )
   LOCAL n, cList := ""
   ? "find [" + cValue + "]:", hs_Set( h, cValue )
   DO WHILE ( n := hs_Next( h ) ) > 0
      cList += " " + LTrim( Str( n ) )
   ENDDO
   ?? cList, n
RETURN

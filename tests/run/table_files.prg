// dbExists, dbDrop and dbRename (Harbour's, docs/rdd.md#a-tables-files): a table with its memo and production order
// files for each driver, an order bag alone, names with and without extensions, the two-argument rename with a driver,
// a new name in another directory, SET DEFAULT, FError() after each. Where xbase is safer than the reference: a name
// already there is not replaced (5), files an area has open are refused (32, FErase and FRename too), a bag named for
// a driver without orders is not its table, and a directory is no table.
REQUEST DBFCDX, DBFNDX, DBFMDX, DBFMEMO, DBFBLOB

FIELD NAME

PROCEDURE Main()
   CleanUp()
   Make( "tbla", "DBFCDX" )
   ? "exists", dbExists( "tbla", , "DBFCDX" ), dbExists( "tbla.dbf", , "DBFCDX" ), dbExists( "nothere", , "DBFCDX" )
   ? "bag exists", dbExists( "tbla", "tbla", "DBFCDX" ), dbExists( "tbla", "nobag", "DBFCDX" )
   Files( "before" )
   ? "rename", dbRename( "tbla", , "tblb", "DBFCDX" ), FError()
   Files( "renamed" )
   MemoWrit( "tblz.dbf", "x" )
   ? "rename onto a file there", dbRename( "tblb", , "tblz", "DBFCDX" ), FError() == 5
   FErase( "tblz.dbf" )
   MemoWrit( "tblz.cdx", "x" )
   ? "rename onto a companion there", dbRename( "tblb", , "tblz", "DBFCDX" ), FError() == 5
   FErase( "tblz.cdx" )
   Files( "kept" )
   ? "rename missing", dbRename( "nothere", , "x", "DBFCDX" ), FError()
   ? "two arguments", dbRename( "tblb", "tbld", , "DBFCDX" ), dbExists( "tbld", , "DBFCDX" )
   Files( "two arguments" )
   ? "back", dbRename( "tbld", "tblb", , "DBFCDX" )
   USE tblb VIA "DBFCDX" SHARED
   ? "drop while open", dbDrop( "tblb", , "DBFCDX" ), FError()
   ? "rename while open", dbRename( "tblb", , "tble", "DBFCDX" ), FError()
   ? "FErase while open", FErase( "tblb.fpt" ), FError(), "FRename while open", FRename( "tblb.cdx", "tblq.cdx" ), FError()
   ? "opened", Alias(), FieldGet( 1 ), FieldGet( 2 ), ordKey( 1 )
   USE
   Files( "after the refusals" )
   ? "drop", dbDrop( "tblb", , "DBFCDX" ), FError()
   Files( "dropped" )
   ? "drop missing", dbDrop( "tblb", , "DBFCDX" ), FError()
   ? "empty names", dbDrop( "", , "DBFCDX" ), dbExists( "", , "DBFCDX" ), dbRename( "tblb", , "", "DBFCDX" )

   dbCreate( "tblc", { { "NAME", "C", 10, 0 } }, "DBFNTX" )
   USE tblc VIA "DBFNTX"
   INDEX ON NAME TO tblcbag
   USE
   ? "bag", dbExists( "tblc", "tblcbag", "DBFNTX" ), dbDrop( "tblc", "tblcbag", "DBFNTX" ), ;
      dbExists( "tblc", "tblcbag", "DBFNTX" ), "table stays", dbExists( "tblc", , "DBFNTX" )
   ? "drop ntx", dbDrop( "tblc", , "DBFNTX" )

   dbCreate( "tbln", { { "NAME", "C", 4, 0 } }, "DBFNTX" )
   MemoWrit( "tblo.dbt", "a memo file the table has not" )
   ? "a companion of the new name there", dbRename( "tbln", , "tblo", "DBFNTX" ), FError(), dbExists( "tbln", , "DBFNTX" )
   FErase( "tblo.dbt" )
   dbCreate( "tblo", { { "NAME", "C", 4, 0 } }, "DBFNTX" )
   USE tblo VIA "DBFNTX" SHARED
   ? "onto an open table", dbRename( "tbln", , "tblo", "DBFNTX" ), FError()
   USE
   ? "another flow has it open", AnotherFlow( "tbln" )
   ? "letter case only", dbRename( "tbln", , "TBLN", "DBFNTX" ), dbExists( "tbln", , "DBFNTX" ), dbDrop( "tbln", , "DBFNTX" ), ;
      dbDrop( "tblo", , "DBFNTX" )

   Make( "tblf", "DBFNDX" )
   ? "ndx", dbRename( "tblf", , "tblg", "DBFNDX" ), dbDrop( "tblg", , "DBFNDX" )
   Make( "tblf", "DBFMDX" )
   Files( "mdx" )
   ? "mdx", dbRename( "tblf", , "tblg", "DBFMDX" ), dbExists( "tblg", , "DBFMDX" )
   Files( "mdx renamed" )
   ? "mdx drop", dbDrop( "tblg", , "DBFMDX" )

   MemoWrit( "tbls.txt", "one" + Chr( 13 ) + Chr( 10 ) )
   ? "sdf", dbExists( "tbls", , "SDF" ), "a bag of a driver without orders", dbDrop( "tbls", "tbls", "SDF" ), ;
      dbExists( "tbls", , "SDF" ), dbDrop( "tbls", , "SDF" ), dbExists( "tbls", , "SDF" )

   MakeDir( "tbldir" )
   ? "into a directory", dbCreate( "tblh", { { "NAME", "C", 4, 0 } }, "DBFNTX" ) == NIL, ;
      dbRename( "tblh", , "tbldir/tblh", "DBFNTX" ), dbExists( "tbldir/tblh", , "DBFNTX" ), ;
      dbDrop( "tbldir/tblh", , "DBFNTX" )
   MakeDir( "tblk.dbf" )
   ? "a directory is no table", dbExists( "tblk", , "DBFNTX" ), dbDrop( "tblk", , "DBFNTX" )
   DirRemove( "tblk.dbf" )

   SET DEFAULT TO tbldir
   Make( "tblm", "DBFCDX" )
   SET DEFAULT TO
   ? "default", dbExists( "tblm", , "DBFCDX" ), dbExists( "tbldir/tblm", , "DBFCDX" )
   SET DEFAULT TO tbldir
   ? "found there", dbExists( "tblm", , "DBFCDX" )
   SET DEFAULT TO
   SET PATH TO tbldir
   ? "found on the path", dbExists( "tblm", , "DBFCDX" ), dbRename( "tblm", , "tblw", "DBFCDX" ), ;
      dbExists( "tbldir/tblw", , "DBFCDX" ), dbDrop( "tblw", , "DBFCDX" ), dbExists( "tbldir/tblw.fpt", , "DBFCDX" )
   SET PATH TO
   DirRemove( "tbldir" )

   SET MFILEEXT TO ".tbx"
   dbCreate( "tblp", { { "NOTE", "M", 10, 0 } }, "DBFMEMO" )
   MemoWrit( "tblv.tbx", "not the blob's" )
   dbCreate( "tblv", {}, "DBFBLOB" )
   Files( "memo and blob" )
   ? "blob", dbExists( "tblv", , "DBFBLOB" ), dbDrop( "tblv", , "DBFBLOB" ), File( "tblv.tbx" )
   FErase( "tblv.tbx" )
   ? "dbfmemo", dbRename( "tblp", , "tblr", "DBFMEMO" ), dbExists( "tblr", , "DBFMEMO" ), File( "tblr.tbx" )
   ? "dbfmemo drop", dbDrop( "tblr", , "DBFMEMO" )
   SET MFILEEXT TO ""
   Files( "end" )
   CleanUp()
   RETURN

// Another thread holds the table open in an area of its own while this flow's dbDrop and dbRename try it (32 each)
STATIC FUNCTION AnotherFlow( cName )
   LOCAL oOpened := Semaphore( 0 ), oDone := Semaphore( 0 ), oThread, cSeen
   oThread := ThreadStart( {|| Hold( cName, oOpened, oDone ) } )
   oOpened:Wait()
   cSeen := LTrim( Str( iif( dbDrop( cName, , "DBFNTX" ), 0, FError() ) ) ) + " " + ;
            LTrim( Str( iif( dbRename( cName, , "tblx", "DBFNTX" ), 0, FError() ) ) )
   oDone:Release()
   oThread:Join()
   RETURN cSeen

STATIC PROCEDURE Hold( cName, oOpened, oDone )
   USE ( cName ) VIA "DBFNTX" SHARED NEW
   oOpened:Release()
   oDone:Wait()
   USE

// A table of the driver with a memo field and, when the driver has production order files, an order in its own
STATIC PROCEDURE Make( cName, cDriver )
   dbCreate( cName, { { "NAME", "C", 10, 0 }, { "NOTE", "M", 10, 0 } }, cDriver )
   USE ( cName ) VIA cDriver EXCLUSIVE
   APPEND BLANK
   REPLACE NAME WITH "one", NOTE WITH "a note"
   IF cDriver $ "DBFCDX,DBFMDX"
      INDEX ON NAME TAG name
   ENDIF
   USE

STATIC PROCEDURE Files( cWhen )
   LOCAL aFiles := {}, aEntry
   FOR EACH aEntry IN Directory( "tbl*.*" )
      AAdd( aFiles, Lower( aEntry[ 1 ] ) )
   NEXT
   ASort( aFiles )
   ? cWhen + ":"
   AEval( aFiles, {| c | QQOut( " " + c ) } )

STATIC PROCEDURE CleanUp()
   LOCAL aEntry
   FOR EACH aEntry IN Directory( "tbl?.*" )
      FErase( aEntry[ 1 ] )
   NEXT
   FOR EACH aEntry IN Directory( "tblcbag.*" )
      FErase( aEntry[ 1 ] )
   NEXT

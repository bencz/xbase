// DBFMDX's locks between two areas of one program, which lock each other out as two programs do (docs/rdd.md, Inside
// the process). As two Clipper 5.3 programs do (traced under dosemu): while one holds the file lock, the other's
// RLock() fails at once (it tries the header's byte a few times) and its APPEND BLANK fails at once with NetErr() (it
// tries the append byte, which the file lock holds, once); once the lock goes, both work.
// The files start with "rml", deleted at the end.
REQUEST DBFMDX

FIELD K

PROCEDURE Main()
   rddSetDefault( "DBFMDX" )
   dbCreate( "rml", { { "K", "C", 10, 0 } } )
   USE rml EXCLUSIVE
   APPEND BLANK
   APPEND BLANK
   CLOSE
   USE rml SHARED NEW ALIAS one
   USE rml SHARED NEW ALIAS two
   ? "file lock", one->( FLock() )
   GO 1
   ? "record lock", RLock()
   APPEND BLANK
   ? "append", NetErr(), LastRec()
   one->( dbUnlock() )
   ? "record lock", RLock()
   APPEND BLANK
   ? "append", NetErr(), LastRec(), RecNo()
   ? "file lock", one->( FLock() )
   CLOSE ALL
   FErase( "rml.dbf" )
RETURN

// FoxPro's lock scheme (XB_LOCKS_FOXPRO, docs/rdd.md, The file protocol), which a driver written in C may choose:
// DBFFOX (rdd_fox_locks.c, DBFCDX with that scheme) in two areas, and DBFCDX (Clipper 5.3's scheme) in a third, on one
// table shared. Record locks at the record's offset from 0x40000000 (a FoxPro file lock covers them, a Clipper one
// too: its bytes go to 2,000,000,000), a new record locked; while the production file is open in the area, below
// 0x7FFFFFFE (past Clipper's file lock); a lock taken before the production file opened let go at both places.
// Clipper's record locks and FoxPro's do not exclude each other. The files start with "rfx", deleted at the end.
REQUEST DBFCDX

PROCEDURE Main()
   LOCAL i
   dbCreate( "rfxt", { { "K", "C", 6, 0 } }, "DBFFOX" )
   USE rfxt VIA "DBFFOX" EXCLUSIVE
   FOR i := 1 TO 5
      APPEND BLANK
      REPLACE FIELD->K WITH Str( i, 6 )
   NEXT
   INDEX ON FIELD->K TAG K
   CLOSE ALL
   SET AUTOPEN OFF
   USE rfxt VIA "DBFFOX" SHARED ALIAS F1 NEW
   USE rfxt VIA "DBFFOX" SHARED ALIAS F2 NEW
   USE rfxt VIA "DBFCDX" SHARED ALIAS CL NEW
   ? "rlock 3", F1->( dbRLock( 3 ) ), "same", F2->( dbRLock( 3 ) ), "next", F2->( dbRLock( 4 ) )
   F2->( dbUnlock() )
   ? "flock", F2->( FLock() ), "clipper rlock 3", CL->( dbRLock( 3 ) ), "clipper flock", CL->( FLock() )
   CL->( dbUnlock() )
   F1->( dbUnlock() )
   ? "flock now", F2->( FLock() ), "rlock 3", F1->( dbRLock( 3 ) )
   F2->( dbUnlock() )
   F1->( dbAppend() )
   ? "appended", F1->( RecNo() ), F2->( dbRLock( 6 ) ), F2->( LastRec() )
   F1->( dbUnlock() )
   ? "after", F2->( dbRLock( 6 ) )
   F2->( dbUnlock() )
   ? "rlock 2", F1->( dbRLock( 2 ) )
   F1->( ordListAdd( "rfxt" ) )
   ? "production", F1->( ordName( 1 ) ), "rlock 2", F2->( dbRLock( 2 ) )
   F1->( dbUnlock() )
   ? "released", F2->( dbRLock( 2 ) )
   F2->( dbUnlock() )
   ? "high rlock 2", F1->( dbRLock( 2 ) ), "low", F2->( dbRLock( 2 ) )
   F2->( dbUnlock() )
   ? "clipper flock", CL->( FLock() )
   CL->( dbUnlock() )
   F2->( ordListAdd( "rfxt" ) )
   ? "both high", F2->( dbRLock( 2 ) ), F2->( dbRLock( 5 ) ), F2->( FLock() )
   F1->( dbUnlock() )
   ? "flock now", F2->( FLock() ), F1->( dbRLock( 5 ) )
   CLOSE ALL
   AEval( Directory( "rfx*.*" ), {| a | FErase( a[ 1 ] ) } )
RETURN

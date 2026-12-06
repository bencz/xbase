// DBFCDX's locks, Clipper 5.3's, between the areas and the threads of one program: a record or file lock held in one
// area keeps another area of the same thread, and an area of another thread, from it until let go; then threads
// appending to one table opened SHARED in each, with its production CDX and an FPT memo, each changing its own keys:
// every append lands, the order and the memos stay right. The files start with "thrcdx", deleted at the end.
REQUEST DBFCDX

#define THREADS 2
#define EACH    200

FIELD WHO, SEQ, NOTE

PROCEDURE Main()
   LOCAL aThreads := {}, n, nFailed := 0, nWrong := 0, nCount := 0, cPrev := ""
   rddSetDefault( "DBFCDX" )
   dbCreate( "thrcdx", { { "WHO", "N", 2, 0 }, { "SEQ", "N", 5, 0 }, { "NOTE", "M", 10, 0 } } )
   USE thrcdx EXCLUSIVE
   APPEND BLANK
   INDEX ON Str( WHO, 2 ) + Str( SEQ, 5 ) TAG WS
   CLOSE ALL

   USE thrcdx SHARED ALIAS ONE NEW
   USE thrcdx SHARED ALIAS TWO NEW
   ONE->( dbGoto( 1 ) )
   TWO->( dbGoto( 1 ) )
   ? "one locks 1:", ONE->( RLock() ), "two locks 1:", TWO->( RLock() ), "two locks the file:", TWO->( FLock() ), ;
     "other thread:", ThreadStart( {|| Try() } ):Join()
   ONE->( dbUnlock() )
   ? "two locks the file:", TWO->( FLock() ), "one locks 1:", ONE->( RLock() ), "other thread:", ;
     ThreadStart( {|| Try() } ):Join()
   TWO->( dbUnlock() )
   ? "let go, other thread:", ThreadStart( {|| Try() } ):Join()
   CLOSE ALL

   FOR n := 1 TO THREADS
      AAdd( aThreads, ThreadStart( {| nWho | Appends( nWho ) }, n ) )
   NEXT
   FOR n := 1 TO THREADS
      nFailed += aThreads[ n ]:Join()
   NEXT
   USE thrcdx SHARED
   SET ORDER TO 1
   GO TOP
   DO WHILE !Eof()
      IF WHO > 0
         nCount++
         IF !( AllTrim( NOTE ) == LTrim( Str( WHO ) ) + "/" + LTrim( Str( SEQ ) ) )
            nWrong++
         ENDIF
      ENDIF
      IF Str( WHO, 2 ) + Str( SEQ, 5 ) < cPrev
         nWrong++
      ENDIF
      cPrev := Str( WHO, 2 ) + Str( SEQ, 5 )
      SKIP
   ENDDO
   ? "records", LastRec(), "in order", nCount, "failed", nFailed, "wrong", nWrong
   CLOSE ALL
   FErase( "thrcdx.dbf" )
   FErase( "thrcdx.cdx" )
   FErase( "thrcdx.fpt" )
RETURN

// Another thread's area: whether it gets record 1's lock and the file lock ("RF", "R-", "-F", "--").
STATIC FUNCTION Try()
   LOCAL c
   USE thrcdx SHARED
   GO 1
   c := iif( RLock(), "R", "-" )
   dbUnlock()
   c += iif( FLock(), "F", "-" )
   CLOSE ALL
RETURN c

// Appends EACH records, then changes its own keys under their record locks: the failures.
STATIC FUNCTION Appends( nWho )
   LOCAL i, nFailed := 0
   USE thrcdx SHARED
   FOR i := 1 TO EACH
      APPEND BLANK
      IF NetErr()
         nFailed++
         LOOP
      ENDIF
      REPLACE WHO WITH nWho, SEQ WITH EACH + i, NOTE WITH LTrim( Str( nWho ) ) + "/" + LTrim( Str( EACH + i ) )
      dbUnlock()
   NEXT
   GO TOP
   DO WHILE !Eof()
      IF WHO == nWho
         IF RLock()
            i := SEQ - EACH
            REPLACE SEQ WITH i, NOTE WITH LTrim( Str( nWho ) ) + "/" + LTrim( Str( i ) )
            dbUnlock()
         ELSE
            nFailed++
         ENDIF
      ENDIF
      SKIP
   ENDDO
   CLOSE ALL
RETURN nFailed

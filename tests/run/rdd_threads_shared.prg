// Threads appending to one table opened SHARED in each, with an NTX index and a memo: the header's, the index's and
// the memo's short locks another thread holds are waited for, so every append lands (no NetErr(), no error) and the
// index and the memo stay right.
#define THREADS 4
#define EACH    150
PROCEDURE Main()
   LOCAL aThreads := {}, n, nFailed := 0, cKeys := "", nWrong := 0
   FIELD WHO, SEQ, NOTE
   dbCreate( "THRSH", { { "WHO", "N", 2, 0 }, { "SEQ", "N", 5, 0 }, { "NOTE", "M", 10, 0 } } )
   USE THRSH EXCLUSIVE
   INDEX ON Str( WHO, 2 ) + Str( SEQ, 5 ) TO THRSH
   USE
   FOR n := 1 TO THREADS
      AAdd( aThreads, ThreadStart( {| nWho | Appends( nWho ) }, n ) )
   NEXT
   FOR n := 1 TO THREADS
      nFailed += aThreads[ n ]:Join()
   NEXT
   USE THRSH INDEX THRSH SHARED
   OutStd( "records", LastRec(), "failed", nFailed, Chr( 10 ) )
   GO TOP
   FOR n := 1 TO THREADS
      cKeys += Str( n, 2 )
   NEXT
   DO WHILE !Eof()
      IF !( AllTrim( NOTE ) == LTrim( Str( WHO ) ) + "/" + LTrim( Str( SEQ ) ) )
         nWrong++
      ENDIF
      SKIP
   ENDDO
   OutStd( "wrong memos", nWrong, Chr( 10 ) )
   SEEK Str( THREADS, 2 ) + Str( EACH, 5 )
   OutStd( "last key found", Found(), Chr( 10 ) )
   nWrong := 0
   GO TOP
   n := ""
   DO WHILE !Eof()
      IF Str( WHO, 2 ) + Str( SEQ, 5 ) < n
         nWrong++
      ENDIF
      n := Str( WHO, 2 ) + Str( SEQ, 5 )
      SKIP
   ENDDO
   OutStd( "out of order", nWrong, Chr( 10 ) )
   USE
   FErase( "THRSH.DBF" )
   FErase( "THRSH.NTX" )
   FErase( "THRSH.DBT" )
RETURN

STATIC FUNCTION Appends( nWho )
   LOCAL n, nFailed := 0
   FIELD WHO, SEQ, NOTE
   USE THRSH INDEX THRSH SHARED
   FOR n := 1 TO EACH
      APPEND BLANK
      IF NetErr()
         nFailed++
      ELSE
         REPLACE WHO WITH nWho, SEQ WITH n, NOTE WITH LTrim( Str( nWho ) ) + "/" + LTrim( Str( n ) )
         UNLOCK
      ENDIF
   NEXT
   USE
RETURN nFailed

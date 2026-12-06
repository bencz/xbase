// Fields assigned at the end of a table (the blank record after the last), as Clipper's (checked against CA-Clipper
// 5.3): REPLACE and FieldPut() there are read back (as the field stores them: cut to its width, rounded to its
// decimals; a memo as given) until the table moves (SKIP 0, GO, SKIP, APPEND BLANK, GO TOP), and never reach the file;
// DELETE there marks nothing. Shared, an assignment there needs the lock as for a record (DBFNTX/1022 without one, or
// with another record's; RLock() there or FLock() lets it), DELETE there is silent. xbase's own: COPY TO, SORT and
// TOTAL REST from the end a backward skip left copy nothing (Clipper's copies the blank record with its values).
// An error handler that closes the table while the value is refused ends the assignment. Also xbase's own: a value
// assigned at the end of a shared table under a lock never reaches the file (Clipper's then writes the record). The
// tables are "rdd_end_buffer.dbf" with its memo file and "rdd_end_buffer_c.dbf", deleted at the end.
#define NL Chr( 10 )
FIELD QTY, NAME, NOTE, WHEN, OK
PROCEDURE Main()
   LOCAL i, x
   dbCreate( "rdd_end_buffer", { { "QTY", "N", 3, 0 }, { "NAME", "C", 5, 0 }, { "NOTE", "M", 10, 0 }, ;
                                 { "WHEN", "D", 8, 0 }, { "OK", "L", 1, 0 } } )
   USE rdd_end_buffer NEW
   FOR i := 1 TO 3
      APPEND BLANK
      REPLACE QTY WITH i * 10, NAME WITH "n" + LTrim( Str( i ) )
   NEXT
   GO 99
   REPLACE QTY WITH 5, NAME WITH "abcdefg", NOTE WITH "memo", WHEN WITH CToD( "01/02/03" ), OK WITH .T.
   Show( "replace" )
   x := FieldPut( 1, 7 )
   OutStd( "fieldput", x, QTY, NL )
   SKIP 0
   Show( "skip 0" )
   GO 99
   Show( "go 99" )
   REPLACE QTY WITH 6
   GO BOTTOM
   SKIP
   Show( "bottom skip" )
   REPLACE QTY WITH 8
   SKIP -1
   SKIP
   Show( "skip -1 skip" )
   REPLACE QTY WITH 9
   dbSkip( 1 )
   Show( "skip at eof" )
   REPLACE QTY WITH 11
   APPEND BLANK
   Show( "append" )
   GO 99
   REPLACE QTY WITH 12
   DELETE
   OutStd( "deleted", Deleted(), NL )
   REPLACE QTY WITH 4.6
   OutStd( "decimals", QTY, NL )
   COMMIT
   OutStd( "lastrec", LastRec(), NL )
   CLOSE
   USE rdd_end_buffer NEW
   OutStd( "reopened", LastRec(), NL )
   GO TOP
   DO WHILE !Eof()
      OutStd( RecNo(), QTY, NAME, NL )
      SKIP
   ENDDO
   OutStd( "end", QTY, NAME, NL )
   SET FILTER TO QTY > 100
   GO TOP
   SKIP -1
   REPLACE QTY WITH 77
   OutStd( "hidden end", QTY, Eof(), NL )
   GO TOP
   OutStd( "go top", QTY, NL )
   GO TOP
   SKIP -1
   COPY TO rdd_end_buffer_c REST
   Copied( "copied" )
   GO TOP
   SKIP -1
   SORT TO rdd_end_buffer_c ON QTY REST
   Copied( "sorted" )
   GO TOP
   SKIP -1
   TOTAL ON QTY TO rdd_end_buffer_c REST
   Copied( "totaled" )
   CLOSE
   USE rdd_end_buffer SHARED NEW
   x := ErrorBlock( {| e | OutStd( "error", e:subSystem, e:subCode, e:description, NL ), Break( e ) } )
   GO BOTTOM
   SKIP
   BEGIN SEQUENCE
      REPLACE QTY WITH 5
   END SEQUENCE
   OutStd( "unlocked", QTY, NL )
   GO 1
   RLock()
   GO BOTTOM
   SKIP
   BEGIN SEQUENCE
      REPLACE QTY WITH 6
   END SEQUENCE
   OutStd( "record 1 locked", QTY, NL )
   dbUnlock()
   GO BOTTOM
   SKIP
   OutStd( "rlock at end", RLock(), NL )
   REPLACE QTY WITH 7
   OutStd( "after rlock", QTY, NL )
   dbUnlock()
   GO BOTTOM
   SKIP
   OutStd( "flock", FLock(), NL )
   REPLACE QTY WITH 8
   OutStd( "after flock", QTY, NL )
   dbUnlock()
   GO BOTTOM
   SKIP
   DELETE
   OutStd( "delete at end", Deleted(), LastRec(), NL )
   ErrorBlock( {|| dbCloseAll(), .F. } )
   FLock()
   REPLACE QTY WITH 99999
   OutStd( "closed by the handler", Used(), NL )
   ErrorBlock( x )
   FErase( "rdd_end_buffer_c.dbf" )
   FErase( "rdd_end_buffer.dbf" )
   FErase( "rdd_end_buffer.dbt" )
   FErase( "rdd_end_buffer.fpt" )
RETURN

STATIC PROCEDURE Show( c )
   OutStd( c, RecNo(), Eof(), QTY, "[" + NAME + "]", "[" + NOTE + "]", DToS( WHEN ), OK, NL )
RETURN

// The records of the table made from the end, its area closed and rdd_end_buffer's selected again.
STATIC PROCEDURE Copied( c )
   USE rdd_end_buffer_c NEW
   OutStd( c, LastRec(), NL )
   CLOSE
   SELECT rdd_end_buffer
RETURN

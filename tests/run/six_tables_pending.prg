// A change whose keys cannot be written (another area of the flow holds the order file's ROX lock) stays pending: the
// record is not written without them, the next writes try again, and a close drops it (docs/rdd.md#six-tables).

PROCEDURE Main()
   LOCAL n, oErr

   FErase( "six_pend.dbf" ); FErase( "six_pend.ntx" )
   dbCreate( "six_pend", { { "NAME", "C", 10, 0 } } )
   USE six_pend EXCLUSIVE
   FOR n := 1 TO 5
      APPEND BLANK
      REPLACE FIELD->NAME WITH "q" + Str( n, 1 )
   NEXT
   INDEX ON FIELD->NAME TO six_pend
   USE

   SELECT 1
   USE six_pend SHARED INDEX six_pend ALIAS a1
   SELECT 2
   USE six_pend SHARED INDEX six_pend ALIAS a2
   ? "rox", sx_ROXLock()
   SELECT 1
   GO 2
   RLock()
   REPLACE FIELD->NAME WITH "q9"
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      COMMIT
   RECOVER USING oErr
      ? "commit", oErr:subsystem, oErr:subCode, oErr:osCode
   END SEQUENCE
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      SKIP
   RECOVER USING oErr
      ? "skip", oErr:subsystem, oErr:subCode, oErr:osCode, RecNo(), FIELD->NAME
   END SEQUENCE
   ? "file", Name( 2 ), "other area", a2->( dbGoto( 2 ), FIELD->NAME )
   SELECT 2
   sx_ROXUnlock()
   SELECT 1
   COMMIT
   ? "after", Name( 2 ), Check()

   // pending when the area closes: the change goes, the record and its keys as they were
   SELECT 2
   sx_ROXLock()
   SELECT 1
   GO 3
   RLock()
   REPLACE FIELD->NAME WITH "q0"
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      COMMIT
   RECOVER USING oErr
      ? "commit", oErr:subsystem, oErr:subCode, oErr:osCode
   END SEQUENCE
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      USE
   RECOVER USING oErr
      ? "close", oErr:subsystem, oErr:subCode, oErr:osCode
   END SEQUENCE
   ? "closed", Used()
   SELECT 2
   sx_ROXUnlock()
   ? "dropped", Name( 3 ), Check()
   CLOSE ALL
   FErase( "six_pend.dbf" ); FErase( "six_pend.ntx" )
RETURN

// Record n's name as the file has it.
STATIC FUNCTION Name( n )
   LOCAL h := FOpen( "six_pend.dbf" ), cHeader := Space( 12 ), cName := Space( 10 ), nHeader, nRecord

   FRead( h, @cHeader, 12 )
   nHeader := Asc( SubStr( cHeader, 9, 1 ) ) + 256 * Asc( SubStr( cHeader, 10, 1 ) )
   nRecord := Asc( SubStr( cHeader, 11, 1 ) ) + 256 * Asc( SubStr( cHeader, 12, 1 ) )
   FSeek( h, nHeader + ( n - 1 ) * nRecord + 1 )
   FRead( h, @cName, 10 )
   FClose( h )
RETURN cName

// The order and the table agree: an entry a record, each its key; every name found.
STATIC FUNCTION Check()
   LOCAL nSeen := 0, lAgree := .T., n

   USE six_pend SHARED INDEX six_pend ALIAS chk NEW
   GO TOP
   DO WHILE ! Eof()
      ++nSeen
      lAgree := lAgree .AND. ordKeyVal() == FIELD->NAME
      SKIP
   ENDDO
   FOR n := 1 TO LastRec()
      GO n
      lAgree := lAgree .AND. dbSeek( FIELD->NAME ) .AND. RecNo() == n
   NEXT
   lAgree := lAgree .AND. nSeen == LastRec() .AND. ordKeyCount() == LastRec()
   USE
RETURN lAgree

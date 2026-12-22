// ROX locks of two order files held by two flows at once, each changing the keys of its record
// (docs/rdd.md#six-tables):
// a change whose write lock the other's hold keeps is a write error after a bounded try, never a wait that ends no
// more; a change that could not have its keys is never written without them, so the table and its orders agree.
#define CHANGES 3

PROCEDURE Main()
   LOCAL aThreads := {}, n

   FErase( "six_rox.dbf" ); FErase( "six_rox_x.ntx" ); FErase( "six_rox_y.ntx" )
   dbCreate( "six_rox", { { "NAME", "C", 10, 0 }, { "NUM", "N", 5, 0 } } )
   USE six_rox EXCLUSIVE
   FOR n := 1 TO 4
      APPEND BLANK
      REPLACE FIELD->NAME WITH "r" + Str( n, 1 ), FIELD->NUM WITH n
   NEXT
   INDEX ON FIELD->NAME TO six_rox_x
   INDEX ON FIELD->NUM TO six_rox_y
   USE
   FOR n := 1 TO 2
      AAdd( aThreads, ThreadStart( {| nWho | Changes( nWho ) }, n ) )
   NEXT
   FOR n := 1 TO 2
      ? "thread", n, "ended", aThreads[ n ]:Join()
   NEXT
   USE six_rox SHARED INDEX six_rox_x, six_rox_y
   ? "agree", Agree( 1 ), Agree( 2 )
   USE
   FErase( "six_rox.dbf" ); FErase( "six_rox_x.ntx" ); FErase( "six_rox_y.ntx" )
RETURN

// Holds both orders' ROX locks and changes its record's keys again and again; a change that fails (its write error)
// stays pending until it is had, and the one left at the end is rolled back.
STATIC FUNCTION Changes( nWho )
   LOCAL n, oErr

   USE six_rox SHARED INDEX six_rox_x, six_rox_y
   sx_ROXLock( 1 )
   sx_ROXLock( 2 )
   GO nWho
   FOR n := 1 TO CHANGES
      BEGIN SEQUENCE WITH {| e | Break( e ) }
         RLock()
         REPLACE FIELD->NAME WITH "t" + Str( nWho, 1 ) + Str( n, 1 ), FIELD->NUM WITH nWho * 100 + n
         COMMIT
      RECOVER USING oErr
         IF ! ( oErr:subCode == 1011 .AND. oErr:osCode == 33 )
            ? "unexpected", oErr:subsystem, oErr:subCode, oErr:osCode
         ENDIF
      END SEQUENCE
   NEXT
   sx_Rollback()
   sx_ROXUnlock( 1 )
   sx_ROXUnlock( 2 )
   USE
RETURN .T.

// Whether order n has one entry for each record, each its key.
STATIC FUNCTION Agree( nOrder )
   LOCAL nSeen := 0, lAgree := .T.

   ordSetFocus( nOrder )
   GO TOP
   DO WHILE ! Eof()
      ++nSeen
      lAgree := lAgree .AND. ordKeyVal() == IIf( nOrder == 1, FIELD->NAME, FIELD->NUM )
      SKIP
   ENDDO
RETURN lAgree .AND. nSeen == LastRec() .AND. ordKeyCount() == LastRec()

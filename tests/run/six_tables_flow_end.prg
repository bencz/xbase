// The end of a flow closes every table, also those a trigger's events open while the others close: their records are
// written; past a few passes no table opens any more, so the end always comes (docs/rdd.md#six-tables).
#include "six.ch"

STATIC s_nOpened := 0, s_nRefused := 0

PROCEDURE Main()
   FErase( "six_end.dbf" ); FErase( "six_end_b.dbf" ); FErase( "six_end_c.dbf" )
   dbCreate( "six_end", { { "N", "N", 5, 0 } } )
   dbCreate( "six_end_b", { { "N", "N", 5, 0 } } )
   dbCreate( "six_end_c", { { "N", "N", 5, 0 } } )

   // a thread's tables close as it ends: its trigger's POSTCLOSE appends to another table, opened then
   ThreadStart( {|| Ending( "AppendTrig" ) } ):Join()
   USE six_end_b
   ? "appended at the end", LastRec(), FIELD->N
   GO BOTTOM
   ? FIELD->N
   USE

   // a trigger that opens a table again at each close: the passes end
   ThreadStart( {|| Ending( "AgainTrig" ) } ):Join()
   ? "opened", s_nOpened, "refused", s_nRefused
   FErase( "six_end.dbf" ); FErase( "six_end_b.dbf" ); FErase( "six_end_c.dbf" )
RETURN

STATIC PROCEDURE Ending( cTrigger )
   sx_SetTrigger( TRIGGER_PENDING, cTrigger )
   USE six_end NEW
RETURN

FUNCTION AppendTrig( nEvent )
   LOCAL n

   IF nEvent == EVENT_POSTCLOSE
      USE six_end_b EXCLUSIVE NEW
      FOR n := 1 TO 2
         APPEND BLANK
         REPLACE FIELD->N WITH 41 + n
      NEXT
      ? "  in the trigger", LastRec()
   ENDIF
RETURN .T.

FUNCTION AgainTrig( nEvent )
   LOCAL oErr

   IF nEvent == EVENT_POSTCLOSE
      sx_SetTrigger( TRIGGER_PENDING, "AgainTrig" )
      BEGIN SEQUENCE WITH {| e | Break( e ) }
         USE six_end_c NEW
         ++s_nOpened
      RECOVER USING oErr
         ++s_nRefused
         ? "  refused", oErr:subsystem, oErr:subCode, oErr:genCode
      END SEQUENCE
   ENDIF
RETURN .T.

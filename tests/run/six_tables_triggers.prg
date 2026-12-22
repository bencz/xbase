// SIx's triggers (docs/rdd.md#six-tables): the events, their arguments, what the trigger's value and changes do
#include "six.ch"

STATIC s_nVeto := 0, s_lQuiet := .F.

PROCEDURE Main()
   LOCAL x, oErr

   FErase( "six_trg.dbf" )
   FErase( "six_trg.dbt" )
   dbCreate( "six_trg", { { "NAME", "C", 10, 0 }, { "NUM", "N", 5, 0 }, { "M", "M", 10, 0 } } )

   // PREUSE (the name as given, which the trigger may change) and POSTUSE; then the events of the operations
   ? "pending", sx_SetTrigger( TRIGGER_PENDING, "MyTrig" )
   USE six_trg EXCLUSIVE
   ? "after use", Alias(), sx_SetTrigger( 0 )
   APPEND BLANK
   ? "appended"
   REPLACE NAME WITH "abc"
   ? "replaced", "the value the trigger left is written"
   x := FIELD->NAME
   ? "read", x, "the value the trigger left is read"
   x := FieldGet( 2 )
   ? "read2", x
   REPLACE M WITH "memo"
   ? "memo", FIELD->M
   DELETE
   RECALL
   SKIP 0
   GO TOP
   ? "commit"
   COMMIT

   // .F. (or any value but .T.) refuses the operation, with no error
   ? "veto append"
   s_nVeto := EVENT_APPEND
   APPEND BLANK
   ? "after veto append", RecNo(), LastRec(), NetErr()
   // a write refused writes nothing, with no error (the reference's assignment raises BASE/1003)
   s_nVeto := EVENT_PUT
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      REPLACE NAME WITH "zzz"
   RECOVER USING oErr
      ? "put err", oErr:subsystem, oErr:subcode, oErr:description, oErr:operation
   END SEQUENCE
   ? "put via fieldput", FieldPut( 1, "yyy" )
   s_nVeto := 0
   ? "after veto put", FIELD->NAME
   // a read refused gives what the trigger left, with no error (the reference's reference raises BASE/1003)
   s_nVeto := EVENT_GET
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      x := FIELD->NAME
   RECOVER USING oErr
      ? "get err", oErr:subsystem, oErr:subcode, oErr:description, oErr:operation
   END SEQUENCE
   ? "get via fieldget", FieldGet( 1 )
   ? "after veto get", x
   s_nVeto := EVENT_DELETE
   DELETE
   ? "after veto delete", Deleted()
   s_nVeto := EVENT_RECALL
   s_lQuiet := .T.
   DELETE
   RECALL
   s_lQuiet := .F.
   ? "after veto recall", Deleted()
   s_nVeto := EVENT_ZAP
   ZAP
   ? "after veto zap", LastRec()
   s_nVeto := EVENT_PACK
   PACK
   ? "after veto pack", LastRec(), Deleted()
   s_nVeto := EVENT_PRECLOSE
   CLOSE
   ? "after veto close", Used(), Alias()
   dbCloseArea()
   CLOSE ALL
   ? "after veto close all", Used(), Alias()
   USE six_trg EXCLUSIVE
   ? "after veto use over it", Used(), Alias(), sx_SetTrigger( 0 )

   // Turned off, on, removed, installed (a name of no function removes it); the name before
   ? "settrigger disable", sx_SetTrigger( TRIGGER_DISABLE )
   s_nVeto := 0
   APPEND BLANK
   ? "enable", sx_SetTrigger( TRIGGER_ENABLE )
   APPEND BLANK
   ? "remove", sx_SetTrigger( TRIGGER_REMOVE ), sx_SetTrigger( 0 )
   APPEND BLANK
   ? "enable none", sx_SetTrigger( TRIGGER_ENABLE ), sx_SetTrigger( 0 )
   APPEND BLANK
   ? "install", sx_SetTrigger( TRIGGER_INSTALL, "MyTrig" ), sx_SetTrigger( 0 )
   ? "install unknown", sx_SetTrigger( TRIGGER_INSTALL, "NoSuchFunc" ), sx_SetTrigger( 0 )
   ? "install back", sx_SetTrigger( TRIGGER_INSTALL, "mytrig" ), sx_SetTrigger( 0 )
   ? "bad", sx_SetTrigger(), sx_SetTrigger( "x" ), sx_SetTrigger( 99 ), sx_SetTrigger( TRIGGER_INSTALL ), ;
     sx_SetTrigger( TRIGGER_INSTALL, 5 )
   CLOSE
   ? "no area", sx_SetTrigger( TRIGGER_DISABLE ), sx_SetTrigger( TRIGGER_INSTALL, "MyTrig" ), Used()

   // A refused opening leaves the area free, with no error
   ? "pending veto use"
   sx_SetTrigger( TRIGGER_PENDING, "MyTrig" )
   s_nVeto := EVENT_PREUSE
   USE six_trg
   ? "after veto use", Used(), NetErr()
   s_nVeto := 0
   // the trigger names the file to open
   sx_SetTrigger( TRIGGER_PENDING, "RenTrig" )
   USE six_trg
   ? "renamed use", Used(), Alias(), sx_TableName()
   CLOSE
   // a pending trigger is taken once, by the next table opened
   sx_SetTrigger( TRIGGER_PENDING, "MyTrig" )
   sx_SetTrigger( TRIGGER_PENDING, "RenTrig" )
   USE six_trg
   CLOSE
   USE six_trg
   ? "taken once", sx_SetTrigger( 0 )
   CLOSE
   // "" or a name of no function: none
   sx_SetTrigger( TRIGGER_PENDING, "MyTrig" )
   sx_SetTrigger( TRIGGER_PENDING, "" )
   USE six_trg
   ? "cleared", sx_SetTrigger( 0 )
   CLOSE
   // another driver's pending trigger is not this one's; a driver of no name is DBCMD/2019
   sx_SetTrigger( TRIGGER_PENDING, "MyTrig", "DBFCDX" )
   USE six_trg
   ? "other driver", sx_SetTrigger( 0 )
   CLOSE
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      sx_SetTrigger( TRIGGER_PENDING, "MyTrig", "NODRIVER" )
   RECOVER USING oErr
      ? "no driver", oErr:subsystem, oErr:subcode, oErr:description
   END SEQUENCE
   sx_SetTrigger( TRIGGER_PENDING, "", "DBFCDX" )

   // sx_DefTrigger() removes itself at PREUSE: the table opens with no trigger
   ? "deftrigger", sx_DefTrigger( EVENT_PREUSE, 1, 0, "x" ), sx_DefTrigger( EVENT_UPDATE, 1, 0 )
   sx_SetTrigger( TRIGGER_PENDING, "sx_DefTrigger" )
   USE six_trg
   ? "deftrig use", Used(), sx_SetTrigger( 0 )
   CLOSE

   // An error in the trigger goes to the program; the table stays open
   sx_SetTrigger( TRIGGER_PENDING, "ErrTrig" )
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      USE six_trg
   RECOVER USING oErr
      ? "err in trigger", oErr:description, oErr:operation
   END SEQUENCE
   ? Used()
   CLOSE ALL

   // A value that is not .T. refuses (the reference's area is left half open)
   sx_SetTrigger( TRIGGER_PENDING, "NumTrig" )
   USE six_trg
   ? "numtrig", Used()

   // In another area: its number
   SELECT 3
   sx_SetTrigger( TRIGGER_PENDING, "MyTrig" )
   USE six_trg ALIAS other
   ? "area", Select(), Alias()
   CLOSE

   // A trigger that writes the record at UPDATE: its write goes with that change, the other records untouched
   sx_SetTrigger( TRIGGER_PENDING, "StampTrig" )
   USE six_trg EXCLUSIVE
   GO 1
   REPLACE NAME WITH "stamped"
   GO 2
   GO 3
   GO TOP
   DO WHILE ! Eof()
      ?? Str( FIELD->NUM, 3 )
      SKIP
   ENDDO
   CLOSE
   ? "end"
RETURN

EXIT PROCEDURE Cleanup()
   s_nVeto := 0
   s_lQuiet := .T.
   CLOSE ALL
   FErase( "six_trg.dbf" )
   FErase( "six_trg.dbt" )
RETURN

FUNCTION MyTrig( nEvent, nArea, nField, xVal )
   IF ! s_lQuiet
      ? "  trig", nEvent, nArea, nField, ValType( xVal ), xVal, PCount(), Alias(), RecNo()
   ENDIF
   IF nEvent == EVENT_PUT .AND. ValType( xVal ) $ "CM"
      xVal := Upper( xVal )
   ENDIF
   IF nEvent == EVENT_GET .AND. ValType( xVal ) $ "CM"
      xVal := "[" + xVal + "]"
   ENDIF
   IF nEvent == s_nVeto
      IF ! s_lQuiet
         ? "  veto"
      ENDIF
      RETURN .F.
   ENDIF
RETURN .T.

FUNCTION RenTrig( nEvent, nArea, nField, xVal )
   ? "  ren", nEvent, nArea, nField, xVal
   IF nEvent == EVENT_PREUSE
      xVal := "six_trg.dbf"
   ENDIF
RETURN .T.

FUNCTION ErrTrig( nEvent )
   ? "  err", nEvent
   IF nEvent == EVENT_POSTUSE
      RETURN 1 + "a"
   ENDIF
RETURN .T.

FUNCTION StampTrig( nEvent )
   IF nEvent == EVENT_UPDATE
      ? "  update", RecNo()
      FieldPut( 2, FIELD->NUM + 1 )
   ENDIF
RETURN .T.

FUNCTION NumTrig( nEvent )
   ? "  num", nEvent
RETURN 1

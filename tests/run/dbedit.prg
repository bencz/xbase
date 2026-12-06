// dbEdit(), as Clipper's (checked against CA-Clipper 5.3, screen by screen and call by call): every field by default,
// columns of expressions (a field, an expression, an alias's field headed on two lines, a memory variable), pictures
// (the cells their text), a memo field (its cells <Memo>), headings, separators and footings as arrays or strings
// (arrays shorter than the columns), the default separators, a window out of order or off the screen, the moves, the
// user function's calls (DE_IDLE at the start and after the moves, DE_HITTOP, DE_HITBOTTOM, DE_EXCEPT, DE_EMPTY) and
// what it gives back (DE_CONT, DE_REFRESH, DE_ABORT, the record moved), keys typed ahead (no SET KEY, no idle call
// until they are taken), the result and the cursor after it. The keys come from KEYBOARD, the user functions putting
// the next ones each time they are called idle. xbase's own, where Clipper's fails (TBROWSE/1001): a top and a left
// corner past the screen give the screen's edge.
#include "dbedit.ch"
#include "inkey.ch"
#define NL Chr( 10 )
MEMVAR mVal
STATIC s_aChunks := {}
PROCEDURE Main()
   LOCAL i, x
   PUBLIC mVal := "memvar"
   SetKey( K_CTRL_K, {|| OutStd( "set key", NL ) } )
   SetColor( "W/N,N/W,,,GR+/B" )
   FErase( "dbedit_t.dbf" )
   FErase( "dbedit_t.dbt" )
   dbCreate( "dbedit_t", { { "NAME", "C", 12, 0 }, { "AMT", "N", 8, 2 }, { "BORN", "D", 8, 0 }, { "OK", "L", 1, 0 }, ;
                           { "NOTE", "C", 30, 0 }, { "CODE", "N", 4, 0 }, { "MEMO", "M", 10, 0 } } )
   USE dbedit_t NEW
   FOR i := 1 TO 20
      APPEND BLANK
      FieldPut( 1, "name" + LTrim( Str( i ) ) )
      FieldPut( 2, i * 1.5 )
      FieldPut( 3, CToD( "01/" + StrZero( i, 2 ) + "/1990" ) )
      FieldPut( 4, i % 2 == 0 )
      FieldPut( 5, Replicate( Chr( 64 + i ), 25 ) )
      FieldPut( 6, i * 7 )
      FieldPut( 7, "text " + LTrim( Str( i ) ) )
   NEXT
   GO TOP
   CLS
   Keys( { Chr( K_DOWN ) + Chr( K_DOWN ) + Chr( K_CTRL_K ) + Chr( K_PGDN ) + Chr( K_CTRL_PGUP ) + Chr( K_RIGHT ) + ;
           Chr( K_CTRL_END ) + Chr( K_CTRL_HOME ) + Chr( K_DOWN ) + "x" + Chr( K_ENTER ) } )
   x := dbEdit( 2, 2, 14, 60 )
   Done( "e1", x )
   GO 5
   CLS
   Keys( { Chr( K_DOWN ) + Chr( K_RIGHT ) + Chr( K_RIGHT ) + Chr( K_RIGHT ) + Chr( K_PGUP ) + Chr( K_ESC ) } )
   x := dbEdit( 3, 5, 15, 70, { "NAME", "AMT*2", "Upper(NAME)", "mVal", "dbedit_t->CODE", "OK" }, , ;
                { "@!", "9999.9" }, { "Name;first", "Twice" }, "=", " | ", "-", { "f1", "f2;x" } )
   Done( "e2", x )
   GO TOP
   CLS
   Keys( { Chr( K_DOWN ), "s" + Chr( K_UP ), Chr( K_UP ), Chr( K_CTRL_K ) + Chr( K_DOWN ), "r", "g", ;
           Chr( K_ENTER ) + Chr( K_RIGHT ), Chr( K_PGDN ), Chr( K_PGDN ) + Chr( K_PGDN ), Chr( K_ESC ) } )
   x := dbEdit( 1, 0, 12, 79, { "NAME", "CODE" }, "Udf", "999", "Head", { "*", "#" }, { "|", "!" }, "~", "Foot" )
   Done( "e3", x )
   GO BOTTOM
   SKIP
   CLS
   x := dbEdit( 1, 0, 12, 79, { "NAME", "CODE", "AMT", "MEMO" }, "Shown", , , { "*" }, { "|" }, { "~" }, { "Foot1" } )
   Done( "e4", x )
   GO 3
   CLS
   x := dbEdit( 20, 70, 10, 5, { "NAME", "", "CODE" }, "Shown" )
   Done( "e5", x )
   CLS
   x := dbEdit( 30, 90, 40, 100, { "NAME", "CODE" }, "Shown" )
   Done( "e5b", x )
   ZAP
   CLS
   x := dbEdit( 1, 0, 12, 79, { "NAME", "CODE" }, "Shown" )
   Done( "e6", x )
   CLOSE
   FErase( "dbedit_t.dbf" )
   FErase( "dbedit_t.dbt" )
   OutStd( "no table", dbEdit(), NL )
RETURN

// dbEdit()'s result, the record, the cursor and its shape after it, and the screen.
STATIC PROCEDURE Done( cName, x )
   OutStd( cName, x, RecNo(), Row(), Col(), SetCursor(), NL )
   __ScreenDump()
RETURN

// The keys of the next calls: the first chunk put now, the others each time the user function is called idle.
STATIC PROCEDURE Keys( aChunks )
   s_aChunks := aChunks
   Feed()
RETURN

STATIC PROCEDURE Feed()
   IF !Empty( s_aChunks )
      KEYBOARD s_aChunks[ 1 ]
      ADel( s_aChunks, 1 )
      ASize( s_aChunks, Len( s_aChunks ) - 1 )
   ENDIF
RETURN

// Esc ends; "r" asks for DE_REFRESH, "g" moves the record, "s" shows the screen; the screen shown when idle.
FUNCTION Udf( nMode, nCol )
   LOCAL nKey := LastKey(), nRequest := DE_CONT
   OutStd( "udf", nMode, nCol, nKey, RecNo(), Row(), Col(), SetCursor(), NL )
   DO CASE
   CASE nMode == DE_EXCEPT
      DO CASE
      CASE nKey == K_ESC
         nRequest := DE_ABORT
      CASE nKey == Asc( "r" )
         nRequest := DE_REFRESH
      CASE nKey == Asc( "g" )
         GO 10
      CASE nKey == Asc( "s" )
         __ScreenDump()
      ENDCASE
   OTHERWISE
      __ScreenDump()
      Feed()
   ENDCASE
RETURN nRequest

// The screen shown, then dbEdit() ended.
FUNCTION Shown( nMode, nCol )
   OutStd( "shown", nMode, nCol, RecNo(), Row(), Col(), NL )
   __ScreenDump()
RETURN DE_ABORT

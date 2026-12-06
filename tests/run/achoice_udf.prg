// AChoice()'s user function, as Clipper's (checked against CA-Clipper 5.3): the keys AChoice() moves with and those it
// leaves to the function (AC_EXCEPT), the calls when no key waits after a move (AC_IDLE, none at the start nor after
// AC_CONT or AC_REDRAW), past the first and the last item (AC_HITTOP, AC_HITBOTTOM, the window showing the items
// beyond), no item that can be chosen (AC_NOITEM, called once), what the function gives back (AC_ABORT, AC_SELECT,
// AC_CONT, AC_GOTO, AC_REDRAW with the items changed, the array shrunk or grown, the current item made one that cannot
// be chosen (the next that can, else the one before; with none left AC_NOITEM, then 0), another number, NIL), the
// arguments, the cursor and its shape in the calls and after. The keys come from KEYBOARD, the next ones put each time the
// function is called idle.
#include "achoice.ch"
#include "inkey.ch"
#define NL Chr( 10 )
STATIC s_aChunks, s_aItems, s_aSelect
PROCEDURE Main()
   LOCAL a := { "One", "Two", "-------", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten" }
   LOCAL l := { .T., .T., .F., .T., .T., "1==2", .T., .T., .T., .T., .F. }
   SetColor( "W/N,N/W,,,GR+/B" )
   CLS
   @ 4, 9 TO 9, 21
   s_aItems := AClone( a )
   Keys( { Chr( K_UP ) + Chr( K_DOWN ), Chr( K_DOWN ) + Chr( K_DOWN ) + Chr( K_DOWN ) + Chr( K_DOWN ), ;
           Chr( K_END ), Chr( K_HOME ), Chr( K_LEFT ), Chr( K_CTRL_PGDN ), Chr( K_DOWN ) + Chr( K_CTRL_HOME ), ;
           Chr( K_PGDN ), Chr( K_CTRL_PGDN ) + Chr( K_PGDN ) + Chr( K_PGUP ), "R" + Chr( K_DOWN ), "C" + Chr( K_UP ), ;
           "t", "x", "Q" + Chr( K_DOWN ), Chr( K_ENTER ) } )
   Out( "u1", AChoice( 5, 10, 8, 20, s_aItems, l, "Udf" ) )
   Keys( { "q" + Chr( K_ESC ) } )
   Out( "u2", AChoice( 5, 10, 8, 20, a, l, "Udf", 5 ) )
   Out( "u3", AChoice( 5, 10, 8, 20, a, .F., "Udf" ) )
   Keys( { Chr( K_DOWN ), Chr( K_ENTER ) } )
   Out( "u4", AChoice( 5, 10, 8, 20, a, l, "Udf2" ) )
   Keys( { Chr( K_ENTER ) } )
   Out( "u5", AChoice( 5, 10, 8, 20, a, l, "Udf3" ) )
   Out( "u6", AChoice( 5, 10, 8, 20, {}, l, "Udf" ) )
   Keys( { Chr( K_DOWN ) + Chr( K_DOWN ) + Chr( K_DOWN ), Chr( K_DOWN ), Chr( K_DOWN ) } )
   Out( "u7", AChoice( 5, 10, 8, 20, a, l, "Udf4" ) )
   s_aItems := { "One", "Two", "Three", "Four", "Five", "Six" }
   Keys( { "R" + Chr( K_DOWN ), Chr( K_DOWN ) + Chr( K_ENTER ) } )
   Out( "r1", AChoice( 5, 10, 8, 20, s_aItems, .T., "Resized" ) )
   s_aItems := { "One", "Two", "Three", "Four", "Five", "Six" }
   Keys( { Chr( K_DOWN ) + Chr( K_DOWN ) + Chr( K_DOWN ) + Chr( K_DOWN ), "R" + Chr( K_UP ), Chr( K_ENTER ) } )
   Out( "r2", AChoice( 5, 10, 8, 20, s_aItems, .T., "Resized" ) )
   s_aItems := { "One", "Two", "Three", "Four", "Five", "Six" }
   Keys( { Chr( K_DOWN ), "G" + Chr( K_DOWN ), Chr( K_ENTER ) } )
   Out( "r3", AChoice( 5, 10, 8, 20, s_aItems, .T., "Resized" ) )
   s_aItems := { "A", "B", "C", "D", "E" }
   s_aSelect := { .T., .T., .T., .T., .T. }
   Keys( { Chr( K_DOWN ) + Chr( K_DOWN ) + Chr( K_DOWN ), "X" + Chr( K_ENTER ) } )
   Out( "s1", AChoice( 5, 10, 8, 20, s_aItems, s_aSelect, "Unselected" ) )
   s_aSelect := { .T., .T., .T., .T., .T. }
   Keys( { Chr( K_DOWN ) + Chr( K_DOWN ) + Chr( K_DOWN ) + Chr( K_DOWN ), "Y" + Chr( K_ENTER ) } )
   Out( "s2", AChoice( 5, 10, 8, 20, s_aItems, s_aSelect, "Unselected" ) )
   s_aSelect := { .T., .T., .T., .T., .T. }
   Keys( { Chr( K_DOWN ), "Z" } )
   Out( "s3", AChoice( 5, 10, 8, 20, s_aItems, s_aSelect, "Unselected" ) )
RETURN

// The keys of the next calls: the first chunk put now, the others each time the function is called idle.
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

FUNCTION Udf( nMode, nCur, nRow )
   LOCAL nKey := LastKey(), n := AC_CONT
   OutStd( "udf", nMode, nCur, nRow, nKey, Row(), Col(), SetCursor(), NL )
   __ScreenDump()
   DO CASE
   CASE nMode == AC_EXCEPT
      DO CASE
      CASE nKey == K_ENTER
         n := AC_SELECT
      CASE nKey == K_ESC
         n := AC_ABORT
      CASE nKey == Asc( "R" )
         s_aItems[ 4 ] := "Changed"
         n := AC_REDRAW
      CASE nKey == Asc( "C" )
         s_aItems[ 2 ] := "Chg2"
         @ 6, 12 SAY "xx"
      CASE nKey == Asc( "q" )
         n := 7
      CASE nKey == Asc( "Q" )
         n := 2.7
      OTHERWISE
         n := AC_GOTO
      ENDCASE
   CASE nMode == AC_IDLE
      Feed()
   ENDCASE
RETURN n

// AC_CONT when idle, else AC_SELECT.
FUNCTION Udf2( nMode, nCur, nRow )
   OutStd( "udf2", nMode, nCur, nRow, LastKey(), NL )
   IF nMode == AC_IDLE
      Feed()
      RETURN AC_CONT
   ENDIF
RETURN AC_SELECT

// NIL for everything.
FUNCTION Udf3( nMode, nCur, nRow )
   OutStd( "udf3", nMode, nCur, nRow, LastKey(), NL )
RETURN NIL

// AC_SELECT when idle on the fifth item, AC_GOTO when idle on another.
FUNCTION Udf4( nMode, nCur, nRow )
   OutStd( "udf4", nMode, nCur, nRow, LastKey(), NL )
   IF nMode == AC_IDLE
      IF nCur == 5
         RETURN AC_SELECT
      ENDIF
      Feed()
      RETURN AC_GOTO
   ENDIF
RETURN AC_CONT

STATIC PROCEDURE Out( c, x )
   OutStd( c, x, Row(), Col(), SetCursor(), NL )
   __ScreenDump()
RETURN

// "R" shrinks the items to two, "G" adds two and changes the first, both with AC_REDRAW; Enter selects.
FUNCTION Resized( nMode, nCur, nRow )
   LOCAL nKey := LastKey()
   OutStd( "resized", nMode, nCur, nRow, nKey, Len( s_aItems ), NL )
   __ScreenDump()
   DO CASE
   CASE nMode == AC_EXCEPT .AND. nKey == Asc( "R" )
      ASize( s_aItems, 2 )
      RETURN AC_REDRAW
   CASE nMode == AC_EXCEPT .AND. nKey == Asc( "G" )
      AAdd( s_aItems, "Seven" )
      AAdd( s_aItems, "Eight" )
      s_aItems[ 1 ] := "Uno"
      RETURN AC_REDRAW
   CASE nMode == AC_EXCEPT .AND. nKey == K_ENTER
      RETURN AC_SELECT
   CASE nMode == AC_IDLE
      Feed()
   ENDCASE
RETURN AC_CONT

// "X" makes the fourth item one that cannot be chosen, "Y" the fifth, "Z" all, each with AC_REDRAW; Enter selects.
FUNCTION Unselected( nMode, nCur, nRow )
   LOCAL nKey := LastKey()
   OutStd( "unselected", nMode, nCur, nRow, nKey, Row(), Col(), NL )
   __ScreenDump()
   DO CASE
   CASE nMode == AC_EXCEPT .AND. nKey == Asc( "X" )
      s_aSelect[ 4 ] := .F.
      RETURN AC_REDRAW
   CASE nMode == AC_EXCEPT .AND. nKey == Asc( "Y" )
      s_aSelect[ 5 ] := .F.
      RETURN AC_REDRAW
   CASE nMode == AC_EXCEPT .AND. nKey == Asc( "Z" )
      AFill( s_aSelect, .F. )
      RETURN AC_REDRAW
   CASE nMode == AC_EXCEPT .AND. nKey == K_ENTER
      RETURN AC_SELECT
   CASE nMode == AC_IDLE
      Feed()
   ENDCASE
RETURN AC_CONT

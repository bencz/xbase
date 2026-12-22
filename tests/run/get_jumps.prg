// Accelerator() and HitTest() (the reference's public forms of what Clipper 5.3's READ does with an Alt key and a
// click, docs/terminal.md#get-and-read): the GET an accelerator of a caption sends the READ to (from the GET read,
// round, not the GET read itself; its WHEN must let it be edited; a key that is no accelerator, a list that is not
// one of GETs), and the GET a screen position is on (the first, its WHEN let it; none there).
#include "inkey.ch"

PROCEDURE Main()
   LOCAL cName := "ann", cAddress := "main st", cCity := "rome", aList
   aList := { GetNew( 1, 10, {| x | IIf( x == NIL, cName, cName := x ) }, "cName" ), ;
              GetNew( 2, 10, {| x | IIf( x == NIL, cAddress, cAddress := x ) }, "cAddress" ), ;
              GetNew( 3, 10, {| x | IIf( x == NIL, cCity, cCity := x ) }, "cCity" ) }
   aList[ 1 ]:caption := "&Name"
   aList[ 2 ]:caption := "&Address"
   aList[ 3 ]:caption := "Ci&ty"
   ? "accelerator", Accelerator( aList, K_ALT_A ), Accelerator( aList, K_ALT_N ), Accelerator( aList, K_ALT_T ), ;
      Accelerator( aList, K_ALT_Z ), Accelerator( aList, K_ENTER ), Accelerator( aList, Asc( "a" ) ), ;
      Accelerator( {}, K_ALT_A ), Accelerator( NIL, K_ALT_A ), Accelerator( aList, "a" ), Accelerator( aList ), ;
      Accelerator( { 1 }, K_ALT_A ), Accelerator( { aList[ 1 ], "x" }, K_ALT_N )
   GetActive( aList[ 2 ] )
   ? "from the second", Accelerator( aList, K_ALT_A ), Accelerator( aList, K_ALT_N ), Accelerator( aList, K_ALT_T )
   GetActive( NIL )
   aList[ 2 ]:preBlock := {|| .F. }
   ? "when", Accelerator( aList, K_ALT_A ), HitTest( aList, 2, 10 )
   aList[ 2 ]:preBlock := NIL
   ? "hittest", HitTest( aList, 1, 10 ), HitTest( aList, 1, 12 ), HitTest( aList, 2, 16 ), HitTest( aList, 3, 13 ), ;
      HitTest( aList, 3, 14 ), HitTest( aList, 1, 9 ), HitTest( aList, 5, 10 ), HitTest( {}, 1, 10 ), ;
      HitTest( NIL, 1, 10 ), HitTest( aList, "1", 10 ), HitTest( aList ), HitTest( { "x" }, 1, 10 ), ;
      HitTest( { aList[ 1 ], {} }, 1, 10 )
RETURN

// Color pairs as Clipper 5.3 keeps them (checked against CA-Clipper 5.3): U, a flag of its side that letters keep and
// a number, X or I clear (a foreground written U blue on black when both sides are black, a background written U
// adding nothing), each pair's attribute and as SetColor() writes it; pairs past the fifth, up to 32, kept by
// SetColor() (also by an empty string, which gives the five defaults) and selected by ColorSelect(); a reader that
// leaves its GET with GE_SHORTCUT or GE_MOUSEHIT and no GET to go to ends the READ.
#include "getexit.ch"
#define NL Chr( 10 )
MEMVAR GetList
PROCEDURE Main()
   LOCAL a := { "UG/N", "GU/N", "UW/N", "UN/N", "9U/N", "U9/N", "N/U", "N/UR", "IU", "UG/UR", "U", "U+", "U*", ;
                "U/U", "UX", "XU", "UI", "U/", "/U", "U/G", "UB/N", "UBG/N", "U+G/N", "W/U", "W/UG", "U/9", "G/9U", ;
                "UU/N", "U/N/R", "UR/N/G", "8U/N", "U8/N", "UNW/N", "U1/N", "1U/N" }
   LOCAL i, s, x1, x2, x3
   CLS
   FOR i := 1 TO Len( a )
      SetColor( a[ i ] )
      DispOutAt( 0, 0, "x" )
      s := SaveScreen( 0, 0, 0, 0 )
      OutStd( PadR( a[ i ], 10 ) + " " + Str( Asc( SubStr( s, 2, 1 ) ), 4 ) + " " + SetColor() + NL )
   NEXT
   SetColor( "" )
   SetColor( "1/2,3/4,5/6,7/8,9/10,11/12" )
   OutStd( "six " + SetColor() + NL )
   SetColor( "1/2,3/4,5/6,7/8,9/10,11/12,13/14,15/1,2/3,4/5,6/7,8/9" )
   OutStd( "twelve " + SetColor() + NL )
   SetColor( "R/G" )
   OutStd( "short " + SetColor() + NL )
   SetColor( "" )
   OutStd( "empty " + SetColor() + NL )
   SetColor( "W/N,N/W,N/N,N/N,N/W" )
   OutStd( "five " + SetColor() + NL )
   SetColor( "1/2,3/4,5/6,7/8,9/10,11/12,13/14" )
   OutStd( "seven " + SetColor() + NL )
   SetColor( "R/G,,,,,,B/W" )
   OutStd( "gaps " + SetColor() + NL )
   SetColor( "1/2,3/4,5/6,7/8,9/10,11/12,13/14" )
   FOR i := 0 TO 8
      ColorSelect( i )
      DispOutAt( 1, i, "y" )
   NEXT
   s := SaveScreen( 1, 0, 1, 8 )
   x1 := ""
   FOR i := 1 TO 9
      x1 += Str( Asc( SubStr( s, i * 2, 1 ) ), 4 )
   NEXT
   OutStd( "select " + x1 + NL )
   ColorSelect( 0 )
   a := { 6, 20, 31, 32, 33 }
   FOR i := 1 TO Len( a )
      SetColor( Replicate( "B/G,", a[ i ] - 1 ) + "R/W" )
      OutStd( LTrim( Str( a[ i ] ) ) + " " + LTrim( Str( Len( SetColor() ) ) ) + " " + Right( SetColor(), 12 ) + NL )
   NEXT
   SetColor( "R/G" + Space( 200 ) + ",B/W" )
   OutStd( "spaces " + Left( SetColor(), 20 ) + NL )
   SetColor( "R/G" + Space( 100 ) + ",B/W" )
   OutStd( "spaces100 " + Left( SetColor(), 20 ) + NL )
   SetColor( "R/G" + Space( 120 ) + ",B/W" )
   OutStd( "spaces120 " + Left( SetColor(), 20 ) + NL )
   SetColor( "" )
   CLS
   x1 := "a"
   x2 := "b"
   x3 := "c"
   GetList := {}
   @ 1, 1 GET x1
   ATail( GetList ):reader := {| o | o:exitState := GE_SHORTCUT }
   @ 2, 1 GET x2
   @ 3, 1 GET x3
   KEYBOARD Chr( 13 ) + Chr( 13 ) + Chr( 13 )
   OutStd( "read " + IIf( ReadModal( GetList ), "T", "F" ) + " " + Str( NextKey() ) + NL )
   GetList := {}
   @ 1, 1 GET x1
   @ 2, 1 GET x2
   ATail( GetList ):reader := {| o | o:exitState := GE_MOUSEHIT }
   @ 3, 1 GET x3
   KEYBOARD Chr( 13 ) + Chr( 13 ) + Chr( 13 )
   OutStd( "read2 " + IIf( ReadModal( GetList ), "T", "F" ) + " " + Str( NextKey() ) + NL )
   RETURN

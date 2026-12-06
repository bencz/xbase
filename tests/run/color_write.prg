// How SetColor() and a Get's colorSpec write a pair back, as Clipper's (checked against CA-Clipper 5.3): the color's
// name, * (a * given, wherever it was) before + (a + or a foreground's number with its 8), then the background's name
// and * when the background was given a number with its 8; U, I and X; numbers; letters in any order and case.
#define NL Chr( 10 )
PROCEDURE Main()
   LOCAL a := { "W+*/B", "W*+/B", "W/B*", "W/B+", "W+/B*", "*W/B", "+W/B", "W/*B", "W/+B", "W*/B", "W+/B", ;
                "N+/N*", "GR+*/RB", "BG*/W+", "U/N", "U+/N", "U*/N", "W/U", "W/U*", "W+/U*", "U/U", "I", "I+", "I*", ;
                "X", "X+", "X*", "15/1", "14/0*", "7+/4", "8/8", "15*/9", "R/G*+", "R/G+*", "R*", "R+", "*", "+", ;
                "/*", "RB/BG", "BR/GB", "W+*", "w+*/b", "N/W*", "GR*" }
   LOCAL i, g
   ErrorBlock( {| e | Break( e ) } )
   g := GetNew( 1, 1, {|| "x" }, "x" )
   FOR i := 1 TO Len( a )
      SetColor( a[ i ] )
      g:colorSpec := a[ i ]
      OutStd( "[" + a[ i ] + "] " + Left( SetColor(), At( ",", SetColor() ) - 1 ) + " " + ;
              Left( g:colorSpec, At( ",", g:colorSpec ) - 1 ) + NL )
   NEXT
   SetColor( "W+*/B,R*/G+,U/N*,X,I*" )
   OutStd( SetColor() + NL )
   RETURN

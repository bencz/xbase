// A Get's colorSpec, as Clipper's (checked against CA-Clipper 5.3): four pairs, each written back as SetColor() writes
// it, a pair not given or that gives no color the first (a first that gives none N/N), pairs past the fourth dropped;
// a value that is no string changes nothing; GetNew()'s and colorDisp()'s colors alike.
#define NL Chr( 10 )
PROCEDURE Main()
   LOCAL g, a := { "R/G,B/W", "R/G", "G/R,B/G", "R/G,B/W,GR+/BG", "R/G,B/W,GR+/BG,W+/R", "R/G,B/W,GR+/BG,W+/R,N/W", ;
                   "", ",B/W", "R/G,,", "W+*/B" }, i, e
   ErrorBlock( {| x | Break( x ) } )
   g := GetNew( 1, 1, {|| "x" }, "x" )
   FOR i := 1 TO Len( a )
      BEGIN SEQUENCE
         g:colorSpec := a[ i ]
         OutStd( "[" + a[ i ] + "] " + g:colorSpec + NL )
      RECOVER USING e
         OutStd( "[" + a[ i ] + "] ERR " + e:description + NL )
      END SEQUENCE
   NEXT
   BEGIN SEQUENCE
      g:colorSpec := 5
      OutStd( "[5] " + ValType( g:colorSpec ) + NL )
   RECOVER USING e
      OutStd( "[5] ERR " + e:description + NL )
   END SEQUENCE
   BEGIN SEQUENCE
      g:colorSpec := NIL
      OutStd( "[NIL] " + ValType( g:colorSpec ) + NL )
   RECOVER USING e
      OutStd( "[NIL] ERR " + e:description + NL )
   END SEQUENCE
   g := GetNew( 1, 1, {|| "x" }, "x", , "R/G,B/W" )
   OutStd( "getnew " + g:colorSpec + NL )
   g:colorDisp( "G/R" )
   OutStd( "colordisp " + g:colorSpec + NL )
   RETURN

// A loop that fills an array of logicals by its counter (sieve's), with no call: its storage pointer is read once
// before the loop and the stores go several elements at a time (codegen.array_fill_vectorized); then a sieve whose
// marks the same kind of loop sets.
PROCEDURE Main()
   LOCAL n := 1000, a := Array( n ), i, j, nCount := 0
   FOR i := 2 TO n
      a[ i ] := .T.
   NEXT
   FOR i := 2 TO n
      IF a[ i ]
         nCount++
         FOR j := i * i TO n STEP i
            a[ j ] := .F.
         NEXT
      ENDIF
   NEXT
   OutStd( nCount, a[ 997 ], a[ 999 ], Chr( 10 ) )
RETURN

// A loop's exits tested on entry count only where the loop's invariant branches let their blocks run: an operand the
// loop does not change, a double read from an array, never takes the integer path, so that path's exit (an integer
// out of range) does not send every entry to the exact copy (fft's butterflies). The same loops with an integer
// operand, which takes that path, and with an operand of another type midway, give what they gave.
PROCEDURE Main()
   LOCAL aW := { Cos( 0.3 ), Sin( 0.3 ) }, aI := { 1, 0 }, aRe, aIm
   aRe := Signal( 64 )
   aIm := Signal( 64 )
   ? "double:", Show( Butterflies( aRe, aIm, aW, 64 ) )
   aRe := Signal( 64 )
   aIm := Signal( 64 )
   ? "integer:", Show( Butterflies( aRe, aIm, aI, 64 ) )
   aRe := Signal( 64 )
   aIm := Signal( 64 )
   aRe[ 40 ] := "x"
   ? "string midway:", Try( {|| Butterflies( aRe, aIm, aW, 64 ) } )
   aRe := Signal( 64 )
   aIm := Signal( 64 )
   aW := { 0.5, 2 }
   ? "a double and an integer:", Show( Butterflies( aRe, aIm, aW, 64 ) )
RETURN

STATIC FUNCTION Signal( n )
   LOCAL a := Array( n ), i
   FOR i := 1 TO n
      a[ i ] := ( i * 37 ) % 17 - 8
   NEXT
RETURN a

// The butterflies of a transform: in each block a twiddle (wr, wi) turned by w0 (from aW, which the loops do not
// change) at every pair, the pair's second element times the twiddle, their sum and difference.
STATIC FUNCTION Butterflies( aRe, aIm, aW, n )
   LOCAL nLen := 2, nHalf, i, j, k, wr, wi, wr0 := aW[ 1 ], wi0 := aW[ 2 ], xr, xi, tmp
   DO WHILE nLen <= n
      nHalf := nLen / 2
      FOR i := 1 TO n STEP nLen
         wr := 1.0
         wi := 0.0
         FOR j := i TO i + nHalf - 1
            k := j + nHalf
            xr := aRe[ k ] * wr - aIm[ k ] * wi
            xi := aRe[ k ] * wi + aIm[ k ] * wr
            aRe[ k ] := aRe[ j ] - xr
            aIm[ k ] := aIm[ j ] - xi
            aRe[ j ] += xr
            aIm[ j ] += xi
            tmp := wr * wr0 - wi * wi0
            wi := wr * wi0 + wi * wr0
            wr := tmp
         NEXT
      NEXT
      nLen := nLen * 2
   ENDDO
RETURN { aRe, aIm }

STATIC FUNCTION Try( b )
   LOCAL e, x
   BEGIN SEQUENCE WITH {| o | Break( o ) }
      x := Show( Eval( b ) )
   RECOVER USING e
      x := e:subSystem + "/" + LTrim( Str( e:subCode ) ) + " " + e:description
   END SEQUENCE
RETURN x

// Each half weighted by place, so that every element counts.
STATIC FUNCTION Show( a )
   LOCAL s := 0, t := 0, i
   FOR i := 1 TO Len( a[ 1 ] )
      s += a[ 1, i ] * i
      t += a[ 2, i ] * i
   NEXT
RETURN LTrim( Str( s, 30, 4 ) ) + " " + LTrim( Str( t, 30, 4 ) )

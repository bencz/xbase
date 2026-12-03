// A codeblock made with its cells: a value captured (a cell of its own), a local variable that moves into a new cell
// at its first capture and whose later captures share that cell, a parameter, a variable passed by reference (its
// caller's cell), a block inside a block (the outer block's cell), a FOR EACH variable (the current element, a cell of
// each block's own), a STATIC, a block of no cells. Hundreds of thousands of blocks, made and kept while collections
// run, then evaluated: every cell holds what it was given.
STATIC s_nTotal := 0

PROCEDURE Main()
   LOCAL n := 0, a, i, nSum := 0, x
   ? "shared:", Shared()
   ? "param:", Param( 5 ), ParamShared( 5 )
   ? "byref:", ByRef( @n ), n
   ? "nested:", Nested( 3 )
   ? "each:", Each()
   ? "static:", Static()
   ? "none:", Eval( {|| 42 } )
   a := Array( 300000 )
   FOR i := 1 TO Len( a )
      a[ i ] := Counter( i % 13 )
   NEXT
   FOR EACH x IN a
      nSum += Eval( x, 1 ) + Eval( x, 2 )
   NEXT
   ? "many:", nSum
   ? "kept:", Kept()
RETURN

// Two blocks capturing one local: the second finds the cell the first made; the function sees their changes.
STATIC FUNCTION Shared()
   LOCAL nCount := 10
   LOCAL bAdd := {| k | nCount += k }, bGet := {|| nCount }
   Eval( bAdd, 5 )
   nCount *= 2
   Eval( bAdd, 1 )
RETURN LTrim( Str( Eval( bGet ) ) ) + " " + LTrim( Str( nCount ) )

STATIC FUNCTION Param( nBase )
   LOCAL b := {| k | nBase += k }
   Eval( b, 1 )
   Eval( b, 2 )
RETURN nBase

// A parameter read, then captured by two blocks: the second finds the cell the first moved it into.
STATIC FUNCTION ParamShared( nBase )
   LOCAL nBefore := nBase + 1, bAdd, bGet
   bAdd := {| k | nBase += k }
   bGet := {|| nBase }
   Eval( bAdd, 10 )
RETURN Eval( bGet ) * 100 + nBefore

STATIC FUNCTION ByRef( nOut )
   LOCAL b := {| k | nOut += k }
   Eval( b, 7 )
   Eval( b, 8 )
RETURN nOut

// The inner block takes the outer block's cells of `nDepth` and `cTag`.
STATIC FUNCTION Nested( nDepth )
   LOCAL cTag := "d", bOuter
   bOuter := {| k | nDepth += k, {|| cTag + LTrim( Str( nDepth ) ) } }
RETURN Eval( Eval( bOuter, 1 ) ) + Eval( Eval( bOuter, 10 ) ) + LTrim( Str( nDepth ) )

// Each block keeps the element current when it was made.
STATIC FUNCTION Each()
   LOCAL aBlocks := {}, x, c := ""
   FOR EACH x IN { "a", "b", "c" }
      AAdd( aBlocks, {|| x } )
   NEXT
   FOR EACH x IN aBlocks
      c += Eval( x )
   NEXT
RETURN c

STATIC FUNCTION Static()
   LOCAL b := {| k | s_nTotal += k }
   Eval( b, 3 )
   Eval( b, 4 )
RETURN s_nTotal

STATIC FUNCTION Counter( nStep )
   LOCAL nCount := 0
RETURN {| k | nCount += nStep + k }

// Blocks whose cells outlive their functions, made between allocations that fill the young space.
STATIC FUNCTION Kept()
   LOCAL aKeep := {}, i, j, nSum := 0, aJunk
   FOR i := 1 TO 2000
      AAdd( aKeep, Pair( i ) )
      FOR j := 1 TO 20
         aJunk := Array( 50 )
      NEXT
   NEXT
   FOR i := 1 TO Len( aKeep )
      Eval( aKeep[ i ][ 1 ], i )
      nSum += Eval( aKeep[ i ][ 2 ] )
   NEXT
RETURN nSum

STATIC FUNCTION Pair( n )
   LOCAL nValue := n * 2, cName := "p" + LTrim( Str( n ) )
RETURN { {| k | nValue += k }, {|| nValue + Len( cName ) } }

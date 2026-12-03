// PRIVATE and PUBLIC variables read and assigned in a loop, more than the eight entries an environment remembers
// (their numbers colliding), hidden by a called function's PRIVATEs of the same names and seen again after it,
// released, and made again while the bindings grow: each read gives the variable visible then.
MEMVAR a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, a12, g
PROCEDURE Main()
   LOCAL n, nSum := 0
   PUBLIC g := 100
   PRIVATE a1 := 1, a2 := 2, a3 := 3, a4 := 4, a5 := 5, a6 := 6, a7 := 7, a8 := 8, a9 := 9, a10 := 10, ;
      a11 := 11, a12 := 12
   FOR n := 1 TO 1000
      a1 := a1 + a9
      a9 := a9 + 1
      a12 := a12 + a4 - a4
      nSum += a1 % 7 + a9 % 5 + a12 + g
   NEXT
   OutStd( nSum, a1, a9, a12, Chr( 10 ) )
   Hide()
   OutStd( "after hide", a1, a5, g, Chr( 10 ) )
   RELEASE a5
   OutStd( "released", Type( "a5" ), Chr( 10 ) )
   Grow( 40 )
   OutStd( "after grow", a1, a2, a12, Chr( 10 ) )
RETURN

STATIC PROCEDURE Hide()
   LOCAL n
   PRIVATE a1 := -1, a5 := -5, g := -100
   FOR n := 1 TO 3
      a1 := a1 * 2
      g := g + a5
   NEXT
   OutStd( "hidden", a1, a5, g, a2, Chr( 10 ) )
RETURN

STATIC PROCEDURE Grow( nCount )
   LOCAL n, c
   FOR n := 1 TO nCount
      c := "v" + LTrim( Str( n ) )
      PRIVATE &c
      &c := n
   NEXT
   OutStd( "grown", &( "v" + LTrim( Str( nCount ) ) ), a2, Chr( 10 ) )
RETURN

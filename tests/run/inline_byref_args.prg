// A small function inlined where only some arguments are references (@z): those write back through what they hold,
// the others are plain variables of the body (their changes stay inside), also one passed on by reference inside,
// one that a block captures and one swapped by reference with the caller's variable; -O2 prints as -O0.
PROCEDURE Main()
   LOCAL x := 1, y := 2, z := 0, w := 10, n
   FOR n := 1 TO 3
      P3( x, y, @z )
      OutStd( x, y, z, Chr( 10 ) )
   NEXT
   Twice( w, @z )
   OutStd( w, z, Chr( 10 ) )
   OutStd( Captured( 5 ), Chr( 10 ) )
   OutStd( Aliased( 7, @w ), w, Chr( 10 ) )
RETURN

STATIC PROCEDURE P3( a, b, c )
   a := a + b       // a value parameter: the caller's x does not change
   c := c + a * b
RETURN

STATIC PROCEDURE Twice( a, b )
   Bump( @a )       // a value parameter passed on by reference: the body's own copy changes
   b := a * 2
RETURN

STATIC PROCEDURE Bump( v )
   v++
RETURN

STATIC FUNCTION Captured( a )
   LOCAL bAdd := {| k | a += k }
   Eval( bAdd, 3 )
RETURN a

STATIC FUNCTION Aliased( a, b )
   Swap( @a, @b )   // the value parameter and the caller's variable, both by reference
   b := b + 1
RETURN a + b

STATIC PROCEDURE Swap( p, q )
   LOCAL t := p
   p := q
   q := t
RETURN

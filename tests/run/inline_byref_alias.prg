// A call whose argument is a variable passed by reference (@x), its body inlined: the parameter is the caller's
// variable. Writes and reads through it, the same variable passed twice, passed on by reference again, captured by a
// codeblock that runs after the call, changed before an error, changed in a loop many times, a parameter of the caller
// passed on by reference, an element passed by reference, a body that counts its arguments, a body that fails inside
// the caller's BEGIN SEQUENCE. A FOR EACH variable, and a parameter holding its loop's reference, passed by reference
// pass the loop's reference itself: the callee writes what assigning the variable writes (a string's current
// character, an array's element, a hash's entry at the loop's position), whether the body is inlined or not.
PROCEDURE Main()
   LOCAL z := 1, a := 0, b, i, aArr := { 1, 2 }, n := 0
   SetTwice( @z )
   ? "set:", z
   Both( @a, @a )
   ? "both:", a
   Outer( @z )
   ? "outer:", z
   b := Keep( @z )
   Eval( b, 100 )
   ? "kept:", z
   ? "error:", Failing( @z ), z
   z := 0
   FOR i := 1 TO 100000
      Bump( @z, i )
   NEXT
   ? "loop:", z
   ? "chain:", Chain( 5 )
   Bump( @aArr[ 2 ], 40 )
   ? "element:", aArr[ 1 ], aArr[ 2 ]
   ? "counted:", Counted( @n ), n
   ? "type:", Retype( @n ), ValType( n ), n
   Sequence()
   Loops()
RETURN

STATIC PROCEDURE Sequence()
   LOCAL z := 1, bOld := ErrorBlock( {| e | Break( e ) } ), i
   BEGIN SEQUENCE
      AddFail( @z )
   RECOVER
      ? "recovered:", z
   END SEQUENCE
   z := 0
   ? "in loop:"
   FOR i := 1 TO 3
      BEGIN SEQUENCE
         AddFail( @z )
      RECOVER
         ?? "", z
      END SEQUENCE
   NEXT
   ErrorBlock( bOld )
RETURN

STATIC PROCEDURE AddFail( x )
   x := x + 7
   x := x + "t"
RETURN

STATIC PROCEDURE Loops()
   LOCAL c, v, n := 0, h := { "a" => 1, "b" => 2, "c" => 3 }, a := { 1, 2, 3 }
   ? "string:"
   FOR EACH c IN "abc"
      SetZ( @c )
      ?? c
   NEXT
   FOR EACH v IN h
      IF ++n == 2
         DelFirst( @v, h )
      ENDIF
   NEXT
   ? "hash:", h[ "b" ], h[ "c" ]
   FOR EACH v IN a
      Times( @v )
   NEXT
   ? "array:", a[ 1 ], a[ 2 ], a[ 3 ]
   ? "param:"
   FOR EACH c IN "abc"
      Passes( @c, 1 )
      ?? c
   NEXT
RETURN

STATIC PROCEDURE SetZ( x )
   x := "Z"
RETURN

STATIC PROCEDURE DelFirst( x, h )
   HDel( h, "a" )
   x := 100
RETURN

STATIC PROCEDURE Times( x )
   x := x * 10
RETURN

// Not inlined (it calls itself): its parameter holds a copy of the loop's reference, which it passes on.
FUNCTION Passes( x, n )
   IF n > 0
      Passes( @x, n - 1 )
   ENDIF
   SetZ( @x )
   ?? x
RETURN NIL

STATIC PROCEDURE SetTwice( x )
   x := x + 10
   x := x * 2
RETURN

STATIC PROCEDURE Both( x, y )
   x += 1
   y += 10
   x := x + y
RETURN

STATIC PROCEDURE Outer( x )
   SetTwice( @x )
   x -= 1
RETURN

STATIC FUNCTION Keep( x )
RETURN {| k | x += k }

STATIC FUNCTION Failing( x )
   LOCAL bOld := ErrorBlock( {| e | Break( e ) } ), cResult := "none"
   BEGIN SEQUENCE
      x := 7
      x := x + "text"
   RECOVER
      cResult := "recovered"
   END SEQUENCE
   ErrorBlock( bOld )
RETURN cResult

STATIC PROCEDURE Bump( x, k )
   x := x + k % 3
RETURN

STATIC FUNCTION Chain( nStart )
   Bump( @nStart, 2 )
   Outer( @nStart )
RETURN nStart

STATIC FUNCTION Counted( x, y )
   x := PCount()
RETURN x

STATIC FUNCTION Retype( x )
   x := "now a string"
RETURN Len( x )

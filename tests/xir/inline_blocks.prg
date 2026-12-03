// A codeblock literal that Eval runs where it is made: its body inlined between inline.enter and inline.leave, its
// parameter a variable of the function, and the variable only it captured no longer shared (no barrier after its
// stores); one whose body folds to a constant (m is 1) needs no frame. A block passed a reference to a LOCAL (@n) has
// that LOCAL as its parameter: the reference goes and the LOCAL folds (n is 1), and a FOR EACH variable keeps its
// barrier.
FUNCTION Main( aList )
   LOCAL n := 0, m := 1, e
   m := Eval( { | k | k * m + 1 }, 2 )
   Eval( { | r | r++ }, @n )
   FOR EACH e IN aList
      e := Eval( { | v | v * 2 }, e )
   NEXT
   RETURN n + m

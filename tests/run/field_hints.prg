// Instance variables read as numbers in a loop are guarded against the one number type the module stores in them
// (infer-hints: their INIT values, object.set and sends assigning by name; a hint, every value that breaks it takes the
// generic copy with the same results). An integer counter and balance, a double stored by another function (no single
// type then), an integer counter past the integers (++ overflows into a double), a subclass that shares the variable, a
// string ObjSend() stores (a way the hint does not see), a variable with no INIT value then a string, a send assigning
// nothing, a variable a subclass declares again, a double INIT value, a FINAL class assigning its own variable. -O2
// prints as -O0.
#define NL Chr( 10 )

PROCEDURE Main()
   LOCAL o := &( "TAcc():New()" ), i, n := 0, p
   FOR i := 1 TO 1000
      o:nBal += 2
      o:nCount++
      n += o:nBal - o:nCount
   NEXT
   OutStd( "ints", o:nBal, o:nCount, n, NL )
   p := &( "TRate():New()" )
   SetRate( p )
   n := 0
   FOR i := 1 TO 10
      n += p:nRate * i
   NEXT
   OutStd( "double", n, NL )
   o:nCount := 9223372036854775806
   n := 0
   FOR i := 1 TO 3
      o:nCount++
      n += o:nCount - 9223372036854775806
   NEXT
   OutStd( "overflow", n, ValType( o:nCount ), NL )
   Shared()
   Mixed()
   Unseen()
   Redeclared()
   DoubleInit()
   Sealed()
   o := &( "TAcc():New()" )
   ObjSend( o, "_NBAL", "text" )
   n := ""
   FOR i := 1 TO 2
      n += o:nBal
   NEXT
   OutStd( "unseen", n, NL )
   RETURN

// A variable a subclass shares: a double stored through the base class's object counts for the subclass's reads too.
STATIC PROCEDURE Shared()
   LOCAL d := TDerived():New(), b := TBase():New(), aKept := {}, i, n := 0
   AAdd( aKept, d )
   AAdd( aKept, b )
   SetBase( b )
   d:nVal := 2
   FOR i := 1 TO 5
      d:nVal += b:nVal
      n += d:nVal * i
   NEXT
   OutStd( "subclass", d:nVal, n, NL )
   RETURN

// A variable with no INIT value in a class that has some (its NIL adds no type), stored integers, then a string.
STATIC PROCEDURE Mixed()
   LOCAL o := TMix():New(), aKept := {}, i, n := 0
   AAdd( aKept, o )
   o:nA := 1
   FOR i := 1 TO 4
      n += o:nA * i + o:nB
      o:nA += 1
   NEXT
   OutStd( "mixed", n, NL )
   o:nA := "s"
   n := ""
   FOR i := 1 TO 2
      n += o:nA
   NEXT
   OutStd( "mixed", n, NL )
   RETURN

// A send assigning no value leaves the variable as it is.
STATIC PROCEDURE Unseen()
   LOCAL o := TAcc():New(), aKept := {}
   AAdd( aKept, o )
   o:_nBal()
   OutStd( "no value", ValType( o:nBal ), NL )
   RETURN

// A variable a subclass declares again with another type: the base class's methods read the base's, the subclass's
// its own.
STATIC PROCEDURE Redeclared()
   LOCAL b := TRBase():New(), d := TRDer():New(), aKept := {}
   AAdd( aKept, b )
   AAdd( aKept, d )
   OutStd( "redeclared", b:Sum( 4 ), d:Sum( 4 ), d:Own(), NL )
   RETURN

// A double INIT value, integers stored: the variable holds both.
STATIC PROCEDURE DoubleInit()
   LOCAL o := TRate():New(), aKept := {}, i, n := 0
   AAdd( aKept, o )
   o:nRate := 0.5
   FOR i := 1 TO 4
      n += o:nRate * i
      o:nRate := i
   NEXT
   OutStd( "double init", n, NL )
   RETURN

// A FINAL class's method assigning its own variable (an object.set whose class the hints do not know).
STATIC PROCEDURE Sealed()
   LOCAL o := TSealedAcc():New(), aKept := {}, i, n := 0
   AAdd( aKept, o )
   FOR i := 1 TO 5
      o:Bump()
      n += o:nZ * i
   NEXT
   OutStd( "sealed", n, o:nZ, NL )
   RETURN

STATIC PROCEDURE SetBase( p )
   p:nVal := 0.25
   RETURN

STATIC PROCEDURE SetRate( p )
   p:nRate := 0.5
   RETURN

CLASS TAcc
   VAR nBal INIT 0
   VAR nCount INIT 0
ENDCLASS

CLASS TBase
   VAR nVal INIT 1
ENDCLASS

CLASS TDerived INHERIT TBase
   VAR cName INIT "derived"
ENDCLASS

CLASS TRate
   VAR nRate INIT 1
ENDCLASS

CLASS TMix
   VAR nA
   VAR nB INIT 0
ENDCLASS

CLASS TRBase
   VAR nV INIT 1
   METHOD Sum( n )
ENDCLASS

METHOD Sum( n ) CLASS TRBase
   LOCAL i, s := 0
   FOR i := 1 TO n
      s += ::nV * i
   NEXT
   RETURN s

CLASS TRDer INHERIT TRBase
   VAR nV INIT "x"
   METHOD Own() INLINE ::nV + "y"
ENDCLASS

FINAL CLASS TSealedAcc
   VAR nZ INIT 0
   METHOD Bump()
ENDCLASS

METHOD Bump() CLASS TSealedAcc
   ::nZ := ::nZ + 1
   RETURN Self

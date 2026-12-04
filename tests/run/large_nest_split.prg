// A nest of loops past 3000 instructions with fewer than 256 cold edges (six inlined calls with loops of their own, a
// lookup table; 3146 and 227 on x86-64 when written) is split whole: its fast copy runs until a value of another type
// (a double midway) sends it to the generic copy, from which the nest runs again, the copies' results joined.
#define XOR(a,b) (a + b - 2*AND(a,b))
#define IOR(a,b) XOR(XOR(a,b),AND(a,b))

#define C4(a,b) ((a)&(b)), ((a)&(b+1)), ((a)&(b+2)), ((a)&(b+3))
#define L(a) C4(a,0), C4(a,4), C4(a,8), C4(a,12)
#define L4(a) L(a), L(a+1), L(a+2), L(a+3)
STATIC s_aAnd := { L4(0), L4(4), L4(8), L4(12) }

PROCEDURE Main()
   LOCAL a, b, c, nAnd := 0, nIor := 0
   FOR a := 0 TO 99
      FOR b := 0 TO 99
         c := IIf( a == 60 .AND. b == 40, b + 0.5, b )
         nAnd += AND( a, c )
         nIor += IOR( a, c )
      NEXT
   NEXT
   ? "and", nAnd
   ? "ior", nIor
RETURN

FUNCTION AND( a, b )
   LOCAL r := 0, i
   FOR i := 0 TO 15 STEP 4
      r := Int( r / 16 ) + s_aAnd[ ( a % 16 ) * 16 + ( b % 16 ) + 1 ] * 4096
      a := Int( a / 16 )
      b := Int( b / 16 )
   NEXT
RETURN r

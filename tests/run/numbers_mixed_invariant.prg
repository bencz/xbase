// Values that are integers in some calls and doubles in others, used unchanged in loops (r * 9, c * 9: LLVM computes
// such products before the loop, for both types): each call computes with its own type, integers near 2^53 and
// negative ones included, as at -O0 (codegen.double_marker_lowered, docs/compiler.md).
PROCEDURE Main()
   LOCAL aArgs := { 1, 2.5, 7, -3, 0.1, 4503599627370495, 9007199254740991, -0.0, 10 ^ 300, 12 }, x, n := 0
   FOR EACH x IN aArgs
      n++
      OutStd( Str( n, 2 ), Mixed( x, n ), Mixed( n, x ), Chr( 10 ) )
   NEXT
   OutStd( Solve( 0 ), Chr( 10 ) )
RETURN

STATIC FUNCTION Mixed( r, c )
   LOCAL i, s := 0
   FOR i := 1 TO 5
      s += r * 9 + c * 9 + i
   NEXT
RETURN s

// sudoku's shape: a recursive search whose row, column and box come from Int() of a position that is an integer or
// a double from one call to the next.
STATIC FUNCTION Solve( p )
   LOCAL r, c, b, k, s := 0
   IF p >= 40
      RETURN 0
   ENDIF
   r := Int( p / 9 )
   c := p % 9
   b := Int( r / 3 ) * 3 + Int( c / 3 )
   FOR k := 1 TO 3
      s += r * 9 + c + b * 9 + k
   NEXT
RETURN s + Solve( IIf( p % 2 == 0, p + 1, p + 1.0 ) )

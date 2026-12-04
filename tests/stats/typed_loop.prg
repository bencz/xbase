// Statistics (--stats): a loop that sums an array's elements, read as numbers of any type, runs in a copy typed for
// numbers past a guard and in its generic copy; a function of integers alone has none. Each function's xIR
// instructions, those in generic copies and its operations by their operands' types; then the optimized LLVM.
FUNCTION Sum( a )
   LOCAL n := 0, i
   FOR i := 1 TO Len( a )
      n += a[ i ] * 2
   NEXT
RETURN n

FUNCTION Twice( k AS INTEGER )
RETURN k * 2 + 1

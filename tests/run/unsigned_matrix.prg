// Unsigned integers (docs/runtime.md, Unsigned integers) against their rules, over a matrix of operands whose types
// the compiler does not know (array elements: the runtime's operators) and literals it knows: + - * / % of an unsigned
// one with an unsigned one or an integer (a negative one by its bits, as C) wrap mod 2^64, / truncates, % is the
// remainder; with a double they are doubles; comparisons are exact (no double in between: 2^64 - 1 and 2^64 - 2
// differ, -1 is below any unsigned one). The expected output was computed apart, with C's rules (tests/run/
// unsigned_matrix.out).
PROCEDURE Main()
   LOCAL aVal := { 7U, 18446744073709551610U, 3, -2, 2.5, 9007199254740993U }
   LOCAL aName := { "7U", "2^64-6U", "3", "-2", "2.5", "2^53+1U" }
   LOCAL aOps := { "+", "-", "*", "/", "%" }, aCmp := { "<", "<=", ">", ">=", "=", "==", "!=" }
   LOCAL i, j, k, x, y, cLine

   FOR k := 1 TO Len( aOps )
      FOR i := 1 TO Len( aVal )
         FOR j := 1 TO Len( aVal )
            x := aVal[ i ]
            y := aVal[ j ]
            IF IsUnsigned( x ) .OR. IsUnsigned( y )
               ? aName[ i ], aOps[ k ], aName[ j ], "=", Show( Arith( k, x, y ) )
            ENDIF
         NEXT
      NEXT
   NEXT
   FOR i := 1 TO Len( aVal )
      cLine := aName[ i ] + ":"
      FOR j := 1 TO Len( aVal )
         IF IsUnsigned( aVal[ i ] ) .OR. IsUnsigned( aVal[ j ] )
            cLine += " " + aName[ j ]
            FOR k := 1 TO Len( aCmp )
               cLine += IIf( Compare( k, aVal[ i ], aVal[ j ] ), "T", "F" )
            NEXT
         ENDIF
      NEXT
      ? cLine
   NEXT
   ? "close:", 18446744073709551615U > 18446744073709551614U, 9007199254740993U > 9007199254740992.0, ;
     9007199254740993U = 9007199254740992.0, 18446744073709551615U < 18446744073709551616.0
   ? "known:", Show( 7U + 3 ), Show( 3 + 7U ), Show( 7U - 8 ), Show( 7U * -1 ), Show( 18446744073709551615U / 4 ), ;
     Show( 18446744073709551615U % 10 ), Show( 7U + 2.5 ), Show( 5U - 6 + 1 ), Show( 2U ^ 3 )
   ? "unary:", Show( -7U ), Show( -0U ), Show( ~0U ), Show( ~7U )
RETURN

STATIC FUNCTION Arith( k, x, y )
   SWITCH k
   CASE 1
      RETURN x + y
   CASE 2
      RETURN x - y
   CASE 3
      RETURN x * y
   CASE 4
      RETURN x / y
   ENDSWITCH
RETURN x % y

STATIC FUNCTION Compare( k, x, y )
   SWITCH k
   CASE 1
      RETURN x < y
   CASE 2
      RETURN x <= y
   CASE 3
      RETURN x > y
   CASE 4
      RETURN x >= y
   CASE 5
      RETURN x = y
   CASE 6
      RETURN x == y
   ENDSWITCH
RETURN x != y

// Unsigned: 0 times it, less 1, wraps.
STATIC FUNCTION IsUnsigned( x )
RETURN ValType( x ) == "N" .AND. x * 0 - 1 > 0

STATIC FUNCTION Show( x )
RETURN IIf( IsUnsigned( x ), "u", "n" ) + LTrim( Str( x, 40, 4 ) )

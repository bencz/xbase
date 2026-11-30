// A library's C functions named like the runtime's Int() and Len() (compiled with -u, types_library_natives.args:
// nothing declares the runtime's) are the library's: Int() of a quotient is not taken for an integer, and a STATIC
// or LOCAL array given to Len() is no table of constants (the library's function may change it).
EXTERN FUNCTION Int( ... ) NATIVE LIBRARY GREET
EXTERN FUNCTION Len( ... ) NATIVE LIBRARY GREET
EXTERN FUNCTION QOut( ... ) NATIVE

STATIC s_aTable := { 1, 2, 3 }

PROCEDURE Main()
   LOCAL k := 7, n := Int( k / 2 ), aLocal := { 4, 5, 6 }, i, nSum := 0

   FOR i := 1 TO 3
      nSum += aLocal[ i ]
   NEXT
   QOut( n, Len( s_aTable ), s_aTable[ 1 ], nSum, Len( aLocal ) )
RETURN

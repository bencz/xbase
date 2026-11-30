// A library's C functions named like runtime functions (compiled with -u: nothing declares the runtime's) are the
// library's: called through their symbols, not lowered inline (Len), not taken for the runtime's Eval, bit functions
// or functions written in xBase that a program may run in place (AEval, while the runtime's AFill, a call of which
// has the compiler load those functions, is run in place).
EXTERN FUNCTION Len( ... ) NATIVE LIBRARY GREET
EXTERN FUNCTION Eval( ... ) NATIVE LIBRARY GREET
EXTERN FUNCTION BitAnd( ... ) NATIVE LIBRARY GREET
EXTERN FUNCTION AEval( ... ) NATIVE LIBRARY GREET
EXTERN FUNCTION QOut( ... ) NATIVE
EXTERN FUNCTION AFill( ... ) NATIVE

PROCEDURE Main()
   LOCAL a := { 1, 2 }

   AFill( a, 0 )
   QOut( Len( "abc" ), Eval( {|| 1 } ), BitAnd( 6, 3 ), AEval( a, {| x | x } ) )
RETURN

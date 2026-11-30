// A library's C function (NATIVE LIBRARY GREET): a call and a function reference go to its symbol, xbn_TWICE_in_GREET.
EXTERN FUNCTION Twice( ... ) NATIVE LIBRARY GREET

PROCEDURE Main()
   ? Twice( 2 ), Eval( @Twice(), 3 )
RETURN

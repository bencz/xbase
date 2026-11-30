// FOLD has the compiler evaluate the runtime's function of that name: a library's C function (compiled with -u,
// extern_fold_library.args: nothing declares the runtime's Upper) is no runtime function.
EXTERN FUNCTION Upper( c ) NATIVE LIBRARY GREET FOLD
EXTERN FUNCTION QOut( ... ) NATIVE

PROCEDURE Main()
   QOut( Upper( "abc" ) )
RETURN

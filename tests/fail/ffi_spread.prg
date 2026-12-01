// A C function takes no further arguments (no variadic functions).
EXTERN C FUNCTION printf( cFormat AS CSTRING, ... ) AS INT

PROCEDURE Main()
   printf( "a" )
RETURN

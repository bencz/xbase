// A C function's parameter needs its C type.
EXTERN C FUNCTION strlen( s ) AS SIZE_T

PROCEDURE Main()
   ? strlen( "a" )
RETURN

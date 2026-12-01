// A C function takes the arguments it declares, no more.
EXTERN C FUNCTION strlen( s AS CSTRING ) AS SIZE_T

PROCEDURE Main()
   ? strlen( "a", "b" )
RETURN

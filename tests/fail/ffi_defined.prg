// A module defines a function it declares a C function.
EXTERN C FUNCTION strlen( s AS CSTRING ) AS SIZE_T

PROCEDURE Main()
   ? strlen( "a" )
RETURN

FUNCTION strlen( s )
RETURN Len( s )

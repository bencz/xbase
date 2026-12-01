// A C function's parameter has a C type, not a value type.
EXTERN C FUNCTION strlen( s AS STRING ) AS SIZE_T

PROCEDURE Main()
   ? strlen( "a" )
RETURN

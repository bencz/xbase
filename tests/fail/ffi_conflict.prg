// Two declarations of one C function that differ.
EXTERN C FUNCTION strlen( s AS CSTRING ) AS SIZE_T
EXTERN C FUNCTION strlen( s AS CSTRING ) AS INT

PROCEDURE Main()
   ? strlen( "a" )
RETURN

// A C function named as a runtime function (GetEnv): NAME gives it another.
EXTERN C FUNCTION getenv( s AS CSTRING ) AS CSTRING

PROCEDURE Main()
   ? getenv( "HOME" )
RETURN

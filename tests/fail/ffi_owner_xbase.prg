// OWNED BY names a function that is no C function.
EXTERN C FUNCTION Make() AS POINTER OWNED BY Unmake
EXTERN FUNCTION Unmake( p )

PROCEDURE Main()
   ? Make()
RETURN

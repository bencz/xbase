// OWNED BY names a C function that does not take one POINTER.
EXTERN C FUNCTION Make() AS POINTER OWNED BY Unmake
EXTERN C FUNCTION Unmake( p AS POINTER, n AS INT )

PROCEDURE Main()
   ? Make()
RETURN

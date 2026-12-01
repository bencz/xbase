// OWNED BY after a result that is no POINTER.
EXTERN C FUNCTION Make() AS INT OWNED BY Unmake
EXTERN C FUNCTION Unmake( p AS POINTER )

PROCEDURE Main()
   ? Make()
RETURN

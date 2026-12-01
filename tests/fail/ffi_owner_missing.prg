// OWNED BY names a C function the module does not declare.
EXTERN C FUNCTION Make() AS POINTER OWNED BY Unmake

PROCEDURE Main()
   ? Make()
RETURN

// OWNED BY is for an `@` POINTER parameter: not a parameter C only reads.
EXTERN C FUNCTION Take( p AS POINTER OWNED BY Unmake )
EXTERN C FUNCTION Unmake( p AS POINTER )

PROCEDURE Main()
   Take()
RETURN

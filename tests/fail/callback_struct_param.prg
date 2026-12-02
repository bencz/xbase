// A CALLBACK taking a structure by value: what it gets is a POINTER TO it.
STRUCTURE Pt
   x AS INT
ENDSTRUCTURE
EXTERN C CALLBACK OnPoint( p AS Pt )

PROCEDURE Main()
   ? 1
RETURN

// `@` before a structure passed by value: C changes its own copy; POINTER TO it is what C changes.
STRUCTURE Pt
   x AS INT
ENDSTRUCTURE
EXTERN C FUNCTION Move( @p AS Pt )

PROCEDURE Main()
   LOCAL p := Pt()
   Move( @p )
RETURN

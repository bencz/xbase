// Two declarations of one STRUCTURE that differ.
STRUCTURE Pt
   x AS INT
ENDSTRUCTURE
STRUCTURE Pt
   x AS DOUBLE
ENDSTRUCTURE

PROCEDURE Main()
   ? Pt():SizeOf()
RETURN

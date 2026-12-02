// Two fields of one name: the second could be reached by no message.
STRUCTURE Pt
   x AS INT
   X AS DOUBLE
ENDSTRUCTURE

PROCEDURE Main()
   ? Pt():SizeOf()
RETURN

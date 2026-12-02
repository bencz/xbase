// A STRUCTURE that holds itself by value: no memory holds it (a POINTER TO it may).
STRUCTURE Node
   value AS INT
   next  AS Node
ENDSTRUCTURE

PROCEDURE Main()
   ? Node():SizeOf()
RETURN

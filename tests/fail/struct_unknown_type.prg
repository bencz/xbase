// A field of a STRUCTURE nobody declares.
STRUCTURE Pt
   origin AS NoSuchStruct
ENDSTRUCTURE

PROCEDURE Main()
   ? Pt():SizeOf()
RETURN

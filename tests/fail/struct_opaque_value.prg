// An OPAQUE STRUCTURE has no value: only a POINTER TO it.
OPAQUE STRUCTURE Handle
STRUCTURE Holder
   h AS Handle
ENDSTRUCTURE

PROCEDURE Main()
   ? Holder():SizeOf()
RETURN

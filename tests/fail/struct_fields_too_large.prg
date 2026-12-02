// A structure whose fields together are larger than the target's objects, each one smaller.
STRUCTURE Halves
   a AS INT64[1000000000000000000]
   b AS INT64[1000000000000000000]
ENDSTRUCTURE

EXTERN C FUNCTION Take( v AS Halves ) AS Halves

PROCEDURE Main()
   ? Halves():SizeOf()
   Take( NIL )
RETURN

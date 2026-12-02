// An array larger than the target's objects (2^61 elements of 8 bytes: 2^64 bytes).
STRUCTURE Huge
   a AS INT64[2305843009213693952]
ENDSTRUCTURE

EXTERN C FUNCTION Take( v AS Huge ) AS Huge

PROCEDURE Main()
   ? Huge():SizeOf()
   Take( NIL )
RETURN

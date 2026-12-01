// The C calls of EXTERN C FUNCTION (docs/ffi.md) as each target's C convention has them (tests/CMakeLists.txt): the
// extensions of narrow integers, LONG's width, STDCALL and the decorated names looked for in a LIBRARY.
EXTERN C FUNCTION Widen32( v AS INT32 ) AS INT64
EXTERN C FUNCTION Narrow( v AS INT8, w AS UINT16 ) AS INT32
EXTERN C FUNCTION Longs( v AS LONG ) AS ULONG
EXTERN C FUNCTION Std( a AS INT32, b AS DOUBLE ) AS INT32 STDCALL LIBRARY "std.dll"

PROCEDURE Main()
   ? Widen32( -1 ), Narrow( -1, 1 ), Longs( 1 ), Std( 1, 2 )
RETURN

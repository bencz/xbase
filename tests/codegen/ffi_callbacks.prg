// The trampolines of callbacks (tests/CMakeLists.txt, ffi_callbacks_*): C functions of their types, each of the
// target's C convention, STDCALL's on 32-bit Windows, narrow integers extended as the callee may rely on, each storing
// its arguments in cells and calling xb_callback_invoke with its slot.
EXTERN C CALLBACK Narrow( a AS INT8, b AS UINT16 ) AS INT16 SLOTS 2
EXTERN C CALLBACK Std( a AS INT32, b AS DOUBLE ) AS INT32 STDCALL SLOTS 1
EXTERN C FUNCTION takes_narrow( f AS Narrow ) AS INT32
EXTERN C FUNCTION takes_std( f AS Std ) AS INT32

PROCEDURE Main()
   ? takes_narrow( {| a, b | a + b } ), takes_std( {| a, b | a } )
RETURN

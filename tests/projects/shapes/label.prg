// The library's own Bracket(), which its Label() calls, also where a program defines a function of that name.
FUNCTION Bracket( c )
RETURN "<" + c + ">"

// A C function the library calls (docs/ffi.md): a program that runs Measure() in place calls it with this declaration's
// types, whatever its own declaration of the name says.
EXTERN C FUNCTION strlen( s AS CSTRING ) AS SIZE_T

FUNCTION Measure( c )
RETURN strlen( c ) * 10

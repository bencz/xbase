// LIBRARY of a C function names each of its files with a string: one after a comma too.
EXTERN C FUNCTION cos( x AS DOUBLE ) AS DOUBLE LIBRARY "libm.so.6", libm

PROCEDURE Main()
   ? cos( 0 )
RETURN

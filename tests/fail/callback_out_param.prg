// `@` before a CALLBACK parameter of a C function.
EXTERN C CALLBACK OnInt( n AS INT ) AS INT
EXTERN C FUNCTION takes( @f AS OnInt )

PROCEDURE Main()
   takes( NIL )
RETURN

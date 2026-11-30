// A program that calls its C function Twice() (twice.c, NATIVE: the runtime's convention and prefix).
EXTERN FUNCTION Twice( n ) NATIVE

PROCEDURE Main()
   ? Twice( 21 )
RETURN

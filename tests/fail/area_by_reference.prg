// Nor passed by reference.
PROCEDURE Main()
   AREA cli
   Foo( @cli )
RETURN

FUNCTION Foo( x )
RETURN x

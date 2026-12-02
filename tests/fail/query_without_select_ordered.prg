// After ORDER BY too: a comma that follows continues its keys, so SELECT ends them.
PROCEDURE Main()
   ? Foo( FROM n IN { 1, 2 } ORDER BY n, 2 )
RETURN

FUNCTION Foo( x, y )
RETURN y

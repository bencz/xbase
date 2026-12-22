// The other module of tests/projects/twin_classes.xbprj: a STATIC CLASS Point of its own, which its function and
// its class Frame's member type reach.

STATIC CLASS Point
   EXPORTED:
   VAR Label INIT "near"
ENDCLASS

CLASS Frame
   EXPORTED:
   VAR Origin AS CLASS Point
ENDCLASS

FUNCTION OtherPoint()
RETURN Point()

// Total() runs shapes' Area() in place in its loop; Title() its Label().
FUNCTION Total( aSizes )
   LOCAL nTotal := 0, aSize

   FOR EACH aSize IN aSizes
      nTotal += Area( aSize[ 1 ], aSize[ 2 ] )
   NEXT
RETURN nTotal

FUNCTION Title( c )
RETURN Upper( Label( c ) )

// Shapes' Hooked() run in place: its call of Hook() stays the program's, not this library's Hook().
FUNCTION ViaShapes()
RETURN Hooked()

FUNCTION Hook()
RETURN "report's hook"

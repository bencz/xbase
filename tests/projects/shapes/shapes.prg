// Small functions a caller may run in place: Area(), Squares() (whose STATIC helper its own body already holds) and
// Label(), which calls Bracket() of the library's other module.
FUNCTION Area( nWidth, nHeight )
RETURN nWidth * nHeight

FUNCTION Squares( n )
RETURN Square( n ) + 1

STATIC FUNCTION Square( n )
RETURN n * n

FUNCTION Label( c )
RETURN Bracket( c )

// An ASYNC function, whose entry a caller may run in place (its task made there).
ASYNC FUNCTION Later( n )
RETURN n + 1

// A generator, which a FOR EACH over it may run in place (its steps fused into the loop).
FUNCTION Evens( nLast )
   LOCAL n
   FOR n := 2 TO nLast STEP 2
      YIELD n
   NEXT
RETURN

// A function, a caller may run in place, that adds 1 to what it is given (by reference too).
FUNCTION Bump( n )
   n++
RETURN n

// Where it runs, as the call stack shows it, also in place in a caller: its own name, file and line.
FUNCTION Where()
RETURN ProcName() + " " + ProcFile() + ":" + LTrim( Str( ProcLine() ) )

// A call of a name the library neither defines nor declares: the program's Hook(), also where report, which defines a
// public Hook() of its own, runs this body in place.
FUNCTION Hooked()
RETURN Hook()

// A class whose objects a program makes and sends messages to: run in place there once its class is known (made by
// the class function, New answered by the runtime, Init), its methods called or inlined, its variables read in place.
// Its attributes, names as declared and types are read by reflection in a program.
ATTRIBUTE Shape( "rect" )
CLASS Rect
   ATTRIBUTE Unit( "cm" )
   VAR nWidth AS NUMERIC
   VAR nHeight
   METHOD Init( nWidth, nHeight )
   METHOD Area() INLINE ::nWidth * ::nHeight
   METHOD Grow( n )
ENDCLASS

METHOD Init( nWidth, nHeight ) CLASS Rect
   ::nWidth := nWidth
   ::nHeight := nHeight
RETURN Self

METHOD Grow( n ) CLASS Rect
   ::nWidth += n
RETURN Self

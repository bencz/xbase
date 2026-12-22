// A program with two libraries, report using shapes, whose bodies it runs in place (cross_library_test.cmake checks
// that it does): their results, the libraries' own Bracket() reached from Label() run in the program where the program
// defines a function of that name, the program's Bracket() its own, the task of the library's ASYNC function, the
// steps of its generator, a reference passed to a library's function, the call stack in a body run in place (the
// library's function, file and line), and the program's Hook() reached from a body of shapes that report runs in place,
// report having a Hook() of its own; shapes' class Rect, whose objects the program makes (its class known: the
// messages resolved, its methods run in place) and reads from an array (its class not known: the messages versioned on
// it), and which report's Framed() uses, its attributes, names as declared and types read by reflection; shapes'
// Measure(), which calls the C function strlen(), run in place beside the program's own declaration of strlen(), of
// another result type.
EXTERN C FUNCTION strlen( s AS CSTRING ) AS INT8

PROCEDURE Main()
   LOCAL n, nBumped := 5, oRect, aRects, o

   ? Area( 6, 7 ), Squares( 9 ), Label( "x" ), Bracket( "y" )
   ? Total( { { 2, 3 }, { 4, 5 } } ), Title( "ab" ), AWAIT Later( 1 )
   ?
   FOR EACH n IN Evens( 7 )
      ?? n
   NEXT
   ? Bump( @nBumped ), nBumped, Bump( nBumped ), nBumped
   ? Where()
   ? Hooked(), ViaShapes()
   oRect := Rect():New( 2, 3 )
   ? oRect:Area(), oRect:Grow( 1 ):Area(), oRect:nWidth, Framed( 4 )
   aRects := { Rect():New( 1, 2 ), Rect():New( 3, 4 ) }
   FOR EACH o IN aRects
      ?? o:Area()
   NEXT
   ? Tally():New():Add( 2 ):Add( 3 ):nSum
   ? JsonEncode( ObjAttributes( oRect ) ), JsonEncode( ObjAttributes( oRect, "nwidth" ) ), ;
      JsonEncode( ObjVars( oRect, .T. )[ 1 ] ), JsonSerializer():Serialize( oRect )
   ? Measure( "abcdefghijklm" ), strlen( Replicate( "x", 130 ) )
RETURN

// The program's own class, numbered before the libraries' classes in its code: theirs renumbered where it runs their
// bodies in place.
CLASS Tally
   VAR nSum INIT 0
   METHOD Add( n ) INLINE ::nSum += n, Self
ENDCLASS

FUNCTION Hook()
RETURN "program's hook"

FUNCTION Bracket( c )
RETURN "[" + c + "]"

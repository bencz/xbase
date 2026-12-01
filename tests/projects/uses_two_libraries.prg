// A program with two libraries, report using shapes, whose bodies it runs in place (cross_library_test.cmake checks
// that it does): their results, the libraries' own Bracket() reached from Label() run in the program where the program
// defines a function of that name, the program's Bracket() its own, the task of the library's ASYNC function, the
// steps of its generator, a reference passed to a library's function, the call stack in a body run in place (the
// library's function, file and line), and the program's Hook() reached from a body of shapes that report runs in place,
// report having a Hook() of its own.
PROCEDURE Main()
   LOCAL n, nBumped := 5

   ? Area( 6, 7 ), Squares( 9 ), Label( "x" ), Bracket( "y" )
   ? Total( { { 2, 3 }, { 4, 5 } } ), Title( "ab" ), AWAIT Later( 1 )
   ?
   FOR EACH n IN Evens( 7 )
      ?? n
   NEXT
   ? Bump( @nBumped ), nBumped, Bump( nBumped ), nBumped
   ? Where()
   ? Hooked(), ViaShapes()
RETURN

FUNCTION Hook()
RETURN "program's hook"

FUNCTION Bracket( c )
RETURN "[" + c + "]"

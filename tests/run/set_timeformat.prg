// SET TIME FORMAT [TO] <picture> (the reference's, docs/runtime.md#functions): Set( _SET_TIMEFORMAT ), its default,
// a string set as given (cut at a NUL), NIL setting "", another value leaving it; Time() does not take it. Checked
// against the reference.
#include "set.ch"

PROCEDURE Main()
   ? "[" + Set( _SET_TIMEFORMAT ) + "]"
   SET TIME FORMAT TO "hh:mm"
   ? "[" + Set( _SET_TIMEFORMAT ) + "]"
   SET TIME FORMAT "hh"
   ? "[" + Set( _SET_TIMEFORMAT ) + "]"
   ? Set( _SET_TIMEFORMAT, 5 ), Set( _SET_TIMEFORMAT, .T. ), Set( _SET_TIMEFORMAT )
   ? Set( _SET_TIMEFORMAT, NIL ), "[" + Set( _SET_TIMEFORMAT ) + "]"
   ? Set( _SET_TIMEFORMAT, "hh:mm:ss" + Chr( 0 ) + "x" ), Len( Set( _SET_TIMEFORMAT ) )
   ? Len( Time() ), SubStr( Time(), 3, 1 ), SubStr( Time(), 6, 1 )
RETURN

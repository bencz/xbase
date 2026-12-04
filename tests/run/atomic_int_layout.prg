// An AtomicInt keeps its word a cache line after its class, with variables before it that the program never sees: no
// variable to ObjVars or ObjHasVar, its methods as they were, local and shared between threads.
PROCEDURE Main()
   LOCAL o := AtomicInt( 5 ), aThreads := {}, i
   ? "vars:", Len( ObjVars( o ) ), ObjHasVar( o, "(BEFORE)" ), ObjHasVar( o, "(VALUE)" )
   ? "methods:", AScan( ObjMethods( o ), "ADD" ) > 0, AScan( ObjMethods( o ), "COMPAREEXCHANGE" ) > 0
   ? "local:", o:Value, o:Add( 2 ), o:CompareExchange( 7, 1 ), o:CompareExchange( 7, 2 ), o:Value
   FOR i := 1 TO 4
      AAdd( aThreads, ThreadStart( {|| Bump( o ) } ) )
   NEXT
   AEval( aThreads, {| t | t:Join() } )
   ? "shared:", o:Value
RETURN

STATIC PROCEDURE Bump( o )
   LOCAL i
   FOR i := 1 TO 10000
      o:Add( 1 )
   NEXT
RETURN

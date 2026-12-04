// Keys found again by value, as Distinct (run in its caller's loop) and Join (through ValueLookup) find them, for each
// kind: numbers (an integer and a double equal), strings, dates, logicals, NIL, arrays and hashes by what they hold
// (a hash whatever the order of its pairs), objects and blocks by identity; interleaved, so that each kind's keys
// take their positions among the others'. The key block runs for the elements asked for alone; keys made otherwise
// than by __ValueKeys() are an argument error.
PROCEDURE Main()
   LOCAL o1 := ErrorNew(), o2 := ErrorNew(), b1 := {|| 1 }, b2 := {|| 1 }, aKeys, a, n := 0, e
   aKeys := { 1, 1.0, "a", "a", SToD( "20240101" ), SToD( "20240101" ), .T., .T., NIL, NIL, ;
      { 1, { 2 } }, { 1, { 2 } }, { "x" => 1, "y" => 2 }, { "y" => 2, "x" => 1 }, o1, o2, o1, b1, b2, b1, 2, "b", ;
      { 1, { 3 } }, .F. }
   ? "distinct:", Show( aKeys:Distinct() )
   ? "by kind:", Show( aKeys:Distinct( {| x | ValType( x ) } ) )
   ? "by length:", Show( { "aa", "b", "cc", "d", "eee" }:Distinct( {| s | Len( s ) } ) )
   a := aKeys:Distinct( {| x | ++n, x } ):Take( 3 ):ToArray()
   ? "deferred:", Len( a ), n
   ? "join:", Show( { { 1, "one" }, { { 1, { 2 } }, "arr" }, { o1, "obj" }, { "z", "none" } }:Join( ;
      { { 1.0, "uno" }, { { 1, { 2 } }, "arr2" }, { o1, "o1" }, { o2, "o2" }, { 1, "again" } }, ;
      {| x | x[ 1 ] }, {| y | y[ 1 ] }, {| x, y | x[ 2 ] + "=" + y[ 2 ] } ) )
   ? "left join:", Show( { 1, "z" }:Join( { 1 }, {| x | x }, {| y | y }, ;
      {| x, y | ValType( x ) + ValType( y ) }, .T. ) )
   BEGIN SEQUENCE WITH {| x | Break( x ) }
      ? "no error:", __ValuePosition( "keys", 1, .T. )
   RECOVER USING e
      ? "error:", e:description, e:operation
   END SEQUENCE
RETURN

STATIC FUNCTION Show( xList )
   LOCAL c := "", x
   FOR EACH x IN xList
      c += ValType( x )
      DO CASE
      CASE ValType( x ) == "C"
         c += ":" + x
      CASE ValType( x ) == "N"
         c += ":" + LTrim( Str( x ) )
      CASE ValType( x ) == "D"
         c += ":" + DToS( x )
      CASE ValType( x ) == "L"
         c += IIF( x, ":T", ":F" )
      ENDCASE
      c += " "
   NEXT
RETURN c

// JSON of values other threads share and change meanwhile: four threads write a shared hash of arrays and an object
// while the program adds entries, deletes and replaces them and grows the arrays (collections running throughout);
// every text written reads back, as one state of the values or another, and holds every key the threads never touch.
PROCEDURE Main()
   LOCAL h := { "fixed" => "kept" }, o := Box():New(), aThreads := {}, i, nBad := 0, t
   h[ "list" ] := {}
   o:items := { 1, 2, 3 }
   FOR i := 1 TO 4
      AAdd( aThreads, ThreadStart( {|| Writer( h, o ) } ) )
   NEXT
   FOR i := 1 TO 3000
      h[ "k" + LTrim( Str( i % 50 ) ) ] := { i, Replicate( "x", i % 100 ) }
      AAdd( h[ "list" ], { "n" => i } )
      IF i % 7 == 0
         HDel( h, "k" + LTrim( Str( ( i + 25 ) % 50 ) ) )
      ENDIF
      o:items := { i, { "deep" => { i } } }
      IF i % 100 == 0
         h[ "list" ] := {}
      ENDIF
   NEXT
   FOR EACH t IN aThreads
      nBad += t:Join()
   NEXT
   ? "threads:", Len( aThreads ), "bad:", nBad
   ? JsonEncode( { "fixed" => h[ "fixed" ], "items" => Len( o:items ) } )
RETURN

STATIC FUNCTION Writer( h, o )
   LOCAL i, x, nBad := 0
   FOR i := 1 TO 200
      x := JsonDecode( JsonEncode( { h, o } ) )
      IF !( x[ 1 ][ "fixed" ] == "kept" ) .OR. !( ValType( x[ 2 ][ "ITEMS" ] ) == "A" )
         nBad++
      ENDIF
   NEXT
RETURN nBad

CLASS Box
   VAR items
ENDCLASS

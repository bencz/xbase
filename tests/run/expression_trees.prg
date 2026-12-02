// Codeblocks' expression trees (docs/data.md#expression-trees): b:Expression() for every kind of node, the values
// read when the tree is built, blocks without one, macro blocks, trees of another module, -O0 as -O2.
#include "error.ch"

STATIC s_nMin := 10
STATIC s_aTable := { 1, 2, 3 } // read only as s_aTable[ i ]: a table, but for the tree that lets it out
MEMVAR cPub

EXTERN C FUNCTION labs( n AS LONG ) AS LONG

CLASS Holder
   VAR nLimit INIT 5
   METHOD Test()
ENDCLASS

METHOD Test() CLASS Holder
RETURN {| r | r:QTY > ::nLimit }

PROCEDURE Main()
   LOCAL cCity := "SP", b, e, x := 7, a, o, n, c
   PUBLIC cPub := "pub"

   ? "-- nodes"
   b := {| c | c:CIDADE == cCity .AND. c:IDADE >= s_nMin + 1 .OR. Upper( c:NOME ) $ "ANA" }
   e := b:Expression()
   ? e:ClassName(), e:Kind(), Len( e:Parameters ), e:Parameters[ 1 ], e:Block == b
   ? e:ToString()
   Show( e:Body, 0 )
   ? {| a, b | a[ 1 ] + b:Len( 2, "x" ) * -2.50 - IIF( a == NIL, 1, 2 ) }:Expression():ToString()
   ? {| r | { "N" => r:NOME, "T" => r:TOTAL * x }, { 1, r, {} }, {=>} }:Expression()
   ? {| r | { "N" => r:NOME, "T" => r:TOTAL * x } }:Expression():ToString()
   ? {| r | { 1, r, {} } }:Expression():ToString(), {| r | {=>} }:Expression():ToString()
   ? {| n | -n + +n - ( ~n ) }:Expression():ToString(), {| l | ! l .AND. .NOT. l }:Expression():ToString()
   ? {| n | n & 3 | n ^^ 1 << 2 >> 1 % 4 ^ 2 / 1 }:Expression():ToString()
   ? {| s | s = "a" .OR. s != "b" .OR. s < "c" .OR. s <= "d" .OR. s > "e" .OR. s >= "f" }:Expression():ToString()
   ? {| r | NIL == r .OR. .T. .OR. .F. .OR. r == 1U .OR. r == 'say "hi"' .OR. r == [it's "x"] }:Expression():ToString()
   ? {| r | r:Owner:Name }:Expression():ToString(), {| r | r[ 1 ][ 2 ] }:Expression():ToString()

   ? "-- variables"
   e := {| r | r == cCity .OR. r == s_nMin .OR. r == cPub .OR. r == M->cPub .OR. r == Undeclared }:Expression()
   a := Flatten( e:Body, {} )
   FOR EACH o IN a
      IF o:Kind() == "VARIABLE"
         ?? " " + o:Name + "/" + o:Scope + "/" + ValType( o:Value )
      ENDIF
   NEXT
   ? {| r | r == FIELD->NOME .OR. r == CLIENTES->NOME }:Expression():ToString()
   b := {| r | r == cCity }
   cCity := "RJ" // read when the tree is built
   ? b:Expression():Body:Right:Value
   a := {}
   FOR n := 1 TO 3
      AAdd( a, {| r | r == n * 10 } )
   NEXT
   ? a[ 1 ]:Expression():Body:Right:Left:Value, a[ 3 ]:Expression():Body:Right:Left:Value
   a := {}
   FOR EACH o IN { "a", "b" }
      AAdd( a, {| r | r == o } )
   NEXT
   ? a[ 1 ]:Expression():Body:Right:Value, a[ 2 ]:Expression():Body:Right:Value
   ? Holder():New():Test():Expression():ToString(), Holder():New():Test():Expression():Body:Right:Object:Value:nLimit

   ? "-- calls" // bound: a STATIC function, a C function, one that reads its caller's activation
   e := {| r | MyLocal( r ) + Date() }:Expression()
   ? e:ToString(), e:Body:Left:Bound, e:Body:Right:Bound, e:Body:Right:IsValue(), e:Body:IsValue()
   ? {| r | MyPublic( r ) }:Expression():Body:Bound, {|| labs( -3 ) }:Expression():Body:Bound
   e := {|| PCount() + labs( -3 ) + MyLocal( 1 ) }:Expression()
   ? e:Body:Left:Left:Bound, e:Body:Left:Right:Bound, e:Body:Right:Bound, e:Body:IsValue()
   ? &( "{|| PCount() + Len( 'a' ) }" ):Expression():Body:Left:Bound, ;
     &( "{| r | Len( r ) }" ):Expression():Body:Bound

   ? "-- values" // a tree's value is the block's
   FOR EACH b IN { {|| cPub + M->cPub + Str( x ) }, {| r | Str( x * 3 ) + Upper( "a" ) + MyPublic( "!" ) }, ;
                   {| r | IIF( x > 5, { 1, x }, {} )[ 2 ] }, {| r | { "k" => x, "j" => -x }[ "j" ] }, ;
                   {| r | "abc":Upper() + "abc":Left( 2 ) }, {| r | { 10, 20, 30 }[ x - 5 ] }, ;
                   {| r | x > 5 .AND. ! ( x > 9 ) .OR. 1 / 0 > 1 }, {| r | x / 3 }, {| r | x % 3 - x ^ 2 }, ;
                   {| r | ( 7 & 3 ) + ( 4 | 1 ) + ( 6 ^^ 3 ) + ( 1 << 3 ) + ( 16 >> 2 ) + ( ~0 ) - x }, ;
                   {| r | x = 7 .AND. cPub == "pub" .AND. cPub != "x" .AND. x < 8 .AND. x <= 7 .AND. x >= 7 }, ;
                   {| r | "u" $ cPub .OR. 1U == 1U .OR. NIL == NIL }, {| r | 1.50 * x }, {| r | +x }, ;
                   {| r | Len( { x, x } ) + Len( { "a" => 1 } ) } }
      ? ValueText( Eval( b ) ), ValueText( b:Expression():Body:Evaluate() )
   NEXT
   SET DECIMALS TO 4
   ? {| r | 10 / 4 }:Expression():Body:Evaluate(), Eval( {| r | 10 / 4 } )
   SET DECIMALS TO
   e := {| r | r:QTY > x }:Expression()
   ? e:Body:IsValue(), e:Body:Right:IsValue(), e:Body:Right:Evaluate()
   ? ErrorText( {|| e:Body:Evaluate() } )
   ? ErrorText( {|| {| r | MyLocal( r ) }:Expression():Body:Evaluate() } )
   ? Len( e:Body:Children() ), Len( e:Children() ), Len( {| r | r:F( 1, 2 ) }:Expression():Body:Children() )

   ? "-- no tree"
   ? {| r | r := 1 }:Expression():ToString(), {| r | r++ }:Expression():ToString()
   ? {| r | {|| r } }:Expression():ToString(), {| r | &( "r" ) }:Expression():ToString()
   ? {| r | r:&( "NAME" ) }:Expression():ToString(), {| r | ( "A" )->NAME }:Expression():ToString()
   ? {| r | 1, r }:Expression(), {|| NIL }:Expression():ToString()
   b := {| r |
         LOCAL k := r
         RETURN k
         }
   ? b:Expression()

   ? "-- macro"
   b := &( "{| c | c:X == 1 + 2 .AND. Upper( c:Y ) = 'A' .OR. c:Z $ cPub }" )
   ? b:Expression():ToString(), b:Expression():Body:Right:Right:Scope
   b := &( "{| a | {| b | a + b + +b } }" )
   ? b:Expression():ToString(), Eval( b, 1 ):Expression():ToString(), Eval( b, 5 ):Expression():Body:Left:Left:Value
   ? &( "{| r | FIELD->NOME + CLIENTES->NOME + -r }" ):Expression():ToString()
   ? &( "{| r | r:F( 1 ) + r[ 2 ] + IIF( r, 1U, 2.5 ) + Len( { 1 } ) + Len( { 'a' => 1 } ) }" ):Expression():ToString()
   ? &( "{| r | r := 1 }" ):Expression():ToString(), &( "{| r | 1, r }" ):Expression()

   ? "-- compiled and macro" // the same text gives the same tree
   FOR EACH b IN { { {| c | c:NAME == "A" + "B" }, "{| c | c:NAME == 'A' + 'B' }" }, ;
                   { {| c | Upper( "sp" ) $ c:CITY }, "{| c | Upper( 'sp' ) $ c:CITY }" }, ;
                   { {| c | ! .T. .OR. c:OK }, "{| c | ! .T. .OR. c:OK }" }, ;
                   { {| c | .T. .AND. c:OK }, "{| c | .T. .AND. c:OK }" }, ;
                   { {| c | IIF( .T., c:A, 1 ) }, "{| c | IIF( .T., c:A, 1 ) }" }, ;
                   { {| c | ( 1, 2, c:B ) }, "{| c | ( 1, 2, c:B ) }" }, ;
                   { {| c | c:N > 2 * 3 + 1U }, "{| c | c:N > 2 * 3 + 1U }" }, ;
                   { {| c | SubStr( c:NAME, 1, 3 ) + Chr( 65 ) }, "{| c | SubStr( c:NAME, 1, 3 ) + Chr( 65 ) }" } }
      ? b[ 1 ]:Expression():ToString(), b[ 1 ]:Expression():ToString() == &( b[ 2 ] ):Expression():ToString()
   NEXT

   ? "-- STATIC table" // the tree gives the STATIC's array: a change through it is the block's to see
   b := {|| s_aTable[ 1 ] }
   b:Expression():Body:Object:Value[ 1 ] := 99
   ? Eval( b ), b:Expression():Body:Evaluate()

   ? "-- many trees" // nodes made while collections run
   b := {| r | { r:A, r:B + "x", Upper( r:C ), { r:D, r:E }, r:F * 2, IIF( r:G, r:H, r:I ), r:J $ "abc", r:K[ 1 ], ;
                 r:L:M( 1, 2 ), r:N == x, r:O >= s_nMin, { "P" => r:P, "Q" => r:Q } } }
   c := b:Expression():ToString()
   n := 0
   FOR x := 1 TO 3000
      a := { Space( x % 500 ), b:Expression() } // more to collect between the trees
      IF a[ 2 ]:ToString() == c
         n++
      ENDIF
   NEXT
   ? n

   ? "-- other module"
   e := OtherModuleBlock():Expression()
   ? e:ToString(), e:Body:Right:Value
RETURN

STATIC FUNCTION MyLocal( x )
RETURN x

FUNCTION MyPublic( x )
RETURN x

// The nodes in prefix order, each with its kind's details, indented by depth.
STATIC PROCEDURE Show( o, nDepth )
   LOCAL c
   ? Space( nDepth * 2 ) + o:Kind()
   SWITCH o:Kind()
   CASE "BINARY"
   CASE "UNARY"
      ?? " " + o:Operator
      EXIT
   CASE "PARAMETER"
      ?? " " + o:Name + " " + LTrim( Str( o:Position ) )
      EXIT
   CASE "MEMBER"
   CASE "SEND"
      ?? " " + o:Message
      EXIT
   CASE "CALL"
   CASE "VARIABLE"
      ?? " " + o:Name
      EXIT
   ENDSWITCH
   ?? IIF( o:IsValue(), " (value)", "" )
   FOR EACH c IN o:Children()
      Show( c, nDepth + 1 )
   NEXT
RETURN

STATIC FUNCTION Flatten( o, a )
   LOCAL c
   AAdd( a, o )
   FOR EACH c IN o:Children()
      Flatten( c, a )
   NEXT
RETURN a

STATIC FUNCTION ValueText( x )
   SWITCH ValType( x )
   CASE "A"
      RETURN "{" + LTrim( Str( Len( x ) ) ) + "}"
   CASE "L"
      RETURN IIF( x, ".T.", ".F." )
   CASE "C"
      RETURN x
   ENDSWITCH
RETURN Str( x )

STATIC FUNCTION ErrorText( b )
   LOCAL oError
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      Eval( b )
   RECOVER USING oError
      RETURN oError:subSystem + "/" + LTrim( Str( oError:genCode ) ) + " " + oError:description + ": " + ;
         oError:operation
   END SEQUENCE
RETURN "no error"

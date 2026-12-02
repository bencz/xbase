// Queries (docs/data.md#queries): Queryable over collections in memory, its operators, the query syntax of std.ch,
// rows, joins, groups, values, the awaitable forms, and Enumerable's Join, GroupJoin and DefaultIfEmpty.
#include "error.ch"

PROCEDURE Main()
   LOCAL aCli := { Cli( 1, "Ana", "SP" ), Cli( 2, "Bia", "RJ" ), Cli( 3, "Caio", "SP" ), Cli( 4, "Davi", "MG" ) }
   LOCAL aPed := { Ped( 10, 1, 500 ), Ped( 11, 1, 1500 ), Ped( 12, 3, 2000 ), Ped( 13, 9, 70 ) }
   LOCAL aItem := { Item( 10, "pen" ), Item( 11, "ink" ), Item( 11, "cap" ), Item( 12, "box" ) }

   Syntax( aCli, aPed, aItem )
   Values( aCli, aPed, aItem )
   Joins( aCli, aPed, aItem )
   Groups( aCli, aPed, aItem )
   Rows( aCli, aPed, aItem )
   Enumerables( aCli, aPed, aItem )
   Keys( aCli )
   Asyncs( aCli, aPed, aItem )
RETURN

STATIC PROCEDURE Syntax( aCli, aPed, aItem )
   LOCAL q, r, x, a, cCity := "SP", oError
   ? "-- syntax and methods"
   q := FROM c IN aCli WHERE c:CID == cCity SELECT c:NOME
   ? q:ToString()
   ? Text( q )
   cCity := "RJ" // the blocks run when the query does
   ? Text( q )
   ? Text( aCli:AsQueryable():Where( {| c | c:ID > 1 } ):Select( {| c | c:NOME } ) )
   ? Text( FROM c IN aCli ORDER BY c:CID, c:NOME DESCENDING SELECT c:NOME )
   ? Text( FROM c IN aCli ORDER BY c:CID DESCENDING, c:ID SELECT c:NOME )
   ? Text( FROM c IN aCli SELECT c:NOME ), Text( FROM n IN { 3, 1, 2 } ORDER BY n SELECT n * 10 )
   ? Text( Foo( FROM n IN { 1, 2, 3 } WHERE n > 1 SELECT n, 2 ) )
   ? Text( aCli:AsQueryable():SelectMany( {| c | { c:ID, -c:ID } } ):Skip( 2 ):Take( 3 ) )
   ? Text( { 3, 1, 3, 2, 1 }:AsQueryable():Distinct() ), Text( {}:AsQueryable():DefaultIfEmpty( "none" ) )
   ? Text( aCli:AsQueryable():OrderByDescending( {| c | c:ID } ):ThenByDescending( {| c | c:NOME } ) ;
      :Select( {| c | c:ID } ) )
   ? Text( aCli:AsQueryable():Where( {| c | c:ID < 3 } ):Reverse() ), Text( ( FROM n IN { 1, 2 } SELECT n ) ;
      :Zip( { "a", "b" } ) )
   ? Text( FROM n IN ( FROM m IN { 1, 2, 3, 4 } WHERE m % 2 == 0 SELECT m ) SELECT n + 1 ) // a query of a query
   ? ObjImplements( q, "IQUERYABLE" ), ObjImplements( aCli:AsQueryable():OrderBy( {| c | c:ID } ), ;
      "IORDEREDENUMERABLE" ), ;
     ObjImplements( q:Provider(), "IQUERYPROVIDER" ), q:Expression():Kind(), q:AsQueryable() == q
   ? ErrorText( {|| aCli:AsQueryable():ThenBy( {| c | c:ID } ) } ) // not ordered
RETURN

STATIC PROCEDURE Values( aCli, aPed, aItem )
   LOCAL q, r, x, a, cCity := "SP", oError
   ? "-- values"
   q := FROM c IN aCli WHERE c:CID == "SP" SELECT c:ID
   ? q:Count(), q:Count( {| n | n > 1 } ), q:Any(), q:Any( {| n | n > 5 } ), q:All( {| n | n < 5 } ), ;
      q:First(), q:Last()
   ? q:Sum(), q:Min(), q:Max(), q:Average(), q:Contains( 3 ), q:Contains( 2 ), Len( q:ToArray() ), ;
      q:ToHash( {| n | n } )[ 3 ]
   ? q:First( {| n | n > 9 } ), {}:AsQueryable():Average(), {}:AsQueryable():Sum(), {}:AsQueryable():Count()
RETURN

STATIC PROCEDURE Joins( aCli, aPed, aItem )
   LOCAL q, r, x, a, cCity := "SP", oError
   ? "-- joins"
   q := FROM c IN aCli JOIN p IN aPed ON c:ID EQUALS p:CLI WHERE p:T > 600 ORDER BY p:T DESCENDING ;
        SELECT { "NOME" => c:NOME, "TOTAL" => p:T }
   ? q:ToString()
   FOR EACH r IN q
      ? r:ClassName(), r:NOME, r:TOTAL, r[ 1 ], r[ "total" ], r[ "Nome" ], Len( r:Fields() ), r:Fields()[ 2 ], ;
         r:Values()[ 2 ]
   NEXT
   ? Text( FROM c IN aCli LEFT JOIN p IN aPed ON c:ID EQUALS p:CLI SELECT c:NOME + "=" + IIF( p == NIL, "-", ;
      Str( p:T, 4 ) ) )
   q := FROM c IN aCli JOIN p IN aPed ON c:ID EQUALS p:CLI JOIN i IN aItem ON p:ID EQUALS i:PED ;
        ORDER BY i:NAME SELECT c:NOME + "/" + LTrim( Str( p:ID ) ) + "/" + i:NAME
   ? Text( q )
   ? Text( aCli:AsQueryable():Join( aPed, {| c | c:ID }, {| p | p:CLI }, {| c, ;
      p | c:NOME + ":" + LTrim( Str( p:T ) ) } ) )
   ? Text( aCli:AsQueryable():Join( aPed, {| c | c:ID }, {| p | p:CLI } ):Join( aItem, {| c, p | p:ID }, ;
      {| i | i:PED }, ;
           {| c, p, i | c:NOME + i:NAME } ) )
   ? Text( aCli:AsQueryable():GroupJoin( aPed, {| c | c:ID }, {| p | p:CLI }, {| c, ;
      aP | c:NOME + LTrim( Str( Len( aP ) ) ) } ) )
   ? Text( aCli:AsQueryable():GroupJoin( aPed, {| c | c:ID }, {| p | p:CLI } ):Select( {| c, aP | Len( aP ) } ) )
   ? Text( { "a", "A", "b ", NIL, 1 }:AsQueryable():Join( { "a", "b", NIL, "1", 1.0 }, {| k | k }, {| k | k }, ;
           {| x, y | ValType( x ) + "=" + ValType( y ) } ) ) // keys equal by ==, of one type: NIL matches NIL
RETURN

STATIC PROCEDURE Groups( aCli, aPed, aItem )
   LOCAL q, r, x, a, cCity := "SP", oError
   ? "-- groups"
   q := FROM p IN aPed GROUP BY p:CLI INTO g ORDER BY g:Key() DESCENDING ;
        SELECT { "C" => g:Key(), "S" => g:Sum( {| y | y:T } ), "N" => g:Count() }
   FOR EACH r IN q
      ?? " " + LTrim( Str( r:C ) ) + ":" + LTrim( Str( r:S ) ) + ":" + LTrim( Str( r:N ) )
   NEXT
   a := aCli:AsQueryable():GroupBy( {| c | c:CID }, {| c | c:NOME } ):ToArray()
   ? Len( a ), a[ 1 ]:Key(), a[ 1 ]:Len(), a[ 1 ]:ToArray()[ 2 ], ObjImplements( a[ 1 ], "IGROUPING" ), a[ 2 ]:Count()
   ? Text( FROM n IN { 1, 2, 3, 4, 5 } GROUP BY { "ODD" => n % 2 == 1 } INTO g SELECT g:Count() ) // hash keys by value
   ? Text( FROM n IN { 1, 2, 3, 4 } GROUP BY { n % 2, "x" } INTO g SELECT g:Key()[ 1 ] ) // array keys by value
RETURN

STATIC PROCEDURE Rows( aCli, aPed, aItem )
   LOCAL q, r, x, a, cCity := "SP", oError
   ? "-- rows"
   a := ( FROM c IN aCli WHERE c:ID < 3 SELECT { "ID" => c:ID, "CITY" => c:CID } ):ToArray()
   ? a[ 1 ]:ID, a[ 1 ]:CITY, a[ 2 ]:ToHash()[ "CITY" ], a[ 1 ]:ClassName() == a[ 2 ]:ClassName()
   a[ 1 ]:CITY := "XX"
   ? a[ 1 ]:CITY, ErrorText( {|| a[ 1 ][ 3 ] } ), ErrorText( {|| a[ 1 ][ "NOPE" ] } ), ErrorText( {|| a[ 1 ]:NOPE } )
   ? Text( { 1, 2, 1 }:AsQueryable():Select( {| n | { "N" => n } } ):Distinct() ;
      :Select( {| r | r:N } ) ) // rows by value
   ? ErrorText( {|| __RowTemplate( { "A", "a" } ) } ), ErrorText( {|| __RowTemplate( { "" } ) } )
   ? Text( { 1, 2 }:AsQueryable():Select( {| n | { n => n } } ) ;
      :Select( {| h | ValType( h ) } ) ) // keys not names: hashes
RETURN

STATIC PROCEDURE Enumerables( aCli, aPed, aItem )
   LOCAL q, r, x, a, cCity := "SP", oError
   ? "-- Enumerable"
   ? Text( aCli:Join( aPed, {| c | c:ID }, {| p | p:CLI } ):Select( {| a | a[ 1 ]:NOME + LTrim( Str( a[ 2 ]:T ) ) } ) )
   ? Text( aCli:LeftJoin( aPed, {| c | c:ID }, {| p | p:CLI }, {| c, p | p == NIL } ) )
   ? Text( aCli:GroupJoin( aPed, {| c | c:ID }, {| p | p:CLI }, {| c, aP | Len( aP ) } ) )
   ? Text( {}:DefaultIfEmpty( 7 ) ), Text( { 1 }:DefaultIfEmpty( 7 ) )
   ? Text( { 2, 1, 3 }:OrderBy( {| n | n }, .T. ) ), Text( { { 1, "b" }, { 1, "a" }, { 0, ;
      "c" } }:OrderBy( {| x | x[ 1 ] } ):ThenBy( {| x | x[ 2 ] }, .T. ):Select( {| x | x[ 2 ] } ) )
RETURN

STATIC PROCEDURE Asyncs( aCli, aPed, aItem )
   LOCAL q, r, x, a, cCity := "SP", oError
   ? "-- async"
   ? Async( aCli ):Result
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      Failing():Wait()
      ? Failing():Result
   RECOVER USING oError
      ? "failed:", oError:description
   END SEQUENCE
RETURN

// Keys equal by value (ValueLookup): Distinct, GroupBy and Join agree.
STATIC PROCEDURE Keys( aCli )
   LOCAL x := 0.1 + 0.2, y := 0.3, o := ErrorNew(), b := {|| 1 }
   LOCAL h1 := { "a" => 1, "b" => 2 }, h2 := { "b" => 2, "a" => 1 }
   ? "-- keys"
   ? x == y, Text( FROM n IN { x, y } GROUP BY n INTO g SELECT g:Count() ), ;
     Text( { { x }, { y } }:AsQueryable():Distinct() ), Text( { x, y }:Distinct() )
   ? Text( FROM n IN { 10 ^ 20, 2 * 10 ^ 20, -3 * 10 ^ 19, 10 ^ -25, 2 * 10 ^ -25 } GROUP BY n INTO g SELECT g:Count() )
   ? Text( { 1, 1.0, 1U, "1", SToD( "20240101" ), .T., NIL, NIL, .F. }:Distinct() )
   ? Text( { { 1 }, "A1(N1)", { 1 }, { "H", { "a" }, { 1 } }, { "a" => 1 } }:Distinct() ) // no collision of kinds
   ? Text( FROM v IN { { o, "x" }, { o, "x" }, { ErrorNew(), "x" } } GROUP BY v INTO g SELECT g:Count() ) // the same o
   ? Text( { { b }, { b }, { {|| 1 } } }:Distinct() ), Text( { h1, h2, { "a" => 1 } }:Distinct() ) // pairs in any order
   ? Text( ( FROM n IN { 5, 6, 5 } SELECT { "VALUES" => 1, "X" => n } ):Distinct() ) // a column named as a method
   ? Text( { "a", "A", "a " }:Distinct() ), Text( { "ab", "ab" + Chr( 0 ) }:Distinct():Select( {| c | Len( c ) } ) )
   ? Text( { { 1, { 2, { 3 } } }, { 1, { 2, { 3 } } } }:Distinct() ), Text( { {}, {}, { => }, { => } }:Distinct() )
   ? Text( { 1, 2 }:Join( { 1.0, 2U, "1" }, {| n | n }, {| m | m }, {| n, m | ValType( m ) } ) )
   ? Text( { { 1, o } }:Join( { { 1, o }, { 1, ErrorNew() } }, {| a | a }, {| a | a }, {| a, c | "match" } ) )
   ? Text( FROM n IN { 3, 1, 2 } ORDER BY n DESCENDING WHERE n > 1 SELECT n ), ;
     Text( FROM n IN { 2, 1 } ORDER BY n JOIN m IN { 1, 2 } ON n EQUALS m GROUP BY m % 2 INTO g SELECT g:Count() )
   ? Text( aCli:AsQueryable():Select( {| c | { "Id" => c:ID, "ID" => 0 } } ):Select( {| v | ValType( v ) } ) )
RETURN

ASYNC FUNCTION Async( aCli )
   LOCAL q := FROM c IN aCli WHERE c:ID % 2 == 0 SELECT c:ID, x, n := 0, c := ""
   ? AWAIT q:CountAsync(), Len( AWAIT q:ToArrayAsync() ), AWAIT q:FirstAsync(), AWAIT q:LastAsync(), ;
      AWAIT q:SumAsync(), ;
     AWAIT q:MinAsync(), AWAIT q:MaxAsync(), AWAIT q:AverageAsync(), AWAIT q:AnyAsync(), ;
        AWAIT q:AllAsync( {| n | n > 1 } ), ;
     AWAIT q:ContainsAsync( 4 ), ( AWAIT q:ToHashAsync( {| n | n } ) )[ 4 ]
   AWAIT FOR EACH x IN q
      n += x
   NEXT
   AWAIT FOR EACH x IN FROM d IN aCli ORDER BY d:NOME DESCENDING SELECT d:NOME
      c += x
   NEXT
RETURN LTrim( Str( n ) ) + " " + c

// A query whose block fails: its task fails with the error.
ASYNC FUNCTION Failing()
RETURN AWAIT { 1, 0 }:AsQueryable():Select( {| n | 1 / n + Nothing( n ) } ):ToArrayAsync()

STATIC FUNCTION Nothing( n )
RETURN Len( n )

STATIC FUNCTION Cli( nId, cNome, cCid )
RETURN Rec():New( { "ID" => nId, "NOME" => cNome, "CID" => cCid } )

STATIC FUNCTION Ped( nId, nCli, nT )
RETURN Rec():New( { "ID" => nId, "CLI" => nCli, "T" => nT } )

STATIC FUNCTION Item( nPed, cName )
RETURN Rec():New( { "PED" => nPed, "NAME" => cName } )

FUNCTION Foo( q, n )
RETURN q:Take( n )

// The elements' texts, joined.
STATIC FUNCTION Text( oSeq )
   LOCAL c := "", x
   FOR EACH x IN oSeq
      c += IIF( Empty( c ), "", " " ) + Plain( x )
   NEXT
RETURN "[" + c + "]"

STATIC FUNCTION Plain( x )
   SWITCH ValType( x )
   CASE "C"
      RETURN x
   CASE "N"
      RETURN LTrim( Str( x ) )
   CASE "L"
      RETURN IIF( x, ".T.", ".F." )
   CASE "U"
      RETURN "NIL"
   CASE "A"
      RETURN "{" + LTrim( Str( Len( x ) ) ) + "}"
   ENDSWITCH
RETURN ValType( x )

STATIC FUNCTION ErrorText( b )
   LOCAL oError
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      Eval( b )
   RECOVER USING oError
      RETURN oError:subSystem + "/" + LTrim( Str( oError:subCode ) ) + " " + oError:description + ": " + ;
         oError:operation
   END SEQUENCE
RETURN "no error"

// A record: its fields as messages, from a hash.
CLASS Rec
   VAR hFields
   METHOD New( hFields ) INLINE ::hFields := hFields, Self
   METHOD ID() INLINE ::hFields[ "ID" ]
   METHOD NOME() INLINE ::hFields[ "NOME" ]
   METHOD CID() INLINE ::hFields[ "CID" ]
   METHOD CLI() INLINE ::hFields[ "CLI" ]
   METHOD T() INLINE ::hFields[ "T" ]
   METHOD PED() INLINE ::hFields[ "PED" ]
   METHOD NAME() INLINE ::hFields[ "NAME" ]
ENDCLASS

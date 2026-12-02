// The common layer of data over DBF (docs/data.md#the-common-layer): Database():Open( "DBF" ), its tables as queries
// (an order of the production file seeked and scoped for the comparisons it can take, the blocks still deciding),
// their changes, a work area's alias as an object (cli:Where), AREA, dbArea(). The tables start with "data_dbf",
// deleted at the end.
#include "error.ch"

AREA dcli, ds // the whole file

MEMVAR nSeen

PROCEDURE Main()
   LOCAL oDb := Database():Open( "DBF", ".", { "DRIVER" => "DBFCDX" } ), oCli
   PUBLIC nSeen := 0
   Clean( oDb )
   oCli := Tables( oDb )
   Queries( oCli )
   Changes( oDb )
   Areas()
   Scoped()
   Errors( oDb )
   ? Async( oDb:Table( "data_dbf_cli" ) ):Result
   Clean( oDb )
RETURN

STATIC PROCEDURE Clean( oDb )
   oDb:Drop( "data_dbf_cli" )
   oDb:Drop( "data_dbf_ped" )
RETURN

STATIC FUNCTION Tables( oDb )
   LOCAL oCli, n
   ? "-- tables"
   oCli := oDb:Create( "data_dbf_cli", { { "ID", "N", 5, 0 }, { "NOME", "C", 10, 0 }, { "CID", "C", 2, 0 }, ;
                                         { "DESDE", "D", 8, 0 } } )
   oDb:Create( "data_dbf_ped", { { "CLI", "N", 5, 0 }, { "T", "N", 8, 2 } } )
   ? oDb:Engine(), oDb:Exists( "data_dbf_cli" ), oDb:Exists( "data_dbf_none" ), ;
     AScan( oDb:Tables(), "DATA_DBF_CLI" ) > 0, oDb:Supports( "orders" ), oDb:Supports( "transactions" )
   ? oCli:Name(), oCli:ClassName(), Len( oCli:Structure() ), oCli:Structure()[ 2 ][ 1 ]
   FOR n := 1 TO 8
      oCli:Insert( { "ID" => n, "NOME" => "Name" + LTrim( Str( n ) ), "CID" => SubStr( "SPRJMGSPRJSPBASP", ;
         2 * n - 1, 2 ), ;
                     "desde" => SToD( "2024010" + LTrim( Str( n ) ) ) } )
   NEXT
   oDb:Table( "data_dbf_ped" ):Insert( { "CLI" => 1, "T" => 10.5 } )
   oDb:Table( "data_dbf_ped" ):Insert( { "CLI" => 4, "T" => 20 } )
   oDb:Table( "data_dbf_ped" ):Insert( { "CLI" => 4, "T" => 30.25 } )
   USE data_dbf_cli NEW EXCLUSIVE VIA "DBFCDX" // orders of the production file, which the table's queries may use
   INDEX ON CID TAG cid
   INDEX ON ID TAG id
   INDEX ON Upper( NOME ) TAG nome
   CLOSE
RETURN oCli

STATIC PROCEDURE Queries( oCli )
   LOCAL q, r, cCity := "SP", a, b
   ? "-- queries"
   q := FROM c IN oCli WHERE c:CID == cCity .AND. c:ID > 1 SELECT { "ID" => c:ID, "NOME" => c:NOME }
   ? q:ToString()
   FOR EACH r IN q
      ?? " " + LTrim( Str( r:ID ) ) + "=" + Trim( r:NOME )
   NEXT
   ? oCli:Count(), oCli:First():NOME, oCli:Last():ID, oCli:Where( {| c | c:CID == "SP" } ):Count()
   // the order CID scoped to "SP": the block runs on its records alone, and the rows come in the record order
   nSeen := 0
   ? Ids( oCli:Where( {| c | Seen() .AND. c:CID == "SP" } ) ), nSeen
   nSeen := 0
   ? Ids( oCli:Where( {| c | Seen() .AND. "SP" == c:CID } ) ), nSeen // the key on either side
   nSeen := 0
   ? Ids( oCli:Where( {| c | Seen() .AND. c:ID >= 3 .AND. c:ID < 6 } ) ), nSeen // a range
   nSeen := 0
   ? Ids( oCli:Where( {| c | Seen() .AND. Upper( c:NOME ) = "NAME7" } ) ), nSeen // a key expression
   nSeen := 0
   ? Ids( oCli:Where( {| c | Seen() .AND. c:DESDE > SToD( "20240105" ) } ) ), nSeen // no order: every record
   nSeen := 0
   ? Ids( oCli:Where( {| c | Seen() .AND. c:CID == cCity } ):Where( {| c | c:ID % 2 == 0 } ) ), nSeen
   // the same results without the orders' help (the query in memory over the rows)
   a := oCli:ToArray()
   ? Ids( a:AsQueryable():Where( {| c | c:CID == "SP" } ) ), Ids( a:AsQueryable() ;
      :Where( {| c | c:ID >= 3 .AND. c:ID < 6 } ) )
   b := {| c, n | c:ID == 3 .OR. n == 2 } // a position: the source's, in memory
   ? Ids( oCli:Where( b ) )
   ? Text( FROM c IN oCli WHERE c:CID == "SP" ORDER BY c:NOME DESCENDING SELECT c:ID )
   ? Text( FROM c IN oCli GROUP BY c:CID INTO g ORDER BY g:Key() SELECT g:Key() + LTrim( Str( g:Count() ) ) )
   ? Text( FROM c IN oCli JOIN p IN {} ON c:ID EQUALS p SELECT c:ID ) // an inner collection of no element
   ? Text( FROM c IN oCli LEFT JOIN p IN Database():Open( "DBF", "." ):Table( "data_dbf_ped" ) ON c:ID EQUALS p:CLI ;
           WHERE c:ID < 5 SELECT LTrim( Str( c:ID ) ) + ":" + IIF( p == NIL, "-", LTrim( Str( p:T, 8, 2 ) ) ) )
RETURN

STATIC PROCEDURE Changes( oDb )
   LOCAL oCli := oDb:Table( "data_dbf_cli" )
   ? "-- changes"
   ? oCli:Where( {| c | c:CID == "BA" } ):Update( { "CID" => "BH" } ), oCli:Where( {| c | c:CID == "BH" } ):Count()
   ? oCli:Where( {| c | c:ID > 6 } ):Update( {| c | { "NOME" => Upper( c:NOME ) } } ), oCli:Last():NOME
   ? oCli:Where( {| c | c:ID == 2 } ):Delete(), oCli:Count()
   SET DELETED ON
   ? oCli:Count(), oCli:Where( {| c | c:CID == "RJ" } ):Count()
   SET DELETED OFF
   ? ErrorText( {|| oCli:Select( {| c | c:ID } ):Delete() } ), ErrorText( {|| { 1 }:AsQueryable() ;
      :Update( { "X" => 1 } ) } )
   ? ErrorText( {|| oCli:Insert( { "NOPE" => 1 } ) } )
RETURN

STATIC PROCEDURE Areas()
   LOCAL o, nRec
   ? "-- work areas"
   USE data_dbf_cli ALIAS dcli NEW SHARED VIA "DBFCDX"
   SET ORDER TO TAG cid
   GO 5
   nRec := RecNo()
   ? dcli:ClassName(), dcli:Alias(), dcli:Number() == Select(), dbArea( "DCLI" ) == dcli, dbArea() == dcli
   ? Ids( dcli:Where( {| c | c:CID == "SP" } ) ), RecNo() == nRec // the order's order; the record kept
   SET FILTER TO ID > 3
   ? Ids( dcli ), Ids( FROM c IN dcli WHERE c:CID == "SP" SELECT c ), RecNo() == nRec
   SET FILTER TO
   ordScope( 0, "RJ" )
   ordScope( 1, "SP" )
   ? Ids( dcli:Where( {| c | c:CID == "SP" } ) ), ordScope( 0 ), ordScope( 1 ) // the area's scope kept
   ordScope( 0, NIL )
   ordScope( 1, NIL )
   o := UndeclaredAlias()
   ? o == dcli, ErrorText( {|| NoSuchAlias() } )
   CLOSE dcli
   ? ErrorText( {|| o:Count() } )
   USE data_dbf_cli ALIAS dcli NEW EXCLUSIVE VIA "DBFCDX"
   ? ErrorText( {|| o:Count() } ), dcli:Count() // another table opened: another object
   ? dcli:Insert( { "ID" => 9, "NOME" => "Nine" } ), RecNo(), dcli:Where( {| c | c:ID == 9 } ) ;
      :Update( { "CID" => "AC" } )
   CLOSE dcli
RETURN

// The alias of an open area read as a name nothing declares: the area's object.
STATIC FUNCTION UndeclaredAlias()
RETURN DCLI2()

STATIC FUNCTION DCLI2()
   LOCAL o
   USE data_dbf_ped ALIAS dped NEW SHARED VIA "DBFCDX"
   o := &( "dped" ) // the macro's rule is the compiler's
   ? o:ClassName(), o:Count(), dped:Sum( {| p | p:T } )
   CLOSE dped
RETURN dbArea( "DCLI" )

STATIC FUNCTION NoSuchAlias()
RETURN &( "data_dbf_none" )

// A work area's own order, scope and record: a query keeps them, and gives what the same query gives in memory over the
// area's rows.
STATIC PROCEDURE Scoped()
   LOCAL n
   ? "-- scoped"
   dbCreate( "data_dbf_s", { { "ID", "N", 5, 0 }, { "CID", "C", 2, 0 }, { "AMT", "N", 5, 1 } }, "DBFNTX" )
   USE data_dbf_s ALIAS ds NEW EXCLUSIVE VIA "DBFNTX"
   FOR n := 1 TO 8
      APPEND BLANK
      REPLACE ID WITH n, CID WITH SubStr( "SPRJMGSPRJSPBASP", 2 * n - 1, 2 ), AMT WITH n * 1.5 - 4
   NEXT
   INDEX ON CID TO data_dbf_s1
   ordScope( 0, "RJ" )
   ordScope( 1, "SP" )
   GO TOP
   Both( {| c | c:CID >= "MG" } ) // the area's scope still applies
   Both( {| c | c:CID <= "SP" } )
   ? ds:Where( {| c | c:ID >= 1 } ):Delete(), ds:Count() // only what the area shows
   SET DELETED ON
   ordScope( 0, NIL )
   ordScope( 1, NIL )
   ? ds:Count()
   SET DELETED OFF
   RECALL ALL
   INDEX ON CID TO data_dbf_s2 DESCENDING
   Both( {| c | c:CID >= "RJ" } )
   Both( {| c | c:CID <= "MG" } )
   Both( {| c | c:CID >= "MG" .AND. c:CID <= "RJ" } )
   INDEX ON AMT TO data_dbf_s3
   Both( {| c | c:AMT < 100000 } ) // too wide for the key: no bound
   Both( {| c | c:AMT > -2 .AND. c:AMT <= 5 } )
   GO 2
   Both( {| c | c:ID > FIELD->ID } ) // the record the block reads stays where it was
   ? RecNo()
   ordScope( 0, 2 )
   ? ErrorText( {|| ds:Where( {| c | c:ID / 0 > 1 .AND. Len( c:ID ) > 0 } ):Count() } ), ordScope( 0 ), RecNo()
   ordScope( 0, NIL )
   ? ErrorText( {|| ds:Insert( { "ID" => "abc" } ) } ), ds:Count() // a value its field refuses: nothing appended
   CLOSE ds
   OwnAreas()
RETURN

// A table's own areas: another than the current one, a table that cannot be opened, a change checked first, the
// orders it may use.
STATIC PROCEDURE OwnAreas()
   PRIVATE ID := 3 // a memory variable of a field's name
   SELECT 40 // no table here: a table's own area is another
   ? Ids( Database():Open( "DBF", "." ):Table( "data_dbf_s" ):Where( {| c | c:ID == ID } ) )
   USE data_dbf_s ALIAS ds NEW EXCLUSIVE VIA "DBFNTX"
   ? ErrorText( {|| Database():Open( "DBF", ".", { "DRIVER" => "DBFNTX" } ):Table( "data_dbf_s" ):Count() } )
   CLOSE ds
   ? ErrorText( {|| Database():Open( "DBF", ".", { "DRIVER" => "DBFNTX" } ):Table( "data_dbf_s" ):Where( ;
                    {| c | c:ID > 99 } ):Update( { "NOPE" => 1 } ) } )
   USE data_dbf_s ALIAS ds NEW EXCLUSIVE VIA "DBFNTX"
   INDEX ON CID TO data_dbf_s4 UNIQUE
   CLOSE ds
   ? Ids( Database():Open( "DBF", ".", { "DRIVER" => "DBFNTX" } ):Table( "data_dbf_s" ) ;
      :Where( {| c | c:CID == "SP" } ) )
   Database():Open( "DBF", ".", { "DRIVER" => "DBFNTX" } ):Drop( "data_dbf_s" )
   AEval( { "data_dbf_s1", "data_dbf_s2", "data_dbf_s3", "data_dbf_s4" }, {| c | FErase( c + ".ntx" ) } )
RETURN

// The query on the area, and the same in memory over the area's rows.
STATIC PROCEDURE Both( bTest )
   ? Ids( ds:Where( bTest ) ), Ids( ds:ToArray():AsQueryable():Where( bTest ) )
RETURN

STATIC PROCEDURE Errors( oDb )
   ? "-- errors"
   ? ErrorText( {|| Database():Open( "NOPE", "x" ) } ), ErrorText( {|| oDb:Begin() } )
   ? ErrorText( {|| oDb:Table( "data_dbf_cli" ):Where( {| c | c:ID == "x" } ):Count() } ), Used(), Select()
   Database():Register( "MINE", {| cWhere | MyDatabase():New( cWhere ) } )
   ? Database():Open( "mine", "here" ):Engine(), Database():Open( "mine", "here" ):cWhere
RETURN

CLASS MyDatabase INHERIT Database
   VAR cWhere
   METHOD New( cWhere ) INLINE ::cWhere := cWhere, Self
   METHOD Engine() INLINE "MINE"
ENDCLASS

ASYNC FUNCTION Async( oCli )
   LOCAL x, c := ""
   AWAIT FOR EACH x IN oCli:Where( {| c | c:CID == "SP" } )
      c += LTrim( Str( x:ID ) )
   NEXT
RETURN LTrim( Str( AWAIT oCli:CountAsync() ) ) + " " + c + " " + LTrim( Str( Len( AWAIT oCli:ToArrayAsync() ) ) )

STATIC FUNCTION Seen()
   nSeen++
RETURN .T.

STATIC FUNCTION Ids( oSeq )
   LOCAL c := "", x
   FOR EACH x IN oSeq
      c += LTrim( Str( x:ID ) ) + " "
   NEXT
RETURN "[" + Trim( c ) + "]"

STATIC FUNCTION Text( oSeq )
   LOCAL c := "", x
   FOR EACH x IN oSeq
      c += IIF( Empty( c ), "", " " ) + IIF( ValType( x ) == "N", LTrim( Str( x ) ), x )
   NEXT
RETURN "[" + c + "]"

STATIC FUNCTION ErrorText( b )
   LOCAL oError
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      Eval( b )
   RECOVER USING oError
      RETURN oError:subSystem + "/" + LTrim( Str( oError:subCode ) ) + " " + oError:description + ": " + ;
         oError:operation
   END SEQUENCE
RETURN "no error"

// A small store kept in DBF tables, queried and changed with LINQ, beside the classic commands.
//
// Database():Open( "DBF", folder ) gives the tables of a folder. Each table is a query of its records: FOR EACH goes
// through them, and Where, OrderBy, joins and the query syntax work on them as on arrays. A Where that compares a key
// of the table's index with a value reads only the records of that key.

AREA cust // the work area opened as "cust", read as an object below (cust:Where)

PROCEDURE Main()
   LOCAL oDb := Database():Open( "DBF", ".", { "DRIVER" => "DBFCDX" } )
   LOCAL oCustomers, oOrders

   CreateTables( oDb )
   oCustomers := oDb:Table( "customers" )
   oOrders := oDb:Table( "orders" )

   CustomersOfCity( oCustomers, "SP" )
   BigOrders( oCustomers, oOrders )
   TotalsPerCustomer( oCustomers, oOrders )
   CityNames( oCustomers )
   ChangeRecords( oOrders )
   WorkArea()
   AWAIT Totals( oOrders )
RETURN

// The customers of a city, by name. The index CITY makes the query read the customers of that city alone.
STATIC PROCEDURE CustomersOfCity( oCustomers, cCity )
   LOCAL oCustomer

   Title( "Customers in " + cCity )
   FOR EACH oCustomer IN FROM c IN oCustomers WHERE c:CITY == cCity ORDER BY c:NAME SELECT c
      ? PadR( oCustomer:NAME, 20 ), "since", DToC( oCustomer:SINCE )
   NEXT
RETURN

// A join of two tables: each order over 100.00 with the name of its customer.
STATIC PROCEDURE BigOrders( oCustomers, oOrders )
   LOCAL oRow

   Title( "Orders over 100.00" )
   FOR EACH oRow IN FROM o IN oOrders ;
                    JOIN c IN oCustomers ON o:CUSTOMER EQUALS c:ID ;
                    WHERE o:TOTAL > 100 ;
                    ORDER BY o:TOTAL DESCENDING ;
                    SELECT { "ORDER" => o:ID, "CUSTOMER" => c:NAME, "TOTAL" => o:TOTAL }
      ? Str( oRow:ORDER, 5 ), PadR( oRow:CUSTOMER, 20 ), Money( oRow:TOTAL )
   NEXT
RETURN

// Groups: what each customer bought, and how many orders. The first query names each order's customer, the second
// groups its rows by that name.
STATIC PROCEDURE TotalsPerCustomer( oCustomers, oOrders )
   LOCAL oNamed, oRow

   oNamed := FROM o IN oOrders ;
             JOIN c IN oCustomers ON o:CUSTOMER EQUALS c:ID ;
             SELECT { "NAME" => c:NAME, "TOTAL" => o:TOTAL }

   Title( "Totals per customer" )
   FOR EACH oRow IN FROM r IN oNamed ;
                    GROUP BY r:NAME INTO g ;
                    ORDER BY g:Key() ;
                    SELECT { "NAME"   => g:Key(), ;
                             "ORDERS" => g:Count(), ;
                             "TOTAL"  => g:Sum( {| r | r:TOTAL } ) }
      ? PadR( oRow:NAME, 20 ), Str( oRow:ORDERS, 3 ), "order(s)", Money( oRow:TOTAL )
   NEXT
RETURN

// A table and objects in memory in one query: the cities' names come from an array of objects.
STATIC PROCEDURE CityNames( oCustomers )
   LOCAL aCities := { City():New( "SP", "Sao Paulo" ), City():New( "RJ", "Rio de Janeiro" ), ;
                      City():New( "MG", "Belo Horizonte" ) }
   LOCAL oRow

   Title( "Customers and their cities" )
   FOR EACH oRow IN FROM c IN oCustomers ;
                    LEFT JOIN t IN aCities ON c:CITY EQUALS t:Code ;
                    ORDER BY c:NAME ;
                    SELECT { "NAME" => c:NAME, "CITY" => IIF( t == NIL, "(unknown)", t:Name ) }
      ? PadR( oRow:NAME, 20 ), oRow:CITY
   NEXT
RETURN

// Changing records: Update() and Delete() change the records a query of Where finds, and give how many. A character
// field keeps its width ("open" is "open      " in a field of 10), hence Trim().
STATIC PROCEDURE ChangeRecords( oOrders )
   LOCAL nChanged

   Title( "Changing records" )

   nChanged := oOrders:Where( {| o | Trim( o:STATUS ) == "open" } ) ;
                      :Update( {| o | { "TOTAL" => o:TOTAL * 0.95, "STATUS" => "discount" } } )
   ? nChanged, "open orders got 5% off"

   nChanged := oOrders:Where( {| o | Trim( o:STATUS ) == "cancelled" } ):Delete()
   ? nChanged, "cancelled order deleted"

   ? "Orders left with SET DELETED ON:"
   SET DELETED ON
   ? oOrders:Count()
   SET DELETED OFF
RETURN

// The classic commands and LINQ on one work area: the alias "cust" (declared with AREA at the top of the file) is the
// area as an object. A query leaves the area's record where it was.
STATIC PROCEDURE WorkArea()
   LOCAL oCustomer

   Title( "A work area, the classic way and with LINQ" )
   USE customers ALIAS cust NEW SHARED VIA "DBFCDX"
   SET ORDER TO TAG name

   ?
   GO TOP
   DO WHILE ! Eof()
      ?? Trim( cust->NAME ) + " "
      SKIP
   ENDDO

   GO TOP
   ? "LINQ on the same area, the record stays on", Trim( cust->NAME )
   FOR EACH oCustomer IN cust:Where( {| c | c:SINCE >= SToD( "20240101" ) } )
      ? "   ", Trim( oCustomer:NAME ), "since", DToC( oCustomer:SINCE )
   NEXT
   ? "Still on", Trim( cust->NAME )
   CLOSE cust
RETURN

// The awaitable forms of a query: their tasks are awaited as any other.
ASYNC PROCEDURE Totals( oOrders )
   LOCAL oOrder

   Title( "Awaited" )
   ? "Orders:", AWAIT oOrders:CountAsync()
   ? "Their totals add:", Money( AWAIT oOrders:SumAsync( {| o | o:TOTAL } ) )
   AWAIT FOR EACH oOrder IN oOrders:Where( {| o | o:CUSTOMER == 1 } )
      ? "Order", LTrim( Str( oOrder:ID ) ), "of customer 1:", Money( oOrder:TOTAL )
   NEXT
RETURN

// The tables, made anew each time: customers and their orders, with the indexes the queries above use.
STATIC PROCEDURE CreateTables( oDb )
   LOCAL oCustomers, oOrders
   FIELD CITY, NAME, CUSTOMER // the fields the indexes' keys read

   oDb:Drop( "customers" )
   oDb:Drop( "orders" )

   oCustomers := oDb:Create( "customers", { { "ID", "N", 4, 0 }, { "NAME", "C", 20, 0 }, ;
                                            { "CITY", "C", 2, 0 }, { "SINCE", "D", 8, 0 } } )
   AddCustomer( oCustomers, 1, "Ana", "SP", "20230115" )
   AddCustomer( oCustomers, 2, "Bruno", "RJ", "20240302" )
   AddCustomer( oCustomers, 3, "Carla", "SP", "20240720" )
   AddCustomer( oCustomers, 4, "Diego", "MG", "20220910" )
   AddCustomer( oCustomers, 5, "Elisa", "BA", "20250201" )

   oOrders := oDb:Create( "orders", { { "ID", "N", 5, 0 }, { "CUSTOMER", "N", 4, 0 }, { "DAY", "D", 8, 0 }, ;
                                      { "TOTAL", "N", 9, 2 }, { "STATUS", "C", 10, 0 } } )
   AddOrder( oOrders, 101, 1, "20260301", 250.00, "paid" )
   AddOrder( oOrders, 102, 2, "20260301", 80.50, "open" )
   AddOrder( oOrders, 103, 1, "20260302", 42.00, "open" )
   AddOrder( oOrders, 104, 3, "20260303", 310.90, "paid" )
   AddOrder( oOrders, 105, 4, "20260304", 15.00, "cancelled" )
   AddOrder( oOrders, 106, 2, "20260305", 120.00, "paid" )

   // The indexes, made the classic way: tags of the tables' production index files, which queries use.
   USE customers NEW EXCLUSIVE VIA "DBFCDX"
   INDEX ON CITY TAG city
   INDEX ON NAME TAG name
   CLOSE
   USE orders NEW EXCLUSIVE VIA "DBFCDX"
   INDEX ON CUSTOMER TAG customer
   CLOSE
RETURN

// Insert() takes the fields by name.
STATIC PROCEDURE AddCustomer( oCustomers, nId, cName, cCity, cSince )
   oCustomers:Insert( { "ID" => nId, "NAME" => cName, "CITY" => cCity, "SINCE" => SToD( cSince ) } )
RETURN

STATIC PROCEDURE AddOrder( oOrders, nId, nCustomer, cDay, nTotal, cStatus )
   oOrders:Insert( { "ID" => nId, "CUSTOMER" => nCustomer, "DAY" => SToD( cDay ), "TOTAL" => nTotal, ;
                     "STATUS" => cStatus } )
RETURN

CLASS City
   VAR Code
   VAR Name
   METHOD New( cCode, cName ) INLINE ::Code := cCode, ::Name := cName, Self
ENDCLASS

STATIC PROCEDURE Title( cText )
   ?
   ? cText
   ? Replicate( "-", Len( cText ) )
RETURN

STATIC FUNCTION Money( nValue )
RETURN Transform( nValue, "999,999.99" )

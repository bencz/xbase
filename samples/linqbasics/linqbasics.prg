// LINQ over objects and arrays in memory.
//
// A query is written with the query syntax (FROM ... WHERE ... SELECT) or with the query methods (Where, OrderBy,
// Select, ...). It is only a description: it runs when it is gone through (FOR EACH), or when a value is asked of it
// (Count, Sum, ToArray, ...).

PROCEDURE Main()
   LOCAL aProducts := Catalog()
   LOCAL aSales := Sales()

   CheapProducts( aProducts )
   PricesWithTax( aProducts )
   Categories( aProducts )
   BestSellers( aProducts, aSales )
   Numbers( aProducts )
   RunsWhenAsked( aProducts )
   AWAIT Report( aSales )
RETURN

// Filtering and ordering, first with the query syntax, then with the methods: both are the same query.
STATIC PROCEDURE CheapProducts( aProducts )
   LOCAL oProduct

   Title( "Products under 20.00, the cheapest first" )
   FOR EACH oProduct IN FROM p IN aProducts WHERE p:Price < 20 ORDER BY p:Price SELECT p
      ? PadR( oProduct:Name, 16 ), Money( oProduct:Price )
   NEXT

   Title( "The same, with the methods" )
   FOR EACH oProduct IN aProducts:AsQueryable() ;
                                 :Where( {| p | p:Price < 20 } ) ;
                                 :OrderBy( {| p | p:Price } )
      ? PadR( oProduct:Name, 16 ), Money( oProduct:Price )
   NEXT
RETURN

// SELECT with a hash of names makes rows: each name is a column, read as a message (r:NAME).
STATIC PROCEDURE PricesWithTax( aProducts )
   LOCAL oRow

   Title( "Prices with 10% of tax" )
   FOR EACH oRow IN FROM p IN aProducts ;
                    WHERE p:Category == "Office" ;
                    ORDER BY p:Name ;
                    SELECT { "NAME" => p:Name, "TOTAL" => p:Price * 1.10 }
      ? PadR( oRow:NAME, 16 ), Money( oRow:TOTAL )
   NEXT
RETURN

// GROUP BY gives groups: each has its key and its elements, which answer Count(), Sum(), Average(), ...
STATIC PROCEDURE Categories( aProducts )
   LOCAL oRow

   Title( "Categories" )
   FOR EACH oRow IN FROM p IN aProducts ;
                    GROUP BY p:Category INTO g ;
                    ORDER BY g:Key() ;
                    SELECT { "CATEGORY" => g:Key(), ;
                             "PRODUCTS" => g:Count(), ;
                             "AVERAGE"  => g:Average( {| p | p:Price } ) }
      ? PadR( oRow:CATEGORY, 12 ), Str( oRow:PRODUCTS, 3 ), "products, average", Money( oRow:AVERAGE )
   NEXT
RETURN

// JOIN pairs each sale with its product; then the sales of each product are added up.
STATIC PROCEDURE BestSellers( aProducts, aSales )
   LOCAL oSold, oTotals, oRow

   oSold := FROM s IN aSales ;
            JOIN p IN aProducts ON s:Code EQUALS p:Code ;
            SELECT { "NAME" => p:Name, "AMOUNT" => s:Quantity * p:Price }

   oTotals := FROM r IN oSold ;
              GROUP BY r:NAME INTO g ;
              ORDER BY g:Sum( {| r | r:AMOUNT } ) DESCENDING ;
              SELECT { "NAME" => g:Key(), "AMOUNT" => g:Sum( {| r | r:AMOUNT } ) }

   Title( "The three products that sold the most" )
   FOR EACH oRow IN oTotals:Take( 3 )
      ? PadR( oRow:NAME, 16 ), Money( oRow:AMOUNT )
   NEXT
RETURN

// Values of a query: a count, a sum, the smallest and the greatest, whether any or all elements match, the first one.
STATIC PROCEDURE Numbers( aProducts )
   LOCAL oOffice := aProducts:AsQueryable():Where( {| p | p:Category == "Office" } )

   Title( "Numbers of the office products" )
   ? "How many:        ", oOffice:Count()
   ? "Their prices add:", Money( oOffice:Sum( {| p | p:Price } ) )
   ? "Cheapest:        ", Money( oOffice:Min( {| p | p:Price } ) )
   ? "Dearest:         ", Money( oOffice:Max( {| p | p:Price } ) )
   ? "Any over 50.00?  ", oOffice:Any( {| p | p:Price > 50 } )
   ? "All over 1.00?   ", oOffice:All( {| p | p:Price > 1 } )
   ? "First by name:   ", oOffice:OrderBy( {| p | p:Name } ):First():Name
RETURN

// A query reads its variables when it runs, not when it is written: the same query gives other products once the
// limit changes.
STATIC PROCEDURE RunsWhenAsked( aProducts )
   LOCAL nLimit := 10
   LOCAL oQuery := FROM p IN aProducts WHERE p:Price <= nLimit SELECT p:Name

   Title( "The same query, run twice" )
   ? "Up to 10.00:", Joined( oQuery:ToArray() )
   nLimit := 30
   ? "Up to 30.00:", Joined( oQuery:ToArray() )
RETURN

// The awaitable forms: ToArrayAsync(), CountAsync(), ... give tasks, and AWAIT FOR EACH goes through a query step by
// step. In memory they run at once; over a database they do not hold the thread while it reads.
ASYNC PROCEDURE Report( aSales )
   LOCAL oBig := FROM s IN aSales WHERE s:Quantity >= 5 SELECT s
   LOCAL oSale

   Title( "Sales of five or more, awaited" )
   ? "There are", AWAIT oBig:CountAsync()
   AWAIT FOR EACH oSale IN oBig
      ? PadR( oSale:Code, 6 ), oSale:Quantity, "on", DToS( oSale:Day )
   NEXT
RETURN

// The data: a catalog of products, and the sales of a week.
CLASS Product
   VAR Code
   VAR Name
   VAR Category
   VAR Price
   METHOD New( cCode, cName, cCategory, nPrice ) INLINE ::Code := cCode, ::Name := cName, ;
      ::Category := cCategory, ::Price := nPrice, Self
ENDCLASS

CLASS Sale
   VAR Code
   VAR Quantity
   VAR Day
   METHOD New( cCode, nQuantity, dDay ) INLINE ::Code := cCode, ::Quantity := nQuantity, ::Day := dDay, Self
ENDCLASS

STATIC FUNCTION Catalog()
RETURN { Product():New( "P01", "Pencil", "Office", 1.50 ), ;
         Product():New( "P02", "Notebook", "Office", 12.90 ), ;
         Product():New( "P03", "Stapler", "Office", 24.00 ), ;
         Product():New( "P04", "Desk lamp", "Home", 59.90 ), ;
         Product():New( "P05", "Mug", "Home", 8.75 ), ;
         Product():New( "P06", "Kettle", "Kitchen", 39.00 ), ;
         Product():New( "P07", "Teaspoons", "Kitchen", 6.40 ) }

STATIC FUNCTION Sales()
RETURN { Sale():New( "P01", 10, SToD( "20260302" ) ), ;
         Sale():New( "P04", 1, SToD( "20260302" ) ), ;
         Sale():New( "P02", 3, SToD( "20260303" ) ), ;
         Sale():New( "P06", 2, SToD( "20260304" ) ), ;
         Sale():New( "P01", 5, SToD( "20260305" ) ), ;
         Sale():New( "P05", 6, SToD( "20260305" ) ), ;
         Sale():New( "P04", 2, SToD( "20260306" ) ) }

STATIC PROCEDURE Title( cText )
   ?
   ? cText
   ? Replicate( "-", Len( cText ) )
RETURN

STATIC FUNCTION Money( nValue )
RETURN Transform( nValue, "999,999.99" )

STATIC FUNCTION Joined( aNames )
   LOCAL cText := "", cName
   FOR EACH cName IN aNames
      cText += IIF( Empty( cText ), "", ", " ) + cName
   NEXT
RETURN cText

// Invoices kept in four DBF tables, written with the classic commands of xBase: customers, products, invoices and the
// items of each invoice. Each table is open in a work area of its own; SELECT chooses the current one, an alias with
// -> reads another's fields, and SET RELATION moves one table along with another.

FIELD CODE, NAME, CITY, PRICE, STOCK, NUMBER, CUSTOMER, DAY, PRODUCT, QTY, TOTAL

PROCEDURE Main()
   SET DATE ANSI
   SET CENTURY ON
   SET DELETED ON

   MakeTables()
   FillTables()

   PriceList()
   InvoicesOfACustomer( "C02" )
   InvoiceTotals()
   SellFromStock()
   CustomersByCity()
   ClassicAndLinq()

   CLOSE DATABASES
RETURN

// The four tables, made anew each time, and their indexes.
STATIC PROCEDURE MakeTables()
   dbCreate( "customers", { { "CODE", "C", 3, 0 }, { "NAME", "C", 20, 0 }, { "CITY", "C", 15, 0 } } )
   dbCreate( "products", { { "CODE", "C", 4, 0 }, { "NAME", "C", 20, 0 }, { "PRICE", "N", 8, 2 }, ;
                           { "STOCK", "N", 5, 0 } } )
   dbCreate( "invoices", { { "NUMBER", "N", 5, 0 }, { "CUSTOMER", "C", 3, 0 }, { "DAY", "D", 8, 0 }, ;
                           { "TOTAL", "N", 10, 2 } } )
   dbCreate( "items", { { "NUMBER", "N", 5, 0 }, { "PRODUCT", "C", 4, 0 }, { "QTY", "N", 4, 0 } } )

   USE customers NEW EXCLUSIVE
   INDEX ON CODE TO customers
   USE products NEW EXCLUSIVE
   INDEX ON CODE TO products
   USE invoices NEW EXCLUSIVE
   INDEX ON NUMBER TO invoices
   USE items NEW EXCLUSIVE
   INDEX ON NUMBER TO items
RETURN

// Records added with APPEND BLANK and REPLACE, each table selected in turn.
STATIC PROCEDURE FillTables()
   SELECT customers
   AddCustomer( "C01", "Ana Lima", "Sao Paulo" )
   AddCustomer( "C02", "Bruno Costa", "Rio de Janeiro" )
   AddCustomer( "C03", "Carla Dias", "Sao Paulo" )

   SELECT products
   AddProduct( "P001", "Pencil", 1.50, 100 )
   AddProduct( "P002", "Notebook", 12.90, 40 )
   AddProduct( "P003", "Stapler", 24.00, 10 )
   AddProduct( "P004", "Desk lamp", 59.90, 1 )

   AddInvoice( 1001, "C01", "20260302", { { "P001", 10 }, { "P002", 2 } } )
   AddInvoice( 1002, "C02", "20260303", { { "P004", 1 } } )
   AddInvoice( 1003, "C02", "20260305", { { "P003", 2 }, { "P001", 4 } } )
   AddInvoice( 1004, "C03", "20260306", { { "P002", 5 } } )
RETURN

STATIC PROCEDURE AddCustomer( cCode, cName, cCity )
   APPEND BLANK
   REPLACE CODE WITH cCode, NAME WITH cName, CITY WITH cCity
RETURN

STATIC PROCEDURE AddProduct( cCode, cName, nPrice, nStock )
   APPEND BLANK
   REPLACE CODE WITH cCode, NAME WITH cName, PRICE WITH nPrice, STOCK WITH nStock
RETURN

// An invoice and its items; each item's price is SEEKed in the products, and the invoice's total is the sum.
STATIC PROCEDURE AddInvoice( nNumber, cCustomer, cDay, aItems )
   LOCAL aItem, nTotal := 0

   SELECT items
   FOR EACH aItem IN aItems
      APPEND BLANK
      REPLACE NUMBER WITH nNumber, PRODUCT WITH aItem[ 1 ], QTY WITH aItem[ 2 ]

      SELECT products
      SEEK aItem[ 1 ]
      nTotal += aItem[ 2 ] * products->PRICE
      SELECT items
   NEXT

   SELECT invoices
   APPEND BLANK
   REPLACE NUMBER WITH nNumber, CUSTOMER WITH cCustomer, DAY WITH SToD( cDay ), TOTAL WITH nTotal
RETURN

// LIST shows the records of the current table, the fields given.
STATIC PROCEDURE PriceList()
   Title( "Price list" )
   SELECT products
   GO TOP
   LIST CODE, NAME, PRICE, STOCK
RETURN

// SEEK finds the first record of a key in the index; DO WHILE goes on while the key stays the same.
STATIC PROCEDURE InvoicesOfACustomer( cCode )
   Title( "Invoices of customer " + cCode )

   SELECT customers
   SEEK cCode
   IF ! Found()
      ? "No such customer"
      RETURN
   ENDIF
   ? Trim( customers->NAME ) + ", " + Trim( customers->CITY )

   SELECT invoices
   GO TOP
   DO WHILE ! Eof()
      IF invoices->CUSTOMER == cCode
         ? "  Invoice", invoices->NUMBER, "of", invoices->DAY, "total", invoices->TOTAL
      ENDIF
      SKIP
   ENDDO
RETURN

// SET RELATION: as the invoices move, the customers table follows to the customer of each invoice.
STATIC PROCEDURE InvoiceTotals()
   LOCAL nSum

   Title( "All invoices, with the customer's name" )

   SELECT invoices
   SET RELATION TO CUSTOMER INTO customers
   GO TOP
   DO WHILE ! Eof()
      ? invoices->NUMBER, invoices->DAY, PadR( customers->NAME, 20 ), invoices->TOTAL
      SKIP
   ENDDO
   SET RELATION TO

   SUM TOTAL TO nSum
   ? "Sum of all invoices:", nSum
RETURN

// The stock of each product sold goes down: the items drive the products through a relation, REPLACE changes them.
STATIC PROCEDURE SellFromStock()
   Title( "Stock after the sales" )

   SELECT items
   SET RELATION TO PRODUCT INTO products
   GO TOP
   DO WHILE ! Eof()
      REPLACE products->STOCK WITH products->STOCK - items->QTY
      SKIP
   ENDDO
   SET RELATION TO

   SELECT products
   DELETE FOR STOCK == 0 // a product out of stock leaves the list (SET DELETED ON hides it)
   GO TOP
   LIST CODE, NAME, STOCK
RETURN

// COUNT with FOR, and an index on an expression: customers by city.
STATIC PROCEDURE CustomersByCity()
   LOCAL nPaulistas

   Title( "Customers by city" )
   SELECT customers
   INDEX ON CITY + NAME TO bycity
   GO TOP
   LIST CITY, NAME

   COUNT FOR CITY = "Sao Paulo" TO nPaulistas
   ? "In Sao Paulo:", nPaulistas
RETURN

// The same work areas, queried with LINQ: an alias (declared with AREA) is the area as an object.
STATIC PROCEDURE ClassicAndLinq()
   AREA invoices, customers
   LOCAL oRow

   Title( "The invoices over 50.00, with LINQ on the open tables" )
   FOR EACH oRow IN FROM i IN invoices ;
                    JOIN c IN customers ON i:CUSTOMER EQUALS c:CODE ;
                    WHERE i:TOTAL > 50 ;
                    ORDER BY i:TOTAL DESCENDING ;
                    SELECT { "NUMBER" => i:NUMBER, "NAME" => c:NAME, "TOTAL" => i:TOTAL }
      ? oRow:NUMBER, PadR( oRow:NAME, 20 ), oRow:TOTAL
   NEXT
RETURN

STATIC PROCEDURE Title( cText )
   ?
   ? cText
   ? Replicate( "-", Len( cText ) )
RETURN

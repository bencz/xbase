// dbCreate() takes a field's name in upper case without the blanks around it (as Clipper's), so CREATE ... FROM, whose
// extended structure holds the names padded to ten characters, makes fields of those names.
#define NL Chr( 10 )
PROCEDURE Main()
   dbCreate( "DBNAMES", { { " ab  ", "C", 3, 0 }, { "cd", "N", 2, 0 } } )
   USE DBNAMES
   OutStd( "[" + FieldName( 1 ) + "][" + FieldName( 2 ) + "]", FCount(), NL )
   USE
   CREATE DBSTRU
   APPEND BLANK
   REPLACE FIELD_NAME WITH "SELLERID", FIELD_TYPE WITH "C", FIELD_LEN WITH 3, FIELD_DEC WITH 0
   USE
   CREATE DBFROM FROM DBSTRU
   OutStd( "[" + FieldName( 1 ) + "]", FieldPos( "SELLERID" ), NL )
   APPEND BLANK
   REPLACE SELLERID WITH "001"
   OutStd( FIELD->SELLERID, NL )
   USE
   FErase( "DBNAMES.DBF" )
   FErase( "DBSTRU.DBF" )
   FErase( "DBFROM.DBF" )
RETURN

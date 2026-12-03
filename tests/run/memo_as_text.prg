// A memo field's value (ValType() "M") is text for the runtime's functions written in xBase, as for Clipper's:
// MemoWrit() writes it, a TBrowse column shows it (its width the text's), Alert() and MemoEdit() take it.
#define NL Chr( 10 )
PROCEDURE Main()
   LOCAL o
   dbCreate( "MEMOTXT", { { "NAME", "C", 4, 0 }, { "NOTES", "M", 10, 0 } } )
   USE MEMOTXT
   APPEND BLANK
   REPLACE NAME WITH "a", NOTES WITH "memo text"
   OutStd( ValType( FIELD->NOTES ), MemoWrit( "MEMOTXT.TXT", FIELD->NOTES ), MemoRead( "MEMOTXT.TXT" ), NL )
   o := TBrowseDB( 1, 1, 5, 40 )
   o:addColumn( TBColumnNew( "Notes", {|| MEMOTXT->NOTES } ) )
   OutStd( o:colWidth( 1 ), NL )
   OutStd( MemoEdit( FIELD->NOTES, 1, 1, 3, 20, .T., .F. ), NL )
   USE
   FErase( "MEMOTXT.DBF" )
   FErase( "MEMOTXT.DBT" )
   FErase( "MEMOTXT.TXT" )
RETURN

// ATTRIBUTE comes right before a CLASS or a member's declaration: not before a function.
ATTRIBUTE Route( "/x" )
FUNCTION Handler()
RETURN NIL

PROCEDURE Main()
   ? Handler()
RETURN

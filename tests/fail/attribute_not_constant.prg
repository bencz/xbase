// An attribute's argument is a constant: a local variable's value is not one.
CLASS Thing
   ATTRIBUTE Range( 1, nMax )
   VAR n
ENDCLASS

PROCEDURE Main()
   ? Thing():n
RETURN

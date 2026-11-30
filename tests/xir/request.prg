// EXTERNAL names: the module's own functions need nothing; another module's stay, in order, once; a C function (the
// runtime's Upper) stays, to register by name.
REQUEST Own, Upper, Elsewhere, Elsewhere
PROCEDURE Main()
   EXTERNAL Other, Own
RETURN

FUNCTION Own()
RETURN 1

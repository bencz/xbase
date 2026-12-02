// A STRUCTURE inside a function's block (a function's own body ends at one, as at a FUNCTION).
PROCEDURE Main()
   IF .T.
      STRUCTURE Pt
         x AS INT
      ENDSTRUCTURE
   ENDIF
RETURN

// An ATTRIBUTE line left before ENDCLASS gives no member attributes: an error.
CLASS Thing
   VAR n
   ATTRIBUTE Stray()
ENDCLASS

PROCEDURE Main()
   ? Thing():n
RETURN

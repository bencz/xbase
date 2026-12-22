// An attribute before a scope label is stray: the label is no member.
CLASS Thing
   ATTRIBUTE Stray()
   HIDDEN:
   VAR n
ENDCLASS

PROCEDURE Main()
   ? Thing()
RETURN

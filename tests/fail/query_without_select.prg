// A query of std.ch's syntax needs SELECT: what is left without it is a call that takes no arguments.
PROCEDURE Main()
   LOCAL q := FROM n IN { 1, 2 } WHERE n > 1
   ? q
RETURN

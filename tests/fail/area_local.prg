// An AREA name is declared once in its frame: a LOCAL of the name after it is an error.
PROCEDURE Main()
   AREA cli
   LOCAL cli := 1
   ? cli
RETURN

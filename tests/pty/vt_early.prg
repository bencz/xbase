// Keys typed before the program reads one (vt_early.script): from the start the terminal gives them as typed (a
// carriage return stays one, nothing is echoed), while Ctrl+C would still end a program that reads no key; the first
// read makes the input raw.
PROCEDURE Main()
   LOCAL t := Seconds()

   ? "ready"
   DO WHILE Seconds() - t < 0.5 .AND. Seconds() >= t
   ENDDO
   CLS
   @ 0, 0 SAY "key " + LTrim( Str( Inkey( 0 ) ) )
   Inkey( 0 )
RETURN

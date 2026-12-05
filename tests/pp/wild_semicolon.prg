// A command whose wild marker matches takes the rest of the line, its ';' too, as Clipper 5.3's preprocessor does
// (checked with clipper /p): SET PATH TO a;b is one statement, as are RUN, !, SET COLOR TO, FIND and ENDDO, ENDIF,
// SET TALK with what follows them on the line; a ';' in a string stays in it; a comment ends the line; a ';' that
// continues the line joins the next one. A command that matches up to a ';' without its wild marker (SET PATH TO
// alone) leaves the statements after it, and so do statements no wild marker takes.
PROCEDURE Main()
   LOCAL x
   SET PATH TO cc;dd
   SET PATH TO cc ; dd
   SET PATH TO cc;dd ;
      ee
   RUN echo a;echo b
   RUN echo "x;y" ; z
   ! dir;w
   SET COLOR TO w/n;x
   FIND abc;def
   x := 1; SET PATH TO q;r
   SET PATH TO s // t;u
   SET PATH TO s && t;u
   SET PATH TO s /* c */ ;t
   SET PATH TO a; [b;c]
   DO WHILE .F.
   ENDDO ; x := 1
   IF .T.
   ENDIF; x := 2
   SET COLOR TO; x := 3
   SET TALK OFF; x := 4
   SET PATH TO ; x := 5
   RUN ; x := 6
   SET DEFAULT TO a; x := 7
   x := 8; y := 9
RETURN

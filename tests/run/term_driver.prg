// A terminal driver written in C against xbrt.h (term_driver.c), registered by a library's INIT procedure
// (term_driver.rt) as the default: the program uses it without //TERM: (the terminal opens after the libraries' INIT
// procedures, before the program's); the screen takes the size it tells when it opens; its functions get the
// screen's size, the console's text, the rows that changed and the cursor (xb_screen_read), the title, whether the
// user may resize it, the end.
INIT PROCEDURE Early()
   OutStd( "program INIT", MaxRow() + 1, MaxCol() + 1, Chr( 10 ) )
RETURN

PROCEDURE Main()
   CLS
   @ 1, 2 SAY "hello"
   ? "line"
   SET WINDOW TITLE TO "title"
   WindowResizable( .T. )
RETURN

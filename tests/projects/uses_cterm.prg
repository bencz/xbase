// A program that links the test library CTERM, whose terminal driver (written in C, registered by the library's INIT
// procedure as the default) it then uses without //TERM: or any other word of its own.
PROCEDURE Main()
   CLS
   @ 1, 2 SAY "from xbase"
RETURN

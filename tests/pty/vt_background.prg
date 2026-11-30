// A program started outside the terminal's foreground (vt_background.script) leaves the terminal alone: the Stream
// driver writes its console's text, its screen functions show nothing, and it ends without being stopped (no SIGTTOU
// for modes it never set).
PROCEDURE Main()
   ? "hello"
   CLS
   @ 2, 2 SAY "not shown"
   ? "done"
RETURN

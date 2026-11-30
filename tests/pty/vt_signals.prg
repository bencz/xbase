// The signals in a pseudo-terminal (vt_signals.script). SIGTSTP stops the program with the terminal given back (its
// modes as found: the wrap, no mouse reports, the cursor's shape, the input as a shell has it), and SIGCONT takes it
// again with the screen drawn anew; the program's title stays while it is stopped. SIGTERM ends the program with the
// terminal given back, its own title too.
PROCEDURE Main()
   SET WINDOW TITLE TO "signals"
   CLS
   @ 2, 2 SAY "waiting" COLOR "W+/B"
   DO WHILE .T.
      Inkey( 0 )
      @ 3, 2 SAY "key"
   ENDDO
RETURN

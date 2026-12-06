// Console and standard stream output, over the __ConsoleWrite() and __StdWrite() primitives (rtl/console.c), each
// call one write that no other thread's output splits.

// QOut( [xValues...] ): a new line, then the values separated by spaces.
FUNCTION QOut( ... )
   __ConsoleWrite( .T., ... )
RETURN NIL

// QQOut( [xValues...] ): the values separated by spaces, on the current line.
FUNCTION QQOut( ... )
   __ConsoleWrite( .F., ... )
RETURN NIL

// OutStd( [xValues...] ): the values separated by spaces, to the standard output (not the console).
FUNCTION OutStd( ... )
   __StdWrite( 1, ... )
RETURN NIL

// OutErr( [xValues...] ): the values separated by spaces, to the standard error.
FUNCTION OutErr( ... )
   __StdWrite( 2, ... )
RETURN NIL

// __TextOutputs( [cFile], [lPrinter], [cExt] ): a command's TO FILE and TO PRINTER clauses (LIST, DISPLAY, REPORT FORM,
// LABEL FORM): the console's output also to the file cFile (cExt, ".txt" without it, added to a name without an
// extension; __TextSave()), then, with lPrinter, to the printer, until __TextOutputsEnd(). What was opened,
// { lFile, lPrinter }; NIL when the file cannot be made (nothing opened).
FUNCTION __TextOutputs( cFile, lPrinter, cExt )
   LOCAL aOpened := { .F., .F. }
   IF cFile != NIL .AND. ! ( aOpened[ 1 ] := __TextSave( cFile, , cExt ) )
      RETURN NIL
   ENDIF
   IF lPrinter == .T.
      aOpened[ 2 ] := __TextSave( , .T. )
   ENDIF
RETURN aOpened

// __TextOutputsEnd( aOpened ): closes what __TextOutputs() opened, the printer first.
PROCEDURE __TextOutputsEnd( aOpened )
   IF aOpened[ 2 ]
      __TextRestore()
   ENDIF
   IF aOpened[ 1 ]
      __TextRestore()
   ENDIF
RETURN

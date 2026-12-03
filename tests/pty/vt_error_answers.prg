// The default error handler's answers in a terminal (vt_error_answers.script): the options in the language's words,
// Esc asks again, Retry tries the operation again (the handler called once more), Default goes on; the updates
// DispBegin() held show for the question and are held again, as deep, after it.
PROCEDURE Main()
   LOCAL bDefault := ErrorBlock(), nCalls := 0, nHeld
   SET LANGUAGE TO PT
   ErrorBlock( {| e | nCalls++, Eval( bDefault, e ) } )
   SetColor( "W/N" )
   CLS
   DispBegin()
   DispBegin()
   @ 2, 2 SAY "held"
   USE NOFILE
   nHeld := DispCount()
   DispEnd()
   DispEnd()
   @ 3, 2 SAY "calls " + LTrim( Str( nCalls ) ) + " held " + LTrim( Str( nHeld ) ) + " area " + Alias() + "."
RETURN

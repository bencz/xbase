// The default error handler. The program's startup calls ErrorSys() by name, after the STATIC initializations and
// before the INIT procedures: a program that defines its own ErrorSys() replaces this one.
#include "error.ch"
#include "language.ch"

STATIC s_bUnobserved // the block TaskUnobservedBlock() set, NIL before

// ErrorSys(): makes DefError() the error block.
PROCEDURE ErrorSys()
   ErrorBlock( {| oError | DefError( oError ) } )
RETURN

// A division by zero gives 0; in a task, any other error fails the task (its waiter gets the error, which keeps the
// lines of the calls where it was raised; no BEGIN SEQUENCE of the task takes it). Elsewhere, when a user can answer
// (__TermCanAsk()), Alert() asks as Clipper's: Quit, and Retry and Default when the error allows them (Esc asks
// again); Retry and Default give .T. and .F. back. One flow asks at a time (__TermQuestion()); an error while this
// flow asks is not asked about. Quit, or nobody to answer: the error is reported to the
// standard error with the call stack (its innermost XB_CALLS_SHOWN calls), after the calls of the tasks it failed when
// it comes from one (then the first call is where it was waited for), and the program ends with exit code 1. This
// function and the block are hidden from the call stack: level 0 is where the error happened.
STATIC FUNCTION DefError( oError )
   LOCAL cBefore, cCalls, nChoice
   IF oError:genCode == EG_ZERODIV .AND. oError:canSubstitute
      RETURN 0
   ENDIF
   // A table another program (or area) uses in a way that excludes this opening, and an append that cannot lock its
   // new record: NetErr() tells, and the operation does nothing.
   IF ( ( oError:genCode == EG_OPEN .AND. oError:osCode == 32 ) .OR. oError:genCode == EG_APPENDLOCK ) .AND. ;
      oError:canDefault
      NetErr( .T. )
      RETURN .F.
   ENDIF
   cBefore := __ErrorCalls( oError )
   cCalls := __CallLines( oError ) // "Waited for in " first when cBefore has lines
   IF __TaskFail( oError, cCalls ) // in a task: it fails with the error, whatever sequence is around
      RETURN .F.
   ENDIF
   IF __TermCanAsk() .AND. __TermQuestion( .T. )
      nChoice := Asked( oError )
      __TermQuestion( .F. )
      IF nChoice == 2
         RETURN .T.
      ELSEIF nChoice == 3
         RETURN .F.
      ENDIF
   ENDIF
   OutErr( Chr( 10 ) + ErrorMessage( oError, .T. ) + cBefore + cCalls )
   ErrorLevel( 1 )
   QUIT
RETURN .F.

// Alert()'s question: 1 Quit, 2 Retry, 3 Default (the options the error allows shown), asked again after Esc; the
// updates DispBegin() held shown first, and held again, as deep as they were, when the program goes on.
STATIC FUNCTION Asked( oError )
   LOCAL aNames := __LanguageCurrent()[ LANG_ERROR_CHOICES ], aOptions := { aNames[ 1 ] }, aCodes := { 1 }
   LOCAL nChoice := 0, nHeld := DispCount(), n
   IF oError:canRetry
      AAdd( aOptions, aNames[ 2 ] )
      AAdd( aCodes, 2 )
   ENDIF
   IF oError:canDefault
      AAdd( aOptions, aNames[ 3 ] )
      AAdd( aCodes, 3 )
   ENDIF
   FOR n := 1 TO nHeld
      DispEnd()
   NEXT
   DO WHILE nChoice == 0
      nChoice := Alert( ErrorMessage( oError, .F. ) + ;
                        IIF( Empty( oError:osCode ), "", ";(DOS Error " + LTrim( Str( oError:osCode ) ) + ")" ), ;
                        aOptions )
      nChoice := IIF( ValType( nChoice ) == "N", nChoice, 1 )
   ENDDO
   IF aCodes[ nChoice ] != 1 // the program goes on
      FOR n := 1 TO nHeld
         DispBegin()
      NEXT
   ENDIF
RETURN aCodes[ nChoice ]

// "Error SUBSYSTEM/subcode  description: operation", with the file name instead of the operation when there is one
// ("Warning" below ES_ERROR), then, with lOsCode, the system's error code when there is one.
STATIC FUNCTION ErrorMessage( oError, lOsCode )
   LOCAL cMessage := IIF( oError:severity > ES_WARNING, "Error", "Warning" ) + " "
   cMessage += IIF( ValType( oError:subSystem ) $ "CM", oError:subSystem, "???" )
   cMessage += "/" + IIF( ValType( oError:subCode ) == "N", LTrim( Str( oError:subCode ) ), "???" )
   IF ValType( oError:description ) $ "CM"
      cMessage += "  " + oError:description
   ENDIF
   IF !Empty( oError:fileName )
      cMessage += ": " + oError:fileName
   ELSEIF !Empty( oError:operation )
      cMessage += ": " + oError:operation
   ENDIF
   IF lOsCode .AND. !Empty( oError:osCode )
      cMessage += " (DOS Error " + LTrim( Str( oError:osCode ) ) + ")"
   ENDIF
RETURN cMessage

// TaskUnobservedBlock( [bNew] ): the block that gets the failures of tasks nothing observed (__TaskUnobserved), NIL
// before one is set; a block replaces it, as ErrorBlock()'s argument does, for every thread and task.
FUNCTION TaskUnobservedBlock( bNew )
   LOCAL bOld := s_bUnobserved
   IF ValType( bNew ) == "B"
      s_bUnobserved := bNew
   ENDIF
RETURN bOld

// __TaskUnobserved( xFailure, oTask ): a task failed with xFailure, nothing observed it (nothing waited for it,
// continued from it, read its failure or asked whether it failed), and the collector found it unreachable (the Task
// class's destructor calls this). The block TaskUnobservedBlock() set gets both; without one, it is reported to the
// standard error: an Error object as the default handler reports one, with the lines of the calls where it was
// raised, another value by its type. The program goes on.
PROCEDURE __TaskUnobserved( xFailure, oTask )
   IF ValType( s_bUnobserved ) == "B"
      Eval( s_bUnobserved, xFailure, oTask )
   ELSEIF ValType( xFailure ) == "O" .AND. xFailure:ClassName() == "ERROR"
      OutErr( Chr( 10 ) + "Unobserved task failure: " + ErrorMessage( xFailure, .T. ) + __ErrorCalls( xFailure ) )
   ELSE
      OutErr( Chr( 10 ) + "Unobserved task failure: a value of type " + ValType( xFailure ) )
   ENDIF
RETURN

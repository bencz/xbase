// Functions of Clipper's runtime that a program can call but that serve its debugger, its startup, its CALL command,
// its graphic modes or its own classes (docs/runtime.md#clippers-internal-functions).
#include "error.ch"
#include "set.ch"
#include "language.ch"

// AltD( [nAction] ): calls the debugger, or turns Alt+D's call of it off (0) or on (1). xbase has no such debugger:
// nothing. NIL.
FUNCTION AltD()
RETURN NIL

// DbgShadow(): the debugger's. Nothing; NIL.
FUNCTION DbgShadow()
RETURN NIL

// SysInit(): the startup Clipper's runtime runs before the program, which a call does not run again. Nothing; NIL.
FUNCTION SysInit()
RETURN NIL

// CLIPPER530(): the mark every module CA-Clipper 5.3 compiles links against (REQUEST CLIPPER530 links there), and
// CLIPPER520(), 5.2's, which 5.3 has not: so that programs and REQUESTs written for either link. Nothing; NIL (a call
// of Clipper's crashes).
FUNCTION CLIPPER530()
RETURN NIL

FUNCTION CLIPPER520()
RETURN NIL

// Word( nNumber ): a number as CALL passes a 16-bit integer to its procedure (CALL ... WITH Word( 30000 )): its integer
// part. A value that is not a number is BASE/1091, which cannot be substituted (Clipper's).
FUNCTION Word( nNumber )
   IF ValType( nNumber ) != "N"
      RETURN __ArgError( 1091 )
   ENDIF
RETURN Int( nNumber )

// _SetVideoMode( nMode ): SET VIDEOMODE's setting (Set( _SET_VIDEOMODE, nMode )). NIL.
FUNCTION _SetVideoMode( nMode )
   Set( _SET_VIDEOMODE, nMode )
RETURN NIL

// _eInstVar( oObject, cVar, xValue, cType, nSubCode ): what Clipper's classes check a value assigned to an instance
// variable with: xValue when its type is cType (ValType()'s letter); else the argument error of the subsystem of
// oObject's class name, nSubCode, with xValue (no operation, as Clipper's shows none: cVar, the variable's name, is
// not used), which the handler may substitute with a value of the type: one of another type ends the program
// (ErrorInHandler()).
FUNCTION _eInstVar( oObject, cVar, xValue, cType, nSubCode )
   LOCAL oError
   IF ValType( xValue ) == cType
      RETURN xValue
   ENDIF
   oError := ErrorNew()
   oError:severity := ES_ERROR
   oError:genCode := EG_ARG
   oError:subSystem := oObject:ClassName()
   oError:subCode := IIf( ValType( nSubCode ) == "N", nSubCode, 0 )
   oError:description := __LanguageCurrent()[ LANG_ERRORS ][ EG_ARG ]
   oError:canSubstitute := .T.
   oError:args := { xValue }
   xValue := Eval( ErrorBlock(), oError )
   IF ValType( xValue ) != cType
      ErrorInHandler()
   ENDIF
RETURN xValue

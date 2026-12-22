// Clipper's internal and national functions a program can call (docs/runtime.md#clippers-internal-functions), and the
// commands Clipper's std.ch drops, checked against CA-Clipper 5.3: NationMsg() by number (its integer part, other
// values), IsAffirm() and IsNegative(), the national modules' names, Word()'s type and its argument error (which
// cannot be substituted), AltD(), DbgShadow(), SysInit(), CLIPPER530() and CLIPPER520() (REQUESTed, as Clipper's
// modules link against CLIPPER530; called, nothing), TEXTBLOCK, the dBASE settings, CLOSE PROCEDURE, SET
// PROCEDURE TO, DO <proc>.PRG, and _eInstVar(): a value of the type, one of another type substituted, then one
// substituted with another type, which ends the program (ErrorInHandler(): exit code 1).
REQUEST CLIPPER530, CLIPPER520

PROCEDURE Main()
   LOCAL i, a, x, o
   FOR i := 0 TO 13
      OutStd( "NationMsg(" + LTrim( Str( i ) ) + ") [" + NationMsg( i ) + "]" + Chr( 10 ) )
   NEXT
   OutStd( "NationMsg(-1) [" + NationMsg( -1 ) + "] NationMsg() [" + NationMsg() + "] NationMsg('3') [" + ;
           NationMsg( "3" ) + "] NationMsg(3.7) [" + NationMsg( 3.7 ) + "]" + Chr( 10 ) )
   a := { "y", "Y", "n", "N", "x", "", "yes", "no", " y" }
   FOR i := 1 TO Len( a )
      OutStd( "[" + a[ i ] + "] " + IIf( IsAffirm( a[ i ] ), "affirm ", "" ) + ;
              IIf( IsNegative( a[ i ] ), "negative", "" ) + Chr( 10 ) )
   NEXT
   OutStd( Left( _NatMsgVer(), 7 ) + " " + Left( _NatSortVer(), 7 ) + Chr( 10 ) )
   OutStd( "Word " + ValType( Word( 5 ) ) + Chr( 10 ) )
   OutStd( "AltD " + ValType( AltD() ) + ValType( AltD( 0 ) ) + ValType( AltD( 1 ) ) + " DbgShadow " + ;
           ValType( DbgShadow() ) + " SysInit " + ValType( SysInit() ) + Chr( 10 ) )
   OutStd( "CLIPPER530 " + Type( "CLIPPER530()" ) + ValType( CLIPPER530() ) + " CLIPPER520 " + ;
           Type( "CLIPPER520()" ) + ValType( CLIPPER520() ) + Chr( 10 ) )
   TEXTBLOCK this line is a comment ( even "quotes" and ; semicolons
   SET ECHO ON
   SET HEADING OFF
   SET MENU ON
   SET STATUS ON
   SET STEP ON
   SET SAFETY OFF
   SET PROCEDURE TO
   CLOSE PROCEDURE
   DO Called.PRG WITH 5
   DO Called.prg
   ErrorBlock( {| e | ErrorShown( e ), Break( e ) } )
   BEGIN SEQUENCE
      x := Word( "a" )
   END SEQUENCE
   ErrorBlock( {| e | ErrorShown( e ), 42 } )
   o := ErrorNew()
   x := _eInstVar( o, "SUBCODE", 3, "N", 1 )
   OutStd( "_eInstVar of the type: " + ValType( x ) + Str( x, 3 ) + Chr( 10 ) )
   x := _eInstVar( o, "SUBCODE", "x", "N", 7 )
   OutStd( "substituted: " + ValType( x ) + Str( x, 3 ) + Chr( 10 ) )
   x := _eInstVar( o, "ANY", 1, "C", 9 )
   OutStd( "not reached" + Chr( 10 ) )
RETURN

PROCEDURE Called( n )
   OutStd( "called " + IIf( n == NIL, "without", Str( n, 2 ) ) + Chr( 10 ) )
RETURN

STATIC PROCEDURE ErrorShown( e )
   OutStd( "error " + LTrim( Str( e:genCode ) ) + " " + e:subSystem + "/" + LTrim( Str( e:subCode ) ) + " " + ;
      e:description + " [" + e:operation + "]" + IIf( e:canSubstitute, " substitute", "" ) + " " + ;
      IIf( ValType( e:args ) == "A", LTrim( Str( Len( e:args ) ) ) + " " + ValType( e:args[ 1 ] ), "" ) + Chr( 10 ) )
RETURN

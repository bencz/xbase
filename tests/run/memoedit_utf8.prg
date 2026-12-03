// MemoEdit() with UTF-8 text (the default codepage), xbase's own: a character typed with a user function given (its
// bytes taken whole), a text whose lines end with LF alone after a character whose last byte is that of a soft return
// (Chr( 141 ): kept as it is), wide characters taking two columns of the line length.
#include "memoedit.ch"
#define NL Chr( 10 )
PROCEDURE Main()
   LOCAL c
   CLS
   Out( "typed", MemoEdit( "ab", 0, 0, 5, 30, .T., "Udf" ) )
   c := "aČ" + Chr( 10 ) + "SÍ" + Chr( 10 ) + "b"
   OutStd( "soft", MemoEdit( c, 0, 0, 5, 30, .T. ) == c, NL )
   Out( "wide", MemoEdit( "日本語 ab", 0, 0, 5, 30, .T., , 4 ) )
RETURN

FUNCTION Udf()
RETURN ME_DEFAULT

STATIC PROCEDURE Out( cCase, x )
   OutStd( cCase, StrTran( StrTran( StrTran( x, Chr( 13 ), "<CR>" ), Chr( 10 ), "<LF>" ), Chr( 141 ) + "<LF>", "<SCR>" ), ;
           Len( x ), NL )
RETURN

// The second module of callbacks.prg: FtClashFn declared otherwise (its slots), its uses as there.
#include "ffitest.ch"

EXTERN C CALLBACK FtClashFn( n AS INT32 ) AS INT32 SLOTS 3

STRUCTURE FtClashBoxMore
   f AS FtClashFn
ENDSTRUCTURE

EXTERN C FUNCTION ft_apply_clash_more( f AS FtClashFn, x AS INT32 ) AS INT32 NAME "ft_apply" FT_FROM

FUNCTION ClashNewMore()
   LOCAL e, o
   BEGIN SEQUENCE WITH {| x | Break( x ) }
      o := FtClashFn():New( {| n | n } )
   RECOVER USING e
      o := LTrim( Str( e:subCode ) ) + " " + e:description
   END SEQUENCE
RETURN o

FUNCTION ClashUseMore( o )
   LOCAL e, cOut := ""
   BEGIN SEQUENCE WITH {| x | Break( x ) }
      FtClashBoxMore():New():f := o
   RECOVER USING e
      cOut += "field " + LTrim( Str( e:subCode ) )
   END SEQUENCE
   BEGIN SEQUENCE WITH {| x | Break( x ) }
      ft_apply_clash_more( o, 1 )
   RECOVER USING e
      cOut += ", call " + LTrim( Str( e:subCode ) )
   END SEQUENCE
RETURN cOut

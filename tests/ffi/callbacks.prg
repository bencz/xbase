// EXTERN C CALLBACK (docs/ffi.md, Callbacks) against the test library (ffitest.c): a codeblock and a function
// reference called by C during the call, many times, by the C library's qsort, during a BLOCKING call (the collector
// running meanwhile); a callback object C keeps and calls later, on the program's thread and on one C starts, bound to
// another target, released, called by an owner releasing a resource, a BREAK in one on a thread C starts; C types of
// every kind each way, narrow integers, STDCALL, a pointer returned, a structure's callback field and C array of them,
// a pointer to callbacks; callbacks within callbacks; an error in a callback raised where the call returns; the slots
// of a type running out; a released object, a value of another type, and the type another module declares otherwise
// (callbacks.d/clash.prg) refused.
#include "ffitest.ch"

EXTERN C CALLBACK FtIntFn( n AS INT32 ) AS INT32
EXTERN C CALLBACK FtCmpFn( a AS POINTER TO INT32, b AS POINTER TO INT32 ) AS INT
EXTERN C CALLBACK FtMixFn( d AS DOUBLE, f AS FLOAT, b AS BOOLEAN, s AS CSTRING, p AS POINTER TO FtPoint ) AS DOUBLE
EXTERN C CALLBACK FtNarrowFn( a AS INT8, b AS UINT16 ) AS INT16
EXTERN C CALLBACK FtStdFn( a AS INT32, b AS INT32 ) AS INT32 STDCALL
EXTERN C CALLBACK FtFewFn( n AS INT32 ) AS INT32 SLOTS 2
EXTERN C CALLBACK FtPickFn( a AS POINTER TO FtPoint, b AS POINTER TO FtPoint ) AS POINTER TO FtPoint
EXTERN C CALLBACK FtClashFn( n AS INT32 ) AS INT32

STRUCTURE FtPoint
   x AS INT32
   y AS INT32
ENDSTRUCTURE

STRUCTURE FtFive
   n AS INT32[5]
ENDSTRUCTURE

STRUCTURE FtOps
   apply AS FtIntFn
   bias  AS INT32
ENDSTRUCTURE

STRUCTURE FtFns
   f    AS FtIntFn[ 2 ]
   bias AS INT32
ENDSTRUCTURE

STRUCTURE FtClashBox
   f AS FtClashFn
ENDSTRUCTURE

EXTERN C FUNCTION ft_apply( f AS FtIntFn, x AS INT32 ) AS INT32 FT_FROM
EXTERN C FUNCTION ft_apply_blocking( f AS FtIntFn, x AS INT32 ) AS INT32 NAME "ft_apply" BLOCKING FT_FROM
EXTERN C FUNCTION ft_apply_few( f AS FtFewFn, x AS INT32 ) AS INT32 NAME "ft_apply" FT_FROM
EXTERN C FUNCTION ft_apply_sum( f AS FtIntFn, n AS INT32 ) AS INT32 FT_FROM
EXTERN C FUNCTION ft_sort( a AS POINTER TO INT32, n AS INT32, cmp AS FtCmpFn ) FT_FROM
EXTERN C FUNCTION ft_keep( f AS FtIntFn ) FT_FROM
EXTERN C FUNCTION ft_fire( x AS INT32 ) AS INT32 FT_FROM
EXTERN C FUNCTION ft_fire_thread( x AS INT32 ) AS INT32 BLOCKING FT_FROM // it waits for a thread that runs xBase
EXTERN C FUNCTION ft_fire_thread_twice( x AS INT32 ) AS INT32 BLOCKING FT_FROM
EXTERN C FUNCTION ft_mix_call( f AS FtMixFn ) AS DOUBLE FT_FROM
EXTERN C FUNCTION ft_narrow_call( f AS FtNarrowFn ) AS INT32 FT_FROM
EXTERN C FUNCTION ft_apply_std( f AS FtStdFn ) AS INT32 FT_FROM
EXTERN C FUNCTION ft_ops_run( o AS POINTER TO FtOps, x AS INT32 ) AS INT32 FT_FROM
EXTERN C FUNCTION ft_fns_size() AS INT32 FT_FROM
EXTERN C FUNCTION ft_fns_run( o AS POINTER TO FtFns, k AS INT32, x AS INT32 ) AS INT32 FT_FROM
EXTERN C FUNCTION ft_nth( fns AS POINTER TO FtIntFn, k AS INT32, x AS INT32 ) AS INT32 FT_FROM
EXTERN C FUNCTION ft_res_free( p AS POINTER ) FT_FROM
EXTERN C FUNCTION ft_res_new() AS POINTER OWNED BY ft_res_free FT_FROM
EXTERN C FUNCTION ft_res_freed() AS INT32 FT_FROM
EXTERN C FUNCTION ft_pick( f AS FtPickFn ) AS INT32 FT_FROM
EXTERN C FUNCTION ft_apply_clash( f AS FtClashFn, x AS INT32 ) AS INT32 NAME "ft_apply" FT_FROM

PROCEDURE Main()
   During()
   Kept()
   Kinds()
   Tables()
   Failures()
   Clash()
RETURN

STATIC PROCEDURE During()
   LOCAL a := FtFive():New( { 50, 30, 90, 10, 70 } )
   ? "block:", ft_apply( {| n | n * 2 }, 21 ), "function:", ft_apply( @Twice(), 5 ), "none:", ft_apply( NIL, 1 )
   ? "sum:", ft_apply_sum( {| n | n * n }, 4 )
   ft_sort( a:n, 5, {| x, y | x:AtC( 0 ) - y:AtC( 0 ) } )
   ? "sorted:", a:n[ 1 ], a:n[ 2 ], a:n[ 3 ], a:n[ 4 ], a:n[ 5 ]
   ? "blocking:", ft_apply_blocking( {| n | Churn(), __GcCollect(), n + 1 }, 41 )
   ? "nested:", ft_apply( {| n | ft_apply( {| m | m + 1 }, n * 10 ) }, 4 )
   ?? " many:", Many()
RETURN

// More calls with a codeblock each than the type has slots: each call gives its slot back.
STATIC FUNCTION Many()
   LOCAL k, nSum := 0
   FOR k := 1 TO 100
      nSum += ft_apply( {| n | n + 1 }, k )
   NEXT
RETURN nSum

STATIC PROCEDURE Kept()
   LOCAL o := FtIntFn():New( {| n | n + 100 } )
   ft_keep( o )
   __GcCollect()
   ? "kept:", ft_fire( 1 ), ft_fire( 2 ), "thread:", ft_fire_thread( 7 )
   o:New( {| n | n - 100 } )
   ?? " again:", ft_fire( 1 ), ft_fire_thread( 7 ), ValType( o:Address() ), o:ClassName()
   o:New( {| n | IIf( n % 2 == 1, Break( n ), n * 2 ) } )
   ? "thread break:", ft_fire_thread_twice( 3 ), ft_fire_thread_twice( 3 )
   o:New( {| n | n * 2 } )
   ?? " after:", ft_fire_thread( 3 ), "owner:", ReleaseOne()
   o:Release()
   ?? " released:", ft_fire( 1 )
   ft_keep( NIL )
RETURN

// An owned pointer's owner, which calls the callback kept, released.
STATIC FUNCTION ReleaseOne()
   LOCAL p := ft_res_new()
   p:Release()
RETURN ft_res_freed()

STATIC PROCEDURE Kinds()
   LOCAL ops := FtOps():New( FtIntFn():New( {| n | n * 3 } ), 1 )
   ? "mix:", ft_mix_call( {| d, f, b, s, p | d + f + IIf( b, 100, 0 ) + Len( s ) * 1000 + p:x * 10 + p:y } )
   ? "narrow:", ft_narrow_call( {| a, b | a + b } ), ft_narrow_call( {| a, b | a * 2 + b * 0 } )
   ? "stdcall:", ft_apply_std( {| a, b | a - b } )
   ? "field:", ft_ops_run( ops, 5 ), ValType( ops:apply )
   __GcCollect()
   ?? "", ft_ops_run( ops, 6 )
   ? "pick:", ft_pick( {| a, b | IIf( a:x > b:x, a, b ) } ), ft_pick( {| a, b | NIL } )
RETURN

// A structure's C array of callbacks, as C lays it out, and a pointer to callbacks (an element each).
STATIC PROCEDURE Tables()
   LOCAL fns := FtFns():New()
   fns:f[ 1 ] := FtIntFn():New( {| n | n + 1 } )
   fns:f[ 2 ] := FtIntFn():New( {| n | n * 10 } )
   fns:bias := 1000
   __GcCollect()
   ? "table:", FtFns():SizeOf() == ft_fns_size(), ft_fns_run( fns, 0, 5 ), ft_fns_run( fns, 1, 5 ), ;
     ft_nth( fns:f, 1, 7 ), ValType( fns:f[ 2 ] ), fns:f:Len()
RETURN

STATIC PROCEDURE Failures()
   LOCAL e, f1, f2, o := FtIntFn():New( {| n | n } )
   BEGIN SEQUENCE WITH {| x | Break( x ) }
      ft_apply( {| n | n + "x" }, 1 )
      ? "no error"
   RECOVER USING e
      ? "error in a callback:", e:subCode, e:operation
   END SEQUENCE
   f1 := FtFewFn():New( {| n | n } )
   f2 := FtFewFn():New( {| n | n } )
   BEGIN SEQUENCE WITH {| x | Break( x ) }
      ? ft_apply_few( {| n | n }, 1 )
   RECOVER USING e
      ? "no slot:", e:subCode, e:description
   END SEQUENCE
   f1:Release()
   ?? " then:", ft_apply_few( {| n | n * 5 }, 2 ), ValType( f2 )
   o:Release()
   BEGIN SEQUENCE WITH {| x | Break( x ) }
      ft_keep( o )
   RECOVER USING e
      ? "released:", e:subCode, e:description
   END SEQUENCE
   BEGIN SEQUENCE WITH {| x | Break( x ) }
      ft_apply( 5, 1 )
   RECOVER USING e
      ? "other type:", e:subCode, e:operation
   END SEQUENCE
RETURN

FUNCTION Twice( n )
RETURN n * 2

// FtClashFn, which callbacks.d/clash.prg declares otherwise: the module that registers it second has no class of it,
// and refuses the other's object where its type is to be passed.
STATIC PROCEDURE Clash()
   LOCAL oHere := ClashNew(), oThere := ClashNewMore()
   IF ValType( oHere ) == "O"
      ? "clash:", oThere, ClashUseMore( oHere )
   ELSE
      ? "clash:", oHere, ClashUse( oThere )
   ENDIF
RETURN

FUNCTION ClashNew()
   LOCAL e, o
   BEGIN SEQUENCE WITH {| x | Break( x ) }
      o := FtClashFn():New( {| n | n } )
   RECOVER USING e
      o := LTrim( Str( e:subCode ) ) + " " + e:description
   END SEQUENCE
RETURN o

FUNCTION ClashUse( o )
   LOCAL e, cOut := ""
   BEGIN SEQUENCE WITH {| x | Break( x ) }
      FtClashBox():New():f := o
   RECOVER USING e
      cOut += "field " + LTrim( Str( e:subCode ) )
   END SEQUENCE
   BEGIN SEQUENCE WITH {| x | Break( x ) }
      ft_apply_clash( o, 1 )
   RECOVER USING e
      cOut += ", call " + LTrim( Str( e:subCode ) )
   END SEQUENCE
RETURN cOut

// Objects made and dropped: the collection in the callback has something to move.
STATIC FUNCTION Churn()
   LOCAL k, a := {}
   FOR k := 1 TO 2000
      AAdd( a, { k, Str( k ) } )
   NEXT
RETURN Len( a )

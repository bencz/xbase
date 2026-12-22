// EXTERN C FUNCTION (docs/ffi.md) against the test library (ffitest.c): ffitest.ch makes FT_FROM a LIBRARY clause
// (the library loaded at the first call) or nothing (the program links it). Each C type both ways, with the target's
// extensions of narrow integers, more arguments than registers, NIL as 0, NULL and .F., strings in and out (a view, a
// NUL inside, UTF-16), buffers, `@` parameters of each kind (an array element too), pointers raw and owned (released
// by Release(), by the collector, by the owner called directly, never twice), STDCALL, BLOCKING calls in tasks while
// the program allocates and collects, and the errors: an argument of a wrong type, a released pointer, a library or
// a function that is not there, each shown in the C function's frame with its arguments' values. A C function's
// reference calls it too; a macro or Do() does not find it. An `@` POINTER OWNED BY that C gives back keeps its one
// owned pointer; a BLOCKING owner; memory C owns given to CSTRING, BUFFER and WSTRING parameters.
#include "ffitest.ch"

STATIC oLast

EXTERN C FUNCTION ft_widen8( v AS INT8 ) AS INT32 FT_FROM
EXTERN C FUNCTION ft_widenu8( v AS UINT8 ) AS INT32 FT_FROM
EXTERN C FUNCTION ft_widen16( v AS INT16 ) AS INT32 FT_FROM
EXTERN C FUNCTION ft_widenu16( v AS UINT16 ) AS INT32 FT_FROM
EXTERN C FUNCTION ft_widen32( v AS INT32 ) AS INT64 FT_FROM
EXTERN C FUNCTION ft_widenu32( v AS UINT32 ) AS INT64 FT_FROM
EXTERN C FUNCTION ft_neg8() AS INT8 FT_FROM
EXTERN C FUNCTION ft_max8u() AS UINT8 FT_FROM
EXTERN C FUNCTION ft_neg16() AS SHORT FT_FROM
EXTERN C FUNCTION ft_max16u() AS USHORT FT_FROM
EXTERN C FUNCTION ft_min32() AS INT FT_FROM
EXTERN C FUNCTION ft_max32u() AS UINT FT_FROM
EXTERN C FUNCTION ft_min64() AS LONGLONG FT_FROM
EXTERN C FUNCTION ft_max64u() AS ULONGLONG FT_FROM
EXTERN C FUNCTION ft_echo64u( v AS UINT64 ) AS UINT64 FT_FROM
EXTERN C FUNCTION ft_long( v AS LONG ) AS LONG FT_FROM
EXTERN C FUNCTION ft_ull_max() AS ULONGLONG FT_FROM
EXTERN C FUNCTION ft_ul_max() AS ULONG FT_FROM
EXTERN C FUNCTION ft_size_max() AS SIZE_T FT_FROM
EXTERN C FUNCTION ft_uptr_max() AS UINTPTR FT_FROM
EXTERN C FUNCTION ft_sizeof_long() AS INT32 FT_FROM
EXTERN C FUNCTION ft_sizeof_ptr() AS INT32 FT_FROM
EXTERN C FUNCTION ft_ull_echo( v AS ULONGLONG ) AS ULONGLONG FT_FROM
EXTERN C FUNCTION ft_ul_echo( v AS ULONG ) AS ULONG FT_FROM
EXTERN C FUNCTION ft_ull_mul( a AS ULONGLONG, b AS ULONGLONG ) AS ULONGLONG FT_FROM
EXTERN C FUNCTION ft_ull_less( @v AS ULONGLONG ) FT_FROM
EXTERN C FUNCTION ft_size( v AS SIZE_T ) AS SIZE_T FT_FROM
EXTERN C FUNCTION ft_wraps( a AS UINT8, b AS INT16 ) AS INT32 FT_FROM
EXTERN C FUNCTION ft_halff( v AS FLOAT ) AS FLOAT FT_FROM
EXTERN C FUNCTION ft_square( v AS DOUBLE ) AS DOUBLE FT_FROM
EXTERN C FUNCTION ft_mix( a AS INT32, b AS DOUBLE, c AS FLOAT, d AS INT64, e AS DOUBLE, f AS INT8, g AS DOUBLE, ;
                          h AS INT32, i AS DOUBLE, j AS DOUBLE, k AS DOUBLE, l AS INT16, m AS DOUBLE, n AS DOUBLE, ;
                          o AS UINT8 ) AS DOUBLE FT_FROM
EXTERN C FUNCTION ft_not( b AS BOOL ) AS BOOL FT_FROM
EXTERN C FUNCTION ft_len( s AS CSTRING ) AS INT64 FT_FROM
EXTERN C FUNCTION ft_greet() AS CSTRING FT_FROM
EXTERN C FUNCTION ft_none() AS CSTRING FT_FROM
EXTERN C FUNCTION ft_word( @s AS CSTRING ) FT_FROM
EXTERN C FUNCTION ft_upper( @buf AS BUFFER ) FT_FROM
EXTERN C FUNCTION ft_wlen( w AS WSTRING ) AS INT32 FT_FROM
EXTERN C FUNCTION ft_wgreet() AS WSTRING FT_FROM
EXTERN C FUNCTION ft_wecho( w AS WSTRING ) AS WSTRING FT_FROM
EXTERN C FUNCTION ft_alloc( n AS INT32 ) AS POINTER FT_FROM
EXTERN C FUNCTION ft_release( p AS POINTER ) FT_FROM
EXTERN C FUNCTION ft_frees() AS INT32 FT_FROM
EXTERN C FUNCTION ft_value( p AS POINTER ) AS INT32 FT_FROM
EXTERN C FUNCTION ft_is_null( p AS POINTER ) AS BOOL FT_FROM
EXTERN C FUNCTION ft_address( n AS INT32 ) AS POINTER FT_FROM
EXTERN C FUNCTION OwnedAlloc( n AS INT32 ) AS POINTER OWNED BY ft_release FT_FROM NAME "ft_alloc"
EXTERN C FUNCTION ft_open( n AS INT32, @p AS POINTER OWNED BY ft_release ) AS INT32 FT_FROM
EXTERN C FUNCTION ft_divmod( a AS INT32, b AS INT32, @q AS INT32, @r AS INT32 ) FT_FROM
EXTERN C FUNCTION ft_twice( @x AS DOUBLE ) FT_FROM
EXTERN C FUNCTION ft_flip( @b AS BOOL ) FT_FROM
EXTERN C FUNCTION ft_count( @n AS UINT8 ) FT_FROM
EXTERN C FUNCTION ft_std( a AS INT32, b AS INT32 ) AS INT32 STDCALL FT_FROM
EXTERN C FUNCTION ft_slow_len( s AS CSTRING, ms AS INT32 ) AS INT32 BLOCKING FT_FROM
EXTERN C FUNCTION ft_reopen( keep AS INT32, @p AS POINTER OWNED BY ft_release ) AS INT32 FT_FROM
EXTERN C FUNCTION BlockingRelease( p AS POINTER ) BLOCKING FT_FROM NAME "ft_release"
EXTERN C FUNCTION BlockingAlloc( n AS INT32 ) AS POINTER OWNED BY BlockingRelease FT_FROM NAME "ft_alloc"
EXTERN C FUNCTION BlockingDivMod( a AS INT32, b AS INT32, @q AS INT32, @r AS INT32 ) BLOCKING FT_FROM ;
   NAME "ft_divmod"
EXTERN C FUNCTION ft_wlone() AS WSTRING FT_FROM
EXTERN C FUNCTION ft_wword( @w AS WSTRING ) FT_FROM
EXTERN C FUNCTION WideAddress() AS POINTER FT_FROM NAME "ft_wgreet"
EXTERN C FUNCTION ft_text() AS POINTER FT_FROM
EXTERN C FUNCTION ft_writable() AS POINTER FT_FROM
EXTERN C FUNCTION ft_echo( s AS CSTRING ) AS CSTRING FT_FROM
EXTERN C FUNCTION UpperAt( buf AS BUFFER ) FT_FROM NAME "ft_upper"
EXTERN C FUNCTION NoLibrary() LIBRARY "xb-no-such-library-anywhere"
EXTERN C FUNCTION NoFunction() FT_LIBRARY NAME "ft_no_such_function"
EXTERN C FUNCTION NoLibraries() LIBRARY "xb-no-such-library-anywhere", "xb-nor-this-one"
EXTERN C FUNCTION SecondWiden( v AS INT8 ) AS INT32 LIBRARY "xb-no-such-library-anywhere", FT_FILE NAME "ft_widen8"
EXTERN C FUNCTION FirstLacks( v AS INT8 ) AS INT32 LIBRARY FT_OTHER, FT_FILE NAME "ft_widen8"
EXTERN C FUNCTION OtherSeven() AS INT LIBRARY FT_OTHER NAME "fo_seven"
EXTERN C FUNCTION LoadedWiden( v AS INT8 ) AS INT32 LIBRARY FT_FILE NAME "ft_widen8"
EXTERN C FUNCTION PipedWiden( v AS INT8 ) AS INT32 LIBRARY FT_PIPED NAME "ft_widen8"
EXTERN C FUNCTION StemWiden( v AS INT8 ) AS INT32 LIBRARY FT_STEM NAME FT_TAIL

PROCEDURE Main()
   Integers()
   Reals()
   Strings()
   Pointers()
   OutParameters()
   Blocking()
   Errors()
   ? "reference:", Eval( @ft_len(), "abcd" ), Eval( @ft_square(), 3 ), ValType( @ft_len() )
   More()
RETURN

STATIC PROCEDURE More()
   LOCAL p, q, n, r, w
   ft_reopen( 0, @p )
   q := p
   n := ft_frees()
   ft_reopen( 1, @p )
   ? "reopen:", p == q, ft_value( p )
   ft_reopen( 0, @p )
   ?? "", p == q, ft_value( p )
   q := NIL
   p := NIL
   Collect()
   ?? "", ft_frees() - n
   p := BlockingAlloc( 3 )
   n := ft_frees()
   p:Release()
   ? "blocking owner:", ft_frees() - n
   BlockingDivMod( 23, 4, @q, @r )
   ?? " blocking out:", q, r
   ? "wide:", ft_wlen( "a" + Chr( 0 ) + "b" ), ft_wlone() == Chr( 0xEF ) + Chr( 0xBF ) + Chr( 0xBD ) + "x"
   w := NIL
   ft_wword( @w )
   ?? "", w
   w := "kept"
   ft_wword( @w )
   ?? "", w, ft_wlen( WideAddress() )
   p := ft_writable()
   UpperAt( p )
   ? "C's memory:", ft_len( ft_text() ), ft_echo( ft_text() ), ft_echo( p )
   ? "unsigned:", ft_echo64u( 18446744073709549568 ) == 18446744073709549568, ;
     ft_echo64u( 9223372036854775808 ) == 9223372036854775808
   ? "by name:"
   Try( {|| Do( "FT_LEN", "a" ) } )
   Try( {|| &( "ft_len( 'a' )" ) } )
RETURN

STATIC PROCEDURE Integers()
   ? "widen:", ft_widen8( -5 ), ft_widenu8( 250 ), ft_widen16( -300 ), ft_widenu16( 65000 ), ft_widen32( -7 ), ;
     ft_widenu32( 4000000000 )
   ? "wrap:", ft_widen8( 200 ), ft_widenu8( -1 ), ft_wraps( 300, -1 ), ft_widen32( 2.9 ), ft_widen32( -2.9 )
   ? "narrow:", ft_neg8(), ft_max8u(), ft_neg16(), ft_max16u(), ft_min32(), ft_max32u()
   ? "64:", ft_min64(), ft_echo64u( 9223372036854775807 ), ft_echo64u( -1 ) == ft_max64u(), ft_max64u() > 0, ;
     ft_max64u() > 18000000000000000000
   ? "words:", ft_long( -5 ), ft_size( 21 ), ft_std( 10, 3 )
   Unsigned()
   ? "nil:", ft_widen8(), ft_widen32( NIL ), ft_not(), ft_not( .T. ), ft_not( .F. )
RETURN

// C's unsigned types (docs/ffi.md): the 64-bit and the pointer-sized ones are unsigned integers on every target
// (their widths the target's: compared with what sizeof gives), arithmetic on them wraps as C's; UINT32 stays an
// integer.
STATIC PROCEDURE Unsigned()
   LOCAL nMax := 18446744073709551615U, n32 := 4294967295U, x
   ? "ulonglong:", ft_ull_max(), IsUnsigned( ft_ull_max() ), ft_ull_echo( nMax ), ft_ull_echo( -1 ) == nMax, ;
     ft_ull_mul( 4294967296U, 4294967297U ), ft_ull_mul( 4294967296U, 4294967297U ) == 4294967296U * 4294967297U
   ? "ulong:", ft_ul_max() == IIf( ft_sizeof_long() == 8, nMax, n32 ), IsUnsigned( ft_ul_max() ), ;
     ft_ul_echo( 4000000000U ), IsUnsigned( ft_ul_echo( 1 ) )
   ? "size_t:", ft_size_max() == IIf( ft_sizeof_ptr() == 8, nMax, n32 ), IsUnsigned( ft_size_max() ), ;
     IsUnsigned( ft_size( 21 ) ), ft_size( 3 ) - 10 == nMax - 3
   ? "uintptr:", ft_uptr_max() == IIf( ft_sizeof_ptr() == 8, nMax, n32 ), IsUnsigned( ft_uptr_max() )
   x := nMax
   ft_ull_less( @x )
   ? "out:", x, IsUnsigned( x ), IsUnsigned( ft_max32u() ), IsUnsigned( ft_widenu32( 1 ) ), ft_max64u()
RETURN

// Unsigned: 0 times it, less 1, wraps.
STATIC FUNCTION IsUnsigned( x )
RETURN ValType( x ) == "N" .AND. x * 0 - 1 > 0

STATIC PROCEDURE Reals()
   ? "real:", ft_halff( 3 ), ft_square( 1.5 ), ft_square( -4 ), ft_square()
   ? "mix:", ft_mix( 1, 2.5, 0.25, 4, 5, -6, 7, 8, 9, 10, 11, -12, 13, 14, 255 )
RETURN

STATIC PROCEDURE Strings()
   LOCAL c, i, cView := ""
   FOR i := 1 TO 600
      cView += "x"
   NEXT
   ? "len:", ft_len( "hello" ), ft_len( NIL ), ft_len(), ft_len( "a" + Chr( 0 ) + "b" ), ft_len( cView ), ;
     ft_len( SubStr( cView, 2 ) )
   ? "give:", ft_greet(), ValType( ft_none() ), Len( ft_greet() )
   c := NIL
   ft_word( @c )
   ?? " word:", c
   ft_word( @c )
   ?? "", c
   c := "kept"
   ft_word( c )
   ?? "", c
   c := "abc1d"
   ft_upper( @c )
   ? "buffer:", c
   c := "ab" + Chr( 0 ) + "cd"
   ft_upper( @c )
   ?? "", Len( c ), c == "AB" + Chr( 0 ) + "cd"
   c := "xy"
   ft_upper( c )
   ?? "", c
   ? "wide:", ft_wlen( "açã" ), ft_wlen( "𝄞" ), ft_wlen( "" ), ft_wlen( NIL ), ft_wgreet(), ;
     ft_wecho( "olá € 𝄞" ) == "olá € 𝄞", ValType( ft_wecho( NIL ) )
RETURN

STATIC PROCEDURE Pointers()
   LOCAL p, q, n, r
   p := ft_alloc( 42 )
   ? "pointer:", ValType( p ), ft_value( p ), ft_is_null( p ), ft_is_null( NIL ), ft_value(), p == p, ;
     p != ft_alloc( 0 )
   ft_release( p )
   ?? "", ft_frees()
   p := ft_address( 4 )
   q := ft_address( 5 )
   ? "address:", p, q, p:ClassName(), p < q, p >= q, p == ft_address( 4 ), p = q, p != q, Empty( p ), ;
     ValType( ft_address( -0x1230 ) )
   q := OwnedAlloc( 7 )
   ? "owned:", ValType( q ), q:ClassName(), ft_value( q ), ft_is_null( q )
   q := NIL
   Collect()
   ?? " collected:", ft_frees()
   q := OwnedAlloc( 8 )
   q:Release()
   q:Release()
   ?? " released:", ft_frees()
   q := NIL
   Collect()
   ?? "", ft_frees()
   q := OwnedAlloc( 9 )
   ft_release( q )
   ?? " owner:", ft_frees()
   q := NIL
   Collect()
   ?? "", ft_frees()
   n := ft_open( 5, @r )
   ? "out owned:", n, ValType( r ), ft_value( r )
   r:Release()
   ?? "", ft_frees()
RETURN

STATIC FUNCTION Collect()
   __GcCollect()
RETURN NIL

STATIC PROCEDURE OutParameters()
   LOCAL q, r, x := 1.25, l := .T., n := 255, a := { 1, 2 }
   ft_divmod( 17, 5, @q, @r )
   ? "out:", q, r
   ft_twice( @x )
   ft_flip( @l )
   ft_count( @n )
   ft_twice( @a[ 2 ] )
   ?? "", x, l, n, a[ 2 ]
   ft_divmod( 7, 2, q, r )
   ?? "", q, r
RETURN

STATIC PROCEDURE Blocking()
   LOCAL aTasks := {}, i, cJunk
   FOR i := 1 TO 4
      AAdd( aTasks, TaskRun( {| n | ft_slow_len( Replicate( "z", n ) + Space( 0 ), 100 ) }, i * 10 ) )
   NEXT
   FOR i := 1 TO 2000 // the program allocates and collects while the calls wait
      cJunk := Replicate( "y", 100 ) + Str( i )
      IF i % 500 == 0
         __GcCollect()
      ENDIF
   NEXT
   ? "blocking:", ft_slow_len( "abcd", 10 )
   FOR i := 1 TO Len( aTasks )
      ?? "", aTasks[ i ]:Result
   NEXT
   ?? "", Len( cJunk ) > 100
RETURN

STATIC PROCEDURE Errors()
   LOCAL q
   ? "errors:"
   Try( {|| ft_len( 12 ) } )
   Try( {|| ft_widen8( "1" ) } )
   Try( {|| ft_not( 1 ) } )
   Try( {|| ft_is_null( "p" ) } )
   Try( {|| ft_widen32( 2 ^ 70 ) } )
   q := OwnedAlloc( 1 )
   q:Release()
   Try( {|| ft_value( q ) } )
   Try( {|| NoLibrary() } )
   Try( {|| NoFunction() } )
   Try( {|| NoLibraries() } )
   ?? "", "xb-nor-this-one" $ oLast:description, oLast:filename
   ? "second library:", SecondWiden( -3 ), SecondWiden( 200 )
   // A file that loads is the function's library: one without the function is the error, the next file not tried.
   Try( {|| FirstLacks( 1 ) } )
   ?? "", oLast:filename == FT_OTHER, OtherSeven()
   // Each declaration its own slot: neither a file with "|" (one file) nor a file and a name split at another dot
   // take the address another declaration's slot keeps.
   ? "slots:", LoadedWiden( -4 ), Raised( {|| PipedWiden( 1 ) } ), Raised( {|| StemWiden( 1 ) } )
   ? "substituted:", Substituted()
   ? "arguments:"
   q := 12
   Try( {|| ft_word( @q ) } )
   ?? "", ValType( oLast:Args[ 1 ] ), oLast:Args[ 1 ], q
   Try( {|| NoLibrary() } )
   ?? "", oLast:filename
RETURN

STATIC PROCEDURE Try( bCall )
   LOCAL e, cWhere
   BEGIN SEQUENCE WITH {| oErr | cWhere := ProcName( 1 ), Break( oErr ) }
      Eval( bCall )
      ? "  no error"
   RECOVER USING e
      ? " ", e:genCode, e:subCode, e:canSubstitute, e:operation, Shown( e:description ), cWhere
      oLast := e
   END SEQUENCE
RETURN

// Whether bCall raised an error.
STATIC FUNCTION Raised( bCall )
   LOCAL lRaised := .F.
   BEGIN SEQUENCE WITH {| oErr | Break( oErr ) }
      Eval( bCall )
   RECOVER
      lRaised := .T.
   END SEQUENCE
RETURN lRaised

// A description without what changes from one system to another: the system's reason, the library's folder.
STATIC FUNCTION Shown( cText )
   LOCAL cCut
   FOR EACH cCut IN { ": ", " in " }
      IF cCut $ cText
         cText := Left( cText, At( cCut, cText ) - 1 )
      ENDIF
   NEXT
RETURN cText

// The error block gives the call's result instead.
STATIC FUNCTION Substituted()
   LOCAL bOld := ErrorBlock( {|| 99 } ), n, x
   n := ft_len( {} )
   x := NoLibrary()
   ErrorBlock( bOld )
RETURN Str( n ) + Str( x )

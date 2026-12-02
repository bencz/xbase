// STRUCTURE, UNION, OPAQUE STRUCTURE and POINTER TO (docs/ffi.md, Structures) against the test library (ffitest.c):
// a copy of Linux's siginfo_t laid out as C lays it out on the target (its size and every field's offset compared
// with C's sizeof and offsetof), filled by C and read, set by the program and read by C; a structure C changes
// through its pointer; one C makes, owned and freed; C's array of structures as an array; C's bool; a linked list
// the program builds of its own structures; a typed pointer's errors; what keeps memory alive (`@` pointers C leaves
// or moves, pointer fields, copies) and what memory released or of no count refuses; values checked before written.
#include "ffitest.ch"

STRUCTURE FtPoint
   x AS INT32
   y AS INT32
ENDSTRUCTURE

STRUCTURE FtNode
   value AS INT32
   next  AS POINTER TO FtNode
ENDSTRUCTURE

STRUCTURE FtPair
   a AS FtPoint
   b AS FtPoint
ENDSTRUCTURE

STRUCTURE FtName
   name AS UINT8[6]
ENDSTRUCTURE

UNION FtByte
   b AS BOOLEAN
   n AS UINT8
ENDUNION

UNION FtSigval
   sival_int AS INT
   sival_ptr AS POINTER
ENDUNION

STRUCTURE FtSiginfo
   si_signo AS INT
   si_errno AS INT
   si_code  AS INT
   __pad0   AS INT
   UNION _sifields
      _pad AS INT[28]
      STRUCTURE _kill
         si_pid AS INT
         si_uid AS UINT
      ENDSTRUCTURE
      STRUCTURE _timer
         si_tid     AS INT
         si_overrun AS INT
         si_sigval  AS FtSigval
      ENDSTRUCTURE
      STRUCTURE _rt
         si_pid    AS INT
         si_uid    AS UINT
         si_sigval AS FtSigval
      ENDSTRUCTURE
      STRUCTURE _sigchld
         si_pid    AS INT
         si_uid    AS UINT
         si_status AS INT
         si_utime  AS LONG
         si_stime  AS LONG
      ENDSTRUCTURE
      STRUCTURE _sigfault
         si_addr     AS POINTER
         si_addr_lsb AS SHORT
         UNION _bounds
            STRUCTURE _addr_bnd
               _lower AS POINTER
               _upper AS POINTER
            ENDSTRUCTURE
            _pkey AS UINT32
         ENDUNION
      ENDSTRUCTURE
      STRUCTURE _sigpoll
         si_band AS LONG
         si_fd   AS INT
      ENDSTRUCTURE
      STRUCTURE _sigsys
         _call_addr AS POINTER
         _syscall   AS INT
         _arch      AS UINT
      ENDSTRUCTURE
   ENDUNION
ENDSTRUCTURE

EXTERN C FUNCTION ft_siginfo_size() AS INT64 FT_FROM
EXTERN C FUNCTION ft_sizeof_ptr() AS INT32 FT_FROM
EXTERN C FUNCTION ft_siginfo_fields() AS INT32 FT_FROM
EXTERN C FUNCTION ft_siginfo_path( k AS INT32 ) AS CSTRING FT_FROM
EXTERN C FUNCTION ft_siginfo_offset( k AS INT32 ) AS INT64 FT_FROM
EXTERN C FUNCTION ft_siginfo_fill( s AS POINTER TO FtSiginfo ) FT_FROM
EXTERN C FUNCTION ft_siginfo_sum( s AS POINTER TO FtSiginfo ) AS INT64 FT_FROM
EXTERN C FUNCTION ft_point_scale( p AS POINTER TO FtPoint, k AS INT32 ) FT_FROM
EXTERN C FUNCTION ft_point_new( x AS INT32, y AS INT32 ) AS POINTER TO FtPoint OWNED BY ft_release FT_FROM
EXTERN C FUNCTION ft_release( p AS POINTER ) FT_FROM
EXTERN C FUNCTION ft_frees() AS INT32 FT_FROM
EXTERN C FUNCTION ft_points() AS POINTER TO FtPoint FT_FROM
EXTERN C FUNCTION ft_flags( @n AS INT32 ) AS POINTER TO BOOLEAN FT_FROM
EXTERN C FUNCTION ft_is_even( n AS INT32 ) AS BOOLEAN FT_FROM
EXTERN C FUNCTION ft_count_true( b AS POINTER TO BOOLEAN, n AS INT32 ) AS INT32 FT_FROM
EXTERN C FUNCTION ft_list_sum( n AS POINTER TO FtNode ) AS INT32 FT_FROM
EXTERN C FUNCTION ft_point_keep( @pp AS POINTER TO FtPoint ) FT_FROM
EXTERN C FUNCTION ft_point_keep_owned( @pp AS POINTER TO FtPoint OWNED BY ft_release ) NAME "ft_point_keep" FT_FROM
EXTERN C FUNCTION ft_point_next( @pp AS POINTER TO FtPoint ) FT_FROM
EXTERN C FUNCTION ft_point_next_owned( @pp AS POINTER TO FtPoint OWNED BY ft_release ) NAME "ft_point_next" FT_FROM
EXTERN C FUNCTION ft_point_prev( @pp AS POINTER ) FT_FROM
EXTERN C FUNCTION ft_node_advance( @pp AS POINTER TO FtNode ) FT_FROM
EXTERN C FUNCTION ft_bytes_skip( @pp AS POINTER TO UINT8 ) FT_FROM
EXTERN C FUNCTION ft_node_new( n AS INT32 ) AS POINTER TO FtNode OWNED BY ft_release FT_FROM
EXTERN C FUNCTION ft_nodes() AS POINTER TO FtNode FT_FROM
EXTERN C FUNCTION ft_bytes_new() AS POINTER TO UINT8 OWNED BY ft_release FT_FROM

PROCEDURE Main()
   Layout()
   Points()
   Others()
   Lifetimes()
   Refusals()
RETURN

STATIC PROCEDURE Layout()
   LOCAL s := FtSiginfo(), k, cPath, nWrong := 0
   ? "size:", s:SizeOf() == ft_siginfo_size()
   FOR k := 0 TO ft_siginfo_fields() - 1
      cPath := ft_siginfo_path( k )
      IF s:OffsetOf( cPath ) != ft_siginfo_offset( k )
         ? "  offset of", cPath, s:OffsetOf( cPath ), "C:", ft_siginfo_offset( k )
         nWrong++
      ENDIF
   NEXT
   ?? " offsets:", ft_siginfo_fields(), "wrong:", nWrong
   ft_siginfo_fill( s )
   ? "filled:", s:si_signo, s:si_code, s:_sifields:_sigfault:si_addr_lsb, s:_sifields:_sigfault:si_addr, ;
     s:_sifields:_sigfault:_bounds:_addr_bnd:_upper, ValType( s:_sifields:_sigfault:_bounds:_addr_bnd:_lower )
   s:si_code := 5
   s:_sifields:_sigchld:si_status := 100
   s:_sifields:_sigchld:si_stime := -1000
   ? "C's sum:", ft_siginfo_sum( s ), 11 + 5 + 100 - 1000
   ? "union:", s:_sifields:_timer:si_sigval:SizeOf() == ft_sizeof_ptr(), s:_sifields:SizeOf() >= 28 * 4
RETURN

STATIC PROCEDURE Points()
   LOCAL p := FtPoint():New( 3, 4 ), q, a, n := ft_frees()
   ft_point_scale( p, 10 )
   ? "scaled:", p:x, p:y
   q := ft_point_new( 7, 8 )
   ? "made:", q:x, q:y, q:ClassName()
   q := NIL
   __GcCollect()
   ?? " freed:", ft_frees() - n
   q := ft_point_new( 1, 1 )
   ft_release( q )
   ?? " released:", ft_frees() - n
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      ? q:x
   RECOVER USING q
      ?? " then:", q:subCode, q:description
   END SEQUENCE
   a := ft_points():AsArray( 3 )
   ? "row:", Len( a ), a[ 1 ]:x, a[ 3 ]:y, a:AtC( 1 ):y
   a[ 2 ]:x := 30
   ?? "", ft_points():AsArray( 3 )[ 2 ]:x
RETURN

STATIC PROCEDURE Others()
   LOCAL n := 0, f, aNodes := {}, i, e
   f := ft_flags( @n )
   ? "bool:", n, ft_is_even( 4 ), ft_is_even( 3 ), f:AsArray( n )[ 2 ], f:AtC( 0 ), ft_count_true( f, n )
   FOR i := 1 TO 3
      AAdd( aNodes, FtNode():New( i * 10 ) )
   NEXT
   aNodes[ 1 ]:next := aNodes[ 2 ]
   aNodes[ 2 ]:next := aNodes[ 3 ]
   ? "list:", ft_list_sum( aNodes[ 1 ] ), aNodes[ 1 ]:next:next:value, ValType( aNodes[ 3 ]:next )
   BEGIN SEQUENCE WITH {| o | Break( o ) }
      ? f[ 1 ]
   RECOVER USING e
      ? "no count:", e:subCode, e:description
   END SEQUENCE
   BEGIN SEQUENCE WITH {| o | Break( o ) }
      ft_point_scale( aNodes[ 1 ], 2 )
   RECOVER USING e
      ? "other type:", e:subCode, e:operation
   END SEQUENCE
RETURN

STATIC PROCEDURE Lifetimes()
   LOCAL p, q, w, n, o, c, e
   p := q := FtPoint():New( 3, 4 )
   ft_point_keep( @p )
   ? "kept:", p == q, p:x
   n := ft_frees()
   ft_point_keep_owned( @p )
   p := q := NIL
   __GcCollect()
   ?? " second owner:", ft_frees() - n
   w := FtPair()
   p := w:a
   ft_point_next( @p )
   p:x := 9
   ? "moved:", w:b:x
   w := NIL
   __GcCollect()
   ?? "", p:x
   w := FtPair()
   p := w:a
   n := ft_frees()
   ft_point_next_owned( @p )
   p:y := 8
   ?? "", w:b:y
   p := w := NIL
   __GcCollect()
   ?? " second owner:", ft_frees() - n
   o := FtNode():New( 1 )
   n := ft_frees()
   o:next := ft_node_new( 5 )
   __GcCollect()
   ? "held:", ft_frees() - n, NextValue( o )
   c := o:Copy()
   o := NIL
   __GcCollect()
   ?? "", ft_frees() - n, NextValue( c )
   c:next := NIL
   __GcCollect()
   ?? "", ft_frees() - n
   o := FtNode():New( 1 )
   o:next := ft_node_new( 6 )
   c := o:next
   n := ft_frees()
   o := NIL
   __GcCollect()
   ? "read back:", ft_frees() - n, c:value
   c := NIL
   __GcCollect()
   ?? "", ft_frees() - n
   o := FtNode():New( 1 )
   o:next := ft_node_new( 7 )
   p := o
   o := NIL
   n := ft_frees()
   ft_node_advance( @p )
   __GcCollect()
   ?? " advanced:", ft_frees() - n, p:value
   p := NIL
   __GcCollect()
   ?? "", ft_frees() - n
   c := ft_nodes()
   BEGIN SEQUENCE WITH {| x | Break( x ) }
      c:next := FtNode():New( 7 )
   RECOVER USING e
      ? "C's memory:", e:subCode, e:description
   END SEQUENCE
   o := FtNode():New( 7 )
   c:next := o:Address()
   ?? "", c:next:value
   c:next := NIL
RETURN

STATIC PROCEDURE Refusals()
   LOCAL b, f, n := 0, p, u, x, e
   LOCAL w, q, c
   LOCAL aTries := { {|| b:ToString() }, {|| b:Address() }, {|| FtName():New( b ) }, {|| b[ 1 ] }, ;
                     {|| Len( f ) }, {|| FtPoint():New( 1, 2 ):AsArray( 2 ) }, {|| p:New( 5, "x" ) }, ;
                     {|| c:AtC( 4 ) }, {|| f:AsArray( 2 ^ 62 ):ToArray() }, {|| ft_siginfo_sum( q ) } }
   b := ft_bytes_new():AsArray( 6 )
   ? "bytes:", b:ToString(), Len( b ), FtName():New( b ):name:ToString()
   ft_release( b )
   f := ft_flags( @n )
   p := FtPoint():New( 1, 2 )
   c := FtName():New( { 1, 2, 3, 4, 5, 6 } ):name
   ft_bytes_skip( @c )
   w := FtPair():New( FtPoint():New( 1, 2 ) )
   q := w:b
   ft_point_prev( @q )
   ft_point_scale( q, 3 )
   ? "inside:", c:AtC( 0 ), c:AtC( 3 ), ValType( q ), w:a:x, w:a:y
   FOR EACH x IN aTries
      BEGIN SEQUENCE WITH {| o | Break( o ) }
         Eval( x )
         ? "no error"
      RECOVER USING e
         ? "refused:", e:subCode, e:description
      END SEQUENCE
   NEXT
   ? "unchanged:", p:x, p:y, FtPoint():New( 1, 2 ):AsArray( 1 )[ 1 ]:y
   BEGIN SEQUENCE WITH {| o | Break( o ) }
      FOR EACH x IN f
         ? "element", x
      NEXT
   RECOVER USING e
      ? "for each:", e:subCode
   END SEQUENCE
   u := FtByte()
   u:n := 2
   ? "bool byte:", u:b
RETURN

// The value of the node after `o`: read in a frame of its own, which ends here, so that no temporary of the caller's
// (kept until it returns at -O0) keeps the node alive when the caller counts what the collector freed.
STATIC FUNCTION NextValue( o )
RETURN o:next:value

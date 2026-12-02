// Structures passed and returned by value (docs/ffi.md, Structures by value) against the test library (ffitest.c):
// every kind of record a C convention tells apart (bytes, floats alone, doubles, mixed, 12, 24 and 3 bytes, a FLOAT
// or a DOUBLE alone, 72 bytes), each one
// changed by C and given back; after the registers ran out; among other arguments; NIL as a structure of zeros;
// STDCALL; a record of another type is the argument error.
#include "ffitest.ch"

STRUCTURE FtC4
   r AS UINT8
   g AS UINT8
   b AS UINT8
   a AS UINT8
ENDSTRUCTURE
STRUCTURE FtF2
   x AS FLOAT
   y AS FLOAT
ENDSTRUCTURE
STRUCTURE FtF4
   x AS FLOAT
   y AS FLOAT
   w AS FLOAT
   h AS FLOAT
ENDSTRUCTURE
STRUCTURE FtD2
   x AS DOUBLE
   y AS DOUBLE
ENDSTRUCTURE
STRUCTURE FtIF
   a AS INT32
   b AS FLOAT
ENDSTRUCTURE
STRUCTURE FtLD
   a AS INT64
   b AS DOUBLE
ENDSTRUCTURE
STRUCTURE FtI3
   a AS INT32
   b AS INT32
   c AS INT32
ENDSTRUCTURE
STRUCTURE FtL3
   a AS INT64
   b AS INT64
   c AS INT64
ENDSTRUCTURE
STRUCTURE FtB3
   a AS UINT8
   b AS UINT8
   c AS UINT8
ENDSTRUCTURE

STRUCTURE FtF1
   x AS FLOAT
ENDSTRUCTURE
STRUCTURE FtD1
   x AS DOUBLE
ENDSTRUCTURE
STRUCTURE FtBig
   a AS INT64[9]
ENDSTRUCTURE

EXTERN C FUNCTION ft_c4_next( v AS FtC4 ) AS FtC4 FT_FROM
EXTERN C FUNCTION ft_f2_next( v AS FtF2 ) AS FtF2 FT_FROM
EXTERN C FUNCTION ft_f4_next( v AS FtF4 ) AS FtF4 FT_FROM
EXTERN C FUNCTION ft_d2_next( v AS FtD2 ) AS FtD2 FT_FROM
EXTERN C FUNCTION ft_if_next( v AS FtIF ) AS FtIF FT_FROM
EXTERN C FUNCTION ft_ld_next( v AS FtLD ) AS FtLD FT_FROM
EXTERN C FUNCTION ft_i3_next( v AS FtI3 ) AS FtI3 FT_FROM
EXTERN C FUNCTION ft_l3_next( v AS FtL3 ) AS FtL3 FT_FROM
EXTERN C FUNCTION ft_b3_next( v AS FtB3 ) AS FtB3 FT_FROM
EXTERN C FUNCTION ft_f1_next( v AS FtF1 ) AS FtF1 FT_FROM
EXTERN C FUNCTION ft_d1_next( v AS FtD1 ) AS FtD1 FT_FROM
EXTERN C FUNCTION ft_big_next( v AS FtBig ) AS FtBig FT_FROM
EXTERN C FUNCTION ft_ld_late( a AS INT64, b AS INT64, c AS INT64, d AS INT64, e AS INT64, f AS INT64, ;
                              v AS FtLD ) AS FtLD FT_FROM
EXTERN C FUNCTION ft_d2_late( a AS DOUBLE, b AS DOUBLE, c AS DOUBLE, d AS DOUBLE, e AS DOUBLE, f AS DOUBLE, ;
                              g AS DOUBLE, h AS DOUBLE, v AS FtD2 ) AS FtD2 FT_FROM
EXTERN C FUNCTION ft_mixed( k AS INT32, c AS FtC4, f AS FLOAT, p AS FtF2, l AS FtL3, i AS FtI3 ) AS DOUBLE FT_FROM
EXTERN C FUNCTION ft_i3_std( v AS FtI3, y AS INT32 ) AS FtI3 STDCALL FT_FROM

PROCEDURE Main()
   LOCAL c, f2, f4, d2, xif, ld, i3, l3, b3, f1, d1, big, e
   c := ft_c4_next( FtC4():New( 10, 20, 30, 40 ) )
   ? "c4:", c:r, c:g, c:b, c:a, c:ClassName()
   f2 := ft_f2_next( FtF2():New( 1.5, 2 ) )
   ? "f2:", f2:x, f2:y
   f4 := ft_f4_next( FtF4():New( 1, 2, 3, 4 ) )
   ? "f4:", f4:x, f4:y, f4:w, f4:h
   d2 := ft_d2_next( FtD2():New( 0.25, 0.5 ) )
   ? "d2:", d2:x, d2:y
   xif := ft_if_next( FtIF():New( -3, 1.5 ) )
   ? "if:", xif:a, xif:b
   ld := ft_ld_next( FtLD():New( 9000000000, 5 ) )
   ? "ld:", ld:a, ld:b
   i3 := ft_i3_next( FtI3():New( 7, 8 ) )
   ? "i3:", i3:a, i3:b, i3:c
   l3 := ft_l3_next( FtL3():New( 3000000, 4000000 ) )
   ? "l3:", l3:a, l3:b, l3:c
   b3 := ft_b3_next( FtB3():New( 100, 0, 27 ) )
   ? "b3:", b3:a, b3:b, b3:c
   f1 := ft_f1_next( FtF1():New( 1.5 ) )
   d1 := ft_d1_next( FtD1():New( 2 ) )
   big := ft_big_next( FtBig():New( { 1, 2, 3, 4, 5, 6, 7, 8, 9 } ) )
   ? "alone:", f1:x, d1:x, "72 bytes:", big:a[ 1 ], big:a[ 5 ], big:a[ 9 ]
   ld := ft_ld_late( 1, 2, 3, 4, 5, 6, FtLD():New( 100, 1 ) )
   d2 := ft_d2_late( 1, 2, 3, 4, 5, 6, 7, 8, FtD2():New( 0.5, 9 ) )
   ? "late:", ld:a, ld:b, d2:x, d2:y
   ? "mixed:", ft_mixed( 1, FtC4():New( 1, 2, 3, 4 ), 0.5, FtF2():New( 2, 3 ), FtL3():New( 10, 20, 30 ), ;
                         FtI3():New( 100, 200, 300 ) )
   i3 := ft_i3_std( FtI3():New( 1, 2, 3 ), 40 )
   ? "stdcall:", i3:a, i3:b, i3:c
   i3 := ft_i3_next( NIL )
   ? "nil:", i3:a, i3:b, i3:c
   BEGIN SEQUENCE WITH {| o | Break( o ) }
      ft_i3_next( FtL3():New( 1, 2, 3 ) )
   RECOVER USING e
      ? "other type:", e:subCode, e:operation
   END SEQUENCE
RETURN

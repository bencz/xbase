// Structures by value as each target's C convention passes and returns them (tests/CMakeLists.txt, ffi_byvalue_*):
// the records C conventions tell apart (bytes, floats alone, doubles, mixed, 12, 24 and 3 bytes, a FLOAT or a DOUBLE
// alone, 72 bytes, 4 bytes of a 3-byte structure and a byte; STDCALL's declaration, whose decorated name counts them),
// checked against the lowering clang gives the same C declarations.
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

STRUCTURE FtN4
   s AS FtB3
   d AS UINT8
ENDSTRUCTURE

EXTERN C FUNCTION c4( v AS FtC4 ) AS FtC4
EXTERN C FUNCTION f2( v AS FtF2 ) AS FtF2
EXTERN C FUNCTION f4( v AS FtF4 ) AS FtF4
EXTERN C FUNCTION d2( v AS FtD2 ) AS FtD2
EXTERN C FUNCTION xif( v AS FtIF ) AS FtIF
EXTERN C FUNCTION ld( v AS FtLD ) AS FtLD
EXTERN C FUNCTION i3( v AS FtI3 ) AS FtI3
EXTERN C FUNCTION l3( v AS FtL3 ) AS FtL3
EXTERN C FUNCTION b3( v AS FtB3 ) AS FtB3
EXTERN C FUNCTION f1( v AS FtF1 ) AS FtF1
EXTERN C FUNCTION d1( v AS FtD1 ) AS FtD1
EXTERN C FUNCTION big( v AS FtBig ) AS FtBig
EXTERN C FUNCTION n4( v AS FtN4 ) AS FtN4
EXTERN C FUNCTION std3( v AS FtI3, y AS INT32 ) AS FtI3 STDCALL

PROCEDURE Main()
   ? c4( FtC4():New() )
   ? f2( FtF2():New() )
   ? f4( FtF4():New() )
   ? d2( FtD2():New() )
   ? xif( FtIF():New() )
   ? ld( FtLD():New() )
   ? i3( FtI3():New() )
   ? l3( FtL3():New() )
   ? b3( FtB3():New() )
   ? f1( FtF1():New() )
   ? d1( FtD1():New() )
   ? big( FtBig():New() )
   ? std3( FtI3():New(), 1 )
   ? n4( FtN4():New() )
RETURN

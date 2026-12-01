// An `@` parameter past the 31st of a C function (the references a call passes are a mask of 31 positions).
EXTERN C FUNCTION Many( p1 AS INT, p2 AS INT, p3 AS INT, p4 AS INT, p5 AS INT, p6 AS INT, p7 AS INT, ;
   p8 AS INT, p9 AS INT, p10 AS INT, p11 AS INT, p12 AS INT, p13 AS INT, p14 AS INT, p15 AS INT, p16 AS INT, ;
   p17 AS INT, p18 AS INT, p19 AS INT, p20 AS INT, p21 AS INT, p22 AS INT, p23 AS INT, p24 AS INT, ;
   p25 AS INT, p26 AS INT, p27 AS INT, p28 AS INT, p29 AS INT, p30 AS INT, p31 AS INT, ;
   @p32 AS INT )

PROCEDURE Main()
   Many()
RETURN

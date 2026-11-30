// GETs of array elements, memory variables and long strings, as Clipper's (checked against CA-Clipper 5.3): ReadVar()
// (upper case, the subscripts as they were when the GET was made), the arguments of SET KEY blocks (the READ's caller
// and line), GetActive(), Down at the last GET, the characters of a string past its template kept, a Get's variables
// (name, type, colorSpec from SetColor(), subscript, block giving the array).
#define NL Chr( 10 )
MEMVAR mv
PROCEDURE Main()
   LOCAL GetList := {}, aArr := { "a1", { "b1", "b2" } }, i := 2, c := "abcdefgh", x := "x"
   PRIVATE mv := "m"
   CLS
   SetKey( Asc( "q" ), {| p, l, v | OutStd( "readvar", v, ReadVar(), p, l, ValType( GetActive() ), NL ) } )
   @ 1, 1 GET aArr[ 1 ]
   @ 2, 1 GET aArr[ i, 1 ]
   @ 3, 1 GET aArr[ 2 ][ 2 ]
   @ 4, 1 GET mv
   @ 5, 1 GET M->mv
   @ 6, 1 GET c PICTURE "XXX"
   i := 1
   KEYBOARD "q" + Chr( 13 ) + "q" + Chr( 13 ) + "q" + Chr( 13 ) + "q" + Chr( 13 ) + "q" + Chr( 13 ) + "Z" + Chr( 13 )
   READ
   OutStd( "values", aArr[ 1 ], aArr[ 2, 1 ], aArr[ 2, 2 ], mv, c, NL )
   OutStd( "names", NL )
   @ 7, 1 GET x
   @ 8, 1 GET c
   KEYBOARD Chr( 24 ) + Chr( 24 ) + Chr( 24 ) + "W" + Chr( 23 )
   READ
   OutStd( "down at last", x, c, LastKey(), NL )
   c := "abc"
   @ 9, 1 GET c
   OutStd( "get vars", GetList[ 1 ]:name, GetList[ 1 ]:type, GetList[ 1 ]:col, GetList[ 1 ]:row, ;
      ValType( GetList[ 1 ]:buffer ), GetList[ 1 ]:hasFocus, GetList[ 1 ]:colorSpec, ;
      ValType( GetList[ 1 ]:pos ), ValType( GetList[ 1 ]:subscript ), GetList[ 1 ]:picture, NL )
   GetList := {}
   @ 9, 1 GET aArr[ 2, 2 ]
   OutStd( "sub", Len( GetList[ 1 ]:subscript ), GetList[ 1 ]:subscript[ 1 ], GetList[ 1 ]:subscript[ 2 ], ;
      ValType( Eval( GetList[ 1 ]:block ) ), GetList[ 1 ]:varGet(), GetList[ 1 ]:name, NL )
RETURN

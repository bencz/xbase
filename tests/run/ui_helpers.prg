// Clipper 5.3's small screen, color and keyboard helpers, as Clipper's (checked against CA-Clipper 5.3): the pairs of a
// color string (GetPairPos, GetPairLen, GetClrPair, SetClrPair: the texts between commas, blanks kept, 0 counting as
// 1, none past the last), GetClrFore and GetClrBack (around the first "/"), _GetNumCol (the names of the colors 1 to
// 15, in any case), IsDefColor after SET COLOR, color.ch, _IsGraphic, NoSnow, SetPosBS (past the edge too), FKLabel
// and FKMax, SetTypeahead, Tone (a wait of a tick at least, no sound), ReadKey after each key that ends a READ (256
// more when Updated()).
#include "color.ch"
#include "inkey.ch"
#include "set.ch"
#define NL Chr( 10 )
PROCEDURE Main()
   LOCAL a := { "W/N,N/W,R/G", "", "W/N", ",N/W", "W/N,,,", "R+/G*,B/W", "N/W", "GR+/B", "BG", "/R", "I", ;
                "U+/BG*", "x/y", "W/N/R", "  R / G  , B", "rb+/n", "BR/N", "N+", "8", "w+", "Gr+" }
   LOCAL i, j, n, c, GetList := {}
   FOR i := 1 TO Len( a )
      OutStd( "[" + a[ i ] + "]", _GetNumCol( a[ i ] ), "[" + GetClrFore( a[ i ] ) + "]", ;
              "[" + GetClrBack( a[ i ] ) + "]", NL )
      FOR j := 0 TO 5
         OutStd( " ", j, "[" + GetClrPair( a[ i ], j ) + "]", GetPairLen( a[ i ], j ), GetPairPos( a[ i ], j ), ;
                 "[" + SetClrPair( a[ i ], j, "Z" ) + "]", NL )
      NEXT
   NEXT
   SetColor( "W/N,N/W,N,N,N/W" )
   OutStd( "def1", IsDefColor(), NL )
   SetColor( "W/N, N/W" )
   OutStd( "def2", IsDefColor(), NL )
   SetColor( "R/N" )
   OutStd( "def3", IsDefColor(), NL )
   SET COLOR TO
   OutStd( "def4", IsDefColor(), SetColor(), NL )
   OutStd( "clr", CLR_STANDARD, CLR_ENHANCED, CLR_BORDER, CLR_BACKGROUND, CLR_UNSELECTED, NL )
   OutStd( "gfx", _IsGraphic(), NL )
   OutStd( "snow", NoSnow(), NoSnow( .T. ), NoSnow(), NL )
   SetPos( 5, 78 )
   SetPosBS()
   OutStd( "bs", Row(), Col(), NL )
   SetPosBS()
   OutStd( "bs2", SetPosBS(), Row(), Col(), NL )
   OutStd( "fkmax", FKMax(), NL )
   c := ""
   FOR i := -1 TO 42
      c += "[" + FKLabel( i ) + "]"
   NEXT
   OutStd( c, NL )
   OutStd( "fk", FKLabel( 1.5 ), FKLabel( 40.5 ), NL )
   OutStd( "ta", SetTypeahead( 100 ), Set( _SET_TYPEAHEAD ), SetTypeahead(), Set( _SET_TYPEAHEAD, 70 ), ;
           SetTypeahead(), NL )
   n := Seconds()
   OutStd( "tone", Tone( 440, 4 ), NL )
   OutStd( "waited", Seconds() - n >= 0.2, NL )
   n := Seconds()
   Tone( 440, 0 )
   OutStd( "a tick", Seconds() - n >= 0.05, Seconds() - n < 0.2, NL )
   ReadExit( .T. )
   FOR i := 1 TO 10
      KEYBOARD { Chr( K_ENTER ), Chr( K_UP ), Chr( K_DOWN ), Chr( K_PGUP ), Chr( K_PGDN ), Chr( K_ESC ), ;
                 Chr( K_CTRL_W ), "zzz", "x" + Chr( K_UP ), "x" + Chr( K_ESC ) }[ i ]
      c := "abc"
      @ 10, 10 GET c
      READ
      OutStd( "readkey", i, LastKey(), ReadKey(), Updated(), NL )
   NEXT
   KEYBOARD Chr( K_TAB )
   Inkey()
   OutStd( "after key", LastKey(), ReadKey(), NL )
RETURN

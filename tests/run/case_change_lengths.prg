// Upper() and Lower() of every length around the multiples of eight (the bytes after the last one go one at a time
// or, six or more of a string of 8 bytes or more, as eight), in every codepage: each byte repeated, random bytes
// and letters, strings from literals, Left, SubStr, Right, a concatenation, a one-byte string, appends and views (a
// string appended to past 512 bytes). Checksums of the results, and the ones a line shows.
#include "set.ch"

STATIC s_n := 12345

PROCEDURE Main()
   LOCAL cp
   FOR EACH cp IN { "UTF8", "CP437", "CP850", "CP1252", "ISO8859-1" }
      Set( _SET_CODEPAGE, cp )
      ? cp, "bytes", EveryByte(), "random", RandomBytes(), "letters", RandomLetters()
      ? Shown()
   NEXT
   Set( _SET_CODEPAGE, "UTF8" )
   Literals()
   Views()
   RETURN

// each byte, 0 to 40 times
STATIC FUNCTION EveryByte()
   LOCAL b, n, s, sum := 0
   FOR b := 0 TO 255
      FOR n := 0 TO 40
         s := Replicate( Chr( b ), n )
         sum := Mix( Mix( sum, Upper( s ) ), Lower( s ) )
      NEXT
   NEXT
   RETURN sum

// random bytes, 0 to 40 of them, whole and through Left, SubStr, Right, a concatenation and a one-byte string
STATIC FUNCTION RandomBytes()
   LOCAL i, j, n, k, s, sum := 0
   FOR i := 1 TO 3000
      n := Rnd( 41 )
      s := ""
      FOR j := 1 TO n
         s += Chr( Rnd( 256 ) )
      NEXT
      k := Rnd( 41 )
      sum := Mix( Mix( sum, Upper( s ) ), Lower( s ) )
      sum := Mix( sum, Upper( Left( s, k ) ) )
      sum := Mix( sum, Lower( SubStr( s, k, Rnd( 24 ) ) ) )
      sum := Mix( sum, Upper( Right( s, Rnd( 24 ) ) ) )
      sum := Mix( sum, Lower( Left( s, k ) + "aZ" + Right( s, 3 ) ) )
      sum := Mix( sum, Upper( Chr( Rnd( 256 ) ) ) )
   NEXT
   RETURN sum

// letters of both cases, the bytes next to them and letters of two bytes
STATIC FUNCTION RandomLetters()
   LOCAL i, j, n, r, s, sum := 0
   FOR i := 1 TO 3000
      n := Rnd( 41 )
      s := ""
      FOR j := 1 TO n
         r := Rnd( 8 )
         s += IIf( r < 5, Chr( 64 + Rnd( 60 ) ), IIf( r == 5, "ç", IIf( r == 6, "Ω", "ß" ) ) )
      NEXT
      sum := Mix( Mix( sum, Upper( s ) ), Lower( s ) )
      sum := Mix( sum, Upper( Left( s, Rnd( 30 ) ) ) )
   NEXT
   RETURN sum

// 13, 14 and 15 bytes whose last ones are above 127, as the codepage reads them: the bytes of the result
STATIC FUNCTION Shown()
   LOCAL n, s, c := ""
   FOR n := 13 TO 15
      s := Left( "abcdefghijkl", n - 3 ) + Chr( 233 ) + "z" + Chr( 196 )
      c += IIf( n > 13, " ", "" ) + Bytes( Right( Upper( s ), 4 ) ) + " " + Bytes( Right( Lower( s ), 4 ) )
   NEXT
   RETURN c

// literals of every length up to 24, and parts of one
STATIC PROCEDURE Literals()
   LOCAL s, n, c := "aBcDeFgHiJkLmNoPqRsTuVwXyZ[`{@"
   FOR EACH s IN { "", "a", "aB", "aBc", "aBcD", "aBcDe", "aBcDeF", "aBcDeFg", "aBcDeFgH", "aBcDeFgHi", "aBcDeFgHiJ", ;
         "aBcDeFgHiJk", "aBcDeFgHiJkL", "aBcDeFgHiJkLm", "aBcDeFgHiJkLmN", "aBcDeFgHiJkLmNo", "aBcDeFgHiJkLmNoP", ;
         "aBcDeFgHiJkLmNoPq", "aBcDeFgHiJkLmNoPqR", "aBcDeFgHiJkLmNoPqRs", "aBcDeFgHiJkLmNoPqRsT", ;
         "aBcDeFgHiJkLmNoPqRsTu", "aBcDeFgHiJkLmNoPqRsTuV", "aBcDeFgHiJkLmNoPqRsTuVw", "aBcDeFgHiJkLmNoPqRsTuVwX" }
      ? Len( s ), Upper( s ) + "|" + Lower( s ) + "|"
   NEXT
   FOR n := 12 TO 30
      ? n, Upper( SubStr( c, 31 - n ) ) + "|" + Lower( Right( c, n ) ) + "|"
   NEXT
   RETURN

// a string appended to, in place and then as views: every length from 500 to 530 and some up to 700
STATIC PROCEDURE Views()
   LOCAL a := { "" }, i, s, sum := 0
   FOR i := 1 TO 700
      a[ 1 ] += Chr( IIf( i % 31 == 0, 200 + i % 50, 65 + i % 58 ) )
      IF ( i >= 500 .AND. i <= 530 ) .OR. i % 97 == 0 .OR. i > 690
         s := a[ 1 ]
         sum := Mix( Mix( sum, Upper( s ) ), Lower( Upper( s ) ) )
         IF i % 8 >= 5 .AND. i < 530
            ? i, Bytes( Right( Upper( s ), 9 ) ), Bytes( Right( Lower( s ), 9 ) )
         ENDIF
      ENDIF
   NEXT
   ? "views", sum, Len( a[ 1 ] ), Bytes( Right( Upper( a[ 1 ] ), 12 ) )
   RETURN

STATIC FUNCTION Bytes( s )
   LOCAL i, c := ""
   FOR i := 1 TO Len( s )
      c += IIf( i > 1, ",", "" ) + LTrim( Str( Asc( SubStr( s, i, 1 ) ) ) )
   NEXT
   RETURN c

STATIC FUNCTION Rnd( n )
   s_n := ( s_n * 16807 ) % 2147483647
   RETURN s_n % n

STATIC FUNCTION Mix( sum, s )
   LOCAL i
   sum := ( sum * 31 + Len( s ) ) % 1000000007
   FOR i := 1 TO Len( s )
      sum := ( sum * 257 + Asc( SubStr( s, i, 1 ) ) ) % 1000000007
   NEXT
   RETURN sum

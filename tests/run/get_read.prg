// READ, as Clipper's (checked against CA-Clipper 5.3): @ SAY ... GET, the moves between GETs (Down, Up, Enter), a
// VALID that keeps the cursor in its GET (a number cleared again), a WHEN that passes a GET over, RANGE, SET
// DELIMITERS, the colors of the GETs after the READ (the unselected pair), PgDn and Ctrl+W, Up at the first GET (READ
// SAVE keeps GetList) and with ReadExit(), SET CONFIRM, ReadInsert() and the scoreboard's "Ins"; WHEN.
#define NL Chr( 10 )
#define K_UP 5
#define K_DOWN 24
#define K_CTRL_W 23
#define K_PGDN 3
#define K_ESC 27
#define K_ENTER 13
MEMVAR a, b, c
PROCEDURE Main()
   LOCAL GetList := {}, x, y, z, n
   PRIVATE a := "aa  ", b := 5, c := "cc"
   CLS
   SetColor( "W/N,N/W,,,W+/B" )
   @ 2, 2 SAY "First" GET a
   @ 3, 2 SAY "Second" GET b PICTURE "99" VALID b < 50
   @ 4, 2 GET c WHEN b > 10
   KEYBOARD Chr( K_DOWN ) + "60" + "7" + Chr( K_UP ) + Chr( K_UP ) + "X" + Chr( K_ENTER ) + "12" + Chr( K_ENTER )
   OutStd( "before read", Row(), Col(), NL )
   READ
   OutStd( "r1", a, b, c, LastKey(), Updated(), Row(), Col(), NL )
   Dump( 0, 6 )
   SET DELIMITERS ON
   SET DELIMITERS TO "[]"
   x := "xx"
   y := 3
   @ 7, 2 SAY "D" GET x
   @ 8, 2 GET y PICTURE "999" RANGE 1, 10
   SET DELIMITERS OFF
   KEYBOARD Chr( K_ENTER ) + "50" + Chr( K_ENTER ) + "5" + Chr( K_ENTER )
   READ
   OutStd( "r2", x, y, LastKey(), Row(), Col(), NL )
   Dump( 0, 9 )
   z := "zz"
   @ 10, 2 GET z
   @ 11, 2 GET n
   KEYBOARD Chr( K_PGDN )
   READ
   OutStd( "pgdn", z, LastKey(), Updated(), NL )
   x := "q"
   y := 1
   @ 12, 2 GET x
   @ 13, 2 GET y
   KEYBOARD "r" + Chr( K_CTRL_W )
   READ
   OutStd( "ctrlw", x, y, LastKey(), NL )
   CLS
   x := "q"
   y := 1
   @ 12, 2 GET x
   @ 13, 2 GET y
   KEYBOARD Chr( K_UP ) + "w" + Chr( K_CTRL_W )
   READ SAVE
   OutStd( "up first", LastKey(), Len( GetList ), NL )
   ReadExit( .T. )
   KEYBOARD Chr( K_UP )
   READ
   OutStd( "up exit", LastKey(), Len( GetList ), ReadExit( .F. ), NL )
   SET CONFIRM ON
   x := "  "
   @ 14, 2 GET x
   KEYBOARD "abc" + Chr( K_ENTER )
   READ
   OutStd( "confirm", x, LastKey(), NL )
   SET CONFIRM OFF
   OutStd( "readinsert", ReadInsert(), ReadInsert( .T. ), ReadInsert(), NL )
   x := "abc"
   @ 15, 2 GET x
   KEYBOARD "Z" + Chr( K_ENTER )
   READ
   OutStd( "ins", x, ReadInsert( .F. ), NL )
   Dump( 0, 1 )
   Whens()
RETURN

// WHEN: a GET whose WHEN is .F. passed over going down and going up; past the first GET back to the GET read; no GET
// to read at all: the READ ends.
PROCEDURE Whens()
   LOCAL GetList := {}, p := "p ", q := "q ", r := "r ", lOk := .F.
   CLS
   @ 1, 1 GET p
   @ 2, 1 GET q WHEN lOk
   @ 3, 1 GET r
   KEYBOARD "A" + Chr( 13 ) + "C" + Chr( 5 ) + "B" + Chr( 24 ) + Chr( 24 ) + "D" + Chr( 13 )
   READ
   OutStd( "when", p, q, r, LastKey(), NL )
   @ 1, 1 GET p WHEN .F.
   @ 2, 1 GET q
   KEYBOARD Chr( 5 ) + "E" + Chr( 13 )
   READ
   OutStd( "when first", p, q, LastKey(), NL )
   @ 1, 1 GET p WHEN .F.
   @ 2, 1 GET q WHEN .F.
   READ
   OutStd( "when none", p, q, LastKey(), NL )
RETURN

PROCEDURE Dump( nFrom, nTo )
   LOCAL r, s, t, i, at
   FOR r := nFrom TO nTo
      s := SaveScreen( r, 0, r, 79 )
      t := ""
      at := ""
      FOR i := 1 TO 160 STEP 2
         t += IIf( Asc( SubStr( s, i, 1 ) ) < 32, "^", SubStr( s, i, 1 ) )
         at += Hx( Asc( SubStr( s, i + 1, 1 ) ) )
      NEXT
      OutStd( Str( r, 2 ) + "|" + RTrim( t ), NL )
      OutStd( "  " + "|" + Left( at, 50 ), NL )
   NEXT
RETURN

FUNCTION Hx( n )
RETURN SubStr( "0123456789ABCDEF", Int( n / 16 ) + 1, 1 ) + SubStr( "0123456789ABCDEF", n % 16 + 1, 1 )

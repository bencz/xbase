// @ ... PROMPT and MENU TO, as Clipper's (checked against CA-Clipper 5.3, screen by screen): the prompts in the
// standard color and the one selected in the enhanced color (the standard one with SET INTENSITY OFF, the cursor
// showing), the first one the variable's value names (none, out of range), the messages (SET MESSAGE, CENTER, the one
// before blanked, cut at the screen's edge, none with SET MESSAGE TO), the keys (Up, Down, Left, Right, SET WRAP, Home,
// End, PgUp, PgDn, Enter, Esc, a prompt's first character past its blanks in any case), MENU TO with no prompts, a
// variable that does not exist (made PRIVATE), and a SET KEY block during the menu (its arguments, ReadVar(), a menu
// of its own, the variable holding the selected prompt and changed by it, a READ in it); ReadVar() after it, and
// after a READ that follows; the cursor after it.
#define NL Chr( 10 )
MEMVAR nNew, nPriv, nSel, nNext
PROCEDURE Main()
   LOCAL n := 2, m := "x", GetList := {}, x := "a"
   SetColor( "W/N,N/W,,,GR+/B" )
   CLS
   @ 22, 0 SAY Replicate( "#", 80 )
   SET MESSAGE TO 22 CENTER
   @ 2, 5 PROMPT "First" MESSAGE "msg one"
   @ 3, 5 PROMPT " 2nd item" MESSAGE "the second message is longer"
   @ 4, 5 PROMPT "third"
   @ 4, 20 PROMPT "Fourth" MESSAGE "m4"
   Out( "after prompts" )
   MENU TO n
   Out( "m1", n )
   SET MESSAGE TO 23
   @ 2, 5 PROMPT "First" MESSAGE "msg one"
   @ 3, 5 PROMPT " 2nd item" MESSAGE "the second message is longer"
   @ 4, 5 PROMPT "third"
   MENU TO m
   Out( "m2", m )
   SET WRAP ON
   @ 6, 5 PROMPT "Alpha"
   @ 7, 5 PROMPT "beta"
   @ 8, 5 PROMPT "Bravo"
   n := 9
   MENU TO n
   Out( "m3", n )
   @ 6, 5 PROMPT "Alpha"
   @ 7, 5 PROMPT "beta"
   @ 8, 5 PROMPT "Bravo"
   n := 3
   MENU TO n
   Out( "m4", n )
   @ 6, 5 PROMPT "Alpha"
   @ 7, 5 PROMPT "beta"
   MENU TO nNew
   Out( "m5", nNew )
   MENU TO n
   Out( "m6", n )
   CLS
   n := 1
   @ 2, 5 PROMPT "one"
   @ 3, 5 PROMPT "a2"
   @ 4, 5 PROMPT "  three"
   MENU TO n
   Out( "w1", n )
   n := 1
   @ 2, 5 PROMPT "one"
   @ 3, 5 PROMPT "a2"
   @ 4, 5 PROMPT "  three"
   MENU TO n
   Out( "w2", n )
   n := 1
   @ 2, 5 PROMPT "one"
   @ 3, 5 PROMPT "a2"
   @ 4, 5 PROMPT "  three"
   MENU TO n
   Out( "w3", n )
   SET WRAP OFF
   n := 1
   @ 2, 5 PROMPT "one"
   @ 3, 5 PROMPT "a2"
   @ 4, 5 PROMPT "  three"
   MENU TO n
   Out( "w4", n )
   SET INTENSITY OFF
   n := 2
   @ 2, 5 PROMPT "one"
   @ 3, 5 PROMPT "a2"
   MENU TO n
   Out( "w5", n )
   SET INTENSITY ON
   SET MESSAGE TO 20
   n := 0
   @ 2, 5 PROMPT "one" MESSAGE Replicate( "z", 90 )
   @ 3, 5 PROMPT "a2" MESSAGE "short"
   MENU TO n
   Out( "w6", n )
   n := 1
   @ 2, 5 PROMPT "  three"
   @ 3, 5 PROMPT "Two"
   MENU TO n
   Out( "w7", n )
   CLS
   SetKey( -1, {| p, l, v | Inner( p, l, v ) } )
   n := 1
   @ 2, 5 PROMPT "one" MESSAGE "first msg"
   @ 3, 5 PROMPT "two" MESSAGE "second msg"
   MENU TO n
   Out( "s1", n )
   @ 2, 5 PROMPT "one"
   @ 3, 5 PROMPT "two"
   MENU TO nPriv
   Out( "s2", nPriv, Type( "nPriv" ) )
   SET MESSAGE TO
   n := 1
   @ 2, 5 PROMPT "one" MESSAGE "first msg"
   @ 3, 5 PROMPT "two"
   MENU TO n
   Out( "s3", n )
   Out( "after menu", ReadVar() )
   @ 6, 5 GET x
   READ
   Out( "after read", ReadVar() )
   CLS
   SetKey( -1, {|| Change() } )
   PUBLIC nSel := 1, nNext := 3
   @ 2, 5 PROMPT "one"
   @ 3, 5 PROMPT "two"
   @ 4, 5 PROMPT "three"
   MENU TO nSel
   Out( "v1", nSel )
   nNext := 9
   @ 2, 5 PROMPT "one"
   @ 3, 5 PROMPT "two"
   @ 4, 5 PROMPT "three"
   MENU TO nSel
   Out( "v2", nSel )
   nNext := 0
   @ 2, 5 PROMPT "one"
   @ 3, 5 PROMPT "two"
   @ 4, 5 PROMPT "three"
   MENU TO nSel
   Out( "v3", nSel )
   nNext := "x"
   @ 2, 5 PROMPT "one"
   @ 3, 5 PROMPT "two"
   @ 4, 5 PROMPT "three"
   MENU TO nSel
   Out( "v4", nSel )
   SetKey( -1, {|| InnerRead() } )
   @ 2, 5 PROMPT "one"
   @ 3, 5 PROMPT "two"
   MENU TO nSel
   Out( "v5", nSel, ReadVar() )
RETURN

// A SET KEY block of a menu: the variable and its name, then the variable changed.
STATIC PROCEDURE Change()
   Out( "change", nSel, ReadVar() )
   nSel := nNext
RETURN

// A READ in a SET KEY block of a menu: ReadVar() the GET's in it, the menu's after it.
STATIC PROCEDURE InnerRead()
   LOCAL GetList := {}, y := "b"
   @ 8, 5 GET y VALID Out( "valid", ReadVar() ) == NIL
   READ
   Out( "inner read", ReadVar() )
RETURN

STATIC PROCEDURE Inner( p, l, v )
   LOCAL k := 1
   Out( "key " + p + Str( l ) + " [" + v + "] [" + ReadVar() + "]" )
   @ 10, 40 PROMPT "inner1"
   @ 11, 40 PROMPT "inner2" MESSAGE "inner msg"
   MENU TO k
   Out( "inner", k, ReadVar() )
RETURN

STATIC PROCEDURE Out( c, x, y )
   OutStd( c, x, y, Row(), Col(), NL )
RETURN

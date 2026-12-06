// AChoice(), as Clipper's (checked against CA-Clipper 5.3, screen by screen): the items in the window (cut to its
// width, the rows past the last item left as they were, the list ending at an empty string or one that is no string),
// the colors (standard, enhanced, unselected), what can be chosen (an array of logicals and macros, shorter than the
// items, a logical for all), the first item and the window's row, the keys (Up, Down, PgUp, PgDn, Home, End, Ctrl+Home,
// Ctrl+End, Ctrl+PgUp, Ctrl+PgDn, a first letter, Enter, Esc, Left, Right) and how the window moves with them, past the
// first and the last item that can be chosen, no item that can be, an empty array, a SET KEY block (its arguments and
// the cursor), and the cursor and its shape after it. The screen is shown each time a menu asks for a key.
#include "inkey.ch"
#define NL Chr( 10 )
PROCEDURE Main()
   LOCAL a := { "One", "Two", "-------", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten" }
   LOCAL l := { .T., .T., .F., .T., .T., "1==2", .T., .T., .T., .T., .F. }
   LOCAL b := { "A1", "B2", "C3", "D4", "E5", "F6", "G7", "H8", "I9", "J10", "K11", "L12" }
   LOCAL lb := { .F., .F., .T., .T., .F., .T., .T., .T., .T., .F., .F., .F. }
   LOCAL lc := { .F., .F., .F., .F., .F., .F., .T., .T., .F., .T., .F., .T. }
   SetColor( "W/N,N/W,,,GR+/B" )
   CLS
   @ 4, 9 TO 9, 21
   Pick( "a1", {|| AChoice( 5, 10, 8, 20, a, l ) } )
   Pick( "a2", {|| AChoice( 5, 10, 8, 20, a, l ) } )
   Pick( "a3", {|| AChoice( 5, 10, 8, 20, a, l, , 9 ) } )
   Pick( "a4", {|| AChoice( 5, 10, 8, 20, a, l, , 5, 2 ) } )
   Pick( "a5", {|| AChoice( 5, 10, 8, 20, a ) } )
   Pick( "a6", {|| AChoice( 5, 10, 8, 20, a, .F. ) } )
   Pick( "a7", {|| AChoice( 5, 10, 8, 14, a, .T., , 3 ) } )
   Pick( "a8", {|| AChoice( 5, 10, 8, 20, { "abc", "Bcd", "xyz", "", "after" } ) } )
   Pick( "a9", {|| AChoice( 5, 10, 8, 20, { "abc", "Bcd", "xyz", "acd", "ab" } ) } )
   Pick( "p1", {|| AChoice( 5, 10, 8, 20, a, l, , 8 ) } )
   Pick( "p2", {|| AChoice( 5, 10, 8, 20, a, l, , 2 ) } )
   Pick( "p3", {|| AChoice( 5, 10, 8, 20, a, l, , 10 ) } )
   CLS
   @ 4, 9 TO 15, 21
   Pick( "p4", {|| AChoice( 5, 10, 14, 20, a, l ) } )
   Pick( "w1", {|| AChoice( 5, 10, 14, 20, { "a1", "b2", "c3" } ) } )
   Pick( "w2", {|| AChoice( 5, 10, 14, 20, { "a1", "b2", "c3" } ) } )
   CLS
   @ 4, 9 TO 9, 21
   Pick( "f1", {|| AChoice( 5, 10, 8, 20, { " apple", "banana", "Apple", " bob" } ) } )
   Pick( "i1", {|| AChoice( 5, 10, 8, 20, a, l, , 0 ) } )
   Pick( "i2", {|| AChoice( 5, 10, 8, 20, a, l, , 20 ) } )
   Pick( "i3", {|| AChoice( 5, 10, 8, 20, a, l, , 3 ) } )
   Pick( "i4", {|| AChoice( 5, 10, 8, 20, a, l, , 2, 10 ) } )
   Pick( "i5", {|| AChoice( 5, 10, 8, 20, a, l, , 10, 0 ) } )
   Pick( "e1", {|| AChoice( 5, 10, 8, 20, a, { .T., "", .T., "", "1==1", .F., " " } ) } )
   Pick( "d1", {|| AChoice( 5, 10, 8, 20, b, lb ) } )
   Pick( "d2", {|| AChoice( 5, 10, 8, 20, b, lb, , 1 ) } )
   Pick( "d3", {|| AChoice( 5, 10, 8, 20, b, lb, , 5 ) } )
   Pick( "d4", {|| AChoice( 5, 10, 8, 20, b, lb, , 11 ) } )
   Pick( "d5", {|| AChoice( 5, 10, 8, 20, b, lb, , 30 ) } )
   Pick( "d6", {|| AChoice( 5, 10, 8, 20, b, { .T., .T., .T., .T., .F., .T. }, , 2, 1 ) } )
   Pick( "n1", {|| AChoice( 5, 10, 8, 20, { "a", "b", 5, "c" } ) } )
   Pick( "s1", {|| AChoice( 5, 10, 8, 20, b, lc ) } )
   Pick( "s2", {|| AChoice( 5, 10, 8, 20, b, lc, , 8 ) } )
   Pick( "s5", {|| AChoice( 5, 10, 8, 20, b, .T., , 4 ) } )
   Pick( "t1", {|| AChoice( 5, 10, 8, 20, b, { .F., .T., .F., .F., .F., .F., .F., .F., .F., .F., .F., .F. } ) } )
   Pick( "t2", {|| AChoice( 5, 10, 8, 20, b, { .F., .F., .F., .F., .F., .T., .F., .F., .F., .F., .F., .F. } ) } )
   Pick( "t3", {|| AChoice( 5, 10, 8, 20, b, { .F., .F., .F., .F., .F., .T., .T., .F., .F., .F., .F., .F. } ) } )
   Pick( "t4", {|| AChoice( 5, 10, 8, 20, b, { .F., .T., .T., .T., .F. }, , 4, 3 ) } )
   Pick( "x1", {|| AChoice( 5, 10, 8, 20, b ) } )
   Pick( "x2", {|| AChoice( 5, 10, 8, 20, {} ) } )
   SetKey( 11, {| p, n, v | OutStd( "key", p, n, "[" + v + "]", Row(), Col(), SetCursor(), "[" + ReadVar() + "]", ;
                                    NL ), ;
                                  DispOutAt( 6, 10, "XXXXXXXXXXXXXXXXXXXXX" ) } )
   OutStd( "k1", AChoice( 5, 10, 8, 20, b ), Row(), Col(), SetCursor(), NL )
RETURN

// The menu run: its result, the cursor and its shape after it, and the screen.
STATIC PROCEDURE Pick( cName, bMenu )
   LOCAL n := Eval( bMenu )
   OutStd( cName, n, Row(), Col(), SetCursor(), NL )
   __ScreenDump()
RETURN

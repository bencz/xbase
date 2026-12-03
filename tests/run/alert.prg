// Alert(), as Clipper's (checked against CA-Clipper 5.3, screen by screen): the box's size and place, the message's
// lines (";", the wrap of a long one), the options and their keys (Left, Right, Tab, Shift+Tab, Enter, Space, Esc, an
// option's first letter in any case), the colors (W+/R and W+/B; a color given and it turned over), what is given
// back, and the screen, the cursor and the colors as they were after it. Then what xbase does where Clipper fails:
// more than four options, options wider than the box, a word wider than the box, options that are no text, more lines
// than the screen, more options than the screen holds (cut shorter, then left out), a screen narrower than the box.
#define NL Chr( 10 )
PROCEDURE Main()
   LOCAL n
   SetColor( "W/N" )
   CLS
   @ 2, 2 SAY "background"
   SetPos( 4, 7 )
   Out( "save", Alert( "File has changed...;second line", { "Save", "Don't Save", "Continue" } ) )
   Out( "hello", Alert( "Hello" ) )
   Out( "long", Alert( "A message that is quite long, longer than sixty characters for sure, to see the wrap of it" ) )
   Out( "pick", Alert( "Pick", { "Alpha", "beta", "Bravo", "gamma" } ) )
   Out( "case", Alert( "Case", { "beta", "Bravo" } ) )
   Out( "esc", Alert( "Esc;;three", { "One", "Two" } ) )
   Out( "colored", Alert( "Colored", { "X", "Y" }, "GR+/B" ) )
   Out( "two colors", Alert( "Two colors", { "X", "Y" }, "GR+/B,W/R" ) )
   Out( "number", Alert( 123 ) )
   Out( "empty", Alert( "" ) )
   Out( "no options", Alert( "Empty opts", {} ) )
   Out( "round", Alert( "Wrap", { "A", "B", "C" } ) )
   Out( "space", Alert( "Space", { "One", "Two", "Three" } ) )
   Out( "keys", Alert( "Keys", { "One", "Two", "Three" } ) )
   Out( "shift", Alert( "Shift", { "One", "Two", "Three" } ) )
   Out( "first", Alert( "Hot2", { "One", "Two", "two" } ) )
   Out( "none", Alert( "Hot3", { "One", "Two", "Three" } ) )
   Out( "57", Alert( "d1" + Replicate( "a", 48 ) + " " + Replicate( "b", 6 ) ) )
   Out( "58", Alert( "d2" + Replicate( "a", 48 ) + " " + Replicate( "b", 7 ) ) )
   Out( "lines", Alert( "d3" + Replicate( "a", 40 ) + " " + Replicate( "b", 6 ) + ";x;y" ) )
   Out( "blank", Alert( "d4 ab ;cd" ) )
   Out( "wrap", Alert( "d5;" + Replicate( "a", 30 ) + " " + Replicate( "b", 30 ), { "Yes", "No" } ) )
   Out( "k45", Alert( "k45" + Replicate( "a", 42 ) + " " + Replicate( "b", 25 ) + " c" ) )
   Out( "five", Alert( "Five", { "A1", "B2", "C3", "D4", "E5" } ) )
   Out( "wide", Alert( "Wide", { Replicate( "w", 30 ), Replicate( "v", 30 ), Replicate( "t", 30 ), "u" } ) )
   Out( "word", Alert( Replicate( "x", 100 ) + ";short" ) )
   Out( "mixed", Alert( "Mixed", { "Aa", 12, "Cc" } ) )
   Out( "tall", Alert( "1;2;3;4;5;6;7;8;9;10;11;12;13;14;15;16;17;18;19;20;21;22;23;24;25" ) )
   Out( "many", Alert( "Many", Many( 60 ) ) )
   Out( "too many", Alert( "Too many", Many( 400 ) ) )
   Out( "small", SetMode( 6, 3 ), Alert( "Hello world", { "Yes", "No" } ), MaxRow(), MaxCol() )
   SetMode( 25, 80 )
RETURN

// n options of 38 characters.
STATIC FUNCTION Many( n )
   LOCAL a := {}, i
   FOR i := 1 TO n
      AAdd( a, "Option" + StrZero( i, 3 ) + Replicate( "-", 29 ) )
   NEXT
RETURN a

STATIC PROCEDURE Out( cCase, n, x, y, z )
   OutStd( cCase, n, Row(), Col(), SetColor(), SetCursor(), x, y, z, NL )
RETURN

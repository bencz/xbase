// Unsigned literals (42U, 0xFFu) are one token each: a #define and a rule pass them on whole, a U after a
// fraction or inside a name is none.
#define BIG 18446744073709551615U
#xtranslate TWICE( <x> ) => ( <x> + <x> )
PROCEDURE Main()
   ? BIG, 0xFFu, TWICE( 7U ), 42U+1u, 1.5 U, x42U
RETURN

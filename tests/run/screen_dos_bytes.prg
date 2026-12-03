// Under UTF-8 (the default codepage) a text that is not UTF-8 shows its bytes as CP437's characters, as Clipper
// programs write the frames' characters (Chr( 196 )): @ SAY, DispOut, DispOutAt, DispBox and ? alike, the whole text
// (UTF-8 characters in it too); a text that is UTF-8 shows as UTF-8 (Chr( 195 ) + Chr( 179 ) is "ó"), and so does a
// UTF-8 character ? writes in two parts; a byte ? ends with, joined with the next text's, shows in CP437 with it. Under
// a single-byte codepage, the bytes are its own. A byte held at a text's end shows when no text finishes it: with the
// next text, before another output on the screen, at the program's end.
#define NL Chr( 10 )
PROCEDURE Main()
   LOCAL i
   CLS
   @ 0, 0 SAY Chr( 205 ) + Chr( 209 ) + Chr( 205 ) + " " + Chr( 179 ) + " " + Chr( 196 )
   DispOutAt( 1, 0, Chr( 179 ) )
   SetPos( 2, 0 )
   DispOut( "a" + Chr( 219 ) + "b" )
   @ 3, 0 SAY Chr( 195 ) + Chr( 179 )
   @ 4, 0 SAY "ação " + Chr( 196 )
   DispBox( 5, 0, 7, 4, Chr( 201 ) + Chr( 205 ) + Chr( 187 ) + Chr( 186 ) + Chr( 188 ) + Chr( 205 ) + Chr( 200 ) + ;
                        Chr( 186 ) )
   SetPos( 8, 0 )
   ?? Chr( 176 ) + Chr( 177 ) + Chr( 178 )
   ?
   ?? "a" + Chr( 195 )
   ?? Chr( 167 ) + "b"
   ?
   ?? Chr( 196 )
   ?? Chr( 196 )
   OutStd( "codepage", Set( 201 ), NL )
   SET CODEPAGE TO CP850
   @ 12, 0 SAY Chr( 196 ) + Chr( 135 )
   SET CODEPAGE TO UTF8
   SetPos( 13, 0 )
   FOR i := 1 TO 5
      ?? Chr( 196 )
   NEXT
   ? "x"
   SetPos( 15, 0 )
   ?? "ab" + Chr( 205 )
   @ 16, 0 SAY "said"
   ? "next"
   SetPos( 19, 0 )
   ?? "end" + Chr( 196 )
RETURN

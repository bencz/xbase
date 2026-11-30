// A program that writes through the console only stays in line mode in a pseudo-terminal (vt_lines.script): its text
// goes to the terminal as it writes it, after the shell's lines (no screen taken, the terminal's wrap kept), a prompt
// without a new line shows before the keys are read, ACCEPT echoes and takes back with Backspace (the character
// blanked; at the right edge, where the terminal's cursor waits on the last column, and back over a line's start,
// the same cells as the model's), WAIT takes one key, a single-byte codepage's text shows as UTF-8, and the terminal's
// input is raw from the first key read until the program ends.
PROCEDURE Main()
   LOCAL c, w

   ? "first line"
   ? "second line"
   ACCEPT "name: " TO c
   ? "hello", c
   WAIT "press a key" TO w
   ? "key", w
   ACCEPT "1234567890123456789012345" TO c
   ? "taken", c
   SET CODEPAGE TO CP850
   ? "a" + Chr( 130 ) + "b"
   ?? "no new line"
RETURN

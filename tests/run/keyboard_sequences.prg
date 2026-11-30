// A terminal's escape sequences in the standard input (keyboard_sequences.in), each group of keys ended by "|" and the
// whole by "!": the cursor keys (CSI and SS3 forms, VT220's numbers and rxvt's Home and End), with Shift, Ctrl, Alt
// and Meta (a modifier parameter: Alt before Ctrl before Shift); the function keys F1 to F12 (SS3, VT220, the Linux
// console's) alone and with modifiers, Shift+Tab; keys named by their codes (CSI u, xterm's CSI 27 ; m ; code ~): Alt
// with letters, digits, "=", Enter, Tab, Backspace and Escape, Ctrl with letters, Enter and Tab, a character past
// ASCII as its UTF-8 bytes; Escape and a byte from a stream as both keys; sequences of no key dropped whole (an unknown
// final byte, a private one, too many parameters, one longer than any key's, an intermediate byte); a control byte
// that cuts a sequence short (a CSI's, an SS3's, the Linux console's F-key's: an Escape starting the next; DEL dropped
// with it as a key of its own); bracketed paste (its line ends as Enter, an Escape in it dropped, a sequence in it as
// text); an Escape that ends the input as K_ESC.
#define NL Chr( 10 )

PROCEDURE Main()
   LOCAL n, c := ""

   DO WHILE ( n := Inkey( 0 ) ) != Asc( "!" )
      IF n == Asc( "|" )
         OutStd( c + NL )
         c := ""
      ELSE
         c += " " + LTrim( Str( n ) )
      ENDIF
   ENDDO
   OutStd( "end", Inkey( 1 ), Inkey( 0.2 ), NL )
RETURN

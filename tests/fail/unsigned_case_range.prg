// A CASE value past 2^63 - 1: SWITCH compares integers.
PROCEDURE Main()
   LOCAL n := 1
   SWITCH n
   CASE 9223372036854775808U
      ? "big"
   ENDSWITCH
RETURN

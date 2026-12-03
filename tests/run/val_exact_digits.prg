// Val() of decimals with up to 15 digits and 22 decimals divides the digits by an exact power of ten (one correctly
// rounded division); every such text must give strtod's double, which the macro compiler's literal gives (&c): texts
// of 1 to 17 digits (past 15 strtod again), the point anywhere, signs, leading zeros.
PROCEDURE Main()
   LOCAL nSeed := 12345, n, k, nDigits, nPoint, c, nDiff := 0, nTried := 0
   FOR n := 1 TO 20000
      nSeed := ( nSeed * 1103515245 + 12345 ) % 2147483648
      nDigits := nSeed % 17 + 1
      nSeed := ( nSeed * 1103515245 + 12345 ) % 2147483648
      nPoint := nSeed % ( nDigits + 1 )
      c := IIf( nSeed % 3 == 0, "-", "" )
      FOR k := 1 TO nDigits
         nSeed := ( nSeed * 1103515245 + 12345 ) % 2147483648
         IF k == nPoint + 1 .AND. nPoint > 0
            c += "."
         ENDIF
         c += Chr( 48 + nSeed % 10 )
      NEXT
      IF nPoint == 0
         c := "0." + StrTran( c, "-", "" )
      ENDIF
      nTried++
      IF !( Val( c ) == &c )
         nDiff++
         IF nDiff <= 5
            OutStd( "differs:", c, Chr( 10 ) )
         ENDIF
      ENDIF
   NEXT
   OutStd( nTried, "texts,", nDiff, "differ", Chr( 10 ) )
   OutStd( Val( "0.1" ) == 0.1, Val( "123456789012.345" ) == 123456789012.345, Val( "-0.000000000000000000001" ), ;
           Val( "9007199254740993.5" ), Chr( 10 ) )
RETURN

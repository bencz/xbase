/*
 * FUNCS.PRG
 * Separate module with the test "framework" and utility routines.
 * Compile: CLIPPER FUNCS /N /W /ES2 /M
 *
 * Exercises: module STATICs, public functions, recursion, passing by
 * reference, PCOUNT(), PARAMETERS (old style), code blocks with
 * "detached" variables, low-level I/O and string handling.
 *
 * NOTE: in Clipper only the first 10 characters of an identifier
 * are significant. Every name here has at most 10 characters.
 */

#include "common.ch"
#include "fileio.ch"
#include "CLIPTEST.CH"

// Module STATIC variables (visible only in this .PRG)
STATIC snOk      := 0
STATIC snFail    := 0
STATIC snSeed    := SEED
STATIC snLog     := -1
STATIC scSection := ""
STATIC saFails   := {}
STATIC slStd     := .F.

// Variables created by PARAMETERS (avoids a warning with /W)
MEMVAR pA, pB

/* =====================================================================
 * Test framework
 * ===================================================================== */

FUNCTION ResetTests()
   snOk      := 0
   snFail    := 0
   scSection := ""
   saFails   := {}
   RETURN NIL

FUNCTION NumOk()
   RETURN snOk

FUNCTION NumFail()
   RETURN snFail

FUNCTION FailList()
   RETURN ACLONE( saFails )

FUNCTION StartLog( cFile )
   DEFAULT cFile TO "CLIPTEST.LOG"
   StopLog()
   snLog := FCREATE( cFile, FC_NORMAL )
   RETURN ( snLog != -1 )

FUNCTION StopLog()
   IF snLog != -1
      FCLOSE( snLog )
      snLog := -1
   ENDIF
   RETURN NIL

FUNCTION WriteLog( cText )
   IF snLog != -1
      FWRITE( snLog, cText + CRLF )
   ENDIF
   RETURN NIL

FUNCTION ToStdOut( lStd )
   slStd := lStd
   RETURN NIL

FUNCTION ShowLine( cText )
   IF slStd
      OUTSTD( cText + CRLF )      // DOS standard output (can be redirected)
   ELSE
      QOUT( cText )               // Clipper console
   ENDIF
   WriteLog( cText )
   RETURN NIL

FUNCTION StartSect( cTitle )
   scSection := cTitle
   ShowLine( "" )
   ShowLine( "=== " + cTitle + " " + ;
             REPLICATE( "=", MAX( 3, 70 - LEN( cTitle ) ) ) )
   RETURN NIL

FUNCTION Verify( lCond, cMsg, cExpr )
   LOCAL cLine
   IF VALTYPE( lCond ) != "L"
      cMsg  := cMsg + " [result is not logical: " + VALTYPE( lCond ) + "]"
      lCond := .F.
   ENDIF
   IF lCond
      snOk++
      cLine := "  [ OK  ] " + cMsg
   ELSE
      snFail++
      cLine := "  [FAIL ] " + cMsg + "  ->  " + cExpr
      AADD( saFails, scSection + ": " + cMsg )
   ENDIF
   ShowLine( cLine )
   RETURN lCond

/* =====================================================================
 * Deterministic pseudo-random generator (Park-Miller / Lehmer)
 * Clipper 5.3 has no RANDOM() in its standard library.
 * 16807 * 2147483646 fits comfortably in the mantissa of a double.
 * ===================================================================== */

FUNCTION SeedRand( nSeed )
   snSeed := nSeed
   RETURN NIL

FUNCTION NextRand( nMax )
   LOCAL nProd := snSeed * 16807
   // Remainder computed with INT() so as not to rely on % with large values
   snSeed := nProd - INT( nProd / 2147483647 ) * 2147483647
   RETURN INT( snSeed % nMax ) + 1

/* =====================================================================
 * Recursion
 * ===================================================================== */

FUNCTION Factorial( nN )
   IF nN <= 1
      RETURN 1
   ENDIF
   RETURN nN * Factorial( nN - 1 )

FUNCTION Fibonacci( nN )
   IF nN < 2
      RETURN nN
   ENDIF
   RETURN Fibonacci( nN - 1 ) + Fibonacci( nN - 2 )

// Tower of Hanoi: counts the moves in a parameter passed by reference
FUNCTION Hanoi( nDisks, cFrom, cTo, cVia, nMoves )
   IF nDisks > 0
      Hanoi( nDisks - 1, cFrom, cVia, cTo, @nMoves )
      nMoves++
      Hanoi( nDisks - 1, cVia, cTo, cFrom, @nMoves )
   ENDIF
   RETURN nMoves

FUNCTION Gcd( nA, nB )
   IF nB == 0
      RETURN nA
   ENDIF
   RETURN Gcd( nB, nA % nB )

FUNCTION RecSum( nN )
   IF nN <= 0
      RETURN 0
   ENDIF
   RETURN nN + RecSum( nN - 1 )

// Mutual recursion
FUNCTION IsEven( nN )
   IF nN == 0
      RETURN .T.
   ENDIF
   RETURN IsOdd( nN - 1 )

FUNCTION IsOdd( nN )
   IF nN == 0
      RETURN .F.
   ENDIF
   RETURN IsEven( nN - 1 )

// Tree of nested arrays: each node is an array of its children
FUNCTION MakeTree( nDepth, nBranches )
   LOCAL aNode := {}, nI
   IF nDepth > 0
      FOR nI := 1 TO nBranches
         AADD( aNode, MakeTree( nDepth - 1, nBranches ) )
      NEXT
   ENDIF
   RETURN aNode

FUNCTION CountNodes( aNode )
   LOCAL nTot := 1
   AEVAL( aNode, {| aChild | nTot += CountNodes( aChild ) } )
   RETURN nTot

// Recursive quicksort (Hoare) with an optional comparison block
FUNCTION QSort( aArr, nLo, nHi, bLess )
   LOCAL nI, nJ, xPivot, xTmp
   DEFAULT nLo TO 1, nHi TO LEN( aArr ), bLess TO {| a, b | a < b }
   IF nLo < nHi
      xPivot := aArr[ INT( ( nLo + nHi ) / 2 ) ]
      nI     := nLo
      nJ     := nHi
      DO WHILE nI <= nJ
         DO WHILE EVAL( bLess, aArr[ nI ], xPivot )
            nI++
         ENDDO
         DO WHILE EVAL( bLess, xPivot, aArr[ nJ ] )
            nJ--
         ENDDO
         IF nI <= nJ
            // An array element cannot be passed by reference (@)
            xTmp       := aArr[ nI ]
            aArr[ nI ] := aArr[ nJ ]
            aArr[ nJ ] := xTmp
            nI++
            nJ--
         ENDIF
      ENDDO
      QSort( aArr, nLo, nJ, bLess )
      QSort( aArr, nI, nHi, bLess )
   ENDIF
   RETURN aArr

/* =====================================================================
 * Parameter passing
 * ===================================================================== */

FUNCTION Swap( xA, xB )
   LOCAL xTmp := xA
   xA := xB
   xB := xTmp
   RETURN NIL

// Variable number of parameters (omitted parameters arrive as NIL)
FUNCTION SumArgs( n1, n2, n3, n4, n5, n6 )
   LOCAL nTot := 0, aArgs := { n1, n2, n3, n4, n5, n6 }, nI
   FOR nI := 1 TO PCOUNT()
      IF aArgs[ nI ] != NIL
         nTot += aArgs[ nI ]
      ENDIF
   NEXT
   RETURN nTot

FUNCTION NumArgs( x1, x2, x3, x4 )
   // The parameters exist only to receive arguments; PCOUNT() counts them
   RETURN PCOUNT()

// dBase/Summer'87 style: parameters as PRIVATE variables
FUNCTION OldStyle
   PARAMETERS pA, pB
   RETURN M->pA * M->pB

// Arrays always travel by reference
FUNCTION WipeArr( aArr )
   AFILL( aArr, 0 )
   RETURN NIL

/* =====================================================================
 * Higher-order functions with code blocks
 * ===================================================================== */

FUNCTION Counter( nStart )
   LOCAL nCount := nStart
   RETURN {|| ++nCount }       // nCount outlives the end of the function (detached)

FUNCTION Compose( bF, bG )
   RETURN {| x | EVAL( bF, EVAL( bG, x ) ) }

FUNCTION MapArr( aArr, bBlock )
   LOCAL aRet := ARRAY( LEN( aArr ) )
   AEVAL( aArr, {| x, n | aRet[ n ] := EVAL( bBlock, x ) } )
   RETURN aRet

FUNCTION FilterArr( aArr, bCond )
   LOCAL aRet := {}
   AEVAL( aArr, {| x | IIF( EVAL( bCond, x ), AADD( aRet, x ), NIL ) } )
   RETURN aRet

FUNCTION ReduceArr( aArr, bBlock, xAcc )
   AEVAL( aArr, {| x | xAcc := EVAL( bBlock, xAcc, x ) } )
   RETURN xAcc

FUNCTION MatMul( aA, aB )
   LOCAL aR, nI, nJ, nK, nRows := LEN( aA ), nCols := LEN( aB[ 1 ] )
   aR := ARRAY( nRows, nCols )
   FOR nI := 1 TO nRows
      FOR nJ := 1 TO nCols
         aR[ nI, nJ ] := 0
         FOR nK := 1 TO LEN( aB )
            aR[ nI, nJ ] += aA[ nI, nK ] * aB[ nK, nJ ]
         NEXT
      NEXT
   NEXT
   RETURN aR

// Adds a value into an array of { key, value } pairs (GROUP BY in memory)
FUNCTION AccumKey( aArr, cKey, nValue )
   LOCAL nPos := ASCAN( aArr, {| x | x[ 1 ] == cKey } )
   IF nPos == 0
      AADD( aArr, { cKey, 0 } )
      nPos := LEN( aArr )
   ENDIF
   aArr[ nPos, 2 ] += nValue
   RETURN NIL

// Compares two arrays of { key, value } pairs regardless of their order
FUNCTION SamePairs( aA, aB )
   LOCAL lOk := ( LEN( aA ) == LEN( aB ) ), nI, nPos
   FOR nI := 1 TO LEN( aA )
      IF !lOk
         EXIT
      ENDIF
      nPos := ASCAN( aB, {| x | x[ 1 ] == aA[ nI, 1 ] } )
      lOk  := ( nPos > 0 .AND. APPROX( aA[ nI, 2 ], aB[ nPos, 2 ] ) )
   NEXT
   RETURN lOk

/* =====================================================================
 * "Scoped" navigation for TBrowse (master-detail)
 * Called from the skipBlock: moves forward/back only while bWhile is .T.
 * ===================================================================== */

FUNCTION SkipScope( nAsked, bWhile )
   LOCAL nSkipped := 0
   IF nAsked > 0
      DO WHILE nSkipped < nAsked
         DBSKIP( 1 )
         IF EOF() .OR. !EVAL( bWhile )
            DBSKIP( -1 )
            EXIT
         ENDIF
         nSkipped++
      ENDDO
   ELSEIF nAsked < 0
      DO WHILE nSkipped > nAsked
         DBSKIP( -1 )
         IF BOF()
            EXIT
         ENDIF
         IF !EVAL( bWhile )
            DBSKIP( 1 )
            EXIT
         ENDIF
         nSkipped--
      ENDDO
   ENDIF
   RETURN nSkipped

/* =====================================================================
 * Dates
 * ===================================================================== */

FUNCTION MonthEnd( dDate )
   LOCAL dTmp := dDate - DAY( dDate ) + 1 + 31
   RETURN dTmp - DAY( dTmp )

FUNCTION AgeAt( dBirth, dRef )
   LOCAL nYears := YEAR( dRef ) - YEAR( dBirth )
   IF MONTH( dRef ) < MONTH( dBirth ) .OR. ;
      ( MONTH( dRef ) == MONTH( dBirth ) .AND. DAY( dRef ) < DAY( dBirth ) )
      nYears--
   ENDIF
   RETURN nYears

FUNCTION WorkDays( dStart, dEnd )
   LOCAL nDays := 0, dDay, nI
   FOR nI := 0 TO dEnd - dStart      // difference of dates = numeric
      dDay := dStart + nI
      IF DOW( dDay ) != 1 .AND. DOW( dDay ) != 7
         nDays++
      ENDIF
   NEXT
   RETURN nDays

/* =====================================================================
 * Strings: CPF, CNPJ, Roman numerals
 * ===================================================================== */

FUNCTION DigitsOnly( cText )
   LOCAL cRet := "", nI, cChar
   FOR nI := 1 TO LEN( cText )
      cChar := SUBSTR( cText, nI, 1 )
      IF ISDIGIT( cChar )
         cRet += cChar
      ENDIF
   NEXT
   RETURN cRet

FUNCTION ValidCPF( cCPF )
   LOCAL nSum, nI, nChk1, nChk2
   cCPF := DigitsOnly( cCPF )
   IF LEN( cCPF ) != 11 .OR. cCPF == REPLICATE( LEFT( cCPF, 1 ), 11 )
      RETURN .F.
   ENDIF
   nSum := 0
   FOR nI := 1 TO 9
      nSum += VAL( SUBSTR( cCPF, nI, 1 ) ) * ( 11 - nI )
   NEXT
   nChk1 := 11 - ( nSum % 11 )
   nChk1 := IIF( nChk1 >= 10, 0, nChk1 )
   nSum := 0
   FOR nI := 1 TO 10
      nSum += VAL( SUBSTR( cCPF, nI, 1 ) ) * ( 12 - nI )
   NEXT
   nChk2 := 11 - ( nSum % 11 )
   nChk2 := IIF( nChk2 >= 10, 0, nChk2 )
   RETURN ( RIGHT( cCPF, 2 ) == STR( nChk1, 1 ) + STR( nChk2, 1 ) )

FUNCTION ValidCNPJ( cCNPJ )
   LOCAL aWeight1, aWeight2, nSum, nI, nChk1, nChk2
   aWeight1 := { 5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2 }
   aWeight2 := { 6, 5, 4, 3, 2, 9, 8, 7, 6, 5, 4, 3, 2 }
   cCNPJ    := DigitsOnly( cCNPJ )
   IF LEN( cCNPJ ) != 14
      RETURN .F.
   ENDIF
   nSum := 0
   FOR nI := 1 TO 12
      nSum += VAL( SUBSTR( cCNPJ, nI, 1 ) ) * aWeight1[ nI ]
   NEXT
   nChk1 := nSum % 11
   nChk1 := IIF( nChk1 < 2, 0, 11 - nChk1 )
   nSum := 0
   FOR nI := 1 TO 13
      nSum += VAL( SUBSTR( cCNPJ, nI, 1 ) ) * aWeight2[ nI ]
   NEXT
   nChk2 := nSum % 11
   nChk2 := IIF( nChk2 < 2, 0, 11 - nChk2 )
   RETURN ( RIGHT( cCNPJ, 2 ) == STR( nChk1, 1 ) + STR( nChk2, 1 ) )

FUNCTION Roman( nNum )
   LOCAL aVal, aSym, cRet := "", nI
   aVal := { 1000, 900, 500, 400, 100, 90, 50, 40, 10, 9, 5, 4, 1 }
   aSym := { "M", "CM", "D", "CD", "C", "XC", "L", "XL", "X", "IX", "V", ;
             "IV", "I" }
   FOR nI := 1 TO LEN( aVal )
      DO WHILE nNum >= aVal[ nI ]
         cRet += aSym[ nI ]
         nNum -= aVal[ nI ]
      ENDDO
   NEXT
   RETURN cRet

/* =====================================================================
 * Text files with low-level I/O
 * ===================================================================== */

// Reads a text file in 512-byte blocks and returns an array of lines.
// Tests the handling of a line split between two blocks read.
FUNCTION ReadLines( cFile )
   LOCAL aLines := {}, nH, cBuf, cRest := "", nRead, nPos
   nH := FOPEN( cFile, FO_READ + FO_SHARED )
   IF nH == -1
      RETURN aLines
   ENDIF
   cBuf := SPACE( 512 )
   DO WHILE .T.
      nRead := FREAD( nH, @cBuf, 512 )
      IF nRead <= 0
         EXIT
      ENDIF
      cRest += LEFT( cBuf, nRead )
      DO WHILE ( nPos := AT( CRLF, cRest ) ) > 0
         AADD( aLines, LEFT( cRest, nPos - 1 ) )
         cRest := SUBSTR( cRest, nPos + 2 )
      ENDDO
   ENDDO
   // COPY TO ... SDF/DELIMITED and MEMOWRIT write CHR(26) (DOS end of file)
   cRest := STRTRAN( cRest, CHR( 26 ), "" )
   IF !EMPTY( cRest )
      AADD( aLines, cRest )
   ENDIF
   FCLOSE( nH )
   RETURN aLines

// Counts the occurrences of a substring
FUNCTION CountSub( cFind, cText )
   LOCAL nCount := 0, nPos
   DO WHILE ( nPos := AT( cFind, cText ) ) > 0
      nCount++
      cText := SUBSTR( cText, nPos + LEN( cFind ) )
   ENDDO
   RETURN nCount

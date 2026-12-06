// Values of every type in FPT memo fields, as Clipper 5.3's DBFCDX stores them (FlexFile's typed memos), byte for
// byte: each value's memo (its type, length and bytes, read with FOpen() and FRead()) and the value read back; memos
// of the codes Clipper reads but does not write, made here byte by byte, read; values the format does not hold. The
// expected output is Clipper's, running this same program (its output sent to a file). The values are ones whose
// display width Clipper and xbase give alike (a literal's width is the compiler's: Clipper keeps 10 columns for some
// small integer literals, xbase none, which only the width byte of an array's item shows). The files start with "rfv",
// deleted at the end.
#include "fileio.ch"

REQUEST DBFCDX

FIELD DATA1

PROCEDURE Main()
   Values()
   Codes()
   Refused()
   FErase( "rfv.dbf" )
   FErase( "rfv.fpt" )
RETURN

// Each value in its own record, then the memos' bytes and the values read back.
STATIC PROCEDURE Values()
   LOCAL d := 1.0, n := 2, i, v
   v := { 2, 127, 128, 255, 256, -32768, -32769, 2147483647, -2147483647, 2147483648, 4294967295, 4294967296, ;
          1.5, 2.50, n / 3, Round( 2.567, 2 ), -1.25, 3 * 1.0, n + 0.00, 10000000000, 12345678901234, Val( "7" ), ;
          Val( "7.25" ), Len( "abc" ), 0 * d, -1 * d, -127 * d, -128 * d, 128 * d, 255 * d, 256 * d, -32767 * d, ;
          -32768 * d, 32768 * d, 65535 * d, 65536 * d, -2147483647 * d, -2147483648 * d, 2147483648 * d, ;
          -2147483649 * d, 0.1 * d, "x", Space( 300 ), Chr( 0 ) + "y", .T., .F., NIL, CToD( "" ), ;
          CToD( "12/31/1999" ), {}, { {} }, { 2, { 3, { "ab", "" } }, .T., .F., NIL, CToD( "01/02/2003" ) } }
   dbCreate( "rfv", { { "DATA1", "M", 10, 0 } }, "DBFCDX" )
   USE rfv VIA "DBFCDX" EXCLUSIVE
   FOR i := 1 TO Len( v )
      APPEND BLANK
      DATA1 := v[ i ]
      APPEND BLANK
      DATA1 := { v[ i ] }
   NEXT
   CLOSE
   Dump()
   USE rfv VIA "DBFCDX" EXCLUSIVE
   DO WHILE !Eof()
      ? Show( DATA1 )
      SKIP
   ENDDO
   CLOSE
RETURN

// Memos of the codes Clipper reads and does not write, written over a record's memo in place: array items of
// unsigned and signed bytes, 16 and 32 bits without a width, a double, a logical byte, 16 and 32 bits with a width, an
// 80-bit double; memos of type 1004 (an array), 1011 and 1013 (unsigned byte and 16 bits), 1017 (an 80-bit double)
// and 2 (FoxPro's object, its bytes).
STATIC PROCEDURE Codes()
   LOCAL c := { Chr( 1 ) + Chr( 200 ), Chr( 2 ) + Chr( 200 ), Chr( 3 ) + I2Bin( -300 ), Chr( 4 ) + I2Bin( -300 ), ;
                Chr( 5 ) + L2Bin( -70000 ), Chr( 9 ) + Bytes( "000000000000F83F" ), Chr( 11 ) + Chr( 7 ), ;
                Chr( 20 ) + I2Bin( 40000 ) + Chr( 6 ), Chr( 21 ) + L2Bin( 123456 ) + Chr( 8 ), ;
                Chr( 27 ) + Bytes( "00000000000000C0FF3F" ) }, i, h
   dbCreate( "rfv", { { "DATA1", "M", 10, 0 } }, "DBFCDX" )
   USE rfv VIA "DBFCDX" EXCLUSIVE
   FOR i := 1 TO Len( c ) + 5
      APPEND BLANK
      DATA1 := Replicate( "x", 40 )
   NEXT
   CLOSE
   h := FOpen( "rfv.fpt", FO_READWRITE )
   FOR i := 1 TO Len( c )
      PutMemo( h, i, 1002, I2Bin( 1 ) + c[ i ] )
   NEXT
   PutMemo( h, i++, 1004, I2Bin( 2 ) + Chr( 18 ) + Chr( 5 ) + Chr( 3 ) + Chr( 24 ) )
   PutMemo( h, i++, 1011, Chr( 250 ) )
   PutMemo( h, i++, 1013, I2Bin( 60000 ) )
   PutMemo( h, i++, 1017, Bytes( "00000000000000C000C0" ) )
   PutMemo( h, i++, 2, "bytes" + Chr( 0 ) )
   FClose( h )
   USE rfv VIA "DBFCDX" EXCLUSIVE
   DO WHILE !Eof()
      ? "code", Show( DATA1 )
      SKIP
   ENDDO
   CLOSE
RETURN

// Record n's memo (its 40 bytes' block, the n-th after the header's 16) as a memo of `nType` and these bytes.
STATIC PROCEDURE PutMemo( h, n, nType, c )
   FSeek( h, ( 15 + n ) * 64 )
   FWrite( h, BE( nType ) + BE( Len( c ) ) + c )
RETURN

// The bytes of hexadecimal digits.
STATIC FUNCTION Bytes( cHex )
   LOCAL c := "", i
   FOR i := 1 TO Len( cHex ) STEP 2
      c += Chr( 16 * Digit( SubStr( cHex, i, 1 ) ) + Digit( SubStr( cHex, i + 1, 1 ) ) )
   NEXT
RETURN c

STATIC FUNCTION Digit( c )
RETURN At( c, "0123456789ABCDEF" ) - 1

// What the format does not hold: a codeblock is Operation not supported, and the memo stays; in an array, NIL.
STATIC PROCEDURE Refused()
   LOCAL e
   dbCreate( "rfv", { { "DATA1", "M", 10, 0 } }, "DBFCDX" )
   USE rfv VIA "DBFCDX" EXCLUSIVE
   APPEND BLANK
   DATA1 := "kept"
   e := ErrorBlock( {|o| Break( o ) } )
   BEGIN SEQUENCE
      DATA1 := {|| 1 }
   RECOVER USING e
      ? "refused", e:genCode, e:subCode, e:description, e:canDefault, e:canRetry, Lower( e:filename )
   END SEQUENCE
   ErrorBlock( e )
   ? "kept", DATA1
   DATA1 := { 1, {|| 2 }, 3 }
   ? "in an array", Show( DATA1 )
   CLOSE
RETURN

// Each record's memo: its type, length and bytes (the field's block in the table, the memo in the .fpt).
STATIC PROCEDURE Dump()
   LOCAL t := FileBytes( "rfv.dbf" ), m := FileBytes( "rfv.fpt" ), nHeader, i, nBlock, nAt, nLen
   nHeader := Bin2W( SubStr( t, 9, 2 ) )
   FOR i := 1 TO Bin2L( SubStr( t, 5, 4 ) )
      nBlock := Val( SubStr( t, nHeader + ( i - 1 ) * 11 + 2, 10 ) )
      IF nBlock == 0
         ? "memo none"
         LOOP
      ENDIF
      nAt := nBlock * 64 + 1
      nLen := Num( SubStr( m, nAt + 4, 4 ) )
      ? "memo", Num( SubStr( m, nAt, 4 ) ), nLen, Hex( SubStr( m, nAt + 8, Min( nLen, 24 ) ) )
   NEXT
RETURN

// A big-endian 32-bit number's bytes, and back.
STATIC FUNCTION BE( n )
RETURN Chr( Int( n / 16777216 ) % 256 ) + Chr( Int( n / 65536 ) % 256 ) + Chr( Int( n / 256 ) % 256 ) + Chr( n % 256 )

STATIC FUNCTION Num( c )
RETURN ( ( Asc( c ) * 256 + Asc( SubStr( c, 2 ) ) ) * 256 + Asc( SubStr( c, 3 ) ) ) * 256 + Asc( SubStr( c, 4 ) )

STATIC FUNCTION Hex( c )
   LOCAL r := "", i, n
   FOR i := 1 TO Len( c )
      n := Asc( SubStr( c, i, 1 ) )
      r += SubStr( "0123456789ABCDEF", Int( n / 16 ) + 1, 1 ) + SubStr( "0123456789ABCDEF", n % 16 + 1, 1 )
   NEXT
RETURN r

STATIC FUNCTION Show( x )
   LOCAL c, i
   DO CASE
   CASE ValType( x ) == "N"
      RETURN "[" + Str( x ) + "]"
   CASE ValType( x ) $ "CM"
      RETURN '"' + StrTran( x, Chr( 0 ), "\0" ) + '"' + LTrim( Str( Len( x ) ) )
   CASE ValType( x ) == "A"
      c := "{"
      FOR i := 1 TO Len( x )
         c += Show( x[ i ] ) + IIf( i < Len( x ), ",", "" )
      NEXT
      RETURN c + "}"
   CASE ValType( x ) == "D"
      RETURN "d" + DToS( x )
   CASE ValType( x ) == "L"
      RETURN IIf( x, ".T.", ".F." )
   ENDCASE
RETURN ValType( x )

// The file's bytes.
STATIC FUNCTION FileBytes( cFile )
   LOCAL h, n, c
   h := FOpen( cFile )
   n := FSeek( h, 0, FS_END )
   c := Space( n )
   FSeek( h, 0, FS_SET )
   FRead( h, @c, n )
   FClose( h )
RETURN c

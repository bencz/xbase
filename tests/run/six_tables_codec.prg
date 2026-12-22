// SIx's compression and cipher of strings and files (docs/rdd.md#six-tables): the bytes as the reference writes them
#include "fileio.ch"

STATIC s_nSeed := 7

PROCEDURE Main()
   Strings()
   Samples()
   Malformed()
   Arrays()
   Cipher()
   Files()
RETURN

STATIC PROCEDURE Strings()
   LOCAL aSizes := { 0, 1, 2, 3, 17, 18, 19, 100, 2030, 2047, 2048, 2049, 4096, 5000, 20000 }
   LOCAL aKinds := { 2, 4, 16, 256 }, nSize, nKind, c, z, e, cKey, nCase := 0

   // Strings of every kind of bytes around the ring's and a match's lengths: compressed (length, checksum), back
   FOR EACH nKind IN aKinds
      FOR EACH nSize IN aSizes
         c := Random( nSize, nKind )
         z := _sx_StrCompress( c )
         e := sx_Encrypt( c, cKey := Random( nSize % 11, 256 ) )
         ? ++nCase, nKind, nSize, Len( z ), Sum( z ), _sx_StrDecompress( z ) == c, Sum( e ), sx_Decrypt( e, cKey ) == c
      NEXT
   NEXT
RETURN

STATIC PROCEDURE Samples()
   LOCAL c, z

   c := Replicate( "The quick brown fox jumps over the lazy dog. ", 200 )
   z := _sx_StrCompress( c )
   ? "text", Len( z ), Sum( z ), _sx_StrDecompress( z ) == c
   c := Replicate( Chr( 0 ), 3000 ) + Replicate( " ", 3000 ) + Replicate( "ab", 1500 )
   z := _sx_StrCompress( c )
   ? "runs", Len( z ), Sum( z ), _sx_StrDecompress( z ) == c

   // Short strings byte for byte
   FOR EACH c IN { "", "a", "abc", Replicate( "a", 44 ), "Hello Hello Hello World", Space( 26 ) + "x" }
      ? Len( c ), Hex( _sx_StrCompress( c ) ), Hex( sx_Encrypt( c, "secret" ) )
   NEXT

   // Bytes that compress to more than 253 bytes past their own go as they are, after the length FFFFFFFF
   c := Random( 3000, 256 )
   z := _sx_StrCompress( c )
   ? "raw", Len( z ), Hex( Left( z, 4 ) ), SubStr( z, 5 ) == c, _sx_StrDecompress( z ) == c
   ? Hex( _sx_StrDecompress( Chr( 255 ) + Chr( 255 ) + Chr( 255 ) + Chr( 255 ) ) ) + "|"
RETURN

STATIC PROCEDURE Malformed()
   LOCAL x, z

   // What is no compressed string comes back as it is: another type, too short, a length its bytes do not give (the
   // reference gives that many bytes, those past the ones its bytes give left from its memory, and runs out of memory
   // for a length past it)
   FOR EACH x IN { NIL, 12, .T., Date(), {}, "", "ab", "abc", Chr( 10 ) + Replicate( Chr( 0 ), 3 ) + Chr( 255 ) + "A", ;
                   Chr( 3 ) + Replicate( Chr( 0 ), 4 ), Chr( 1 ) + Replicate( Chr( 0 ), 3 ) + Chr( 255 ) + "AB", ;
                   Replicate( Chr( 255 ), 3 ) + Chr( 127 ) + "xy" }
      z := _sx_StrDecompress( x )
      ? ValType( z ), ValType( _sx_StrCompress( x ) ), IIf( ValType( z ) == "C", Hex( z ), "" ), ;
        ValType( x ) != "C" .OR. z == x
   NEXT
   ? _sx_StrDecompress(), _sx_StrCompress()
RETURN

STATIC PROCEDURE Arrays()
   LOCAL aValues, x

   // sx_Compress(), sx_Decompress(): strings and arrays' elements, other values as they are
   aValues := { "abcabcabc", 1, { "x", { "yy", .F. } }, NIL }
   x := sx_Compress( aValues )
   ? ValType( x ), Len( x ), x[ 1 ] == _sx_StrCompress( "abcabcabc" ), x[ 2 ], x[ 3 ][ 1 ] == _sx_StrCompress( "x" ), ;
     x[ 3 ][ 2 ][ 2 ], x[ 4 ]
   x := sx_Decompress( x )
   ? x[ 1 ], x[ 2 ], x[ 3 ][ 1 ], x[ 3 ][ 2 ][ 1 ], x[ 3 ][ 2 ][ 2 ], x[ 4 ], aValues[ 1 ]
   ? sx_Compress( 5 ), sx_Decompress( .T. ), sx_Compress(), Len( sx_Compress( {} ) )
RETURN

STATIC PROCEDURE Cipher()
   // The cipher: a password's first 8 bytes, NULs after a shorter one; no key: the value as it is
   ? Hex( sx_Encrypt( "abc", "" ) ), Hex( sx_Encrypt( "abc", "12345678" ) ), Hex( sx_Encrypt( "abc", "12345678901" ) )
   ? Hex( sx_Encrypt( "abc", Chr( 0 ) ) ), Hex( sx_Decrypt( sx_Encrypt( Chr( 0 ) + Chr( 255 ), "k" ), "k" ) )
   ? sx_Encrypt( "abc" ), sx_Decrypt( "abc" ), sx_Encrypt( 12, "x" ), sx_Encrypt( "", "x" ) + "|", sx_Encrypt()
   ? sx_Decrypt( "abc", 5 ), sx_Encrypt( {}, "x" )
   ? Hex( sx_Encrypt( Replicate( "A", 20 ), "pw" ) )
   ? sx_Decrypt( sx_Encrypt( "Text", "one" ), "two" ) == "Text"
RETURN

STATIC PROCEDURE Files()
   LOCAL c, h

   // Files: the length (32 bits) and the compressed bytes; back again
   FErase( "six_codec_a.txt" ); FErase( "six_codec_a.cmp" ); FErase( "six_codec_b.txt" )
   MemoWrit( "six_codec_a.txt", Replicate( "Lorem ipsum dolor sit amet, ", 400 ) + Random( 500, 16 ) )
   ? "fcompress", sx_FCompress( "six_codec_a.txt", "six_codec_a.cmp" ), FError()
   c := FileBytes( "six_codec_a.cmp" )
   ? Len( c ), Hex( Left( c, 4 ) ), Sum( c ), ;
     c == Left( c, 4 ) + SubStr( _sx_StrCompress( FileBytes( "six_codec_a.txt" ) ), 5 )
   ? "fdecompress", sx_FDecompress( "six_codec_a.cmp", "six_codec_b.txt" ), FError(), ;
     MemoRead( "six_codec_b.txt" ) == MemoRead( "six_codec_a.txt" )
   ? "empty", MemoWrit( "six_codec_a.txt", "" ), sx_FCompress( "six_codec_a.txt", "six_codec_a.cmp" ), ;
     Hex( MemoRead( "six_codec_a.cmp" ) ), sx_FDecompress( "six_codec_a.cmp", "six_codec_b.txt" ), ;
     Len( MemoRead( "six_codec_b.txt" ) )
   ? "missing", sx_FCompress( "six_codec_none.txt", "six_codec_x.cmp" ), FError(), File( "six_codec_x.cmp" ), ;
     sx_FDecompress( "six_codec_none.cmp", "six_codec_x.txt" ), FError(), File( "six_codec_x.txt" )
   ? "same file", sx_FCompress( "six_codec_b.txt", "six_codec_b.txt" ), FError()
   h := FCreate( "six_codec_a.cmp" )
   FWrite( h, "abc" )
   FClose( h )
   // a file shorter than its length is none (the reference makes an empty file of it)
   ? "short", sx_FDecompress( "six_codec_a.cmp", "six_codec_b.txt" ), FError(), File( "six_codec_b.txt" )
   // the length the file starts with must be what its bytes give, as a string's (the reference expands it anyway)
   MemoWrit( "six_codec_a.txt", Replicate( "length ", 300 ) )
   sx_FCompress( "six_codec_a.txt", "six_codec_a.cmp" )
   c := FileBytes( "six_codec_a.cmp" )
   h := FCreate( "six_codec_a.cmp" )
   FWrite( h, Replicate( Chr( 0 ), 4 ) + SubStr( c, 5 ) )
   FClose( h )
   ? "length 0", sx_FDecompress( "six_codec_a.cmp", "six_codec_b.txt" ), FError(), File( "six_codec_b.txt" ), ;
     _sx_StrDecompress( Replicate( Chr( 0 ), 4 ) + SubStr( c, 5 ) ) == Replicate( Chr( 0 ), 4 ) + SubStr( c, 5 )
   ? "args", sx_FCompress(), sx_FCompress( "six_codec_a.txt" ), sx_FCompress( "", "x" ), sx_FCompress( 1, 2 ), ;
     sx_FDecompress( "six_codec_a.cmp", "" )
   FErase( "six_codec_a.txt" ); FErase( "six_codec_a.cmp" ); FErase( "six_codec_b.txt" )
RETURN

STATIC FUNCTION Random( nLen, nKind )
   LOCAL c := "", i
   FOR i := 1 TO nLen
      s_nSeed := ( s_nSeed * 69069 + 1 ) % 4294967296
      c += Chr( Int( s_nSeed / 65536 ) % nKind + IIf( nKind == 256, 0, 65 ) )
   NEXT
RETURN c

STATIC FUNCTION Sum( c )
   LOCAL n := 0, i
   FOR i := 1 TO Len( c )
      n := ( n * 31 + Asc( SubStr( c, i, 1 ) ) ) % 1000000007
   NEXT
RETURN Int( n )

STATIC FUNCTION FileBytes( cFile )
   LOCAL h := FOpen( cFile ), c := Space( 65536 ), n

   n := FRead( h, @c, Len( c ) )
   FClose( h )
RETURN Left( c, n )

STATIC FUNCTION Hex( c )
   LOCAL r := "", i
   FOR i := 1 TO Len( c )
      r += SubStr( "0123456789ABCDEF", Int( Asc( SubStr( c, i, 1 ) ) / 16 ) + 1, 1 ) + ;
           SubStr( "0123456789ABCDEF", Asc( SubStr( c, i, 1 ) ) % 16 + 1, 1 )
   NEXT
RETURN r

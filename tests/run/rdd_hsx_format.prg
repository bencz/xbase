// The .hsx format against the reference's bytes. An index the reference wrote (its bytes below, in hexadecimal: key
// size 1, case ignored, the codepage's filter, a key expression, a deleted entry) reads back with its entries, marks,
// searches and key expression, and an entry added to it is the reference's. Then indexes of every key size, case
// and filter are made of the same texts (letters, blanks, bytes above 127, control characters, a NUL): their bytes
// are printed, the header's fields and every entry, and they are the reference's (the reference running this
// program prints the same). Files that are no index are refused. The files start with "rdd_hsx_format_" and are
// deleted at the end.
PROCEDURE Main()
   Reference()
   Mine()
   Damaged()
RETURN

// Files that are no index: too short for a header (a read error), entries of a size no index has (xbase refuses
// them as a read error), a key expression that does not compile.
STATIC PROCEDURE Damaged()
   LOCAL cHead := Bytes( "0000000020000000050000000100010001000000" )
   Write( "rdd_hsx_format_bad.hsx", Left( cHead, 10 ) )
   ? "damaged (xbase: entries of 20 bytes refused):", hs_Open( "rdd_hsx_format_bad" )
   Write( "rdd_hsx_format_bad.hsx", Stuff( cHead, 5, 1, Chr( 20 ) ) + Replicate( Chr( 0 ), 492 ) )
   ?? "", hs_Open( "rdd_hsx_format_bad" )
   Write( "rdd_hsx_format_bad.hsx", cHead + "1 +" + Replicate( Chr( 0 ), 489 ) )
   ?? "", hs_Open( "rdd_hsx_format_bad" )
   FErase( "rdd_hsx_format_bad.hsx" )
RETURN

// The reference's file read, and added to.
STATIC PROCEDURE Reference()
   LOCAL cHex := "", h, cFile
   cHex += "0400000010000000040000000100030000000000" + "557070657228202778797A272029" + Replicate( "00", 478 )
   cHex += "00000000000400000000000000000008" + "80000000000400000000000000000000"
   cHex += "00010008100000000000000000000080" + "02000000000400000000040000000008"
   Write( "rdd_hsx_format_ref.hsx", Bytes( cHex ) )
   h := hs_Open( "rdd_hsx_format_ref", , 1 )
   ? "reference's:", h, hs_KeyCount( h ), hs_IfDel( h, 1 ), hs_IfDel( h, 2 ), hs_IfDel( h, 3 ), hs_IfDel( h, 4 )
   Matches( h, "xyz" )
   Matches( h, "XY" )
   Matches( h, "" )
   ? "its key expression:", hs_Verify( h, , "XYZ", 4 ), hs_Add( h ), hs_Add( h, "!" ), hs_Close( h )
   cFile := Read( "rdd_hsx_format_ref.hsx" )
   ? "added as the reference adds:", Len( cFile ), Hex( Left( cFile, 4 ) ), ;
      Hex( SubStr( cFile, 513 + 64, 16 ) ) == Hex( SubStr( cFile, 513, 16 ) ), ;
      Hex( SubStr( cFile, 513 + 80, 16 ) ) == Replicate( "00", 16 )
   FErase( "rdd_hsx_format_ref.hsx" )
RETURN

// Indexes made here of every key size, case and filter: their bytes.
STATIC PROCEDURE Mine()
   LOCAL h, n, a, cFile
   FOR EACH a IN { { 1, .T., 1 }, { 2, .T., 1 }, { 3, .T., 1 }, { 2, .F., 1 }, { 2, .T., 2 }, { 2, .F., 2 }, ;
         { 2, .T., 3 }, { 1, .F., 3 }, { 3, .T., 3 } }
      h := hs_Create( "rdd_hsx_format_mine", 1, a[ 1 ], a[ 2 ], a[ 3 ], "FIELD->NAME" )
      FOR EACH cFile IN Texts()
         hs_Add( h, cFile )
      NEXT
      hs_Delete( h, 2 )
      hs_Close( h )
      cFile := Read( "rdd_hsx_format_mine.hsx" )
      n := Bin2L( SubStr( cFile, 5, 4 ) )
      ? "key size", a[ 1 ], "case", a[ 2 ], "filter", a[ 3 ], "header:", Hex( Left( cFile, 20 ) ), ;
         SubStr( cFile, 21, 11 ), SubStr( cFile, 32, 481 ) == Replicate( Chr( 0 ), 481 ), Len( cFile )
      FOR h := 513 TO Len( cFile ) STEP n
         ? "", Hex( SubStr( cFile, h, n ) )
      NEXT
   NEXT
   FErase( "rdd_hsx_format_mine.hsx" )
RETURN

STATIC FUNCTION Texts()
RETURN { "Hello World", "the QUICK brown fox jumps", Chr( 220 ) + "n" + Chr( 239 ) + "c" + Chr( 246 ) + Chr( 233 ), ;
   "tab" + Chr( 9 ) + "sep" + Chr( 127 ) + "x" + Chr( 31 ) + "y", "nul" + Chr( 0 ) + "byte", "12345 67890", "a", "", ;
   "ZZ yy Xx wW qu QU", Replicate( "abcdefghij", 10 ), "~!@#$%^&*()_+{}|:<>?" }

// The entries hs_Next() finds for a value.
STATIC PROCEDURE Matches( h, cValue )
   LOCAL n, cList := ""
   ? "find [" + cValue + "]:", hs_Set( h, cValue )
   DO WHILE ( n := hs_Next( h ) ) > 0
      cList += " " + LTrim( Str( n ) )
   ENDDO
   ?? cList, n
RETURN

STATIC FUNCTION Hex( c )
   LOCAL cOut := "", i
   FOR i := 1 TO Len( c )
      cOut += SubStr( "0123456789ABCDEF", Int( Asc( SubStr( c, i, 1 ) ) / 16 ) + 1, 1 ) + ;
         SubStr( "0123456789ABCDEF", Asc( SubStr( c, i, 1 ) ) % 16 + 1, 1 )
   NEXT
RETURN cOut

STATIC FUNCTION Bytes( cHex )
   LOCAL cOut := "", i
   FOR i := 1 TO Len( cHex ) STEP 2
      cOut += Chr( ( At( SubStr( cHex, i, 1 ), "0123456789ABCDEF" ) - 1 ) * 16 + ;
         At( SubStr( cHex, i + 1, 1 ), "0123456789ABCDEF" ) - 1 )
   NEXT
RETURN cOut

STATIC PROCEDURE Write( cName, cBytes )
   LOCAL h := FCreate( cName )
   FWrite( h, cBytes )
   FClose( h )
RETURN

STATIC FUNCTION Read( cName )
   LOCAL h := FOpen( cName ), n := FSeek( h, 0, 2 ), c := Space( n )
   FSeek( h, 0, 0 )
   FRead( h, @c, n )
   FClose( h )
RETURN c

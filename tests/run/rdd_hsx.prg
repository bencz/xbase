// HiPer-SEEK indexes without a table: hs_Create(), hs_Add(), hs_Set() and hs_Next(), hs_IfDel(), hs_Delete(),
// hs_Undelete(), hs_Replace(), hs_KeyCount(), hs_Close(), hs_Open() in its four modes, hs_Verify() in both forms,
// hs_Version(), the handles, the cfts*() names, and every function's answer to arguments that are not its own (the
// error codes HiPer-SEEK gives them). Checked against the reference; where xbase differs (hs_Next() before any
// hs_Set(), hs_Verify() of a string and of words with blanks around them, an index closed by a block it runs) the
// line says so. The files start with "rdd_hsx_" and are deleted at the end.
PROCEDURE Main()
   LOCAL h, h2, i, a

   ? "version:", Left( hs_Version(), 36 ) == "HiPer-SEEK / FTS library emulation: ", ;
      SubStr( hs_Version(), 37 ) == Version(), cftsVers() == hs_Version()

   ? "create:", h := hs_Create( "rdd_hsx_a", 8, 2, .T., 1 )
   ? "next before any set (xbase: 0):", hs_Next( h )
   ? "set on no entry:", hs_Set( h, "x" ), hs_Next( h ), hs_KeyCount( h )
   ? "add:", hs_Add( h, "Hello World" ), hs_Add( h, "the quick brown fox" ), hs_Add( h, "HELLO there" ), ;
      hs_Add( h, "" ), hs_Add( h, {|| "Brown " + "dog" } ), hs_Add( h, "deleted hello", .T. )
   ? "count:", hs_KeyCount( h ), cftsRecN( h )
   Matches( h, "hello" )
   Matches( h, "HeLLo" )
   Matches( h, "brown" )
   Matches( h, "o" )
   Matches( h, "" )
   Matches( h, "zebra" )
   Matches( h, "lo wo" )
   SET DELETED ON
   Matches( h, "hello" )
   SET DELETED OFF
   ? "ifdel:", hs_IfDel( h, 1 ), hs_IfDel( h, 6 ), hs_IfDel( h, 0 ), hs_IfDel( h, 7 ), hs_IfDel( h, -1 ), ;
      hs_IfDel( h, 6.9 )
   ? "delete:", hs_Delete( h, 1 ), hs_Delete( h, 1 ), hs_IfDel( h, 1 ), hs_Delete( h, 99 ), hs_Delete( h, 0 )
   ? "undelete:", hs_Undelete( h, 1 ), hs_Undelete( h, 1 ), hs_IfDel( h, 1 ), hs_Undelete( h, 99 )
   ? "replace:", hs_Replace( h, "brown hello", 2 ), hs_Replace( h, "x", 99 ), hs_Replace( h, "x", 0 ), ;
      hs_Replace( h, "zz", 4, .T. ), hs_IfDel( h, 4 ), hs_Replace( h, {|| "zz top" }, 4 ), hs_IfDel( h, 4 )
   Matches( h, "hello" )
   Matches( h, "zz" )
   ? "close:", hs_Close( h ), hs_Close( h )

   ? "open:", h := hs_Open( "rdd_hsx_a", 8, 1 ), hs_KeyCount( h )
   Matches( h, "hello" )
   ? "verify:", hs_Verify( h, {|| "Say Hello World" }, "hello", 4 ), hs_Verify( h, "Say Hello", "say", 1 ), ;
      hs_Verify( h, "Say Hello", "lo", 2 ), hs_Verify( h, "Say Hello", "hel sa", 3 ), ;
      hs_Verify( h, "Say Hello", "hex", 4 ), hs_Verify( h, "Say Hello", "hel", 2 ), ;
      hs_Verify( h, "Say Hello", "ay", 1 ), hs_Verify( h, "Say", "Say Hello" ), hs_Verify( h, "Say", "" )
   ? "verify, words (xbase: each word):", hs_Verify( h, "Say Hello", "  hel   sa ", 3 ), ;
      hs_Verify( h, "Say Hello", "hel xx", 3 ), hs_Verify( h, "abc", "c b a", 3 )
   ? "verify, hs_Set()'s value:", hs_Verify( h, "well, hello", , 4 ), hs_Verify( h, "nothing", NIL ), ;
      hs_Verify( h, "Hello", , 1 )
   ? "verify, no source:", hs_Verify( h ), hs_Verify( h, 5, "x" ), hs_Verify( h, NIL, "x" )
   ? "verify, values:", hs_Verify( {|| "abc" }, "B" ), hs_Verify( {|| "abc" }, "B", .T. ), ;
      hs_Verify( {|| "abc" }, "" ), hs_Verify( {|| 5 }, "5" ), hs_Verify( "abc", "b" ), hs_Verify()
   ? "verify a string (xbase: its text):", hs_Verify( "xyz", "b" ), hs_Verify( "xyz", "Y", .T. )
   ? "cfts:", cftsVeri( {|| "abc" }, "b" ), cftsSet( h, "brown" ), cftsNext( h ), cftsNext( h ), cftsNext( h ), ;
      cftsIfDel( h, 2 ), cftsClose( h )

   ? "modes:"
   FOR i := -1 TO 5
      h := hs_Open( "rdd_hsx_a", , i )
      ?? "", i, h, hs_Add( h, "m" ), hs_KeyCount( h )
      h2 := hs_Open( "rdd_hsx_a", , i )
      ?? " /", h2, hs_KeyCount( h2 ), hs_Close( h2 ), hs_Close( h )
   NEXT
   ? "read-only:", h := hs_Open( "rdd_hsx_a", 8, 2 ), hs_Add( h, "x" ), hs_Delete( h, 1 ), hs_Undelete( h, 1 ), ;
      hs_Replace( h, "x", 1 ), hs_Add( h ), hs_IfDel( h, 1 ), hs_Close( h )
   ? "create while open:", h := hs_Open( "rdd_hsx_a", , 0 ), hs_Create( "rdd_hsx_a" ), hs_Close( h )

   ? "handles:", h := hs_Create( "rdd_hsx_b" ), h2 := hs_Create( "rdd_hsx_c" ), hs_Close( h ), ;
      hs_Create( "rdd_hsx_d" ), hs_Close( 0 ), hs_Close( 1 ), hs_Close( 2 ), hs_Close( 1.5 )
   ? "open missing:", hs_Open( "rdd_hsx_none" ), hs_Open( "" ), hs_Open(), hs_Open( 5 )
   ? "create bad:", hs_Create( "" ), hs_Create(), hs_Create( 5 ), ;
      hs_Create( "rdd_hsx_nodir/x" ), hs_Create( "rdd_hsx_e", 1, 1, .T., 1, "1 +" )

   h := hs_Create( "rdd_hsx_b" )
   ? "bad arguments:"
   ? "", hs_Set( h, 5 ), hs_Set( h ), hs_Set( "x", "y" ), hs_Set( 99, "y" ), hs_Set( -1, "y" )
   ? "", hs_Add( h ), hs_Add( h, 5 ), hs_Add( 99, "x" ), hs_Add( "x", "y" ), hs_Add()
   ? "", hs_Replace( h, , 1 ), hs_Replace( h, "zz", "1" ), hs_Replace( h, "zz" ), hs_Replace( 99, "zz", 1 )
   ? "", hs_IfDel( h ), hs_IfDel( h, "1" ), hs_IfDel( 99, 1 ), hs_IfDel()
   ? "", hs_Delete( h ), hs_Delete( 99, 1 ), hs_Undelete( h ), hs_Undelete( "1", 1 )
   ? "", hs_KeyCount(), hs_KeyCount( "x" ), hs_KeyCount( 99 ), hs_KeyCount( -1 )
   ? "", hs_Next(), hs_Next( "x" ), hs_Next( 99 ), hs_Close(), hs_Close( "x" ), hs_Close( 99 )
   ? "", hs_Filter(), hs_Filter( "" ), hs_Filter( "rdd_hsx_b" ), hs_Filter( 99, "x" ), hs_Filter( "x", 5 )
   ? "add to an empty one:", hs_Add( h, "abc" ), hs_Replace( h, "zz", 1.7 ), hs_IfDel( h, 1 ), hs_Set( h, "" ), ;
      hs_Next( h ), hs_Next( h )
   ? "closed by its own key (xbase):", hs_Add( h, {|| hs_Close( h ), "x" } ), hs_KeyCount( h ), hs_Close( h )

   // a key expression stored as text, and one given as a block (not stored)
   h := hs_Create( "rdd_hsx_e", 1, 3, NIL, 9, "Upper( 'x' ) + 'yz'" )
   ? "text key (xbase: lDeleted taken):", h, hs_Add( h ), hs_Add( h, , .T. ), hs_IfDel( h, 2 ), ;
      hs_Set( h, "XYZ" ), hs_Next( h ), hs_Next( h ), hs_Replace( h, , 1 ), hs_Close( h )
   h := hs_Open( "rdd_hsx_e", , 0 )
   ? "kept:", h, hs_Add( h ), hs_KeyCount( h ), hs_Verify( h, , "YZ", 2 ), hs_Close( h )
   h := hs_Create( "rdd_hsx_f", 1, 1, "x", 3, {|| "blk" } )
   ? "block key:", h, hs_Add( h ), hs_Close( h ), h := hs_Open( "rdd_hsx_f", , 0 ), hs_Add( h ), hs_Close( h )

   FOR EACH a IN { "a", "b", "c", "d", "e", "f" }
      FErase( "rdd_hsx_" + a + ".hsx" )
   NEXT
RETURN

// The entries hs_Next() finds for a value.
STATIC PROCEDURE Matches( h, cValue )
   LOCAL n, cList := ""
   ? "find [" + cValue + "]:", hs_Set( h, cValue )
   DO WHILE ( n := hs_Next( h ) ) > 0
      cList += " " + LTrim( Str( n ) )
   ENDDO
   ?? cList, n
RETURN

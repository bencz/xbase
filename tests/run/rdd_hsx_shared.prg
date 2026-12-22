// HiPer-SEEK indexes open shared: two handles of one flow see each other's entries and marks at once (the reference
// answers hs_IfDel() from what a handle read before), hs_Set() counts the entries another handle added; an index
// open exclusive keeps other openings out, and one open shared keeps out an exclusive opening and hs_Create(). The
// handles are a flow's own: a thread starts with none, numbers its own from 0, and those left open are written and
// closed when it ends. Threads adding to one shared index at once each wait for the header's lock: every entry lands,
// and each thread's texts are found where it put them. The files start with "rdd_hsx_shared" and are deleted at the
// end.
#define THREADS 4
#define EACH    200

PROCEDURE Main()
   LOCAL h, h2, n, aThreads := {}, nFailed := 0, aFound

   h := hs_Create( "rdd_hsx_shared" )
   ? "made:", hs_Add( h, "first entry" ), hs_Close( h )
   h := hs_Open( "rdd_hsx_shared", , 0 )
   h2 := hs_Open( "rdd_hsx_shared", , 0 )
   ? "two handles:", h, h2, hs_Add( h, "shared one" ), hs_KeyCount( h2 ), hs_Set( h2, "one" ), hs_Next( h2 ), ;
      hs_Next( h2 )
   ? "marks:", hs_Delete( h, 2 ), hs_IfDel( h2, 2 ), hs_Replace( h2, "two", 2 ), hs_IfDel( h, 2 ), ;
      hs_Delete( h2, 2 ), hs_Undelete( h, 2 ), hs_IfDel( h2, 2 )
   ? "set counts again:", hs_Set( h, "marks" ), hs_Next( h ), hs_Add( h2, "x marks" ), hs_Set( h, "marks" ), ;
      hs_Next( h ), hs_Next( h )
   ? "exclusive kept out:", hs_Open( "rdd_hsx_shared", , 1 ), hs_Open( "rdd_hsx_shared", , 3 ), ;
      hs_Create( "rdd_hsx_shared" ), hs_Close( h2 ), hs_Close( h )
   h := hs_Open( "rdd_hsx_shared", , 1 )
   ? "exclusive keeps out:", h, hs_Open( "rdd_hsx_shared", , 0 ), hs_Open( "rdd_hsx_shared", , 2 ), ;
      hs_Create( "rdd_hsx_shared" ), hs_Close( h )

   h := hs_Open( "rdd_hsx_shared", , 0 )
   ? "a thread's own handles:", h, ThreadStart( {|| ThreadHandles( h ) } ):Join(), hs_KeyCount( h ), hs_Close( h ), ;
      hs_Close( hs_Open( "rdd_hsx_shared", , 1 ) )
   ThreadStart( {|| Unclosed() } ):Join()
   h := hs_Open( "rdd_hsx_shared3" )
   ? "left open, written when the thread ended:", h, hs_KeyCount( h ), hs_Close( h )

   h := hs_Create( "rdd_hsx_shared2" )
   hs_Close( h )
   FOR n := 1 TO THREADS
      AAdd( aThreads, ThreadStart( {| nWho | Adds( nWho ) }, n ) )
   NEXT
   FOR n := 1 TO THREADS
      nFailed += aThreads[ n ]:Join()
   NEXT
   h := hs_Open( "rdd_hsx_shared2", , 0 )
   ? "threads:", hs_KeyCount( h ), nFailed
   FOR n := 1 TO THREADS
      aFound := Entries( h, "w" + LTrim( Str( n ) ) + "x" )
      ?? "", Len( aFound ) >= EACH
   NEXT
   hs_Close( h )
   FErase( "rdd_hsx_shared.hsx" )
   FErase( "rdd_hsx_shared2.hsx" )
   FErase( "rdd_hsx_shared3.hsx" )
RETURN

// A thread that leaves an exclusive index open with entries not yet written.
STATIC PROCEDURE Unclosed()
   LOCAL h := hs_Create( "rdd_hsx_shared3" )
   hs_Add( h, "one" )
   hs_Add( h, "two" )
   hs_Add( h, "three" )
RETURN

// A thread: the handle of the flow that started it is none of its own; its own start at 0; one left open closes when
// it ends. Returns what it added.
STATIC FUNCTION ThreadHandles( hOuter )
   LOCAL h
   QOut( " in the thread:", hs_KeyCount( hOuter ), h := hs_Open( "rdd_hsx_shared", , 0 ), hs_Add( h, "from a thread" ) )
RETURN hs_KeyCount( h )

// Adds EACH entries "w<n>x ..." to the shared index: the number that failed.
STATIC FUNCTION Adds( nWho )
   LOCAL h := hs_Open( "rdd_hsx_shared2", , 0 ), n, nFailed := 0
   FOR n := 1 TO EACH
      IF hs_Add( h, "w" + LTrim( Str( nWho ) ) + "x entry " + LTrim( Str( n ) ) ) < 1
         nFailed++
      ENDIF
   NEXT
   hs_Close( h )
RETURN nFailed

// The entries that may hold a value.
STATIC FUNCTION Entries( h, cValue )
   LOCAL a := {}, n
   hs_Set( h, cValue )
   DO WHILE ( n := hs_Next( h ) ) > 0
      AAdd( a, n )
   ENDDO
RETURN a

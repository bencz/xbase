// HiPer-SEEK key expressions given as text, compiled while another thread only allocates (its collections move and
// free young objects at any time, also while this thread waits in a file operation): every path that compiles one
// (hs_Create(), hs_Open() shared, exclusive and read-only, hs_Index()) keeps the block for hs_Add(), hs_Verify() and
// hs_Filter() to evaluate, with many indexes open at once, again and again. The files start with "rdd_hsx_gc" and are
// deleted at the end.
#define REPEATS 10
#define ROUNDS  120

PROCEDURE Main()
   LOCAL aStop := { .F. }, oThread, aWrong := { 0, 0, 0, 0, 0, 0 }, n, i
   FIELD NAME
   dbCreate( "rdd_hsx_gc", { { "NAME", "C", 10, 0 } } )
   USE rdd_hsx_gc
   FOR i := 1 TO 20
      APPEND BLANK
      REPLACE NAME WITH "row" + Str( i, 3 )
   NEXT
   oThread := ThreadStart( {|| Allocate( aStop ) } )
   FOR n := 1 TO REPEATS
      aWrong[ 1 ] += Created()
      FOR i := 0 TO 3
         aWrong[ i + 2 ] += Opened( i )
      NEXT
      aWrong[ 6 ] += Indexed()
   NEXT
   aStop[ 1 ] := .T.
   oThread:Join()
   ? "created:", aWrong[ 1 ]
   ? "opened in modes 0 to 3:", aWrong[ 2 ], aWrong[ 3 ], aWrong[ 4 ], aWrong[ 5 ]
   ? "indexed:", aWrong[ 6 ]
   dbClearFilter()
   CLOSE
   FOR i := 1 TO ROUNDS
      FErase( Name( i ) + ".hsx" )
   NEXT
   FErase( "rdd_hsx_gc.dbf" )
RETURN

// Indexes made with a key text, kept open while each adds and verifies: the entries that went wrong.
STATIC FUNCTION Created()
   LOCAL aHandles := {}, i, h, nWrong := 0
   FOR i := 1 TO ROUNDS
      h := hs_Create( Name( i ), , , , , "Replicate( Chr( 72 ), 3 ) + Space( 3 )" )
      AAdd( aHandles, h )
      IF hs_Add( h ) != 1 .OR. hs_Verify( h, , "HHH", 1 ) != 1
         nWrong++
      ENDIF
   NEXT
   AEval( aHandles, {| h | hs_Close( h ) } )
RETURN nWrong

// The same indexes opened in a mode, their key text read from the file.
STATIC FUNCTION Opened( nMode )
   LOCAL aHandles := {}, i, nWrong := 0
   FOR i := 1 TO ROUNDS
      AAdd( aHandles, hs_Open( Name( i ), , nMode ) )
   NEXT
   FOR i := 1 TO ROUNDS
      IF hs_Verify( aHandles[ i ], , "HHH", 1 ) != 1 .OR. ( nMode < 2 .AND. hs_Add( aHandles[ i ] ) < 1 )
         nWrong++
      ENDIF
   NEXT
   AEval( aHandles, {| h | hs_Close( h ) } )
RETURN nWrong

// Indexes of the table with a key text, then an entry added and a filter of each.
STATIC FUNCTION Indexed()
   LOCAL aHandles := {}, i, nWrong := 0
   FOR i := 1 TO ROUNDS / 4
      AAdd( aHandles, hs_Index( Name( i ), "Upper( NAME ) + Space( 2 )", , 1 ) )
   NEXT
   FOR i := 1 TO ROUNDS / 4
      IF hs_Add( aHandles[ i ] ) != 21 .OR. hs_Filter( aHandles[ i ], "row" ) != 20
         nWrong++
      ENDIF
   NEXT
   AEval( aHandles, {| h | hs_Close( h ) } )
RETURN nWrong

STATIC FUNCTION Name( i )
RETURN "rdd_hsx_gc" + LTrim( Str( i ) )

// Allocates until told to stop.
STATIC PROCEDURE Allocate( aStop )
   LOCAL a := {}, i := 0
   DO WHILE ! aStop[ 1 ]
      AAdd( a, { Replicate( "z", i % 50 ), i } )
      IF Len( a ) > 5000
         a := {}
      ENDIF
      i++
   ENDDO
RETURN

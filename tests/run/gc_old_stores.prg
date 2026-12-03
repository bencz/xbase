// Stores into old containers (after a full collection) of old values, which need no record, and of young values,
// which must survive the next young collections: array elements (small arrays, and large ones whose cards are
// recorded), ranges of them (ACopy, AFill), hash keys and values, object variables. Allocation in between makes the
// young collections run (__GcCollect( .T. ) forces one).
PROCEDURE Main()
   LOCAL aSmall := Array( 4 ), aLarge := Array( 5000 ), hMap := { => }, oBox := Box():New(), aOld, n, nBad := 0
   aOld := { "old" + Str( 1, 1 ), { 1, 2 } }
   __GcCollect() // everything above is old now
   aSmall[ 1 ] := aOld[ 1 ]                 // old into old: nothing to record
   aSmall[ 2 ] := "young" + Str( 2, 1 )     // young into old
   aLarge[ 10 ] := aOld[ 2 ]
   aLarge[ 4000 ] := { "young", 4000 }
   ACopy( { aOld[ 1 ], "young" + Str( 3, 1 ), aOld[ 2 ] }, aLarge, 1, 3, 2000 )
   AFill( aSmall, "young" + Str( 4, 1 ), 3, 2 )
   hMap[ aOld[ 1 ] ] := "young" + Str( 5, 1 ) // old key, young value
   hMap[ "young" + Str( 6, 1 ) ] := aOld[ 2 ] // young key, old value
   oBox:xValue := { "young", 7 }
   FOR n := 1 TO 20
      Churn()
      __GcCollect( .T. )
   NEXT
   nBad += Check( aSmall[ 1 ] == "old1", "small old" )
   nBad += Check( aSmall[ 2 ] == "young2", "small young" )
   nBad += Check( aSmall[ 3 ] == "young4" .AND. aSmall[ 4 ] == "young4", "small fill" )
   nBad += Check( aLarge[ 10 ][ 2 ] == 2, "large old" )
   nBad += Check( aLarge[ 4000 ][ 2 ] == 4000, "large young" )
   nBad += Check( aLarge[ 2000 ] == "old1" .AND. aLarge[ 2001 ] == "young3" .AND. aLarge[ 2002 ][ 1 ] == 1, "range" )
   nBad += Check( hMap[ "old1" ] == "young5", "hash value" )
   nBad += Check( hMap[ "young6" ][ 2 ] == 2, "hash key" )
   nBad += Check( oBox:xValue[ 2 ] == 7, "object variable" )
   __GcCollect()
   nBad += Check( aLarge[ 4000 ][ 1 ] == "young" .AND. hMap[ "young6" ][ 1 ] == 1, "after a full collection" )
   OutStd( IIf( nBad == 0, "all kept", LTrim( Str( nBad ) ) + " lost" ), Chr( 10 ) )
RETURN

STATIC FUNCTION Check( lOk, cWhat )
   IF !lOk
      OutStd( "lost:", cWhat, Chr( 10 ) )
   ENDIF
RETURN IIf( lOk, 0, 1 )

STATIC PROCEDURE Churn()
   LOCAL a := {}, n
   FOR n := 1 TO 2000
      AAdd( a, { n, Str( n ) } )
   NEXT
RETURN

CLASS Box
   VAR xValue
ENDCLASS

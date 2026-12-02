// File names as DOS programs write them (docs/runtime.md#files): an extension added to a name takes its case (CASEUP
// gives CASEUP.DBF), and a name with no file of its exact spelling finds one spelled otherwise. The files start with
// "caseup", "caselow" or "CaseMix" and are deleted at the end.
PROCEDURE Main()
   LOCAL aDir, h, n

   dbCreate( "CASEUP", { { "NAME", "C", 10, 0 }, { "NOTES", "M", 10, 0 } } )
   dbCreate( "caselow", { { "NAME", "C", 10, 0 } } )
   dbCreate( "CaseMix", { { "NAME", "C", 10, 0 } } )
   ? Names( "CASEUP.*" ), Names( "caselow.*" ), Names( "CaseMix.*" )

   ? "-- found apart from case"
   ? File( "CASEUP.DBF" ), File( "caseup.dbf" ), File( "CaseUp.Dbf" ), File( "CASELOW.DBF" ), File( "nothere.dbf" )
   USE caseup NEW // caseup.dbf is CASEUP.DBF, its memo CASEUP.DBT
   APPEND BLANK
   REPLACE NAME WITH "up", NOTES WITH "a memo"
   INDEX ON NAME TO CASEIDX
   ? Alias(), LastRec(), Trim( NAME ), NOTES, Names( "caseidx.*" )
   CLOSE
   USE CASELOW NEW
   SET INDEX TO caseidx // no such order of this table: the name finds CASEIDX.NTX
   ? Alias(), LastRec(), IndexKey( 1 )
   CLOSE

   ? "-- masks"
   aDir := Directory( "case*.dbf" )
   ASort( aDir, , , {| a, b | a[ 1 ] < b[ 1 ] } )
   AEval( aDir, {| a | QQOut( " " + a[ 1 ] ) } )

   ? "-- low-level functions"
   h := FOpen( "Caseup.Dbt" )
   ? h >= 0, FError()
   FClose( h )
   h := FCreate( "CASEMIX.DBF" ) // made anew: the file there, not a second one
   FClose( h )
   ? Names( "casemix.*" ), Directory( "CaseMix.dbf" )[ 1 ][ 2 ]
   ? Directory( "casemix.DBF" )[ 1 ][ 1 ] // an exact name otherwise spelled: the entry as it is spelled
   ? FRename( "casemix.dbf", "CASEREN.DBF" ), Names( "CaseRen.*" ), Names( "casemix.*" )
   FClose( FCreate( "caseRen.txt" ) )
   FClose( FCreate( "caseOther.txt" ) )
   ? FRename( "CASEREN.TXT", "CaseRen.Txt" ), FError(), Names( "caseren.txt" ) // its case changes
   ? FRename( "caseother.txt", "CASEREN.TXT" ), FError(), Names( "case*.txt" ) // another file: it exists
   n := FErase( "caseren.TXT" ) + FErase( "CASEOTHER.txt" )
   AEval( { "caseup.dbf", "CASEUP.dbt", "caselow.DBF", "caseren.dbf", "CaseIdx.ntx" }, ;
          {| c | n += IIF( FErase( c ) == 0, 1, 0 ) } )
   ? n, Len( Directory( "case*.*" ) )
RETURN

// The names of the files a mask finds, sorted, as they are spelled.
STATIC FUNCTION Names( cMask )
   LOCAL aNames := {}
   AEval( Directory( cMask ), {| a | AAdd( aNames, a[ 1 ] ) } )
   ASort( aNames )
   IF Empty( aNames )
      RETURN "(none)"
   ENDIF
RETURN AJoin( aNames )

STATIC FUNCTION AJoin( a )
   LOCAL c := "", k
   FOR k := 1 TO Len( a )
      c += IIF( k > 1, ",", "" ) + a[ k ]
   NEXT
RETURN c

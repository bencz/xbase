// A database driver written in xBase (docs/rdd.md#drivers-written-in-xbase): ARRAYS keeps its tables in memory, by
// name, registered in an INIT procedure; the commands, the copies to and from DBF, LINQ over its work area, its
// errors. The files start with "rdd_object_driver", deleted at the end.
#include "error.ch"

STATIC s_hTables := { => } // the ARRAYS tables by name: { aStruct, aRecords, aDeleted }

INIT PROCEDURE RegisterArrays()
   ArraysDriver():New( "arrays" ):Register()
RETURN

PROCEDURE Main()
   LOCAL n, nTotal, a
   ErrorBlock( {| e | QOut( "ERR", e:subSystem, e:subCode, e:description, "[" + e:operation + "]" ), Break( e ) } )

   dbCreate( "people", { { "NAME", "C", 10, 0 }, { "AGE", "N", 3, 0 }, { "BORN", "D", 8, 0 }, { "OK", "L", 1, 0 } }, ;
             "ARRAYS" )
   USE people VIA "ARRAYS" NEW
   ? RddName(), Alias(), FCount(), LastRec(), Eof(), Bof(), dbStruct()[ 3 ][ 2 ]
   FOR n := 1 TO 4
      APPEND BLANK
      REPLACE NAME WITH "P" + LTrim( Str( n ) ), AGE WITH n * 10, BORN WITH SToD( "2000010" + LTrim( Str( n ) ) ), ;
              OK WITH n % 2 == 0
   NEXT
   ? LastRec(), RecNo(), NAME, AGE, BORN, OK
   GO TOP
   DO WHILE ! Eof()
      ?? " " + Trim( NAME )
      SKIP
   ENDDO
   ? Eof(), RecNo()
   GO 2
   DELETE
   ? Deleted(), RecNo()
   SET DELETED ON
   COUNT TO n
   SUM AGE TO nTotal
   ? n, nTotal
   SET DELETED OFF
   GO 2
   RECALL
   LOCATE FOR AGE > 25
   ? Found(), RecNo(), NAME
   SET FILTER TO OK
   GO TOP
   ? RecNo(), NAME
   SET FILTER TO
   GO 1
   ? Try( {|| FIELD->AGE := "x" } ), AGE // a value of another type: nothing written
   ? Try( {|| FIELD->AGE := 12345 } ), AGE // too wide: the stars a DBF field holds then, read as 0

   ? "-- LINQ", people:Where( {| p | p:AGE > 15 } ):Count(), people:First():NAME
   a := ( FROM p IN people WHERE p:OK ORDER BY p:AGE DESCENDING SELECT p:NAME ):ToArray()
   ? Len( a ), a[ 1 ]

   ? "-- copies"
   COPY TO rdd_object_driver_a // its records through their bytes as DBF stores them
   USE rdd_object_driver_a NEW
   ? LastRec(), NAME, AGE, BORN, OK
   CLOSE
   SELECT people
   ZAP
   ? LastRec()
   APPEND FROM rdd_object_driver_a
   ? LastRec(), NAME
   GO 3
   ? NAME, AGE, BORN

   ? "-- errors"
   ? Try( {|| ordCreate( "x", , "NAME" ) } )
   ? Try( {|| dbUseArea( .T., "ARRAYS", "nothing" ) } )
   ? Try( {|| dbUseArea( .T., "ARRAYS", "broken" ) } )
   ? Try( {|| people->( dbGoto( 99 ) ), people->NAME } ) // past the last: the blank record
   CLOSE ALL
   FErase( "rdd_object_driver_a.dbf" )
RETURN

STATIC FUNCTION Try( b )
   LOCAL oError, x
   BEGIN SEQUENCE
      x := Eval( b )
   RECOVER USING oError
      RETURN "failed"
   END SEQUENCE
RETURN IIF( ValType( x ) == "C", "[" + x + "]", x )

CLASS ArraysDriver INHERIT DatabaseDriver
   METHOD Create( cPath, aStruct )
   METHOD Open( cPath, lReadonly, lExclusive )
ENDCLASS

METHOD Create( cPath, aStruct ) CLASS ArraysDriver
   s_hTables[ Upper( cPath ) ] := { aStruct, {}, {} }
RETURN .T.

METHOD Open( cPath, lReadonly, lExclusive ) CLASS ArraysDriver
   IF Upper( cPath ) == "BROKEN"
      RETURN BrokenTable():New()
   ENDIF
   IF ! Upper( cPath ) $ s_hTables
      RETURN NIL // the work area raises its Open error
   ENDIF
RETURN ArraysTable():New( s_hTables[ Upper( cPath ) ] )

// A table in memory: its records arrays of values, the current one past the last when on none.
CLASS ArraysTable INHERIT DriverTable
   VAR aTable
   VAR nRecord INIT 0
   METHOD New( aTable ) INLINE ::aTable := aTable, Self
   METHOD Fields() INLINE ::aTable[ 1 ]
   METHOD LastRec() INLINE Len( ::aTable[ 2 ] )
   METHOD GoTo( nRecord ) INLINE ::nRecord := nRecord, .T.
   METHOD Get( nField )
   METHOD Put( nField, xValue ) INLINE ::aTable[ 2 ][ ::nRecord ][ nField ] := xValue, .T.
   METHOD Append()
   METHOD Deleted() INLINE ::nRecord >= 1 .AND. ::nRecord <= ::LastRec() .AND. ::aTable[ 3 ][ ::nRecord ]
   METHOD SetDeleted( lDeleted ) INLINE ::aTable[ 3 ][ ::nRecord ] := lDeleted
   METHOD Zap() INLINE ASize( ::aTable[ 2 ], 0 ), ASize( ::aTable[ 3 ], 0 ), .T.
ENDCLASS

METHOD Get( nField ) CLASS ArraysTable
   LOCAL aField := ::aTable[ 1 ][ nField ]
   IF ::nRecord < 1 .OR. ::nRecord > ::LastRec()
      SWITCH aField[ 2 ] // the blank record
      CASE "N"
         RETURN 0
      CASE "D"
         RETURN SToD( "" )
      CASE "L"
         RETURN .F.
      ENDSWITCH
      RETURN Space( aField[ 3 ] )
   ENDIF
RETURN ::aTable[ 2 ][ ::nRecord ][ nField ]

METHOD Append() CLASS ArraysTable
   LOCAL aRecord := Array( Len( ::aTable[ 1 ] ) ), k
   ::nRecord := 0
   FOR k := 1 TO Len( aRecord )
      aRecord[ k ] := ::Get( k )
   NEXT
   AAdd( ::aTable[ 2 ], aRecord )
   AAdd( ::aTable[ 3 ], .F. )
   ::nRecord := ::LastRec()
RETURN ::nRecord

// A table whose fields are no structure: its Open error is Corruption.
CLASS BrokenTable INHERIT DriverTable
   METHOD Fields() INLINE { { "X", "Q", 1, 0 } }
   METHOD LastRec() INLINE 0
   METHOD GoTo( nRecord ) INLINE .T.
   METHOD Get( nField ) INLINE NIL
ENDCLASS

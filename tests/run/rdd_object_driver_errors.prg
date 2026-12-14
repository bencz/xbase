// A driver written in xBase whose tables misbehave (docs/rdd.md#drivers-written-in-xbase): every table's Close() runs
// at CLOSE ALL though one raises; a table whose Fields() fails is closed; a GoTo() that fails leaves the blank record;
// results that are not logicals count as done; a default registered follows a replacement of its name; lKeep gives
// way to another driver of the name, before or after it; an Append() answering AppendLocked() is a shared area's
// append lock error (NetErr() with the default handler), an exclusive one's write error, as another negative number.
STATIC s_aLog := {}

INIT PROCEDURE RegisterDrivers()
   ? FakeDriver():New( "fake", "first" ):Register( .T. )
   ? FakeDriver():New( "fake", "second" ):Register()       // the default follows the name
   ? FakeDriver():New( "kept", "mine" ):Register()
   ? FakeDriver():New( "kept", "theirs" ):Register( , .T. ) // gives way: .F.
   ? FakeDriver():New( "later", "kept" ):Register( , .T. )
   ? FakeDriver():New( "later", "replacing" ):Register()
RETURN

PROCEDURE Main()
   LOCAL oError
   USE anything ALIAS a1 NEW
   ? RddName(), Trim( FIELD->TEXT )
   USE anything VIA "KEPT" ALIAS a2 NEW
   ? Trim( FIELD->TEXT )
   USE anything VIA "LATER" ALIAS a3 NEW
   ? Trim( FIELD->TEXT )

   ? "-- GoTo fails"
   USE badgoto VIA "FAKE" ALIAS a4 NEW
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      GO 2
   RECOVER USING oError
      ? oError:subCode, oError:description
   END SEQUENCE
   ? Eof(), RecNo(), "[" + FIELD->TEXT + "]"
   GO 1
   ? Eof(), Trim( FIELD->TEXT )

   ? "-- Fields fails"
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      USE badfields VIA "FAKE" ALIAS a5 NEW
   RECOVER USING oError
      ? oError:subCode, oError:description
   END SEQUENCE
   ? Len( s_aLog ), s_aLog[ Len( s_aLog ) ]

   ? "-- CLOSE ALL"
   USE badclose VIA "FAKE" ALIAS a6 NEW
   ASize( s_aLog, 0 )
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      CLOSE ALL
   RECOVER USING oError
      ? oError:description
   END SEQUENCE
   ASort( s_aLog )
   AEval( s_aLog, {| c | QOut( c ) } )
   ? Select( "A1" ), Select( "A6" )

   ? "-- Append locked"
   USE locked VIA "FAKE" ALIAS a7 NEW SHARED
   ? Failure( {|| dbAppend() } ), LastRec()
   APPEND BLANK
   ? NetErr(), RecNo()
   USE locked VIA "FAKE" ALIAS a8 EXCLUSIVE
   ? Failure( {|| dbAppend() } )
   USE negative VIA "FAKE" ALIAS a9 SHARED
   ? Failure( {|| dbAppend() } )
   CLOSE ALL
RETURN

STATIC FUNCTION Failure( bWork )
   LOCAL oError, cOut := "none"
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      Eval( bWork )
   RECOVER USING oError
      cOut := oError:subSystem + "/" + LTrim( Str( oError:subCode ) ) + " " + LTrim( Str( oError:genCode ) ) + " " + ;
              oError:description
   END SEQUENCE
RETURN cOut

CLASS FakeDriver INHERIT DatabaseDriver
   VAR cText
   METHOD New( cName, cText ) INLINE ::Super:New( cName ), ::cText := cText, Self
   METHOD Open( cPath, lReadonly, lExclusive ) INLINE FakeTable():New( ::cText, Lower( cPath ) )
ENDCLASS

// One record; a path names how it fails. Its answers are numbers and NIL, not logicals.
CLASS FakeTable INHERIT DriverTable
   VAR cText
   VAR cHow
   VAR nRecord INIT 0
   METHOD New( cText, cHow ) INLINE ::cText := cText, ::cHow := cHow, Self
   METHOD Fields()
   METHOD LastRec() INLINE 2
   METHOD GoTo( nRecord )
   METHOD Get( nField ) INLINE PadR( ::cText + " " + LTrim( Str( ::nRecord ) ), 20 )
   METHOD Flush( lHeader ) INLINE 1
   METHOD Append() INLINE IIF( ::cHow == "locked", ::AppendLocked(), -5 )
   METHOD Close()
ENDCLASS

METHOD Fields() CLASS FakeTable
   IF ::cHow == "badfields"
      RETURN 1 + "x"
   ENDIF
RETURN { { "TEXT", "C", 20, 0 } }

METHOD GoTo( nRecord ) CLASS FakeTable
   IF ::cHow == "badgoto" .AND. nRecord == 2
      RETURN .F.
   ENDIF
   ::nRecord := nRecord
RETURN nRecord // not a logical: done

METHOD Close() CLASS FakeTable
   AAdd( s_aLog, "closed " + ::cText + " " + ::cHow )
   IF ::cHow == "badclose"
      RETURN 1 + "x"
   ENDIF
RETURN NIL

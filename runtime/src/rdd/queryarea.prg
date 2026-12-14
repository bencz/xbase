// USE QUERY (docs/data.md#work-areas-and-queries): a query's elements as the records of a work area, through this
// file's driver QUERY (a DatabaseDriver: docs/rdd.md#drivers-written-in-xbase). The query runs as the area opens; its
// records are numbered in its order. A query of one writable table (a WorkArea, a DbfTable) of the operators
// __AreaRecords() applies has that table's fields, and its records are the table's: the area reads a record's values
// from the table as it moves to it, and REPLACE, DELETE, RECALL and APPEND BLANK change the table's records, in the
// alias's area (its locks those the query's area takes, released with it) or a Database's table's own one. Any other
// query is read-only; its elements are rows (Row objects) of one list of columns, kept as they were, its fields those
// of the columns: one a Select gives as a table's field (c:NAME) keeps that field's type, length and decimals, AsField(
// xValue, cType, nLength, nDecimals ) gives them, and another takes those its values need.
#include "dbinfo.ch"
#include "dbstruct.ch"
#include "error.ch"
#include "set.ch"

#define QUERY_DRIVER "QUERY"
#define QUERY_ALIAS  "QUERY"

STATIC s_hPending // the tables __dbUseQuery made, by the token it opens each by, until the driver's Open() takes it
STATIC s_oPending // their Mutex
STATIC s_oTokens  // the tokens' count

INIT PROCEDURE QueryAreas()
   s_hPending := { => }
   s_oPending := Mutex()
   s_oTokens := AtomicInt()
   QueryDriver():New( QUERY_DRIVER ):Register()
RETURN

// __dbUseQuery( oQuery, [cAlias], [lNew] ): USE QUERY's work, a work area of the query's records, its alias cAlias
// (QUERY without one), in a new area with lNew (current even when the query gives none, as USE ... NEW's). Without
// lNew, the current area must not be the one the query changes the table in: opening the query there would close it.
FUNCTION __dbUseQuery( oQuery, cAlias, lNew )
   LOCAL lUsing := .F.
   lNew := lNew == .T.
   BEGIN SEQUENCE
      lUsing := UseQuery( oQuery, cAlias, lNew )
   ALWAYS
      IF lNew .AND. ! lUsing // as USE ... NEW's, which selects the area first
         dbSelectArea( 0 )
      ENDIF
   END SEQUENCE
RETURN NIL

// __dbUseQuery()'s work: whether it came to open the area (dbUseArea(), which selects a new area itself).
STATIC FUNCTION UseQuery( oQuery, cAlias, lNew )
   LOCAL oTable, cToken
   IF ! ValType( oQuery ) == "O" .OR. ! ObjImplements( oQuery, "IQueryable" )
      __DataNotTable( "Not a query" )
      RETURN .F.
   ENDIF
   oTable := QueryTable():New( oQuery )
   IF oTable:Failed()
      RETURN .F.
   ENDIF
   IF ! lNew .AND. oTable:Writable() .AND. oTable:Area() == Select()
      oTable:Close()
      __DataNotTable( "The query's table is in the current area: USE QUERY ... NEW" )
      RETURN .F.
   ENDIF
   cToken := QUERY_DRIVER + LTrim( Str( s_oTokens:Add( 1 ) ) )
   SYNCHRONIZED s_oPending
      s_hPending[ cToken ] := oTable
   END
   BEGIN SEQUENCE
      dbUseArea( lNew, QUERY_DRIVER, cToken, IIF( Empty( cAlias ), QUERY_ALIAS, cAlias ), oTable:Shared(), ;
                 ! oTable:Writable() )
   ALWAYS
      IF Taken( cToken ) != NIL // the area did not open: no Close() comes
         oTable:Close()
      ENDIF
   END SEQUENCE
RETURN .T.

// AsField( xValue, cType, [nLength], [nDecimals] ): xValue; as a column of a query's Select, the field USE QUERY makes
// of it (dbStruct()'s type, length and decimals).
FUNCTION AsField( xValue, cType, nLength, nDecimals )
RETURN xValue

// The table waiting under the token the path cPath ends with, taken off (NIL: none). The path is the token as the work
// area made it a file's (SET DEFAULT's directory or drive before it, SET FILECASE's letter case).
STATIC FUNCTION Taken( cPath )
   LOCAL cName := Upper( cPath ), cToken, oTable
   SYNCHRONIZED s_oPending
      FOR EACH cToken IN HKeys( s_hPending )
         IF Right( cName, Len( cToken ) ) == cToken .AND. ;
            ( Len( cName ) == Len( cToken ) .OR. SubStr( cName, Len( cName ) - Len( cToken ), 1 ) $ "/\:" )
            oTable := s_hPending[ cToken ]
            HDel( s_hPending, cToken )
            EXIT
         ENDIF
      NEXT
   END
RETURN oTable

STATIC CLASS QueryDriver INHERIT DatabaseDriver
   EXPORTED:
   // The table __dbUseQuery left under the token of cPath; NIL for another path (the area's open error).
   METHOD Open( cPath, lReadonly, lExclusive ) INLINE Taken( cPath )
ENDCLASS

// The table of a query. A writable one changes the table's records in an area of the table: an alias's area (its
// locks those the query's area takes through it), a Database's table's own one (the query another user of it).
STATIC CLASS QueryTable INHERIT DriverTable
   EXPORTED:
   METHOD New( oQuery )
   METHOD Fields() INLINE ::aFields
   METHOD LastRec() INLINE Len( ::aRows )
   METHOD GoTo( nRecord )
   METHOD Get( nField ) INLINE ::aValues[ nField ]
   METHOD Put( nField, xValue )
   METHOD Append()
   METHOD Deleted() INLINE ::lDeleted
   METHOD SetDeleted( lDeleted )
   METHOD Flush( lHeader ) INLINE ::Commit()
   METHOD Sync() INLINE ::Commit()
   METHOD Lock( nRecord, lOn )
   METHOD Close()
   // Whether its records are a table's, which it changes.
   METHOD Writable() INLINE ::nArea > 0
   // The area it changes the table in, checked: closed or reused, DBCMD/2001.
   METHOD Area() INLINE IIF( ::lOwnArea, ( __AreaCheck( ::nArea, ::nGeneration ), ::nArea ), ::oSource:Number() )
   // Whether the area is shared: when the table is.
   METHOD Shared() INLINE ::Writable() .AND. ( ::Area() )->( dbInfo( DBI_SHARED ) )
   // Whether the query gave no table (its error raised).
   METHOD Failed() INLINE ::lFailed
   HIDDEN:
   VAR aFields INIT {}
   VAR aRows INIT {}        // a read-only table's records' values; a writable one's record numbers, each in an array
   VAR aValues INIT {}      // the current record's values
   VAR lDeleted INIT .F.    // the current record's deleted mark
   VAR oSource              // the WorkArea whose area it changes the table in
   VAR nArea INIT 0         // the area it changes the table in
   VAR lOwnArea INIT .F.    // an area of its own, closed with it
   VAR nGeneration INIT 0   // its own area's table (__AreaGeneration())
   VAR nPacks INIT 0        // the PACKs and ZAPs of the table in the area when the query ran
   VAR oTemplate            // a row of the table's fields
   VAR aLocked INIT {}      // the table's records locked through it
   VAR lFileLocked INIT .F. // whether the table's file was locked through it
   VAR nRecord INIT 0
   VAR lFailed INIT .F.
   METHOD Record() INLINE ::aRows[ ::nRecord ][ 1 ]
   METHOD At( nRecord, bWork, xResult )
   METHOD Commit()
   METHOD OfTable( xSource, aChain )
   METHOD OfRows( aElements, aChain, xSource )
   METHOD Release()
ENDCLASS

METHOD New( oQuery ) CLASS QueryTable
   LOCAL aChain := __QueryChain( oQuery:Expression() ), xSource := aChain[ 2 ]
   aChain := aChain[ 1 ]
   IF ! OfTable( xSource ) .OR. ! OnlyKept( aChain ) .OR. ! ::OfTable( xSource, aChain )
      ::OfRows( oQuery:ToArray(), aChain, xSource )
   ENDIF
RETURN Self

// The records of xSource that aChain keeps, as a writable table: .F. when the table is read-only (the query then a
// read-only one of its rows); .T. after the error of a table that could not be opened.
METHOD OfTable( xSource, aChain ) CLASS QueryTable
   LOCAL lDone := .F., a
   IF ObjIsKindOf( xSource, "DbfTable" )
      ::nArea := xSource:OpenOwn( .F. )
      ::lOwnArea := .T.
      IF ::nArea == 0
         ::lFailed := .T.
         __DataNotOpen( xSource:Name() )
         RETURN .T.
      ENDIF
      ::nGeneration := __AreaGeneration( ::nArea )
   ELSE
      ::oSource := xSource
      ::nArea := xSource:Number()
   ENDIF
   BEGIN SEQUENCE
      IF __AreaWritable( ::nArea )
         ::aFields := ( ::nArea )->( dbStruct() )
         ::oTemplate := __RowTemplate( Names( ::aFields ) )
         ::nPacks := __AreaPacks( ::nArea )
         FOR EACH a IN __AreaRecords( ::nArea, aChain, ! ::lOwnArea )
            AAdd( ::aRows, { a[ 1 ] } )
         NEXT
         lDone := .T.
      ENDIF
   ALWAYS
      IF ! lDone // read-only, or an error's
         ::Close()
         ::aRows := {}
      ENDIF
   END SEQUENCE
RETURN lDone

// The elements as the records of a read-only table: rows of the same columns, whose fields Fields() gives, and whose
// values those fields hold.
METHOD OfRows( aElements, aChain, xSource ) CLASS QueryTable
   LOCAL nSelect := LastSelect( aChain ), oTree, aNames
   oTree := IIF( nSelect == 0, NIL, aChain[ nSelect ]:Arguments[ 1 ]:Expression() )
   IF oTree != NIL .AND. oTree:Body:Kind() != "HASH"
      oTree := NIL
   ENDIF
   aNames := RowNames( aElements, oTree )
   ::aRows := Values( aElements, aNames )
   ::aFields := Fields( aNames, oTree, Variables( aChain, nSelect, xSource ), ::aRows, nSelect == 0 )
   ::lFailed := ::aRows == NIL .OR. ::aFields == NIL .OR. ! Held( ::aRows, ::aFields )
RETURN NIL

// A writable table's record read from the table (its values and deleted mark), a read-only one's kept; after the
// error of a table packed since (handled), the blank record's values.
METHOD GoTo( nRecord ) CLASS QueryTable
   LOCAL oTemplate := ::oTemplate, a
   ::nRecord := nRecord
   IF nRecord < 1 .OR. nRecord > Len( ::aRows )
      RETURN .T.
   ENDIF
   IF ! ::Writable()
      ::aValues := ::aRows[ nRecord ]
      RETURN .T.
   ENDIF
   IF ! ::At( ::Record(), {|| { __dbRow( oTemplate ):Values(), Deleted() } }, @a )
      a := { Blanks( ::aFields ), .F. }
   ENDIF
   ::aValues := a[ 1 ]
   ::lDeleted := a[ 2 ]
RETURN .T.

// The field written in the table, its value what the field then holds; not after the error of a table packed since
// (handled).
METHOD Put( nField, xValue ) CLASS QueryTable
   LOCAL xHeld
   IF ! ::Writable()
      RETURN ::Super:Put( nField, xValue )
   ENDIF
   IF ::At( ::Record(), {|| FieldPut( nField, xValue ), FieldGet( nField ) }, @xHeld )
      ::aValues[ nField ] := xHeld
   ENDIF
RETURN .T.

// A blank record appended to the table, current: its number; 0 after its error, AppendLocked() when another user's
// lock kept it from being added.
METHOD Append() CLASS QueryTable
   LOCAL nLocked := ::AppendLocked(), nRecord := 0
   IF ! ::Writable()
      RETURN ::Super:Append()
   ENDIF
   ::At( 0, {|| Appended( nLocked ) }, @nRecord )
   IF nRecord == 0 .OR. nRecord == nLocked
      RETURN nRecord
   ENDIF
   AAdd( ::aRows, { nRecord } )
   ::nRecord := Len( ::aRows )
   ::aValues := Blanks( ::aFields )
   ::lDeleted := .F.
RETURN ::nRecord

METHOD SetDeleted( lDeleted ) CLASS QueryTable
   IF ! ::Writable()
      RETURN ::Super:SetDeleted( lDeleted )
   ENDIF
   IF ::At( ::Record(), {|| IIF( lDeleted, dbDelete(), dbRecall() ) } )
      ::lDeleted := lDeleted
   ENDIF
RETURN .T.

// The lock of the table's record that is record nRecord (0: the table's file), taken with lOn, else released: in the
// area it changes the table in, as RLock(), FLock() and UNLOCK there (the area calls it only when shared).
METHOD Lock( nRecord, lOn ) CLASS QueryTable
   LOCAL nArea, nTable, nAt
   IF ! ::Writable()
      RETURN .T.
   ENDIF
   nArea := ::Area()
   IF nRecord == 0
      IF ! lOn
         ::Release()
      ELSEIF ( nArea )->( FLock() )
         ::aLocked := {} // the file lock goes with no record lock
         ::lFileLocked := .T.
      ENDIF
      RETURN ! lOn .OR. ::lFileLocked
   ENDIF
   IF nRecord > Len( ::aRows )
      RETURN .F.
   ENDIF
   nTable := ::aRows[ nRecord ][ 1 ]
   nAt := AScan( ::aLocked, nTable )
   IF ! lOn
      ( nArea )->( dbRUnlock( nTable ) )
      IF nAt > 0
         ADel( ::aLocked, nAt )
         ASize( ::aLocked, Len( ::aLocked ) - 1 )
      ENDIF
      RETURN .T.
   ENDIF
   IF ! ( nArea )->( dbRLock( nTable ) )
      RETURN .F.
   ENDIF
   IF nAt == 0
      AAdd( ::aLocked, nTable )
   ENDIF
RETURN .T.

// The locks taken through it released (none when another table is open in the area now).
METHOD Release() CLASS QueryTable
   LOCAL nTable
   IF __AreaGeneration( ::nArea ) == IIF( ::lOwnArea, ::nGeneration, ::oSource:nGeneration )
      FOR EACH nTable IN ::aLocked
         ( ::nArea )->( dbRUnlock( nTable ) )
      NEXT
      IF ::lFileLocked
         ( ::nArea )->( dbUnlock() )
      ENDIF
   ENDIF
   ::aLocked := {}
   ::lFileLocked := .F.
RETURN NIL

METHOD Commit() CLASS QueryTable
   IF ::Writable()
      ( ::Area() )->( dbCommit() )
   ENDIF
RETURN .T.

// The locks taken through it released, its own area closed, unless another table was opened there meanwhile.
METHOD Close() CLASS QueryTable
   IF ::Writable()
      ::Release()
   ENDIF
   IF ::lOwnArea .AND. ::nArea > 0 .AND. __AreaGeneration( ::nArea ) == ::nGeneration
      ( ::nArea )->( dbCloseArea() )
   ENDIF
   ::nArea := 0
   ::lOwnArea := .F.
   ::oSource := NIL
RETURN NIL

// Whether bWork ran at the table's record nRecord (0: where the area is), its value in xResult; an area of its own
// left there, an alias's record as it was. A table packed or zapped since the query ran (its records renumbered)
// has none of the query's records: DATA/1003, raised.
METHOD At( nRecord, bWork, xResult ) CLASS QueryTable
   IF nRecord > 0 .AND. __AreaPacks( ::Area() ) != ::nPacks
      __DataNotTable( "The table was packed since the query ran" )
      RETURN .F.
   ENDIF
   xResult := ( ::Area() )->( AtRecord( nRecord, bWork, ! ::lOwnArea ) )
RETURN .T.

// bWork's value at record nRecord of the current area (0: where it is); with lRestore, its record as it was after (at
// the end when it was: not Found() nor Bof()).
STATIC FUNCTION AtRecord( nRecord, bWork, lRestore )
   LOCAL nWas := RecNo(), lEof := Eof(), xResult
   IF ! lRestore
      IF nRecord > 0
         dbGoto( nRecord )
      ENDIF
      RETURN Eval( bWork )
   ENDIF
   BEGIN SEQUENCE
      IF nRecord > 0
         dbGoto( nRecord )
      ENDIF
      xResult := Eval( bWork )
   ALWAYS
      dbGoto( IIF( lEof, LastRec() + 1, nWas ) )
   END SEQUENCE
RETURN xResult

// A blank record appended to the current area, current: its number; 0 after its error (raised), nLocked when another
// user's lock kept it from being added (that error not raised: the query's area raises its own).
STATIC FUNCTION Appended( nLocked )
   LOCAL nLast := LastRec(), bError := ErrorBlock(), lLocked := .F., nRecord := 0
   BEGIN SEQUENCE
      ErrorBlock( {| e | IIF( e:genCode == EG_APPENDLOCK, ( lLocked := .T., .F. ), Eval( bError, e ) ) } )
      dbAppend( .F. )
      nRecord := IIF( RecNo() > nLast .AND. ! Eof(), RecNo(), 0 )
   ALWAYS
      ErrorBlock( bError )
   END SEQUENCE
RETURN IIF( lLocked, nLocked, nRecord )

// The blank record's values of fields aFields.
STATIC FUNCTION Blanks( aFields )
   LOCAL aValues := {}, a
   FOR EACH a IN aFields
      AAdd( aValues, __dbFieldHeld( NIL, a[ DBS_TYPE ], a[ DBS_LEN ], a[ DBS_DEC ], QUERY_DRIVER ) )
   NEXT
RETURN aValues

// Whether x is a table a query of whose records keep their numbers: a WorkArea, a DbfTable.
STATIC FUNCTION OfTable( x )
RETURN ValType( x ) == "O" .AND. ( ObjIsKindOf( x, "WorkArea" ) .OR. ObjIsKindOf( x, "DbfTable" ) )

// Whether every operator of aChain only keeps, orders or counts the records, as __AreaRecords() applies them.
STATIC FUNCTION OnlyKept( aChain )
   LOCAL o
   FOR EACH o IN aChain
      IF ! __AreaKeeps( o:Operator )
         RETURN .F.
      ENDIF
   NEXT
RETURN .T.

// Whether operator cOperator leaves the elements what they are (rows of the same columns): it keeps, orders or counts
// them, or drops repeats.
STATIC FUNCTION Keeps( cOperator )
RETURN __AreaKeeps( cOperator ) .OR. cOperator == "DISTINCT"

// The position in aChain of the Select whose rows are the elements (the operators after it Keeps()); 0 for none.
STATIC FUNCTION LastSelect( aChain )
   LOCAL k
   FOR k := Len( aChain ) TO 1 STEP -1
      IF aChain[ k ]:Operator == "SELECT"
         RETURN k
      ENDIF
      IF ! Keeps( aChain[ k ]:Operator )
         RETURN 0
      ENDIF
   NEXT
RETURN 0

// The tables of the range variables the Select at nSelect receives (with none, 0: what the elements are), NIL for one
// that is no table's row: the source's, then each inner one a Join without a result block adds; another operator that
// changes the elements leaves one unknown.
STATIC FUNCTION Variables( aChain, nSelect, xSource )
   LOCAL aVariables := { IIF( OfTable( xSource ), xSource, NIL ) }, k, o
   FOR k := 1 TO IIF( nSelect == 0, Len( aChain ) + 1, nSelect ) - 1
      o := aChain[ k ]
      IF ( o:Operator == "JOIN" .OR. o:Operator == "LEFTJOIN" ) .AND. o:Arguments[ 4 ] == NIL
         AAdd( aVariables, IIF( OfTable( o:Arguments[ 1 ] ), o:Arguments[ 1 ], NIL ) )
      ELSEIF ! Keeps( o:Operator )
         aVariables := { NIL }
      ENDIF
   NEXT
RETURN aVariables

// The names of fields aFields.
STATIC FUNCTION Names( aFields )
   LOCAL aNames := {}, a
   FOR EACH a IN aFields
      AAdd( aNames, a[ DBS_NAME ] )
   NEXT
RETURN aNames

// The columns' names: the first element's (a row), else, with no element, the keys of the Select's hash literal.
STATIC FUNCTION RowNames( aElements, oTree )
   LOCAL aNames := {}, oKey
   IF Len( aElements ) > 0
      RETURN IIF( __RowIs( aElements[ 1 ] ), aElements[ 1 ]:Fields(), {} )
   ENDIF
   IF oTree != NIL
      FOR EACH oKey IN oTree:Body:Keys
         AAdd( aNames, IIF( oKey:Kind() == "CONSTANT" .AND. ValType( oKey:Value ) $ "CM", oKey:Value, "" ) )
      NEXT
   ENDIF
RETURN aNames

// Each element's values, all rows of the columns aNames; NIL after the error of another element, or of no columns.
STATIC FUNCTION Values( aElements, aNames )
   LOCAL aRows := {}, x
   FOR EACH x IN aElements
      IF ! __RowIs( x ) .OR. ! SameNames( x:Fields(), aNames )
         __DataNotTable( "The elements are not rows of one list of columns" )
         RETURN NIL
      ENDIF
      AAdd( aRows, x:Values() )
   NEXT
   IF Len( aNames ) == 0
      __DataNotTable( "No columns" )
      RETURN NIL
   ENDIF
RETURN aRows

STATIC FUNCTION SameNames( aNames, aOther )
   LOCAL k
   IF Len( aNames ) != Len( aOther )
      RETURN .F.
   ENDIF
   FOR k := 1 TO Len( aNames )
      IF ! Upper( aNames[ k ] ) == Upper( aOther[ k ] )
         RETURN .F.
      ENDIF
   NEXT
RETURN .T.

// The columns' fields: the one a column's tree gives (Column()), else the one its values need (their numbers' digits
// as Str() shows them, SET FIXED off), the widest character fields of those made memos until the table can have them;
// checked as a table's (__dbStructFits()). NIL after an error. lRows: the elements are the source table's rows (no
// Select).
STATIC FUNCTION Fields( aNames, oTree, aVariables, aRows, lRows )
   LOCAL lFixed, aFields, aMade := {}
   IF aRows == NIL
      RETURN NIL
   ENDIF
   lFixed := Set( _SET_FIXED, .F. )
   BEGIN SEQUENCE
      aFields := Columns( aNames, oTree, aVariables, aRows, lRows, aMade )
   ALWAYS
      Set( _SET_FIXED, lFixed )
   END SEQUENCE
   IF aFields == NIL
      RETURN NIL
   ENDIF
   DO WHILE ! __dbStructFits( aFields, QUERY_DRIVER ) .AND. Memo( aFields, aMade )
   ENDDO
   IF ! __dbStructFits( aFields, QUERY_DRIVER )
      __DataNotTable( "The columns are no table's fields (names, sizes, how many)" )
      RETURN NIL
   ENDIF
RETURN aFields

// Each column's field (Fields()), the positions of the character ones made of its values added to aMade; NIL after an
// error.
STATIC FUNCTION Columns( aNames, oTree, aVariables, aRows, lRows, aMade )
   LOCAL aFields := {}, aField, oNode, k
   FOR k := 1 TO Len( aNames )
      oNode := IIF( oTree == NIL .OR. k > Len( oTree:Body:Values ), NIL, oTree:Body:Values[ k ] )
      aField := Column( aNames[ k ], oNode, aVariables, lRows )
      IF ValType( aField ) == "L"
         aField := ValueField( aNames[ k ], aRows, k )
         IF aField != NIL .AND. aField[ DBS_TYPE ] == "C"
            AAdd( aMade, k )
         ENDIF
      ENDIF
      IF aField == NIL
         RETURN NIL
      ENDIF
      AAdd( aFields, aField )
   NEXT
RETURN aFields

// Whether the widest character field of aFields at the positions aMade became a memo (taken off aMade).
STATIC FUNCTION Memo( aFields, aMade )
   LOCAL nAt := 0, k
   FOR k := 1 TO Len( aMade )
      IF nAt == 0 .OR. aFields[ aMade[ k ] ][ DBS_LEN ] > aFields[ aMade[ nAt ] ][ DBS_LEN ]
         nAt := k
      ENDIF
   NEXT
   IF nAt == 0
      RETURN .F.
   ENDIF
   aFields[ aMade[ nAt ] ] := { aFields[ aMade[ nAt ] ][ DBS_NAME ], "M", 0, 0 }
   ADel( aMade, nAt )
   ASize( aMade, Len( aMade ) - 1 )
RETURN .T.

// The field of column cName that its value's tree in the Select (oNode; NIL: none) gives: a table's field (c:NAME of a
// range variable that is a table's row, or, with lRows, the column of the source table's rows), AsField()'s (NIL after
// its error); .T. when it gives none.
STATIC FUNCTION Column( cName, oNode, aVariables, lRows )
   LOCAL oTable, cField, a, aArgs
   IF lRows .AND. aVariables[ 1 ] != NIL
      oTable := aVariables[ 1 ]
      cField := cName
   ELSEIF oNode != NIL .AND. oNode:Kind() == "MEMBER" .AND. oNode:Object:Kind() == "PARAMETER" .AND. ;
      oNode:Object:Position >= 1 .AND. oNode:Object:Position <= Len( aVariables )
      oTable := aVariables[ oNode:Object:Position ]
      cField := oNode:Message
   ELSEIF oNode != NIL .AND. oNode:Kind() == "CALL" .AND. Upper( oNode:Name ) == "ASFIELD" .AND. ;
      Len( oNode:Arguments ) >= 2
      aArgs := { NIL, NIL, NIL }
      FOR a := 2 TO Min( Len( oNode:Arguments ), 4 )
         IF oNode:Arguments[ a ]:Kind() != "CONSTANT"
            RETURN .T.
         ENDIF
         aArgs[ a - 1 ] := oNode:Arguments[ a ]:Value
      NEXT
      RETURN Given( cName, aArgs[ 1 ], aArgs[ 2 ], aArgs[ 3 ] )
   ENDIF
   IF oTable != NIL
      FOR EACH a IN oTable:Structure()
         IF Upper( a[ DBS_NAME ] ) == Upper( cField )
            RETURN { cName, a[ DBS_TYPE ], a[ DBS_LEN ], a[ DBS_DEC ] }
         ENDIF
      NEXT
   ENDIF
RETURN .T.

// AsField()'s field (a date's, logical's or memo's size the one DBF gives them), checked as a table's
// (__dbStructFits()); NIL after its error.
STATIC FUNCTION Given( cName, cType, nLen, nDec )
   LOCAL aField
   cType := IIF( ValType( cType ) $ "CM", Upper( cType ), "" )
   aField := { cName, cType, IIF( ValType( nLen ) == "N", nLen, 0 ), IIF( ValType( nDec ) == "N", nDec, 0 ) }
   IF ! __dbStructFits( { aField }, QUERY_DRIVER )
      __DataNotTable( "Column " + cName + ": AsField() gives no field" )
      RETURN NIL
   ENDIF
RETURN aField

// The field column k of aRows needs: a character field of the longest string (a memo past the longest a character
// field holds), a number's of the most digits before and after the point, a date, a logical; NIL alone, a character
// field of 1. NIL after its error: values of two types, of one no field holds, or numbers too wide for one.
STATIC FUNCTION ValueField( cName, aRows, k )
   LOCAL cType := "", nLen := 1, nWhole := 1, nDec := 0, lStars := .F., aRow, x, cOf, cText, nAt, aField
   FOR EACH aRow IN aRows
      x := aRow[ k ]
      IF x == NIL
         LOOP
      ENDIF
      cOf := ValType( x )
      cOf := IIF( cOf == "M", "C", cOf )
      IF ! cOf $ "CNDL"
         __DataNotTable( "Column " + cName + " holds a value no field holds" )
         RETURN NIL
      ENDIF
      IF ! cType == "" .AND. ! cType == cOf
         __DataNotTable( "Column " + cName + " holds values of two types" )
         RETURN NIL
      ENDIF
      cType := cOf
      IF cOf == "C"
         nLen := Max( nLen, Len( x ) )
      ELSEIF cOf == "N"
         cText := LTrim( Str( x ) )
         lStars := lStars .OR. "*" $ cText
         nAt := At( ".", cText )
         nWhole := Max( nWhole, IIF( nAt == 0, Len( cText ), nAt - 1 ) )
         nDec := Max( nDec, IIF( nAt == 0, 0, Len( cText ) - nAt ) )
      ENDIF
   NEXT
   DO CASE
   CASE cType == "N"
      aField := { cName, "N", nWhole + IIF( nDec > 0, nDec + 1, 0 ), nDec }
      IF lStars .OR. ! __dbStructFits( { aField }, QUERY_DRIVER )
         __DataNotTable( "Column " + cName + " holds numbers too wide for a field" )
         RETURN NIL
      ENDIF
      RETURN aField
   CASE cType $ "DL" // the size DBF gives the type
      RETURN { cName, cType, 0, 0 }
   ENDCASE
   aField := { cName, "C", nLen, 0 }
RETURN IIF( __dbStructFits( { aField }, QUERY_DRIVER ), aField, { cName, "M", 0, 0 } )

// Whether every value of aRows was made what its field holds (in place, __dbFieldHeld()): .F. after the error of one
// of another type.
STATIC FUNCTION Held( aRows, aFields )
   LOCAL aRow, k, aField, xValue
   IF aRows == NIL .OR. aFields == NIL
      RETURN .F.
   ENDIF
   FOR EACH aRow IN aRows
      FOR k := 1 TO Len( aRow )
         aField := aFields[ k ]
         xValue := __dbFieldHeld( aRow[ k ], aField[ DBS_TYPE ], aField[ DBS_LEN ], aField[ DBS_DEC ], QUERY_DRIVER )
         IF xValue == NIL
            __DataNotTable( "Column " + aField[ DBS_NAME ] + " holds a value its field does not" )
            RETURN .F.
         ENDIF
         aRow[ k ] := xValue
      NEXT
   NEXT
RETURN .T.

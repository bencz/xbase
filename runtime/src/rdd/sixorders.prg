// SIx 3's functions of orders, keys, tags, scopes, seeks and drivers (docs/rdd.md#six-functions), over the order
// functions; what needs the runtime's own state is in rdd/sixorders.c. An order is named as SIx names it: a name
// (cBag, a file's name, picks the file), a position among the area's orders, or with nBag (a position among the
// area's order files, in the order of their first orders) a position in that file; neither (or another type): the
// controlling one. A position with something but NIL, or a number below 1, as nBag names none, and the function gives
// what it gives without a table.
#include "dbinfo.ch"
#include "fileio.ch"
#include "ord.ch"
#include "sixorders.ch"

// The trigger action _sx_IniInit() asks for (sx_SetTrigger()'s TRIGGER_INSTALL).
#define TRIGGER_INSTALL 4

// The positions of the orders of the order file nBag (a position among the area's order files, in the order of their
// first orders: __sxBags()), cBag names (found once: __sxBagOrders()), else (NIL or "") of the controlling order's
// file; {} for none.
STATIC FUNCTION BagOrders( xBag )
   LOCAL aBags, nBag, aOrders := {}, i
   IF ValType( xBag ) $ "CM" .AND. Len( xBag ) > 0
      RETURN __sxBagOrders( xBag )
   ENDIF
   aBags := __sxBags()
   nBag := IIF( ValType( xBag ) == "N", xBag, IIF( IndexOrd() == 0, 0, aBags[ IndexOrd() ] ) )
   FOR i := 1 TO Len( aBags )
      IF aBags[ i ] == nBag
         AAdd( aOrders, i )
      ENDIF
   NEXT
RETURN aOrders

// The order xTag and xBag name in the current area (a table is open), SIx's rule for every function: xTag a name or a
// position, among the orders of the file xBag names (a name, or a position among the files from 1) or, with no xBag
// (NIL or ""), of the area; another xTag, the controlling order. Its position, 0 for none, -1 when xBag is no file's
// name nor a position (a number below 1, another type).
STATIC FUNCTION SixOrder( xTag, xBag )
   LOCAL aOrders, lNoBag := xBag == NIL .OR. ( ValType( xBag ) $ "CM" .AND. Len( xBag ) == 0 )
   IF ! ValType( xTag ) $ "CMN"
      RETURN IndexOrd()
   ENDIF
   IF ! lNoBag .AND. ! ValType( xBag ) $ "CM" .AND. ! ( ValType( xBag ) == "N" .AND. xBag >= 1 )
      RETURN -1
   ENDIF
   IF ValType( xTag ) == "N"
      aOrders := IIF( lNoBag, AllOrders(), BagOrders( xBag ) )
      RETURN IIF( xTag >= 1 .AND. xTag < Len( aOrders ) + 1, aOrders[ Int( xTag ) ], 0 )
   ENDIF
   IF Len( xTag ) == 0
      RETURN 0
   ENDIF
   IF ValType( xBag ) == "N"
      aOrders := BagOrders( xBag )
      RETURN IIF( Empty( aOrders ), 0, dbOrderInfo( DBOI_NUMBER, dbOrderInfo( DBOI_FULLPATH, , aOrders[ 1 ] ), xTag ) )
   ENDIF
RETURN IIF( lNoBag, ordNumber( xTag ), dbOrderInfo( DBOI_NUMBER, xBag, xTag ) )

// The position among the area's order files of the file of order nOrder (0 for none).
STATIC FUNCTION BagNumber( nOrder )
RETURN IIF( nOrder == 0, 0, __sxBags()[ nOrder ] )

// sx_TagOrder( [xTag], [xBag] ): the order's position among the area's orders; 0 for none.
FUNCTION sx_TagOrder( xTag, xBag )
RETURN IIF( Used(), Max( SixOrder( xTag, xBag ), 0 ), 0 )

// sx_TagNo( [xTag], [xBag] ): the order's position among its file's orders; 0 for none.
FUNCTION sx_TagNo( xTag, xBag )
   LOCAL nOrder := IIF( Used(), SixOrder( xTag, xBag ), 0 )
   IF nOrder < 1
      RETURN 0
   ENDIF
RETURN AScan( BagOrders( BagNumber( nOrder ) ), nOrder )

// sx_Freeze( [xTag], [xBag] ): makes the order custom (ordCustom()), its entries the program's from then on: whether
// it is (.F. for no order; NIL without a table or an order named by SIx's rule).
FUNCTION sx_Freeze( xTag, xBag )
   LOCAL nOrder := IIF( Used(), SixOrder( xTag, xBag ), -1 )
RETURN IIF( nOrder < 0, NIL, nOrder > 0 .AND. __sxOrderMode( nOrder, SIX_MODE_FROZEN ) == SIX_MODE_FROZEN )

// sx_Warm( [xTag], [xBag] ): ends sx_Chill()'s mode: whether the order is not in it (no order: .T.).
FUNCTION sx_Warm( xTag, xBag )
   LOCAL nOrder := IIF( Used(), SixOrder( xTag, xBag ), -1 )
RETURN IIF( nOrder < 0, NIL, __sxOrderMode( nOrder, SIX_MODE_FULL ) != SIX_MODE_CHANGES )

// sx_Chill( [xTag], [xBag] ): a change of a record moves the entry it has in the order and gives none to a record
// without one (an appended one too), until sx_Warm() or the order is built again; not for a custom order. Whether the
// order is in that mode.
FUNCTION sx_Chill( xTag, xBag )
   LOCAL nOrder := IIF( Used(), SixOrder( xTag, xBag ), -1 )
RETURN IIF( nOrder < 0, NIL, __sxOrderMode( nOrder, SIX_MODE_CHANGES ) == SIX_MODE_CHANGES )

// sx_Thermometer( [xTag], [xBag] ): how changes keep the order: 1 fully, 2 fully but it lacks records (built from some,
// chilled or custom since), 3 only the entries records have (sx_Chill()), 4 not at all (custom); -1 for none.
FUNCTION sx_Thermometer( xTag, xBag )
   LOCAL nOrder := IIF( Used(), SixOrder( xTag, xBag ), -1 )
RETURN IIF( nOrder < 1, SIX_MODE_NONE, __sxOrderMode( nOrder ) )

// sx_ClrScope( [nScope] ): clears the controlling order's top scope (0), its bottom one (1 or another number), or both
// (2, the default). NIL.
FUNCTION sx_ClrScope( nScope )
   nScope := IIF( ValType( nScope ) == "N", nScope, 2 )
   IF Used() .AND. IndexOrd() != 0
      IF nScope != 0
         ordScope( BOTTOMSCOPE, NIL )
      ENDIF
      IF nScope == 0 .OR. nScope == 2
         ordScope( TOPSCOPE, NIL )
      ENDIF
   ENDIF
RETURN NIL

// sx_SetScope( nScope, [xValue] ): the controlling order's top scope (nScope 0, or not a number) or bottom one
// (another number) before the call, set to xValue when one is given (NIL sets nothing: sx_ClrScope() clears).
FUNCTION sx_SetScope( nScope, xValue )
   LOCAL nBound := IIF( ValType( nScope ) == "N" .AND. nScope != 0, BOTTOMSCOPE, TOPSCOPE )
   IF ! Used()
      RETURN NIL
   ENDIF
RETURN IIF( xValue == NIL, ordScope( nBound ), ordScope( nBound, xValue ) )

// sx_KeysIncluded(): the keys the order being made has taken so far (DBOI_KEYSINCLUDED); 0 otherwise.
FUNCTION sx_KeysIncluded()
RETURN IIF( Used(), dbOrderInfo( DBOI_KEYSINCLUDED ), 0 )

// sx_IndexCount(): the order files the area has open.
FUNCTION sx_IndexCount()
RETURN IIF( Used(), BagCount(), 0 )

// The area's order files: the greatest of __sxBags()'s positions.
STATIC FUNCTION BagCount()
   LOCAL nCount := 0, nBag
   FOR EACH nBag IN __sxBags()
      nCount := Max( nCount, nBag )
   NEXT
RETURN nCount

// sx_IndexName( [xTag], [xBag] ): the path of the order's file, as opened ("" for none; NIL without a table).
FUNCTION sx_IndexName( xTag, xBag )
   LOCAL nOrder
   IF ! Used()
      RETURN NIL
   ENDIF
   nOrder := SixOrder( xTag, xBag )
RETURN IIF( nOrder < 1, "", dbOrderInfo( DBOI_FULLPATH, , nOrder ) )

// sx_IndexType( [xTag], [xBag] ): the kind of the order's file: DBOI_TYPE_COMPOUND for a file of several orders (CDX,
// MDX), DBOI_TYPE_NONCOMPACT for one of one order (NTX, NDX); DBOI_TYPE_UNDEF for none. One string alone names a
// file.
FUNCTION sx_IndexType( xTag, xBag )
   LOCAL lOrder
   IF ! Used()
      RETURN DBOI_TYPE_UNDEF
   ENDIF
   IF PCount() == 1 .AND. ValType( xTag ) $ "CM"
      lOrder := ! Empty( xTag ) .AND. ordCount( xTag ) > 0
   ELSE
      lOrder := SixOrder( xTag, xBag ) > 0
   ENDIF
   IF ! lOrder
      RETURN DBOI_TYPE_UNDEF
   ENDIF
RETURN IIF( rddInfo( RDDI_MULTITAG, , rddName() ), DBOI_TYPE_COMPOUND, DBOI_TYPE_NONCOMPACT )

// sx_Descend( [xTag], [xBag] ): turns the order (SET DESCENDING): descending when it was ascending, and back. NIL.
FUNCTION sx_Descend( xTag, xBag )
   LOCAL nOrder := IIF( Used(), SixOrder( xTag, xBag ), 0 )
   IF nOrder > 0
      ordDescend( nOrder, , ! ordDescend( nOrder ) )
   ENDIF
RETURN NIL

// sx_KeyAdd( [xTag], [xBag], [xKey] ), sx_KeyDrop(): ordKeyAdd() and ordKeyDel() of the order; .F. for none.
FUNCTION sx_KeyAdd( xTag, xBag, xKey )
   LOCAL nOrder := IIF( Used(), SixOrder( xTag, xBag ), 0 )
RETURN nOrder > 0 .AND. ordKeyAdd( nOrder, , xKey )

FUNCTION sx_KeyDrop( xTag, xBag, xKey )
   LOCAL nOrder := IIF( Used(), SixOrder( xTag, xBag ), 0 )
RETURN nOrder > 0 .AND. ordKeyDel( nOrder, , xKey )

// sx_KeyData( [xTag], [xBag] ): the current record's key in the order (ordKeyVal()'s value); NIL for none.
FUNCTION sx_KeyData( xTag, xBag )
   LOCAL nOrder := IIF( Used(), SixOrder( xTag, xBag ), 0 )
RETURN IIF( nOrder > 0, dbOrderInfo( DBOI_KEYVAL, , nOrder ), NIL )

// sx_KeySkip( [nRecords] ): ordSkipRaw( nRecords ) (1 when it is not a number): whether the area is on a record then,
// neither past the end nor before the first.
FUNCTION sx_KeySkip( nRecords )
   IF ! Used()
      RETURN .F.
   ENDIF
   ordSkipRaw( IIF( ValType( nRecords ) == "N", nRecords, 1 ) )
RETURN ! Eof() .AND. ! Bof()

// sx_KeyCount( [xTag], [xBag] ), sx_KeyNo(): ordKeyCount() and ordKeyNo() of the order (no order: LastRec() and
// RecNo()); 0 without a table or an order named by SIx's rule.
FUNCTION sx_KeyCount( xTag, xBag )
   LOCAL nOrder := IIF( Used(), SixOrder( xTag, xBag ), -1 )
RETURN IIF( nOrder < 0, 0, IIF( nOrder == 0, LastRec(), ordKeyCount( nOrder ) ) )

FUNCTION sx_KeyNo( xTag, xBag )
   LOCAL nOrder := IIF( Used(), SixOrder( xTag, xBag ), -1 )
RETURN IIF( nOrder < 0, 0, IIF( nOrder == 0, RecNo(), ordKeyNo( nOrder ) ) )

// sx_KeyGoto( [xTag], [xBag], nKeyNo ): ordKeyGoto( nKeyNo ) in the order (no order: GO nKeyNo), the controlling one
// staying as it was; .F. for nKeyNo 0 or not a number.
FUNCTION sx_KeyGoto( xTag, xBag, nKeyNo )
   LOCAL nOrder, nFocus, lDone
   IF ! Used() .OR. ValType( nKeyNo ) != "N" .OR. nKeyNo == 0 .OR. ( nOrder := SixOrder( xTag, xBag ) ) < 0
      RETURN .F.
   ENDIF
   nFocus := IndexOrd()
   ordSetFocus( nOrder )
   lDone := ordKeyGoto( nKeyNo )
   ordSetFocus( nFocus )
RETURN lDone

// sx_SkipUnique( [nDirection] ): ordSkipUnique( nDirection ). NIL.
FUNCTION sx_SkipUnique( nDirection )
   IF Used()
      ordSkipUnique( nDirection )
   ENDIF
RETURN NIL

// sx_SeekLast( xKey, [lSoftSeek] ): SEEK ... LAST, softly only with lSoftSeek .T. (SET SOFTSEEK aside): Found(). .F.
// without arguments.
FUNCTION sx_SeekLast( xKey, lSoftSeek )
RETURN Used() .AND. PCount() > 0 .AND. dbSeek( xKey, ValType( lSoftSeek ) == "L" .AND. lSoftSeek, .T. )

// sx_TagUnique( [xTag], [xBag] ): whether the order keeps one entry per key (.F. for none; NIL without a table or an
// order named by SIx's rule).
FUNCTION sx_TagUnique( xTag, xBag )
   LOCAL nOrder := IIF( Used(), SixOrder( xTag, xBag ), -1 )
RETURN IIF( nOrder < 0, NIL, nOrder > 0 .AND. ordIsUnique( nOrder ) )

// sx_WildSeek( cPattern, [lContinue] ): ordWildSeek( cPattern, lContinue ) in the controlling order; with no order, or
// a pattern that is not a string or is empty, the end (Eof()) and .F.
FUNCTION sx_WildSeek( cPattern, lContinue )
   IF ! Used()
      RETURN .F.
   ENDIF
   IF IndexOrd() == 0 .OR. ! ValType( cPattern ) $ "CM" .OR. Len( cPattern ) == 0
      dbGoto( 0 )
      RETURN .F.
   ENDIF
RETURN ordWildSeek( cPattern, ValType( lContinue ) == "L" .AND. lContinue )

// sx_SortOption( [lUseCurrent] ): .T.: SORT takes the records of its scope in the controlling order, always.
FUNCTION sx_SortOption()
RETURN .T.

// sx_TagInfo( [cBag] ): { cName, cKey, cFor, lUnique, lDescend, lCustom } of each order of the file cBag (another
// value: of every order of the area); {} for none.
FUNCTION sx_TagInfo( cBag )
   LOCAL aInfo := {}, nOrder
   IF Used()
      FOR EACH nOrder IN IIF( ValType( cBag ) $ "CM", BagOrders( cBag ), AllOrders() )
         AAdd( aInfo, { ordName( nOrder ), ordKey( nOrder ), ordFor( nOrder ), ordIsUnique( nOrder ), ;
                        ordDescend( nOrder ), ordCustom( nOrder ) } )
      NEXT
   ENDIF
RETURN aInfo

// The positions of all the area's orders.
STATIC FUNCTION AllOrders()
   LOCAL aOrders := Array( ordCount() ), i
   FOR i := 1 TO Len( aOrders )
      aOrders[ i ] := i
   NEXT
RETURN aOrders

// sx_TagCount( [xBag] ): the orders of the file nBag (a position among the files) or cBag names, else of the
// controlling order's file; 0 for none.
FUNCTION sx_TagCount( xBag )
RETURN IIF( Used(), Len( BagOrders( xBag ) ), 0 )

// sx_Tags( [xBag] ): the names of those orders.
FUNCTION sx_Tags( xBag )
   LOCAL aNames := {}, nOrder
   IF Used()
      FOR EACH nOrder IN BagOrders( xBag )
         AAdd( aNames, ordName( nOrder ) )
      NEXT
   ENDIF
RETURN aNames

// sx_SetTag( xTag, [xBag] ): makes the order controlling (SixOrder()); an empty name or position 0 makes none. Whether
// it did.
FUNCTION sx_SetTag( xTag, xBag )
   LOCAL nOrder, nFocus
   IF ! Used() .OR. ! ValType( xTag ) $ "CMN"
      RETURN .F.
   ENDIF
   IF ( nOrder := Max( SixOrder( xTag, xBag ), 0 ) ) == 0
      IF Empty( xTag )
         ordSetFocus( 0 )
         RETURN .T.
      ENDIF
      RETURN .F.
   ENDIF
   nFocus := IndexOrd()
   ordSetFocus( nOrder )
   IF IndexOrd() != nOrder
      ordSetFocus( nFocus )
      RETURN .F.
   ENDIF
RETURN .T.

// sx_KillTag( xTag, [xBag] ): takes the order (SixOrder()) out of its file (ordDestroy()); with xTag .T., closes
// the orders of the file xBag names (the controlling order's without it) and erases it, the table's header telling of
// no production file any more when it was that one (__sxBagDrop()). Whether it did.
FUNCTION sx_KillTag( xTag, xBag )
   LOCAL nOrder, nCount, aOrders
   IF ! Used()
      RETURN .F.
   ENDIF
   IF ValType( xTag ) == "L"
      aOrders := IIF( xTag, BagOrders( IIF( Empty( xBag ), NIL, xBag ) ), {} )
      IF Empty( aOrders )
         RETURN .F.
      ENDIF
      RETURN __sxBagDrop( dbOrderInfo( DBOI_FULLPATH, , aOrders[ 1 ] ) )
   ENDIF
   IF ! ValType( xTag ) $ "CMN" .OR. ( nOrder := Max( SixOrder( xTag, xBag ), 0 ) ) == 0
      RETURN .F.
   ENDIF
   nCount := ordCount()
   ordDestroy( nOrder )
RETURN ordCount() < nCount

// sx_FileOrder(): the position among the area's order files of the controlling order's file (0 for none). Without a
// table, DBCMD/2001.
FUNCTION sx_FileOrder()
RETURN IIF( __dbUsed( "SX_FILEORDER" ), BagNumber( IndexOrd() ), 0 )

// sx_SetFileOrd( [nBag] ): makes the first order of file nBag controlling (none for a file of none); ordSetFocus()'s
// value, the name of the controlling order before.
FUNCTION sx_SetFileOrd( nBag )
RETURN IIF( ValType( nBag ) == "N", ordSetFocus( sx_TagOrder( 1, nBag ) ), ordSetFocus() )

// sx_ClearOrder( xBag ): ordBagClear( xBag ). sx_FindRec( nRecord, [lContinue] ): ordFindRec(), DBCMD/2001 without a
// table.
FUNCTION sx_ClearOrder( xBag )
RETURN ordBagClear( xBag )

FUNCTION sx_FindRec( nRecord, lContinue )
RETURN __dbUsed( "SX_FINDREC" ) .AND. ordFindRec( nRecord, lContinue )

// sxChar( [nLength], [@xValue] ): a value as text (a number's Str(), a date's DToS(), T or F; another value: "", or
// 10 blanks without nLength), with nLength its first nLength characters after its leading blanks, padded with blanks.
// xValue, given by reference, gets it too.
FUNCTION sxChar( nLength, xValue )
   SWITCH ValType( xValue )
   CASE "C"
   CASE "M"
      EXIT
   CASE "N"
      xValue := Str( xValue )
      EXIT
   CASE "D"
      xValue := DToS( xValue )
      EXIT
   CASE "L"
      xValue := IIF( xValue, "T", "F" )
      EXIT
   OTHERWISE
      xValue := IIF( ValType( nLength ) == "N", "", Space( 10 ) )
   ENDSWITCH
   IF ValType( nLength ) == "N"
      xValue := PadR( LTrim( xValue ), nLength )
   ENDIF
RETURN xValue

// sxNum( [@xValue] ): a value as a number (a string's Val(), a date's day number, 1 or 0 for a logical; another value:
// 0.00); xValue, given by reference, gets it too.
FUNCTION sxNum( xValue )
   SWITCH ValType( xValue )
   CASE "N"
      EXIT
   CASE "C"
   CASE "M"
      xValue := Val( xValue )
      EXIT
   CASE "D"
      xValue := xValue - SToD( "" )
      EXIT
   CASE "L"
      xValue := IIF( xValue, 1, 0 )
      EXIT
   OTHERWISE
      xValue := 0.00
   ENDSWITCH
RETURN xValue

// sxDate( [@xValue] ): a value as a date (a string's CToD(), the date of a day number; another value: the empty date);
// xValue, given by reference, gets it too.
FUNCTION sxDate( xValue )
   SWITCH ValType( xValue )
   CASE "D"
      EXIT
   CASE "C"
   CASE "M"
      xValue := CToD( xValue )
      EXIT
   CASE "N"
      xValue := SToD( "" ) + xValue
      EXIT
   OTHERWISE
      xValue := SToD( "" )
   ENDSWITCH
RETURN xValue

// sxLog( [@xValue] ): a value as a logical (.T. for the strings T, Y, .T. and .Y. in either case, a number but 0;
// another value .F.); xValue, given by reference, gets it too.
FUNCTION sxLog( xValue )
   SWITCH ValType( xValue )
   CASE "L"
      EXIT
   CASE "C"
   CASE "M"
      xValue := AScan( { "T", "t", "Y", "y", ".T.", ".t.", ".Y.", ".y." }, {| c | c == xValue } ) > 0
      EXIT
   CASE "N"
      xValue := xValue != 0
      EXIT
   OTHERWISE
      xValue := .F.
   ENDSWITCH
RETURN xValue

// sx_SlimFast( cExpression ): the expression in upper case with each run of blanks outside quotes ("" or '') as one;
// "" for what is not a string.
FUNCTION sx_SlimFast( cExpression )
   LOCAL cSlim := "", cQuote := "", cChar
   IF ! ValType( cExpression ) $ "CM"
      RETURN ""
   ENDIF
   FOR EACH cChar IN Upper( cExpression )
      IF cChar == cQuote
         cQuote := ""
      ELSEIF Empty( cQuote )
         IF cChar $ ["']
            cQuote := cChar
         ELSEIF cChar == " " .AND. Right( cSlim, 1 ) == " "
            LOOP
         ENDIF
      ENDIF
      cSlim += cChar
   NEXT
RETURN cSlim

// rdd_Count(): the drivers there are (rddList()). rdd_Name( nDriver ): the name of the nDriver-th ("" for none).
FUNCTION rdd_Count()
RETURN Len( rddList() )

FUNCTION rdd_Name( nDriver )
   LOCAL aDrivers := rddList()
RETURN IIF( ValType( nDriver ) == "N" .AND. nDriver >= 1 .AND. nDriver < Len( aDrivers ) + 1, ;
            aDrivers[ Int( nDriver ) ], "" )

// rdd_Info( [xDriver] ): { cName, .T., cTableExt, cOrderBagExt, cOrderExt, cMemoExt } of a driver: the one an area
// (a number) uses, the one named (a string), else the default one; {} for none.
FUNCTION rdd_Info( xDriver )
   LOCAL cDriver
   DO CASE
   CASE ValType( xDriver ) == "N"
      IF ! Empty( Alias( xDriver ) )
         cDriver := ( xDriver )->( rddName() )
      ENDIF
   CASE ValType( xDriver ) $ "CM"
      cDriver := Upper( AllTrim( xDriver ) )
      IF AScan( rddList(), {| c | Upper( c ) == cDriver } ) == 0
         cDriver := NIL
      ENDIF
   CASE xDriver == NIL
      cDriver := rddSetDefault()
   ENDCASE
   IF Empty( cDriver )
      RETURN {}
   ENDIF
RETURN { cDriver, .T., rddInfo( RDDI_TABLEEXT, , cDriver ), rddInfo( RDDI_ORDBAGEXT, , cDriver ), ;
         rddInfo( RDDI_ORDEREXT, , cDriver ), rddInfo( RDDI_MEMOEXT, , cDriver ) }

// sx_AutoOpen( [lOpen], [cDriver] ): SET AUTOPEN (rddInfo( RDDI_AUTOOPEN )) before the call; lOpen sets it.
FUNCTION sx_AutoOpen( lOpen, cDriver )
RETURN rddInfo( RDDI_AUTOOPEN, lOpen, cDriver )

// sx_AutoShare( [lShare], [cDriver] ): whether SET AUTOSHARE was on (not 0) before the call; lShare sets it to 1 or 0.
FUNCTION sx_AutoShare( lShare, cDriver )
   LOCAL lWas := rddInfo( RDDI_AUTOSHARE, , cDriver ) != 0
   IF ValType( lShare ) == "L"
      rddInfo( RDDI_AUTOSHARE, IIF( lShare, 1, 0 ), cDriver )
   ENDIF
RETURN lWas

// _sx_IniInit( [nArea] ): reads the INI file of area nArea's table (its name with the extension .ini, beside it): its
// sections ([NAME]) of lines KEY=value (keys in upper case, both without blanks around them; a later line of a key
// gives its value; lines starting with ; or # and lines before the first section are left out), which sx_IniHeader()
// gives; its section SXKEYWORDS's TRIGGER installs that trigger in the area (sx_SetTrigger()). .F.; without the file
// (or with an empty one) the area has no sections.
FUNCTION _sx_IniInit( nArea )
   LOCAL cText, hSections := { => }, aSection, cLine, cKey, cValue, nAt, nEntry, xTrigger, nSelect
   IF nArea == NIL
      RETURN .F.
   ENDIF
   cText := MemoRead( sx_FNameParser( ( nArea )->( dbInfo( DBI_FULLPATH ) ), .T. ) + ".ini" )
   nSelect := ( nArea )->( Select() )
   IF Empty( cText )
      __sxIni( nSelect, NIL )
      RETURN .F.
   ENDIF
   FOR EACH cLine IN __Split( StrTran( cText, Chr( 13 ), "" ), Chr( 10 ) )
      cLine := AllTrim( cLine )
      DO CASE
      CASE Left( cLine, 1 ) == "[" .AND. Right( cLine, 1 ) == "]"
         aSection := {}
         hSections[ Upper( AllTrim( SubStr( cLine, 2, Len( cLine ) - 2 ) ) ) ] := aSection
      CASE aSection == NIL .OR. Left( cLine, 1 ) $ ";#" .OR. ( nAt := At( "=", cLine ) ) == 0
      OTHERWISE
         cKey := Upper( AllTrim( Left( cLine, nAt - 1 ) ) )
         cValue := AllTrim( SubStr( cLine, nAt + 1 ) )
         IF ( nEntry := AScan( aSection, {| a | a[ 1 ] == cKey } ) ) == 0
            AAdd( aSection, { cKey, cValue } )
         ELSE
            aSection[ nEntry ][ 2 ] := cValue
         ENDIF
      ENDCASE
   NEXT
   __sxIni( nSelect, hSections )
   IF "SXKEYWORDS" $ hSections
      AEval( hSections[ "SXKEYWORDS" ], {| a | IIF( a[ 1 ] == "TRIGGER", xTrigger := a[ 2 ], NIL ) } )
   ENDIF
   IF xTrigger != NIL .AND. Type( "sx_SetTrigger()" ) == "UI"
      ( nArea )->( Do( "SX_SETTRIGGER", TRIGGER_INSTALL, xTrigger ) )
   ENDIF
RETURN .F.

// sx_IniHeader( cSection, [nArea] ): the { cKey, cValue } entries of a section of the INI file _sx_IniInit() read for
// the table open in area nArea (the current one by default; they go with the table when it closes), a copy; {} for
// none.
FUNCTION sx_IniHeader( cSection, nArea )
   LOCAL hSections := __sxIni( IIF( nArea == NIL, Select(), nArea ) )
   IF ValType( cSection ) $ "CM" .AND. ValType( hSections ) == "H" .AND. Upper( cSection ) $ hSections
      RETURN AClone( hSections[ Upper( cSection ) ] )
   ENDIF
RETURN {}

// _sxOpenInit( nArea, [lShared], [lReadOnly], [cAlias] ): the sharing, read-only mode and alias an area being opened
// takes from its INI file; xbase opens a table in one step, so no area is being opened at a call: NIL, nothing
// changes.
FUNCTION _sxOpenInit()
RETURN NIL

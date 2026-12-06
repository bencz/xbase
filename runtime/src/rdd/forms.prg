// REPORT FORM and LABEL FORM (docs/rdd.md#report-form-and-label-form): the records of a scope laid out by a report
// form (.frm) or a label form (.lbl), the files dBASE III and Clipper's RL utility write, as lines of the console.
#include "set.ch"
#include "error.ch"
#include "fileio.ch"
#include "../rtl/language.ch"

#define FORM_MARK          2    // a report form's first and last 16-bit numbers
#define FORM_NUMBER_MOST   999  // a form's sizes and margins: RL takes three digits

// A report form: 1990 bytes, its 16-bit numbers little-endian. Offsets from 0: the mark 2 at the start and at the end;
// 55 texts (a title, the expressions, the headings) as two tables of 55 numbers, their lengths (the NUL after each
// counted) and their offsets in the area of texts; 25 blocks of a column (the first unused), each its width, a "Y" when
// it is totaled, its decimals, the numbers of its expression's and its heading's texts; then the report's numbers:
// the texts of the title, the group's and the subgroup's expressions and headings, the page's width, its lines, the
// left and right margins, the columns, "Y"s for double spacing, a summary and a page after each group, and the
// options (1: no page eject before the report, 2: one after it, 4: plain pages). A text's number FRM_NO_TEXT is none.
#define FRM_SIZE           1990
#define FRM_TEXT_LENGTHS   4
#define FRM_TEXT_OFFSETS   114
#define FRM_TEXT_AREA      224
#define FRM_TEXT_AREA_SIZE 1440
#define FRM_TEXT_COUNT     55
#define FRM_COLUMN_BLOCKS  1664
#define FRM_COLUMN_SIZE    12
#define FRM_COLUMNS_MOST   24
#define FRM_COLUMN_MOST    99   // a column's width and decimals: RL takes two digits
#define FRM_REPORT         1964
#define FRM_NO_TEXT        65535
#define FRM_TITLE_PARTS    4    // the title's lines, each its text up to a ";" or FRM_TITLE_PART bytes
#define FRM_TITLE_PART     254
#define FRM_TITLE_WRAP_MOST 254 // the widest a title's line is wrapped at
#define FRM_NO_EJECT_BEFORE 1
#define FRM_EJECT_AFTER     2
#define FRM_PLAIN           4
#define NO_PAGE_END        ( 2 ^ 53 )    // the lines of PLAIN's one page
#define PLAIN_PAGE_LINES   1000 // the lines of a plain form's pages after the first (Clipper's)

// A label form: 1034 bytes: the mark 2, a remark of 60 bytes, the label's height, width, left margin, the lines
// between two labels, the blanks between two labels side by side and how many labels go across (16-bit numbers,
// little-endian), then the expression of each of the label's 16 lines, 60 bytes each, the mark 2.
#define LBL_SIZE           1034
#define LBL_NUMBERS        61
#define LBL_LINES          73
#define LBL_LINE_SIZE      60
#define LBL_LINES_MOST     16

// __ReportForm( cForm, lPrinter, cToFile, lNoConsole, bFor, bWhile, nNext, nRecord, lRest, lPlain, cHeading,
// lNoEject, lSummary ) (REPORT FORM): the report of the current work area's records in the scope (all of them
// without one), as dbEval() goes through them.
PROCEDURE __ReportForm( cForm, lPrinter, cToFile, lNoConsole, bFor, bWhile, nNext, nRecord, lRest, lPlain, cHeading, ;
                        lNoEject, lSummary )
   LOCAL cBytes := FormBytes( cForm, ".frm", FRM_SIZE, {| c | ReportSound( c ) } ), oReport, oOutput
   IF cBytes == NIL
      RETURN
   ENDIF
   oReport := ReportForm():New( cBytes, lPlain == .T., IIf( ValType( cHeading ) $ "CM", cHeading, "" ), ;
                                lSummary == .T. )
   oOutput := FormOutput():New()
   IF oOutput:Open( lPrinter == .T., cToFile, lNoConsole == .T. )
      BEGIN SEQUENCE
         oReport:Run( oOutput, lNoEject == .T., bFor, bWhile, nNext, nRecord, lRest )
      ALWAYS
         oOutput:Close()
      END SEQUENCE
   ENDIF
RETURN

// __LabelForm( cForm, lPrinter, cToFile, lNoConsole, bFor, bWhile, nNext, nRecord, lRest, lSample ) (LABEL FORM):
// the labels of the current work area's records in the scope (all of them without one), after rows of samples with
// lSample.
PROCEDURE __LabelForm( cForm, lPrinter, cToFile, lNoConsole, bFor, bWhile, nNext, nRecord, lRest, lSample )
   LOCAL cBytes := FormBytes( cForm, ".lbl", LBL_SIZE, {| c | LabelSound( c ) } ), oLabels, oOutput
   IF cBytes == NIL
      RETURN
   ENDIF
   oLabels := LabelForm():New( cBytes )
   oOutput := FormOutput():New()
   IF oOutput:Open( lPrinter == .T., cToFile, lNoConsole == .T. )
      BEGIN SEQUENCE
         oLabels:Run( oOutput, lSample == .T., bFor, bWhile, nNext, nRecord, lRest )
      ALWAYS
         oOutput:Close()
      END SEQUENCE
   ENDIF
RETURN

// The form file cName (cExt added to a name without an extension), found where files are looked for (SET DEFAULT,
// then SET PATH): its first nSize bytes, or NIL after the error of one that cannot be opened (an open error, FRMLBL)
// or that is no such form (shorter, or not one by bSound: corruption).
STATIC FUNCTION FormBytes( cName, cExt, nSize, bSound )
   LOCAL aPlaces := IIf( ValType( cName ) $ "CM", __FilePlaces( AllTrim( cName ), cExt ), {} ), cPath := "", i := 0
   LOCAL nHandle := F_ERROR, cBytes := Space( nSize ), nRead
   DO WHILE nHandle == F_ERROR .AND. ++i <= Len( aPlaces )
      nHandle := FOpen( cPath := aPlaces[ i ], FO_READ + FO_SHARED )
   ENDDO
   IF nHandle == F_ERROR
      FormError( EG_OPEN, IIf( Empty( aPlaces ), "", aPlaces[ 1 ] ), IIf( Empty( aPlaces ), 0, FError() ) )
      RETURN NIL
   ENDIF
   nRead := FRead( nHandle, @cBytes, nSize )
   FClose( nHandle )
   IF nRead < nSize .OR. ! Eval( bSound, cBytes )
      FormError( EG_CORRUPTION, cPath, 0 )
      RETURN NIL
   ENDIF
RETURN cBytes

// Whether cBytes is a report form within RL's limits: the marks at its ends, the page's numbers up to
// FORM_NUMBER_MOST, up to FRM_COLUMNS_MOST columns, each up to FRM_COLUMN_MOST wide with as many decimals, and the
// texts it uses (none, or one of the table whose NUL is inside the area of texts).
STATIC FUNCTION ReportSound( cBytes )
   LOCAL nColumns := Word16( cBytes, FRM_REPORT + 18 ), aUsed := {}, i, nAt, nText
   IF Word16( cBytes, 0 ) != FORM_MARK .OR. Word16( cBytes, FRM_SIZE - 2 ) != FORM_MARK .OR. ;
         nColumns > FRM_COLUMNS_MOST
      RETURN .F.
   ENDIF
   FOR i := 10 TO 16 STEP 2 // the width, the lines, the left and right margins
      IF Word16( cBytes, FRM_REPORT + i ) > FORM_NUMBER_MOST
         RETURN .F.
      ENDIF
   NEXT
   FOR i := 0 TO 8 STEP 2   // the title, the groups' expressions and headings
      AAdd( aUsed, Word16( cBytes, FRM_REPORT + i ) )
   NEXT
   FOR i := 1 TO nColumns
      nAt := FRM_COLUMN_BLOCKS + i * FRM_COLUMN_SIZE
      IF Word16( cBytes, nAt ) > FRM_COLUMN_MOST .OR. Word16( cBytes, nAt + 6 ) > FRM_COLUMN_MOST
         RETURN .F.
      ENDIF
      AAdd( aUsed, Word16( cBytes, nAt + 8 ) )
      AAdd( aUsed, Word16( cBytes, nAt + 10 ) )
   NEXT
   FOR EACH nText IN aUsed
      IF nText != FRM_NO_TEXT .AND. ( nText >= FRM_TEXT_COUNT .OR. ;
            Word16( cBytes, FRM_TEXT_OFFSETS + nText * 2 ) + Word16( cBytes, FRM_TEXT_LENGTHS + nText * 2 ) > ;
            FRM_TEXT_AREA_SIZE )
         RETURN .F.
      ENDIF
   NEXT
RETURN .T.

// Whether cBytes is a label form within RL's limits: 1 to LBL_LINES_MOST lines, its other numbers up to
// FORM_NUMBER_MOST.
STATIC FUNCTION LabelSound( cBytes )
   LOCAL nHeight := Word16( cBytes, LBL_NUMBERS ), i
   IF nHeight < 1 .OR. nHeight > LBL_LINES_MOST
      RETURN .F.
   ENDIF
   FOR i := 2 TO 10 STEP 2  // the width, the margin, the lines and blanks between labels, how many across
      IF Word16( cBytes, LBL_NUMBERS + i ) > FORM_NUMBER_MOST
         RETURN .F.
      ENDIF
   NEXT
RETURN .T.

STATIC PROCEDURE FormError( nGenCode, cFile, nOsCode )
   LOCAL oError := ErrorNew()
   oError:severity := ES_ERROR
   oError:genCode := nGenCode
   oError:subSystem := "FRMLBL"
   oError:description := __LanguageCurrent()[ LANG_ERRORS ][ nGenCode ]
   oError:filename := cFile
   oError:osCode := nOsCode
   Eval( ErrorBlock(), oError )
RETURN

// The 16-bit number (little-endian) at offset nAt (from 0) of cBytes.
STATIC FUNCTION Word16( cBytes, nAt )
RETURN Bin2W( SubStr( cBytes, nAt + 1, 2 ) )

// Where a form's lines go: the console (unless NOCONSOLE), the TO FILE clause's file (.prn added to a name without an
// extension), the printer with TO PRINTER, which alone takes the form feeds of the pages.
STATIC CLASS FormOutput
   EXPORTED:
   VAR aOpened
   VAR lConsole
   METHOD New() INLINE Self
   METHOD Open( lPrinter, cToFile, lNoConsole )
   METHOD Close()
   METHOD Line( cText ) INLINE QQOut( cText ), QOut()
   METHOD Eject() INLINE IIf( ::aOpened[ 2 ], __Eject(), NIL )
ENDCLASS

// Whether the output could start: a file that cannot be made shows nothing.
METHOD Open( lPrinter, cToFile, lNoConsole ) CLASS FormOutput
   IF ( ::aOpened := __TextOutputs( cToFile, lPrinter, ".prn" ) ) == NIL
      RETURN .F.
   ENDIF
   IF lNoConsole
      ::lConsole := Set( _SET_CONSOLE, .F. )
   ENDIF
RETURN .T.

METHOD Close() CLASS FormOutput
   IF ::lConsole != NIL
      Set( _SET_CONSOLE, ::lConsole )
   ENDIF
   __TextOutputsEnd( ::aOpened )
RETURN NIL

// A column of a report: its value's block and type (as it is at the current record when the form is read), headings,
// width, whether it is totaled, the picture of its numbers (its decimals in it).
STATIC CLASS ReportColumn
   EXPORTED:
   VAR bValue
   VAR cType
   VAR aHeadings
   VAR nWidth
   VAR lTotal
   VAR cPicture
   METHOD New( cExpr, cHeadings, nWidth, nDecimals, lTotal )
   METHOD Heading( nLine )
   METHOD Lines( xValue )
   METHOD Number( nValue ) INLINE PadR( Transform( nValue, ::cPicture ), ::nWidth )
   METHOD Totals() INLINE ::lTotal .AND. ::cType == "N"
ENDCLASS

METHOD New( cExpr, cHeadings, nWidth, nDecimals, lTotal ) CLASS ReportColumn
   ::bValue := &( "{||" + cExpr + "}" )
   ::cType := IIf( Used(), ValType( Eval( ::bValue ) ), "U" )
   ::aHeadings := __Split( cHeadings, ";" )
   ::nWidth := nWidth
   ::lTotal := lTotal
   ::cPicture := IIf( nDecimals > 0, Replicate( "9", nWidth - nDecimals - 1 ) + "." + Replicate( "9", nDecimals ), ;
                      Replicate( "9", nWidth ) )
RETURN Self

// The column's heading on its line nLine: a number's to the right, others to the left; blanks past its last line.
METHOD Heading( nLine ) CLASS ReportColumn
   LOCAL cText := IIf( nLine <= Len( ::aHeadings ), Left( ::aHeadings[ nLine ], ::nWidth ), "" )
RETURN IIf( ::cType == "N", PadL( cText, ::nWidth ), PadR( cText, ::nWidth ) )

// The column's lines for the value: a text's lines without its trailing blanks (a ";" starts a new one) wrapped at
// the column's width as MemoLine() wraps them, at least one; a number through the picture; a date or a logical value
// as Transform() shows it.
METHOD Lines( xValue ) CLASS ReportColumn
   LOCAL aLines, nCount, i
   SWITCH ::cType
   CASE "C"
   CASE "M"
      xValue := StrTran( IIf( ValType( xValue ) $ "CM", RTrim( xValue ), "" ), ";", Chr( 13 ) + Chr( 10 ) )
      nCount := Max( 1, MLCount( xValue, ::nWidth ) )
      aLines := Array( nCount )
      FOR i := 1 TO nCount
         aLines[ i ] := PadR( MemoLine( xValue, ::nWidth, i ), ::nWidth )
      NEXT
      RETURN aLines
   CASE "N"
      RETURN { ::Number( xValue ) }
   CASE "D"
      RETURN { PadR( Transform( xValue, "@D" ), ::nWidth ) }
   ENDSWITCH
RETURN { PadR( Transform( xValue, "" ), ::nWidth ) }

// A group of a report (the group, then the subgroup): its level (1 the group, 2 the subgroup), its key's block,
// heading, whether a page ends after it, the key of the records it is at and the totals of its columns.
STATIC CLASS ReportGroup
   EXPORTED:
   VAR nLevel
   VAR bKey
   VAR cHeading
   VAR lEject
   VAR xKey
   VAR aSums
   METHOD New( nLevel, cExpr, cHeading, lEject, nColumns ) INLINE ::nLevel := nLevel, ;
      ::bKey := &( "{||" + cExpr + "}" ), ::cHeading := cHeading, ::lEject := lEject, ;
      ::aSums := AFill( Array( nColumns ), 0 ), Self
ENDCLASS

// A report form read, and its run: pages of its lines per page (after each page's heading lines: the page's number,
// the HEADING clause's text and the date unless plain; the title; the columns' headings), its groups' headings and
// totals, the report's totals.
STATIC CLASS ReportForm
   EXPORTED:
   VAR aTitle INIT {}
   VAR nWidth
   VAR nLines
   VAR nLeft
   VAR nRight
   VAR lDouble
   VAR lSummary
   VAR lPlain
   VAR lNoPages
   VAR nOptions
   VAR aColumns INIT {}
   VAR aGroups INIT {}
   VAR aSums
   VAR cHeading
   VAR cMargin
   VAR oOutput
   VAR nPage INIT 0
   VAR nHeadingLines INIT 0
   VAR nLinesLeft INIT 0
   VAR lStarted INIT .F.
   METHOD New( cBytes, lPlain, cHeading, lSummary )
   METHOD Run( oOutput, lNoEject, bFor, bWhile, nNext, nRecord, lRest )
   METHOD Record()
   METHOD GroupTotals( oGroup )
   METHOD SumsLine( aSums )
   METHOD Totaled()
   METHOD Heading()
   METHOD NewPage()
   METHOD Block( aLines, lCounted )
   METHOD Lines( aLines )
   METHOD Option( nOption ) INLINE ( ::nOptions % ( 2 * nOption ) ) >= nOption
   // the lines of a new page: past the heading; PLAIN_PAGE_LINES on a plain form's pages after the first; no end
   // with PLAIN
   METHOD PageLines() INLINE IIf( ::lNoPages, NO_PAGE_END, ;
                                  IIf( ::lPlain .AND. ::nPage > 1, PLAIN_PAGE_LINES, ::nLines - ::nHeadingLines ) )
   // PLAIN's report has no pages: no form feed at all
   METHOD Eject() INLINE IIf( ::lNoPages, NIL, ::oOutput:Eject() )
ENDCLASS

METHOD New( cBytes, lPlain, cHeading, lSummary ) CLASS ReportForm
   LOCAL aTexts := Array( FRM_TEXT_COUNT ), i, nAt, cText, nPos, nColumns
   FOR i := 1 TO FRM_TEXT_COUNT
      aTexts[ i ] := TextAt( cBytes, Word16( cBytes, FRM_TEXT_OFFSETS + ( i - 1 ) * 2 ), ;
                             Word16( cBytes, FRM_TEXT_LENGTHS + ( i - 1 ) * 2 ) )
   NEXT
   ::nWidth := Word16( cBytes, FRM_REPORT + 10 )
   ::nLines := Word16( cBytes, FRM_REPORT + 12 )
   ::nLeft := Word16( cBytes, FRM_REPORT + 14 )
   ::nRight := Word16( cBytes, FRM_REPORT + 16 )
   ::lDouble := IsYes( cBytes, FRM_REPORT + 20 )
   ::lSummary := lSummary .OR. IsYes( cBytes, FRM_REPORT + 21 )
   ::nOptions := Asc( SubStr( cBytes, FRM_REPORT + 23 + 1, 1 ) )
   ::lPlain := lPlain .OR. ::Option( FRM_PLAIN )
   ::lNoPages := lPlain
   ::cHeading := IIf( ::lPlain, "", cHeading )
   ::cMargin := Space( ::nLeft )
   cText := TextOf( aTexts, Word16( cBytes, FRM_REPORT ) )
   FOR i := 1 TO FRM_TITLE_PARTS
      nPos := At( ";", Left( cText, FRM_TITLE_PART ) )
      AAdd( ::aTitle, Left( cText, IIf( nPos > 0, nPos - 1, FRM_TITLE_PART ) ) )
      cText := SubStr( cText, IIf( nPos > 0, nPos, FRM_TITLE_PART ) + 1 )
   NEXT
   DO WHILE ! Empty( ::aTitle ) .AND. Empty( ATail( ::aTitle ) )
      ASize( ::aTitle, Len( ::aTitle ) - 1 )
   ENDDO
   nColumns := Word16( cBytes, FRM_REPORT + 18 )
   FOR i := 1 TO nColumns
      nAt := FRM_COLUMN_BLOCKS + i * FRM_COLUMN_SIZE
      AAdd( ::aColumns, ReportColumn():New( TextOf( aTexts, Word16( cBytes, nAt + 8 ) ), ;
         TextOf( aTexts, Word16( cBytes, nAt + 10 ) ), Word16( cBytes, nAt ), Word16( cBytes, nAt + 6 ), ;
         IsYes( cBytes, nAt + 5 ) ) )
   NEXT
   FOR i := 1 TO 2
      IF ! Empty( cText := TextOf( aTexts, Word16( cBytes, FRM_REPORT + i * 2 ) ) )
         AAdd( ::aGroups, ReportGroup():New( i, cText, TextOf( aTexts, Word16( cBytes, FRM_REPORT + 4 + i * 2 ) ), ;
            i == 1 .AND. IsYes( cBytes, FRM_REPORT + 22 ), nColumns ) )
      ENDIF
   NEXT
   ::aSums := AFill( Array( nColumns ), 0 )
RETURN Self

// The text of number nText (from 0) of the form's texts: "" for none.
STATIC FUNCTION TextOf( aTexts, nText )
RETURN IIf( nText < FRM_TEXT_COUNT, aTexts[ nText + 1 ], "" )

// The text at nOffset of the area of texts, nLength bytes with the NUL that ends it (up to a NUL); "" past the area.
STATIC FUNCTION TextAt( cBytes, nOffset, nLength )
   LOCAL cText
   IF nOffset >= FRM_TEXT_AREA_SIZE .OR. nLength < 1
      RETURN ""
   ENDIF
   cText := SubStr( cBytes, FRM_TEXT_AREA + nOffset + 1, Min( nLength - 1, FRM_TEXT_AREA_SIZE - nOffset ) )
RETURN UpToNul( cText )

// cText up to its first NUL.
STATIC FUNCTION UpToNul( cText )
RETURN IIf( Chr( 0 ) $ cText, Left( cText, At( Chr( 0 ), cText ) - 1 ), cText )

// Whether the flag at offset nAt (from 0) is "Y" or "T", in either case.
STATIC FUNCTION IsYes( cBytes, nAt )
RETURN Upper( SubStr( cBytes, nAt + 1, 1 ) ) $ "YT"

METHOD Run( oOutput, lNoEject, bFor, bWhile, nNext, nRecord, lRest ) CLASS ReportForm
   LOCAL i, aHeading
   ::oOutput := oOutput
   QOut()
   IF ! lNoEject .AND. ! ::Option( FRM_NO_EJECT_BEFORE )
      ::Eject()
   ENDIF
   ::nPage := 1
   aHeading := ::Heading()
   ::nHeadingLines := Len( aHeading )
   ::Lines( aHeading )
   ::nLinesLeft := ::PageLines()
   dbEval( {|| ::Record() }, bFor, bWhile, nNext, nRecord, lRest )
   IF ::Totaled()
      // each group's totals on a page of their own when the page has no room for them, then counted on none
      // (Clipper's): the next ones and the report's totals may go past the page's end
      FOR i := Len( ::aGroups ) TO 1 STEP -1
         ::Block( ::GroupTotals( ::aGroups[ i ] ), .F. )
      NEXT
      ::Block( { ::cMargin + __LanguageCurrent()[ LANG_TOTAL ], ::SumsLine( ::aSums ) }, .T. )
   ENDIF
   IF ::Option( FRM_EJECT_AFTER )
      ::Eject()
   ENDIF
RETURN NIL

// The current record: the lines of the groups that end and start at it, then its own lines (none in a summary), each
// page's lines counted; its numbers added to the totals.
METHOD Record() CLASS ReportForm
   LOCAL nChanged := 0, aNew := {}, i, k, oColumn, aLines := {}, aRecord := Array( Len( ::aColumns ) ), xValue
   LOCAL nCount := 1, lSame
   // Clipper's compares the keys twice: a group ends when the new key != the last one (as SET EXACT says), and a
   // group's heading shows when the two are not exactly equal (so a key that starts with the last one shows a heading
   // in the same group with SET EXACT off; a subgroup's key that stays the same in a new group shows none)
   FOR i := Len( ::aGroups ) TO 1 STEP -1
      xValue := Eval( ::aGroups[ i ]:bKey )
      lSame := ::lStarted .AND. ValType( xValue ) == ValType( ::aGroups[ i ]:xKey )
      IF ! lSame .OR. xValue != ::aGroups[ i ]:xKey
         nChanged := i
      ENDIF
      IF ! lSame .OR. ! xValue == ::aGroups[ i ]:xKey
         AAdd( aNew, i )
      ENDIF
      ::aGroups[ i ]:xKey := xValue
   NEXT
   IF ::lStarted .AND. nChanged > 0
      FOR i := Len( ::aGroups ) TO nChanged STEP -1
         AEval( ::GroupTotals( ::aGroups[ i ] ), {| c | AAdd( aLines, c ) } )
      NEXT
      IF nChanged == 1 .AND. ::aGroups[ 1 ]:lEject
         ::Block( aLines, .T. )
         ::NewPage()
         aLines := {}
      ENDIF
   ENDIF
   FOR i := Len( aNew ) TO 1 STEP -1
      k := aNew[ i ]
      AAdd( aLines, ::cMargin )
      AAdd( aLines, ::cMargin + Replicate( "*", 3 - ::aGroups[ k ]:nLevel ) + " " + ::aGroups[ k ]:cHeading + " " + ;
                    KeyText( ::aGroups[ k ]:xKey ) )
   NEXT
   IF ! Empty( aLines )
      ::Block( aLines, .T. )
      IF ::nLinesLeft == 0 // the page they fill ends at once (Clipper's)
         ::NewPage()
      ENDIF
   ENDIF
   ::lStarted := .T.
   FOR i := 1 TO Len( ::aColumns )
      oColumn := ::aColumns[ i ]
      xValue := Eval( oColumn:bValue )
      IF oColumn:Totals() .AND. ValType( xValue ) == "N"
         ::aSums[ i ] += xValue
         FOR k := 1 TO Len( ::aGroups )
            ::aGroups[ k ]:aSums[ i ] += xValue
         NEXT
      ENDIF
      aRecord[ i ] := oColumn:Lines( xValue )
      nCount := Max( nCount, Len( aRecord[ i ] ) )
   NEXT
   IF ::lSummary
      RETURN NIL
   ENDIF
   aLines := Array( nCount )
   FOR k := 1 TO nCount
      aLines[ k ] := ::cMargin
      FOR i := 1 TO Len( ::aColumns )
         aLines[ k ] += IIf( i > 1, " ", "" ) + ;
                        IIf( k <= Len( aRecord[ i ] ), aRecord[ i ][ k ], Space( ::aColumns[ i ]:nWidth ) )
      NEXT
   NEXT
   IF nCount > ::nLinesLeft .AND. nCount > ::PageLines()
      // more lines than a page holds: they go on over pages, a new one each time one becomes full (Clipper's drops
      // the record's last line); a page already full or past its end takes the first ones, as in Clipper's
      FOR k := 1 TO nCount
         ::oOutput:Line( aLines[ k ] )
         IF --::nLinesLeft == 0
            ::NewPage()
         ENDIF
      NEXT
   ELSE
      ::Block( aLines, .T. )
   ENDIF
   IF ::lDouble .AND. ::nLinesLeft > 0
      ::oOutput:Line( ::cMargin )
      --::nLinesLeft
   ENDIF
RETURN NIL

// A group's key as its heading shows it.
STATIC FUNCTION KeyText( xKey )
   SWITCH ValType( xKey )
   CASE "C"
   CASE "M"
      RETURN xKey
   CASE "N"
      RETURN Str( xKey )
   CASE "D"
      RETURN DToC( xKey )
   CASE "L"
      RETURN IIf( xKey, "T", "F" )
   ENDSWITCH
RETURN ""

// The lines of the totals of oGroup, which ends (none when no column is totaled); its totals then back to 0.
METHOD GroupTotals( oGroup ) CLASS ReportForm
   LOCAL aLines := {}
   IF ::Totaled()
      aLines := { ::cMargin + __LanguageCurrent()[ IIf( oGroup:nLevel == 1, LANG_SUBTOTAL, LANG_SUBSUBTOTAL ) ], ;
                  ::SumsLine( oGroup:aSums ) }
      AFill( oGroup:aSums, 0 )
   ENDIF
RETURN aLines

// A line of totals: each totaled column's, blanks for the others.
METHOD SumsLine( aSums ) CLASS ReportForm
   LOCAL cLine := ::cMargin, i
   FOR i := 1 TO Len( ::aColumns )
      cLine += IIf( i > 1, " ", "" ) + IIf( ::aColumns[ i ]:Totals(), ::aColumns[ i ]:Number( aSums[ i ] ), ;
                                             Space( ::aColumns[ i ]:nWidth ) )
   NEXT
RETURN cLine

METHOD Totaled() CLASS ReportForm
   LOCAL oColumn
   FOR EACH oColumn IN ::aColumns
      IF oColumn:Totals()
         RETURN .T.
      ENDIF
   NEXT
RETURN .F.

// The lines that head the current page: unless plain, the page's number (the HEADING clause's text beside it: each of
// its parts between ";" without the blanks before it, wrapped as MemoLine() wraps and centered in the room between the
// number and as much room on the right), the date; each part of the title without the blanks around it, wrapped at
// the width less the right margin (FRM_TITLE_WRAP_MOST at most) and centered between the margins; a blank line; the
// columns' headings; two blank lines.
METHOD Heading() CLASS ReportForm
   LOCAL aLines := {}, cPrefix, nRoom, nCount, i, cItem, cText, nUsable := ::nWidth - ::nLeft - ::nRight
   LOCAL nWrap := Min( ::nWidth - ::nRight, FRM_TITLE_WRAP_MOST )
   IF ! ::lPlain
      cPrefix := __LanguageCurrent()[ LANG_PAGE_NO ] + Str( ::nPage, 6 )
      IF ::cHeading == ""
         AAdd( aLines, ::cMargin + cPrefix )
      ELSE
         cPrefix += " "
         nRoom := ::nWidth - ::nLeft - 2 * Len( cPrefix )
         FOR EACH cItem IN __Split( ::cHeading, ";" )
            cItem := LTrim( cItem )
            nCount := IIf( nRoom > 0, Max( 1, MLCount( cItem, nRoom ) ), 1 )
            FOR i := 1 TO nCount
               AAdd( aLines, ::cMargin + IIf( Empty( aLines ), cPrefix, Space( Len( cPrefix ) ) ) + ;
                             IIf( nRoom > 0, PadC( RTrim( MemoLine( cItem, nRoom, i ) ), nRoom ), "" ) )
            NEXT
         NEXT
      ENDIF
      AAdd( aLines, ::cMargin + DToC( Date() ) )
   ENDIF
   FOR EACH cItem IN ::aTitle
      cItem := AllTrim( cItem )
      nCount := IIf( nWrap > 0, Max( 1, MLCount( cItem, nWrap ) ), 1 )
      FOR i := 1 TO nCount
         cText := RTrim( IIf( nWrap > 0, MemoLine( cItem, nWrap, i ), cItem ) )
         AAdd( aLines, ::cMargin + Space( Int( ( nUsable - Len( cText ) ) / 2 ) ) + cText )
      NEXT
   NEXT
   AAdd( aLines, ::cMargin )
   nCount := 0
   AEval( ::aColumns, {| o | nCount := Max( nCount, Len( o:aHeadings ) ) } )
   FOR i := 1 TO nCount
      cText := ::cMargin
      AEval( ::aColumns, {| o, n | cText += IIf( n > 1, " ", "" ) + o:Heading( i ) } )
      AAdd( aLines, cText )
   NEXT
   AAdd( aLines, ::cMargin )
   AAdd( aLines, ::cMargin )
RETURN aLines

// A new page: its form feed (on the printer), then, unless plain, its heading.
METHOD NewPage() CLASS ReportForm
   ::Eject()
   ++::nPage
   IF ! ::lPlain
      ::Lines( ::Heading() )
   ENDIF
   ::nLinesLeft := ::PageLines()
RETURN NIL

// Lines that stay on one page: on a new one when the current one has no room for all of them (written anyway when a
// page has none), counted on it with lCounted.
METHOD Block( aLines, lCounted ) CLASS ReportForm
   IF Empty( aLines )
      RETURN NIL
   ENDIF
   IF Len( aLines ) > ::nLinesLeft
      ::NewPage()
   ENDIF
   ::Lines( aLines )
   IF lCounted
      ::nLinesLeft -= Len( aLines )
   ENDIF
RETURN NIL

METHOD Lines( aLines ) CLASS ReportForm
   LOCAL cLine
   FOR EACH cLine IN aLines
      ::oOutput:Line( cLine )
   NEXT
RETURN NIL

// A label form read, and its run: the labels side by side in rows, each label's lines the values of its line
// expressions (the empty ones dropped, the lines under them moving up; a line without an expression stays blank).
// The margin is the form's and SET MARGIN's, on every output: SET MARGIN is 0 while the labels print.
STATIC CLASS LabelForm
   EXPORTED:
   VAR nHeight
   VAR nWidth
   VAR nMargin
   VAR nBetween
   VAR nSpaces
   VAR nAcross
   VAR aLines
   VAR aRow INIT {}
   VAR lPrinted INIT .F.
   VAR cMargin
   VAR oOutput
   METHOD New( cBytes )
   METHOD Run( oOutput, lSample, bFor, bWhile, nNext, nRecord, lRest )
   METHOD Record()
   METHOD Samples()
   METHOD Row( aLabels, lFull )
ENDCLASS

METHOD New( cBytes ) CLASS LabelForm
   LOCAL i, cLine
   ::nHeight := Word16( cBytes, LBL_NUMBERS )
   ::nWidth := Word16( cBytes, LBL_NUMBERS + 2 )
   ::nMargin := Word16( cBytes, LBL_NUMBERS + 4 )
   ::nBetween := Word16( cBytes, LBL_NUMBERS + 6 )
   ::nSpaces := Word16( cBytes, LBL_NUMBERS + 8 )
   ::nAcross := Max( 1, Word16( cBytes, LBL_NUMBERS + 10 ) )
   ::aLines := Array( ::nHeight )
   FOR i := 1 TO ::nHeight
      cLine := SubStr( cBytes, LBL_LINES + ( i - 1 ) * LBL_LINE_SIZE + 1, LBL_LINE_SIZE )
      cLine := Trim( UpToNul( cLine ) )
      IF ! Empty( cLine )
         ::aLines[ i ] := &( "{||" + cLine + "}" )
      ENDIF
   NEXT
RETURN Self

METHOD Run( oOutput, lSample, bFor, bWhile, nNext, nRecord, lRest ) CLASS LabelForm
   LOCAL nMargin := Set( _SET_MARGIN, 0 )
   ::oOutput := oOutput
   ::cMargin := Space( ::nMargin + nMargin )
   BEGIN SEQUENCE
      IF lSample
         ::Samples()
      ENDIF
      dbEval( {|| ::Record() }, bFor, bWhile, nNext, nRecord, lRest )
      IF ! Empty( ::aRow ) .OR. ! ::lPrinted
         ::Row( ::aRow, .F. )
      ENDIF
   ALWAYS
      Set( _SET_MARGIN, nMargin )
   END SEQUENCE
RETURN NIL

// The current record's label, in the row; the row printed once it is full.
METHOD Record() CLASS LabelForm
   LOCAL aLabel := {}, bLine, cText
   FOR EACH bLine IN ::aLines
      IF bLine == NIL
         AAdd( aLabel, "" )
      ELSEIF ! Empty( cText := LabelText( Eval( bLine ) ) )
         AAdd( aLabel, cText )
      ENDIF
   NEXT
   DO WHILE Len( aLabel ) < ::nHeight
      AAdd( aLabel, "" )
   ENDDO
   AAdd( ::aRow, aLabel )
   IF Len( ::aRow ) == ::nAcross
      ::Row( ::aRow, .T. )
   ENDIF
RETURN NIL

// A value as a label's line shows it: a text as it is, a number without the blanks before it, a date as DToC() shows
// it; nothing for another value.
STATIC FUNCTION LabelText( xValue )
   SWITCH ValType( xValue )
   CASE "C"
   CASE "M"
      RETURN xValue
   CASE "N"
      RETURN LTrim( Str( xValue ) )
   CASE "D"
      RETURN DToC( xValue )
   ENDSWITCH
RETURN ""

// Rows of labels of asterisks, one more after each key that answers the question on the screen, until one answers no
// (IsNegative(): any other key is a yes, as in Clipper's).
METHOD Samples() CLASS LabelForm
   LOCAL aRow := Array( ::nAcross ), i, cKey
   AFill( aRow, AFill( Array( ::nHeight ), Replicate( "*", ::nWidth ) ) )
   DO WHILE .T.
      ::Row( aRow, .F. )
      FOR i := 1 TO ::nBetween
         ::oOutput:Line( "" )
      NEXT
      // the question and the key typed after it, on the screen alone, then the next row's start below them
      SetPos( Row(), 0 )
      DispOut( __LanguageCurrent()[ LANG_SAMPLES ] + " (" + __LanguageCurrent()[ LANG_YES_NO ] + ")" )
      DispOut( cKey := __KeyText( Inkey( 0 ) ) )
      IF Row() < MaxRow()
         SetPos( Row() + 1, 0 )
      ELSE
         Scroll( 0, 0, MaxRow(), MaxCol(), 1 )
         SetPos( MaxRow(), 0 )
      ENDIF
      IF IsNegative( cKey )
         EXIT
      ENDIF
   ENDDO
RETURN NIL

// A row of labels, line by line: each label's line its width wide, then the blanks between labels; a full row
// without the blanks at the end of its lines, then the lines between rows (it counts as printed).
METHOD Row( aLabels, lFull ) CLASS LabelForm
   LOCAL nLine, cLine, aLabel, i
   FOR nLine := 1 TO ::nHeight
      cLine := ::cMargin
      FOR EACH aLabel IN aLabels
         cLine += PadR( aLabel[ nLine ], ::nWidth ) + Space( ::nSpaces )
      NEXT
      ::oOutput:Line( IIf( lFull, RTrim( cLine ), cLine ) )
   NEXT
   IF lFull
      FOR i := 1 TO ::nBetween
         ::oOutput:Line( "" )
      NEXT
      ::lPrinted := .T.
   ENDIF
   ::aRow := {}
RETURN NIL

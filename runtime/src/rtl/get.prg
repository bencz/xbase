// The Get class and GetNew() (docs/terminal.md#get-and-read): a GET's editing buffer, laid out by its PICTURE, the
// cursor's moves over its editable positions, and the text it gives its variable back. Clipper's rules, checked
// against CA-Clipper 5.3. The buffer is a list of characters (UTF-8 characters whole), so `pos` counts characters.
#include "button.ch"
#include "color.ch"
#include "getexit.ch"
#include "set.ch"

// The template characters a character can be typed at.
#define EDITABLE "ANX9#LY!$*"

CLASS Get
   EXPORTED:
   VAR block
   VAR capCol INIT 0
   VAR capRow INIT 0
   VAR caption INIT ""
   VAR cargo
   VAR changed INIT .F.
   VAR clear INIT .F.
   VAR col INIT 0
   VAR control
   VAR decPos
   VAR exitState INIT GE_NOEXIT
   VAR hasFocus INIT .F.
   VAR message INIT ""
   VAR minus INIT .F.
   VAR name INIT ""
   VAR original
   VAR picture
   VAR pos INIT 0
   VAR postBlock
   VAR preBlock
   VAR reader
   VAR rejected INIT .F.
   VAR row INIT 0
   VAR subscript
   VAR type
   VAR typeOut INIT .F.
   ACCESS buffer
   ACCESS colorSpec INLINE ::cColors
   ASSIGN colorSpec( cColors )
   ASSIGN buffer( cText )
   ACCESS badDate
   METHOD New( nRow, nCol, bBlock, cName, cPicture, cColorSpec ) CONSTRUCTOR
   METHOD assign()
   METHOD colorDisp( cColorSpec )
   METHOD display()
   METHOD hitTest( nRow, nCol )
   METHOD killFocus()
   METHOD reset()
   METHOD setFocus()
   METHOD undo()
   METHOD unTransform()
   METHOD updateBuffer()
   METHOD varGet()
   METHOD varPut( xValue )
   METHOD end()
   METHOD home()
   METHOD left()
   METHOD right()
   METHOD toDecPos()
   METHOD wordLeft()
   METHOD wordRight()
   METHOD backSpace()
   METHOD delete()
   METHOD delEnd()
   METHOD delLeft()
   METHOD delRight()
   METHOD delWordLeft()
   METHOD delWordRight()
   METHOD insert( cChar )
   METHOD overStrike( cChar )
   HIDDEN:
   VAR cColors          // colorSpec: four pairs
   VAR aChars           // the buffer's characters, while the GET has the focus
   VAR aTmpl            // the template's character at each position ("" past it)
   VAR cRest INIT ""    // a string's characters past the template, kept as they are
   VAR cFuncs INIT ""   // the picture's functions (upper case, without @)
   VAR nWidth INIT 0    // @S: the columns shown (0: the whole buffer)
   VAR nFirst INIT 1    // @S: the first position shown
   METHOD Layout( xValue )
   METHOD TextOf( xValue )
   METHOD Fill( xValue )
   METHOD Editable( n )
   METHOD NextEditable( n, nStep )
   METHOD FirstEditable()
   METHOD LastEditable()
   METHOD Accepts( cChar, n )
   METHOD Blank()
   METHOD Edited()
   METHOD Moved( n )
   METHOD Colors( lSelected, nPair )
   METHOD Put( cTaken )
ENDCLASS

// GetNew( [nRow], [nCol], [bBlock], [cName], [cPicture], [cColorSpec] ): a Get object, at the cursor by default, its
// colors by default the unselected and the enhanced pairs of SetColor(), then the standard one (a caption's) and the
// background one (its accelerator's), as Clipper 5.3's.
FUNCTION GetNew( nRow, nCol, bBlock, cName, cPicture, cColorSpec )
RETURN Get():New( nRow, nCol, bBlock, cName, cPicture, cColorSpec )

METHOD New( nRow, nCol, bBlock, cName, cPicture, cColorSpec ) CLASS Get
   ::row := IIf( nRow == NIL, Row(), nRow )
   ::col := IIf( nCol == NIL, Col(), nCol )
   ::block := bBlock
   ::name := IIf( cName == NIL, "", cName )
   ::picture := cPicture
   IF cColorSpec == NIL
      cColorSpec := __ColorPair( CLR_UNSELECTED ) + "," + __ColorPair( CLR_ENHANCED ) + "," + ;
         __ColorPair( CLR_STANDARD ) + "," + __ColorPair( CLR_BACKGROUND )
   ENDIF
   ::colorSpec := cColorSpec
RETURN Self

ACCESS buffer CLASS Get
RETURN IIf( ::hasFocus, Joined( ::aChars ), NIL )

ASSIGN buffer( cText ) CLASS Get
   IF ::hasFocus .AND. ValType( cText ) $ "CM"
      ::aChars := Padded( cText, Len( ::aTmpl ) )
      ::Edited()
   ENDIF
RETURN cText

// Whether the buffer of a date GET holds no date (with a digit in it: blank is the empty date).
ACCESS badDate CLASS Get
   IF ! ::hasFocus .OR. ::type != "D"
      RETURN .F.
   ENDIF
RETURN Empty( ::unTransform() ) .AND. AScan( ::aChars, {| c | IsDigit( c ) } ) > 0

// The picture's functions and template for the value's type, the template at each position (aTmpl), the characters
// of a string past it (cRest).
METHOD Layout( xValue ) CLASS Get
   LOCAL cPicture := PictureOf( ::picture ), cTmpl := "", n, cShown, i
   ::cFuncs := ""
   ::nWidth := 0
   IF Left( cPicture, 1 ) == "@"
      n := At( " ", cPicture )
      ::cFuncs := Upper( SubStr( cPicture, 2, IIf( n == 0, Len( cPicture ), n - 2 ) ) )
      cTmpl := IIf( n == 0, "", SubStr( cPicture, n + 1 ) )
      IF ( n := At( "S", ::cFuncs ) ) > 0
         ::nWidth := Val( SubStr( ::cFuncs, n + 1 ) )
      ENDIF
   ELSE
      cTmpl := cPicture
   ENDIF
   ::type := ValType( xValue )
   IF cTmpl == ""
      SWITCH ::type
      CASE "C"
         cTmpl := Replicate( "X", CharLen( xValue ) )
         EXIT
      CASE "N"
         cShown := Transform( xValue, IIf( ::cFuncs == "", "", "@" + ::cFuncs ) )
         FOR i := 1 TO Len( cShown )
            cTmpl += IIf( SubStr( cShown, i, 1 ) $ ".,", IIf( "E" $ ::cFuncs, IIf( SubStr( cShown, i, 1 ) == ",", ;
               ".", "," ), SubStr( cShown, i, 1 ) ), "9" )
         NEXT
         EXIT
      CASE "D" // the date as shown (SET DATE, @E): its digits' places, its separators
         cShown := Transform( xValue, IIf( ::cFuncs == "", "", "@" + ::cFuncs ) )
         FOR i := 1 TO Len( cShown )
            cTmpl += IIf( IsDigit( SubStr( cShown, i, 1 ) ) .OR. SubStr( cShown, i, 1 ) == " ", "9", ;
               SubStr( cShown, i, 1 ) )
         NEXT
         EXIT
      CASE "L"
         cTmpl := "L"
         EXIT
      ENDSWITCH
   ENDIF
   ::aTmpl := Characters( cTmpl )
   ::decPos := 0
   IF ::type == "N"
      i := AScan( ::aTmpl, "." )
      ::decPos := IIf( i == 0, Len( ::aTmpl ) + 1, i )
   ENDIF
RETURN Self

// The text of a value laid out by the picture (Layout()), as the buffer holds it ("" for a value of no type a GET
// edits).
METHOD TextOf( xValue ) CLASS Get
   LOCAL aValue, aText := {}, i, k := 0, lR := "R" $ ::cFuncs, cChar
   IF ! ::type $ "CNDL" // NIL, or a value no GET edits: nothing
      RETURN ""
   ELSEIF ::type != "C"
      RETURN Transform( xValue, PictureOf( ::picture ) )
   ENDIF
   aValue := Characters( xValue )
   ::cRest := ""
   FOR i := 1 TO Len( ::aTmpl )
      IF ::Editable( i ) .OR. ! lR
         k++
         cChar := IIf( k <= Len( aValue ), aValue[ k ], " " )
         IF ::Editable( i )
            IF "!" $ ::cFuncs .OR. ::aTmpl[ i ] == "!"
               cChar := Upper( cChar )
            ENDIF
         ELSE
            cChar := ::aTmpl[ i ]
         ENDIF
      ELSE
         cChar := ::aTmpl[ i ]
      ENDIF
      AAdd( aText, cChar )
   NEXT
   FOR i := k + 1 TO Len( aValue )
      ::cRest += aValue[ i ]
   NEXT
RETURN Joined( aText )

// The buffer from a value, the cursor brought within it.
METHOD Fill( xValue ) CLASS Get
   ::aChars := Padded( ::TextOf( xValue ), Len( ::aTmpl ) )
RETURN Self

METHOD Editable( n ) CLASS Get
   IF n < 1 .OR. n > Len( ::aTmpl )
      RETURN .F.
   ENDIF
   IF ::type == "N" .AND. ::aTmpl[ n ] $ ".,"
      RETURN .F.
   ENDIF
RETURN ::aTmpl[ n ] $ EDITABLE

// The next editable position from n in direction nStep (1, -1), 0 for none.
METHOD NextEditable( n, nStep ) CLASS Get
   n += nStep
   DO WHILE n >= 1 .AND. n <= Len( ::aTmpl )
      IF ::Editable( n )
         RETURN n
      ENDIF
      n += nStep
   ENDDO
RETURN 0

METHOD FirstEditable() CLASS Get
RETURN ::NextEditable( 0, 1 )

METHOD LastEditable() CLASS Get
RETURN ::NextEditable( Len( ::aTmpl ) + 1, -1 )

// The character typed at position n as the buffer takes it, NIL when the position takes no such character.
METHOD Accepts( cChar, n ) CLASS Get
   LOCAL cTmpl := ::aTmpl[ n ]
   SWITCH ::type
   CASE "N"
      RETURN IIf( IsDigit( cChar ) .OR. cChar $ "+-" .OR. ( cTmpl == "#" .AND. cChar == " " ), cChar, NIL )
   CASE "D"
      RETURN IIf( IsDigit( cChar ), cChar, NIL )
   CASE "L"
      RETURN IIf( Upper( cChar ) $ IIf( cTmpl == "Y", "YN", "TFYN" ), Upper( cChar ), NIL )
   ENDSWITCH
   IF "A" $ ::cFuncs .AND. ! IsAlpha( cChar )
      RETURN NIL
   ENDIF
   SWITCH cTmpl
   CASE "A"
      IF ! IsAlpha( cChar )
         RETURN NIL
      ENDIF
      EXIT
   CASE "N"
      IF ! IsAlpha( cChar ) .AND. ! IsDigit( cChar )
         RETURN NIL
      ENDIF
      EXIT
   CASE "9"
      IF ! IsDigit( cChar )
         RETURN NIL
      ENDIF
      EXIT
   CASE "#"
      IF ! IsDigit( cChar ) .AND. ! cChar $ "+- "
         RETURN NIL
      ENDIF
      EXIT
   CASE "L"
      RETURN IIf( Upper( cChar ) $ "TFYN", Upper( cChar ), NIL )
   CASE "Y"
      RETURN IIf( Upper( cChar ) $ "YN", Upper( cChar ), NIL )
   CASE "!"
      RETURN Upper( cChar )
   ENDSWITCH
RETURN IIf( "!" $ ::cFuncs, Upper( cChar ), cChar )

// The buffer cleared for a new value (a number's: Get:clear): its editable positions blank, the others the template's
// (the decimal point as shown).
METHOD Blank() CLASS Get
   LOCAL i
   FOR i := 1 TO Len( ::aChars )
      IF ::Editable( i )
         ::aChars[ i ] := " "
      ELSEIF i != ::decPos
         ::aChars[ i ] := ::aTmpl[ i ]
      ENDIF
   NEXT
   ::minus := .F.
RETURN Self

// After a change of the buffer: changed, and shown.
METHOD Edited() CLASS Get
   ::changed := .T.
   ::display()
RETURN Self

// The cursor at position n (0: no move: typeOut), Get:clear dropped.
METHOD Moved( n ) CLASS Get
   IF n == 0
      ::typeOut := .T.
   ELSE
      ::pos := n
      ::typeOut := .F.
   ENDIF
   ::clear := .F.
   ::display()
RETURN Self

// The colors of the GET: its unselected or its selected pair, or with nPair that pair (the first when colorSpec has
// none); the standard one with SET INTENSITY OFF.
METHOD Colors( lSelected, nPair ) CLASS Get
   LOCAL aPairs
   IF ! Set( _SET_INTENSITY )
      RETURN __ColorPair( CLR_STANDARD )
   ENDIF
   aPairs := __Split( IIf( ValType( ::colorSpec ) $ "CM", ::colorSpec, SetColor() ), "," )
   IF nPair == NIL
      nPair := IIf( lSelected, 2, 1 )
   ENDIF
RETURN aPairs[ IIf( Len( aPairs ) >= nPair, nPair, 1 ) ]

// hitTest( nRow, nCol ): where a position is on the GET: its control's answer for a GET of a control; else HTCLIENT on
// the GET's text, HTCAPTION on its caption's text, HTNOWHERE elsewhere.
METHOD hitTest( nRow, nCol ) CLASS Get
   LOCAL nWidth, xValue
   IF ValType( ::control ) == "O"
      RETURN ::control:hitTest( nRow, nCol )
   ENDIF
   IF ::hasFocus
      nWidth := Len( ::aChars )
   ELSE
      xValue := ::varGet()
      ::Layout( xValue )
      nWidth := __ScreenCells( ::TextOf( xValue ) )
   ENDIF
   IF ::nWidth > 0
      nWidth := Min( nWidth, ::nWidth )
   ENDIF
   IF nRow == ::row .AND. nCol >= ::col .AND. nCol < ::col + nWidth
      RETURN HTCLIENT
   ENDIF
   IF ValType( ::caption ) $ "CM" .AND. nRow == ::capRow .AND. nCol >= ::capCol .AND. ;
      nCol < ::capCol + __ScreenCells( __CaptionText( ::caption ) )
      RETURN HTCAPTION
   ENDIF
RETURN HTNOWHERE

METHOD assign() CLASS Get
   IF ::hasFocus
      ::varPut( ::unTransform() )
   ENDIF
RETURN Self

// colorSpec: four pairs, each as SetColor() writes it back; a pair not given, or that gives no color, is the first
// (a first that gives none is black on black), the pairs past the fourth dropped, as Clipper's. A value that is no
// string changes nothing.
ASSIGN colorSpec( cColors ) CLASS Get
   LOCAL aPairs, cFirst, cPair, i
   IF ValType( cColors ) $ "CM"
      aPairs := __Split( cColors, "," )
      cFirst := __ColorWritten( aPairs[ 1 ] )
      IF cFirst == ""
         cFirst := __ColorWritten( "N/N" )
      ENDIF
      ::cColors := cFirst
      FOR i := 2 TO 4
         cPair := IIf( i <= Len( aPairs ), __ColorWritten( aPairs[ i ] ), "" )
         ::cColors += "," + IIf( cPair == "", cFirst, cPair )
      NEXT
   ENDIF
RETURN ::cColors

METHOD colorDisp( cColorSpec ) CLASS Get
   IF cColorSpec != NIL
      ::colorSpec := cColorSpec
   ENDIF
RETURN ::display()

// The GET on the screen: its caption first (colorSpec's third pair, its accelerator in the fourth; the standard pair
// with SET INTENSITY OFF); with the focus its buffer in the selected color and the cursor at its position; else the
// variable's value laid out by the picture in the unselected color. @S shows its width, scrolled to the cursor.
METHOD display() CLASS Get
   LOCAL cText, xValue
   IF ValType( ::caption ) $ "CM" .AND. ! ::caption == "" .AND. ValType( ::capRow ) == "N" .AND. ;
      ValType( ::capCol ) == "N"
      __CaptionShow( ::capRow, ::capCol, ::caption, ::Colors( .F., 3 ), ::Colors( .F., 4 ) )
   ENDIF
   IF ::hasFocus
      IF ::nWidth > 0
         IF ::pos < ::nFirst
            ::nFirst := ::pos
         ELSEIF ::pos >= ::nFirst + ::nWidth
            ::nFirst := ::pos - ::nWidth + 1
         ENDIF
         cText := ""
         AEval( ::aChars, {| c | cText += c }, ::nFirst, ::nWidth )
      ELSE
         cText := Joined( ::aChars )
      ENDIF
      DispOutAt( ::row, ::col, cText, ::Colors( .T. ) )
      SetPos( ::row, ::col + ::pos - ::nFirst )
   ELSE
      xValue := ::varGet()
      ::Layout( xValue )
      cText := ::TextOf( xValue )
      IF ::nWidth > 0
         cText := CharLeft( cText, ::nWidth )
      ENDIF
      DispOutAt( ::row, ::col, cText, ::Colors( .F. ) )
   ENDIF
RETURN Self

METHOD killFocus() CLASS Get
   ::hasFocus := .F.
   ::aChars := NIL
   ::original := NIL
   ::decPos := NIL
   ::display()
RETURN Self

// The buffer from the variable again, the cursor at the first editable position; a number's (or with @K any) cleared
// by the first character typed. Get:changed stays (set: a VALID that failed sees it again, as RANGE does).
METHOD reset() CLASS Get
   IF ::hasFocus
      ::Layout( ::varGet() )
      ::Fill( ::varGet() )
      ::pos := Max( ::FirstEditable(), 1 )
      ::nFirst := 1
      ::clear := ::type == "N" .OR. "K" $ ::cFuncs
      ::minus := .F.
      ::rejected := .F.
      ::typeOut := ::FirstEditable() == 0
      ::display()
   ENDIF
RETURN Self

METHOD setFocus() CLASS Get
   IF ! ::hasFocus
      ::hasFocus := .T.
      ::original := ::varGet()
      ::exitState := GE_NOEXIT
      ::changed := .F.
      ::reset()
   ENDIF
RETURN Self

METHOD undo() CLASS Get
   IF ::hasFocus
      ::varPut( ::original )
      ::reset()
   ENDIF
RETURN Self

// The buffer's text as a value of the variable's type: a string with @R without the template's other characters (and
// the characters past the template, kept); a number as Val() reads it (thousand separators out; @E's comma the
// decimal point; $ and * fills as blanks); a date as CToD() reads it (@E: day before month); a logical .T. for Y or T.
METHOD unTransform() CLASS Get
   LOCAL cText := "", i, cFormat, dValue
   IF ! ::hasFocus
      RETURN NIL
   ENDIF
   SWITCH ::type
   CASE "C"
      FOR i := 1 TO Len( ::aChars )
         IF ::Editable( i ) .OR. ! "R" $ ::cFuncs
            cText += ::aChars[ i ]
         ENDIF
      NEXT
      RETURN cText + ::cRest
   CASE "N"
      FOR i := 1 TO Len( ::aChars )
         IF ::Editable( i ) .OR. i == ::decPos
            cText += IIf( i == ::decPos, ".", ::aChars[ i ] )
         ELSEIF ::aChars[ i ] == "("
            cText += "-"
         ENDIF
      NEXT
      RETURN Val( StrTran( StrTran( cText, "$", " " ), "*", " " ) ) // a number as wide as its text, as Val() keeps it
   CASE "D"
      cText := Joined( ::aChars )
      IF "E" $ ::cFuncs
         cFormat := Set( _SET_DATEFORMAT, IIf( Set( _SET_DATEFORMAT ) == Upper( Set( _SET_DATEFORMAT ) ), ;
            "DD/MM/", "dd/mm/" ) + IIf( __SetCentury(), "yyyy", "yy" ) )
         dValue := CToD( cText )
         Set( _SET_DATEFORMAT, cFormat )
         RETURN dValue
      ENDIF
      RETURN CToD( cText )
   CASE "L"
      RETURN Upper( Left( Joined( ::aChars ), 1 ) ) $ "TY"
   ENDSWITCH
RETURN ::varGet()

METHOD updateBuffer() CLASS Get
   IF ::hasFocus
      ::Fill( ::varGet() )
      ::display()
   ENDIF
RETURN Self

METHOD varGet() CLASS Get
   LOCAL xValue, i
   IF ValType( ::block ) != "B"
      RETURN NIL
   ENDIF
   xValue := Eval( ::block )
   IF ::subscript != NIL
      FOR i := 1 TO Len( ::subscript )
         xValue := xValue[ ::subscript[ i ] ]
      NEXT
   ENDIF
RETURN xValue

METHOD varPut( xValue ) CLASS Get
   LOCAL aBase, i
   IF ValType( ::block ) != "B"
      RETURN xValue
   ENDIF
   IF ::subscript == NIL
      Eval( ::block, xValue )
   ELSE
      aBase := Eval( ::block )
      FOR i := 1 TO Len( ::subscript ) - 1
         aBase := aBase[ ::subscript[ i ] ]
      NEXT
      aBase[ ATail( ::subscript ) ] := xValue
   ENDIF
RETURN xValue

METHOD end() CLASS Get
RETURN IIf( ::hasFocus, ::Moved( ::LastEditable() ), Self )

METHOD home() CLASS Get
RETURN IIf( ::hasFocus, ::Moved( ::FirstEditable() ), Self )

METHOD left() CLASS Get
RETURN IIf( ::hasFocus, ::Moved( ::NextEditable( ::pos, -1 ) ), Self )

METHOD right() CLASS Get
RETURN IIf( ::hasFocus, ::Moved( ::NextEditable( ::pos, 1 ) ), Self )

// The cursor right of the decimal point, the number laid out again from the buffer (a cleared buffer: 0); a number
// with no decimals, at the last position (typeOut).
METHOD toDecPos() CLASS Get
   LOCAL nValue, n
   IF ! ::hasFocus .OR. ::type != "N"
      RETURN Self
   ENDIF
   IF ::clear
      ::Blank()
      ::clear := .F.
   ENDIF
   nValue := ::unTransform()
   ::aChars := Padded( Transform( nValue, PictureOf( ::picture ) ), Len( ::aTmpl ) )
   IF ::minus .AND. nValue == 0 // a minus sign typed before a zero integer part stays: "-.5" is -0.5
      n := AScan( ::aChars, {| c | ! c == " " } )
      IF n > 1 .AND. ::Editable( n - 1 )
         ::aChars[ n - 1 ] := "-"
      ELSEIF n > 0 .AND. ::Editable( n )
         ::aChars[ n ] := "-"
      ENDIF
   ENDIF
   ::changed := .T.
   IF ::decPos <= Len( ::aTmpl )
      RETURN ::Moved( ::NextEditable( ::decPos, 1 ) )
   ENDIF
   ::Moved( ::LastEditable() )
   ::typeOut := .T.
RETURN Self

// The start of the word before the cursor (a word: characters that are not blanks).
METHOD wordLeft() CLASS Get
   LOCAL n := ::pos
   IF ! ::hasFocus
      RETURN Self
   ENDIF
   DO WHILE n > 1 .AND. ::aChars[ n - 1 ] == " "
      n--
   ENDDO
   DO WHILE n > 1 .AND. ! ::aChars[ n - 1 ] == " "
      n--
   ENDDO
RETURN ::Moved( IIf( n == ::pos, 0, IIf( ::Editable( n ), n, ::NextEditable( n, 1 ) ) ) )

METHOD wordRight() CLASS Get
   LOCAL n := ::pos
   IF ! ::hasFocus
      RETURN Self
   ENDIF
   DO WHILE n < Len( ::aChars ) .AND. ! ::aChars[ n ] == " "
      n++
   ENDDO
   DO WHILE n < Len( ::aChars ) .AND. ::aChars[ n ] == " "
      n++
   ENDDO
RETURN ::Moved( IIf( n == ::pos, 0, IIf( ::Editable( n ), n, ::NextEditable( n, -1 ) ) ) )

// The character left of the cursor taken out, the cursor on its place.
METHOD backSpace() CLASS Get
   LOCAL n
   IF ::hasFocus .AND. ( n := ::NextEditable( ::pos, -1 ) ) > 0
      ::pos := n
      ::delete()
   ENDIF
RETURN Self

// The character under the cursor taken out, those after it (to the next character that is not editable) one place
// left, a blank at the end.
METHOD delete() CLASS Get
   LOCAL n, k
   IF ! ::hasFocus .OR. ! ::Editable( ::pos )
      RETURN Self
   ENDIF
   n := ::pos
   DO WHILE ( k := ::NextEditable( n, 1 ) ) > 0 .AND. k == n + 1
      ::aChars[ n ] := ::aChars[ k ]
      n := k
   ENDDO
   ::aChars[ n ] := " "
   ::clear := .F.
   ::minus := .F.
RETURN ::Edited()

METHOD delEnd() CLASS Get
   LOCAL n := IIf( ::Editable( ::pos ), ::pos, ::NextEditable( ::pos, 1 ) )
   IF ::hasFocus
      DO WHILE n > 0
         ::aChars[ n ] := " "
         n := ::NextEditable( n, 1 )
      ENDDO
      ::clear := .F.
      ::Edited()
   ENDIF
RETURN Self

METHOD delLeft() CLASS Get
RETURN ::backSpace()

METHOD delRight() CLASS Get
   LOCAL n
   IF ::hasFocus .AND. ( n := ::NextEditable( ::pos, 1 ) ) > 0
      ::pos := n
      ::delete()
      ::pos := ::NextEditable( n, -1 )
   ENDIF
RETURN Self

METHOD delWordLeft() CLASS Get
   LOCAL nEnd := ::pos
   IF ::hasFocus
      ::wordLeft()
      DO WHILE ::pos < nEnd
         ::delete()
         nEnd--
      ENDDO
   ENDIF
RETURN Self

// The characters from the cursor to the next word (the word under the cursor's rest, the blanks after it) taken out.
METHOD delWordRight() CLASS Get
   LOCAL n := ::pos, nCount := 0
   IF ! ::hasFocus
      RETURN Self
   ENDIF
   DO WHILE n <= Len( ::aChars ) .AND. ! ::aChars[ n ] == " "
      n++
      nCount++
   ENDDO
   DO WHILE n <= Len( ::aChars ) .AND. ::aChars[ n ] == " "
      n++
      nCount++
   ENDDO
   DO WHILE nCount-- > 0
      ::delete()
   ENDDO
RETURN Self

// The character at the cursor, the characters from there (to the next one that is not editable) one place right, the
// last one lost; the cursor after it (typeOut at the end).
METHOD insert( cChar ) CLASS Get
   LOCAL cTaken, n, k, aRun
   IF ! ::hasFocus
      RETURN Self
   ENDIF
   IF ::clear
      ::Blank()
      ::clear := .F.
      ::pos := Max( ::FirstEditable(), 1 )
   ENDIF
   IF ! ::Editable( ::pos ) .OR. ( cTaken := ::Accepts( cChar, ::pos ) ) == NIL
      ::rejected := .T.
      RETURN Self
   ENDIF
   aRun := { ::pos }
   n := ::pos
   DO WHILE ( k := ::NextEditable( n, 1 ) ) > 0 .AND. k == n + 1
      AAdd( aRun, k )
      n := k
   ENDDO
   FOR n := Len( aRun ) TO 2 STEP -1
      ::aChars[ aRun[ n ] ] := ::aChars[ aRun[ n - 1 ] ]
   NEXT
RETURN ::Put( cTaken )

// The character at the cursor, over the one there; the cursor after it (typeOut at the end).
METHOD overStrike( cChar ) CLASS Get
   LOCAL cTaken
   IF ! ::hasFocus
      RETURN Self
   ENDIF
   IF ::clear
      ::Blank()
      ::clear := .F.
      ::pos := Max( ::FirstEditable(), 1 )
   ENDIF
   IF ! ::Editable( ::pos ) .OR. ( cTaken := ::Accepts( cChar, ::pos ) ) == NIL
      ::rejected := .T.
      RETURN Self
   ENDIF
RETURN ::Put( cTaken )

// A character the position takes put there, the cursor after it (typeOut at the end).
METHOD Put( cTaken ) CLASS Get
   LOCAL n
   ::rejected := .F.
   ::aChars[ ::pos ] := cTaken
   IF ::type == "N" .AND. cTaken == "-"
      ::minus := .T. // until the buffer is cleared or reset
   ENDIF
   ::clear := .F.
   ::changed := .T.
   n := ::NextEditable( ::pos, 1 )
   IF n == 0
      ::typeOut := .T.
   ELSE
      ::pos := n
      ::typeOut := .F.
   ENDIF
   ::display()
RETURN Self

// The picture, "" when it is no string.
STATIC FUNCTION PictureOf( xPicture )
RETURN IIf( ValType( xPicture ) $ "CM", xPicture, "" )

// The characters of a text, one an element, as many as the template's positions (blanks after the text).
STATIC FUNCTION Padded( cText, nWidth )
   LOCAL aChars := Characters( cText ), i := Len( aChars )
   ASize( aChars, nWidth )
   DO WHILE ++i <= nWidth
      aChars[ i ] := " "
   ENDDO
RETURN aChars

// The characters of a string, one an element (in the codepage: a UTF-8 character whole).
STATIC FUNCTION Characters( cText )
   LOCAL aChars := Array( CharLen( cText ) ), i
   FOR i := 1 TO Len( aChars )
      aChars[ i ] := CharSubStr( cText, i, 1 )
   NEXT
RETURN aChars

STATIC FUNCTION Joined( aChars )
   LOCAL cText := ""
   AEval( aChars, {| c | cText += c } )
RETURN cText

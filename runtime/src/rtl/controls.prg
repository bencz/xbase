// Clipper 5.3's controls in text mode (docs/terminal.md#controls): CheckBox, PushButton, RadioButtn and RadioGroup,
// ListBox and ScrollBar, with Clipper's public API, and the default colors of the controls and the menus (ButtnDefCo()
// and the others, ApplyDefau()), checked against CA-Clipper 5.3 screen by screen.
#include "box.ch"
#include "button.ch"
#include "color.ch"
#include "error.ch"
#include "inkey.ch"
#include "language.ch"
#include "set.ch"
#include "setcurs.ch"

// What each kind of control's colorSpec holds by default: with SetColor() the default, its own pairs; else pairs of
// SetColor() by number (1 standard, 2 enhanced, 3 border, 4 background, 5 unselected).
#define DEFAULT_OWN   1
#define DEFAULT_PAIRS 2

// The subcode of a value a control's instance variable does not take (CHECKBOX/1001, LISTBOX/1001, ...).
#define CONTROL_ARGUMENT 1001

// The columns from a check box or a radio button to its caption.
#define CAPTION_OFFSET 4

// A list box item: its text and its data.
#define ITEM_TEXT 1
#define ITEM_DATA 2

// The default pairs of the controls of each kind, the menus' too (MenuDefCol()).
STATIC FUNCTION Defaults( cKind )
   SWITCH cKind
   CASE "BUTTON"
      RETURN { { "W/N", "N/W", "W+/N", "W+/N" }, { 5, 2, 1, 4 } }
   CASE "CHECK"
      RETURN { { "W/N", "W+/N", "W/N", "W+/N" }, { 5, 2, 1, 4 } }
   CASE "COMBO"
      RETURN { { "W/N", "W+/N", "W+/N", "N/W", "W/N", "W/N", "W+/N", "W/N" }, { 5, 5, 5, 2, 3, 1, 4, 1 } }
   CASE "LIST"
      RETURN { { "W/N", "W+/N", "W+/N", "N/W", "W/N", "W/N", "W+/N" }, { 5, 5, 5, 2, 3, 1, 4 } }
   CASE "MENU"
      RETURN { { "N/W", "W/N", "W+/W", "W+/N", "N+/W", "W/N" }, { 5, 2, 4, 2, 1, 3 } }
   CASE "GROUP"
      RETURN { { "W/N", "W/N", "W+/N" }, { 3, 1, 4 } }
   CASE "RADIO"
      RETURN { { "W/N", "W+/N", "W+/N", "N/W", "W/N", "W/N", "W+/N" }, { 5, 5, 2, 2, 1, 1, 4 } }
   ENDSWITCH
RETURN NIL

// cColor with the defaults of a kind of control applied (ApplyDefau()).
STATIC FUNCTION DefaultsApplied( cColor, cKind )
   LOCAL aDefaults := Defaults( cKind )
RETURN __ApplyDefaults( cColor, aDefaults[ IIf( IsDefColor(), DEFAULT_OWN, DEFAULT_PAIRS ) ] )

// The colorSpec a control of a kind starts with: its defaults for each of its nPairs pairs.
STATIC FUNCTION DefaultColors( cKind, nPairs )
RETURN DefaultsApplied( Replicate( ",", nPairs - 1 ), cKind )

// ButtnDefCo( cColor ), CheckDefCo(), ComboDefCo(), ListBDefCo(), MenuDefCol(), RadGrDefCo(), RadItDefCo(): cColor with
// the defaults of a push button, a check box, a drop-down list box, a list box, a menu, a radio group, a radio button
// applied (ApplyDefau()).
FUNCTION ButtnDefCo( cColor )
RETURN DefaultsApplied( cColor, "BUTTON" )

FUNCTION CheckDefCo( cColor )
RETURN DefaultsApplied( cColor, "CHECK" )

FUNCTION ComboDefCo( cColor )
RETURN DefaultsApplied( cColor, "COMBO" )

FUNCTION ListBDefCo( cColor )
RETURN DefaultsApplied( cColor, "LIST" )

FUNCTION MenuDefCol( cColor )
RETURN DefaultsApplied( cColor, "MENU" )

FUNCTION RadGrDefCo( cColor )
RETURN DefaultsApplied( cColor, "GROUP" )

FUNCTION RadItDefCo( cColor )
RETURN DefaultsApplied( cColor, "RADIO" )

// ApplyDefau( cColor, [xDefault1], ... ): cColor with a default for each of its first pairs, one per default given (a
// number names a pair of SetColor(), a string is the pair): a pair with a "/" takes the default's foreground or
// background where it has none, another pair is the default. "" when cColor has fewer pairs than defaults; cColor as
// it is when it is no string. A default that is neither (or names no pair of SetColor()) leaves its pair as it is.
FUNCTION ApplyDefau( cColor, ... )
   LOCAL aDefaults := {}, i
   IF PCount() == 0
      RETURN ""
   ENDIF
   FOR i := 2 TO PCount()
      AAdd( aDefaults, PValue( i ) )
   NEXT
RETURN __ApplyDefaults( cColor, aDefaults )

// __ApplyDefaults( cColor, aDefaults ): ApplyDefau()'s rule over an array of defaults.
FUNCTION __ApplyDefaults( cColor, aDefaults )
   LOCAL cPair, cDefault, i
   IF ValType( cColor ) != "C"
      RETURN cColor
   ENDIF
   IF Len( aDefaults ) > 0 .AND. GetPairPos( cColor, Len( aDefaults ) ) == 0
      RETURN ""
   ENDIF
   FOR i := 1 TO Len( aDefaults )
      cDefault := aDefaults[ i ]
      IF ValType( cDefault ) == "N"
         cDefault := IIf( cDefault >= 1 .AND. cDefault <= CLR_UNSELECTED + 1, __ColorPair( Int( cDefault ) - 1 ), ;
                          NIL )
      ENDIF
      IF ValType( cDefault ) == "C"
         cPair := GetClrPair( cColor, i )
         IF "/" $ cPair
            cPair := IIf( GetClrFore( cPair ) == "", GetClrFore( cDefault ), GetClrFore( cPair ) ) + "/" + ;
                     IIf( GetClrBack( cPair ) == "", GetClrBack( cDefault ), GetClrBack( cPair ) )
         ELSE
            cPair := cDefault
         ENDIF
         cColor := SetClrPair( cColor, i, cPair )
      ENDIF
   NEXT
RETURN cColor

// The text of a caption as shown: without the first "&", which marks the character after it as the accelerator key
// (an "&" at the end is shown).
FUNCTION __CaptionText( cCaption )
   LOCAL nAt := At( "&", cCaption )
RETURN IIf( nAt == 0 .OR. nAt == Len( cCaption ), cCaption, Stuff( cCaption, nAt, 1, "" ) )

// The accelerator key of a caption, in lower case: the character after its first "&" ("" when it has none).
FUNCTION __CaptionKey( cCaption )
   LOCAL nAt := At( "&", cCaption )
RETURN IIf( nAt == 0 .OR. nAt == Len( cCaption ), "", Lower( CharSubStr( SubStr( cCaption, nAt + 1 ), 1, 1 ) ) )

// The caption shown at nRow, nCol in cColor, its accelerator key in cKeyColor; the cursor stays.
FUNCTION __CaptionShow( nRow, nCol, cCaption, cColor, cKeyColor )
   LOCAL nCursorRow := Row(), nCursorCol := Col()
   DispOutAt( nRow, nCol, __CaptionText( cCaption ), cColor )
   __CaptionKeyShow( nRow, nCol, cCaption, cKeyColor )
   SetPos( nCursorRow, nCursorCol )
RETURN NIL

// The accelerator key of a caption shown at nRow, nCol in cKeyColor, over its text shown there; nothing for a caption
// without one.
FUNCTION __CaptionKeyShow( nRow, nCol, cCaption, cKeyColor )
   LOCAL nAt := At( "&", cCaption ), nCursorRow := Row(), nCursorCol := Col()
   IF nAt > 0 .AND. nAt < Len( cCaption )
      DispOutAt( nRow, nCol + __ScreenCells( Left( cCaption, nAt - 1 ) ), ;
                 CharSubStr( SubStr( cCaption, nAt + 1 ), 1, 1 ), cKeyColor )
      SetPos( nCursorRow, nCursorCol )
   ENDIF
RETURN NIL

// The character a key types, as accelerators compare it: in lower case; "" for a key that types none. A string is its
// first character.
FUNCTION __KeyChar( xKey )
   IF ValType( xKey ) == "C"
      RETURN Lower( CharSubStr( xKey, 1, 1 ) )
   ENDIF
RETURN IIf( ValType( xKey ) == "N" .AND. xKey >= 32 .AND. xKey <= 255, Lower( Chr( xKey ) ), "" )

// The letter or digit an Alt key stands for (Alt+A to Alt+Z, Alt+0 to Alt+9), in lower case, as the accelerators of a
// READ's controls and of a top bar menu compare it; "" for another key.
FUNCTION __AltKeyChar( nKey )
   LOCAL nAt := AScan( { K_ALT_A, K_ALT_B, K_ALT_C, K_ALT_D, K_ALT_E, K_ALT_F, K_ALT_G, K_ALT_H, K_ALT_I, K_ALT_J, ;
                         K_ALT_K, K_ALT_L, K_ALT_M, K_ALT_N, K_ALT_O, K_ALT_P, K_ALT_Q, K_ALT_R, K_ALT_S, K_ALT_T, ;
                         K_ALT_U, K_ALT_V, K_ALT_W, K_ALT_X, K_ALT_Y, K_ALT_Z }, nKey )
   IF nAt > 0
      RETURN Chr( Asc( "a" ) + nAt - 1 )
   ENDIF
   nAt := AScan( { K_ALT_0, K_ALT_1, K_ALT_2, K_ALT_3, K_ALT_4, K_ALT_5, K_ALT_6, K_ALT_7, K_ALT_8, K_ALT_9 }, nKey )
RETURN IIf( nAt > 0, Chr( Asc( "0" ) + nAt - 1 ), "" )

// The argument error a control raises when one of its instance variables is given a value of the wrong type: the
// class's name as the subsystem, as Clipper's.
FUNCTION __ControlError( cClass )
   LOCAL oError := ErrorNew()
   oError:severity := ES_ERROR
   oError:genCode := EG_ARG
   oError:subSystem := cClass
   oError:subCode := CONTROL_ARGUMENT
   oError:description := __LanguageCurrent()[ LANG_ERRORS ][ EG_ARG ]
   oError:operation := ""
RETURN Eval( ErrorBlock(), oError )

// __PairsOf( cColors, nPairs ): whether cColors holds exactly nPairs pairs (the colorSpec a control or a menu takes).
FUNCTION __PairsOf( cColors, nPairs )
RETURN ValType( cColors ) == "C" .AND. GetPairPos( cColors, nPairs ) != 0 .AND. GetPairPos( cColors, nPairs + 1 ) == 0

// What the controls with a caption share: the instance variables a program assigns, each of the type it takes (another
// value is the class's argument error, NIL for a string keeps it), the input focus and the blocks evaluated when it
// changes and when the state changes. Each class answers ClassName() with Clipper's name, and has its part in the
// READ of its GET (GUIReader(), GUIApplyKey()): KeyInRead( nKey ) applies a key of its own (whether it took it),
// ClickInRead( nHit ) acts where a left click was (its hitTest()), ReadEnded() ends the READ of the GET.
STATIC CLASS Control
   EXPORTED:
   VAR cargo
   ACCESS capCol INLINE ::nCapCol
   ASSIGN capCol( n ) INLINE ::nCapCol := ::Typed( n, "N", ::nCapCol )
   ACCESS capRow INLINE ::nCapRow
   ASSIGN capRow( n ) INLINE ::nCapRow := ::Typed( n, "N", ::nCapRow )
   ACCESS caption INLINE ::cCaption
   ASSIGN caption( c ) INLINE ::cCaption := ::Typed( c, "C", ::cCaption )
   ACCESS colorSpec INLINE ::cColorSpec
   ASSIGN colorSpec( c ) INLINE ::cColorSpec := ::Colors( c )
   ACCESS fBlock INLINE ::bFocus
   ASSIGN fBlock( b ) INLINE ::bFocus := ::Typed( b, "BU", ::bFocus )
   ACCESS hasFocus INLINE ::lFocus
   ASSIGN hasFocus( l ) INLINE ::lFocus
   ACCESS sBlock INLINE ::bState
   ASSIGN sBlock( b ) INLINE ::bState := ::Typed( b, "BU", ::bState )
   ACCESS style INLINE ::cStyle
   ASSIGN style( c ) INLINE ::cStyle := ::Typed( c, "C", ::cStyle )
   METHOD killFocus()
   METHOD setFocus()
   METHOD KeyInRead( nKey ) INLINE .F.
   METHOD ClickInRead( nHit ) INLINE NIL
   METHOD ReadEnded() INLINE NIL
   PROTECTED:
   VAR nCapCol INIT 0
   VAR nCapRow INIT 0
   VAR cCaption INIT ""
   VAR cColorSpec INIT ""
   VAR bFocus
   VAR lFocus INIT .F.
   VAR nCursor
   VAR bState
   VAR cStyle INIT ""
   METHOD Typed( xValue, cTypes, xNow )
   METHOD Colors( cColors )
   VAR nPairs INIT 0
   METHOD Color( nPair ) INLINE GetClrPair( ::cColorSpec, nPair )
   METHOD Changed()
ENDCLASS

// The value given when it is of one of the types, else the class's argument error and the value kept; NIL for a string
// keeps it.
METHOD Typed( xValue, cTypes, xNow ) CLASS Control
   IF ValType( xValue ) $ cTypes
      RETURN xValue
   ENDIF
   IF xValue != NIL .OR. !( "C" $ cTypes )
      __ControlError( ::ClassName() )
   ENDIF
RETURN xNow

// A colorSpec with exactly the pairs the class takes, else the argument error and the colors kept.
METHOD Colors( cColors ) CLASS Control
   IF __PairsOf( cColors, ::nPairs )
      RETURN cColors
   ENDIF
   __ControlError( ::ClassName() )
RETURN ::cColorSpec

// The state block evaluated, after a change of the state.
METHOD Changed() CLASS Control
   IF ValType( ::bState ) == "B"
      Eval( ::bState )
   ENDIF
RETURN NIL

// setFocus(), killFocus(): the focus given (the cursor hidden, its shape kept; shown, then the focus block evaluated)
// or taken (the block evaluated, then shown, the cursor's shape back); nothing when it is so already.
METHOD setFocus() CLASS Control
   IF ! ::lFocus
      ::lFocus := .T.
      ::nCursor := SetCursor( SC_NONE )
      ::display()
      IF ValType( ::bFocus ) == "B"
         Eval( ::bFocus )
      ENDIF
   ENDIF
RETURN Self

METHOD killFocus() CLASS Control
   IF ::lFocus
      ::lFocus := .F.
      IF ValType( ::bFocus ) == "B"
         Eval( ::bFocus )
      ENDIF
      ::display()
      SetCursor( ::nCursor )
   ENDIF
RETURN Self

// CheckBox( nRow, nCol, [cCaption] ): a check box, "[√ ]" by default, its caption four columns to the right; NIL
// without the row and the column. Colors: the box unfocused, focused, the delimiters and the caption, the accelerator.
FUNCTION CheckBox( nRow, nCol, cCaption )
   IF ValType( nRow ) != "N" .OR. ValType( nCol ) != "N"
      RETURN NIL
   ENDIF
RETURN CheckBoxControl():New( nRow, nCol, cCaption )

CLASS CheckBoxControl INHERIT Control
   EXPORTED:
   ACCESS typeOut INLINE .F.
   ASSIGN typeOut( l ) INLINE .F.
   ACCESS bitmaps INLINE ::aBitmaps
   ASSIGN bitmaps( a ) INLINE ::aBitmaps := ::Typed( a, "A", ::aBitmaps )
   ACCESS buffer INLINE ::lBuffer
   ASSIGN buffer( l ) INLINE ::lBuffer
   ACCESS col INLINE ::nCol
   ASSIGN col( n ) INLINE ::nCol := ::Typed( n, "N", ::nCol )
   ACCESS message INLINE ::cMessage
   ASSIGN message( c ) INLINE ::cMessage := ::Typed( c, "C", ::cMessage )
   ACCESS row INLINE ::nRow
   ASSIGN row( n ) INLINE ::nRow := ::Typed( n, "N", ::nRow )
   METHOD New( nRow, nCol, cCaption )
   METHOD ClassName() INLINE "CHECKBOX"
   METHOD display()
   METHOD hitTest( nRow, nCol )
   METHOD select( lState )
   METHOD KeyInRead( nKey )
   METHOD ClickInRead( nHit )
   PROTECTED:
   VAR aBitmaps INIT { "CHECK_F.BMU", "CHECK_E.BMU" }
   VAR lBuffer INIT .F.
   VAR nCol
   VAR cMessage INIT ""
   VAR nRow
ENDCLASS

METHOD New( nRow, nCol, cCaption ) CLASS CheckBoxControl
   ::nRow := ::nCapRow := nRow
   ::nCol := nCol
   ::nCapCol := nCol + CAPTION_OFFSET
   ::cCaption := IIf( ValType( cCaption ) == "C", cCaption, "" )
   ::cStyle := "[√ ]"
   ::nPairs := 4
   ::cColorSpec := DefaultColors( "CHECK", ::nPairs )
RETURN Self

METHOD display() CLASS CheckBoxControl
   LOCAL nRow := Row(), nCol := Col()
   DispBegin()
   IF ! ::cStyle == ""
      DispOutAt( ::nRow, ::nCol, CharSubStr( ::cStyle, 1, 1 ), ::Color( 3 ) )
      DispOutAt( ::nRow, ::nCol + 1, CharSubStr( ::cStyle, IIf( ::lBuffer, 2, 3 ), 1 ), ;
                 ::Color( IIf( ::lFocus, 2, 1 ) ) )
      DispOutAt( ::nRow, ::nCol + 2, CharSubStr( ::cStyle, 4, 1 ), ::Color( 3 ) )
   ENDIF
   __CaptionShow( ::nCapRow, ::nCapCol, ::cCaption, ::Color( 3 ), ::Color( 4 ) )
   SetPos( nRow, nCol )
   DispEnd()
RETURN Self

// hitTest( nRow, nCol ): HTCLIENT on the box, HTCAPTION on the caption's text, else HTNOWHERE.
METHOD hitTest( nRow, nCol ) CLASS CheckBoxControl
   IF nRow == ::nRow .AND. nCol >= ::nCol .AND. nCol <= ::nCol + 2
      RETURN HTCLIENT
   ENDIF
RETURN CaptionHit( nRow, nCol, ::nCapRow, ::nCapCol, ::cCaption, HTCAPTION )

// select( [lState] ): checked or not as lState says, else the other way; when it changes, shown and the state block
// evaluated.
METHOD select( lState ) CLASS CheckBoxControl
   LOCAL lNew := IIf( ValType( lState ) == "L", lState, ! ::lBuffer )
   IF lNew != ::lBuffer
      ::lBuffer := lNew
      ::display()
      ::Changed()
   ENDIF
RETURN Self

// In a READ, Space checks the box or not, and so does a click on it or its caption.
METHOD KeyInRead( nKey ) CLASS CheckBoxControl
   IF nKey == K_SPACE
      ::select()
      RETURN .T.
   ENDIF
RETURN .F.

METHOD ClickInRead( nHit ) CLASS CheckBoxControl
   IF nHit == HTCLIENT .OR. nHit == HTCAPTION
      ::select()
   ENDIF
RETURN NIL

// nHit when nRow, nCol is on the caption's text shown at nCapRow, nCapCol; else HTNOWHERE.
STATIC FUNCTION CaptionHit( nRow, nCol, nCapRow, nCapCol, cCaption, nHit )
   IF nRow == nCapRow .AND. nCol >= nCapCol .AND. nCol < nCapCol + __ScreenCells( __CaptionText( cCaption ) )
      RETURN nHit
   ENDIF
RETURN HTNOWHERE

// PushButton( nRow, nCol, [cCaption] ): a push button, its caption between "<" and ">" by default, in a box with an
// eight-character style, alone with an empty one; NIL without the row and the column. Colors: unfocused, focused,
// pressed, the accelerator.
FUNCTION PushButton( nRow, nCol, cCaption )
   IF ValType( nRow ) != "N" .OR. ValType( nCol ) != "N"
      RETURN NIL
   ENDIF
RETURN PushButtonControl():New( nRow, nCol, cCaption )

CLASS PushButtonControl INHERIT Control
   EXPORTED:
   ACCESS typeOut INLINE .F.
   ASSIGN typeOut( l ) INLINE .F.
   VAR bitmap INIT ""
   VAR bmpXOff INIT -1
   VAR bmpYOff INIT -1
   VAR capXOff INIT -1
   VAR capYOff INIT -1
   VAR sizeX INIT 0
   VAR sizeY INIT 0
   ACCESS buffer INLINE ::lBuffer
   ASSIGN buffer( l ) INLINE ::lBuffer
   ACCESS col INLINE ::nCol
   ASSIGN col( n ) INLINE ::nCol := ::Typed( n, "N", ::nCol )
   ACCESS message INLINE ::cMessage
   ASSIGN message( c ) INLINE ::cMessage := ::Typed( c, "C", ::cMessage )
   ACCESS row INLINE ::nRow
   ASSIGN row( n ) INLINE ::nRow := ::Typed( n, "N", ::nRow )
   METHOD New( nRow, nCol, cCaption )
   METHOD ClassName() INLINE "PUSHBUTTON"
   METHOD display()
   METHOD hitTest( nRow, nCol )
   METHOD select( nKey )
   METHOD KeyInRead( nKey )
   METHOD ClickInRead( nHit )
   PROTECTED:
   VAR lBuffer INIT .F.
   VAR nCol
   VAR cMessage INIT ""
   VAR nRow
   METHOD Boxed() INLINE CharLen( ::cStyle ) >= 8
   METHOD Width()
ENDCLASS

METHOD New( nRow, nCol, cCaption ) CLASS PushButtonControl
   ::nRow := nRow
   ::nCol := nCol
   ::cCaption := IIf( ValType( cCaption ) == "C", cCaption, "" )
   ::cStyle := "<>"
   ::nPairs := 4
   ::cColorSpec := DefaultColors( "BUTTON", ::nPairs )
RETURN Self

// The columns the button takes: the caption's, and the delimiters' or the box's two.
METHOD Width() CLASS PushButtonControl
RETURN __ScreenCells( __CaptionText( ::cCaption ) ) + IIf( CharLen( ::cStyle ) >= 2, 2, 0 )

METHOD display() CLASS PushButtonControl
   LOCAL nRow := Row(), nCol := Col(), cColor, nTextRow := ::nRow, nTextCol := ::nCol
   cColor := ::Color( IIf( ::lBuffer, 3, IIf( ::lFocus, 2, 1 ) ) )
   DispBegin()
   IF ::Boxed()
      DispBox( ::nRow, ::nCol, ::nRow + 2, ::nCol + ::Width() - 1, CharLeft( ::cStyle, 8 ), cColor )
      nTextRow++
      nTextCol++
   ELSEIF CharLen( ::cStyle ) >= 2
      DispOutAt( ::nRow, ::nCol, CharLeft( ::cStyle, 1 ), cColor )
      DispOutAt( ::nRow, ::nCol + ::Width() - 1, CharSubStr( ::cStyle, 2, 1 ), cColor )
      nTextCol++
   ENDIF
   __CaptionShow( nTextRow, nTextCol, ::cCaption, cColor, ::Color( 4 ) )
   SetPos( nRow, nCol )
   DispEnd()
RETURN Self

// hitTest( nRow, nCol ): HTCLIENT anywhere on the button (its box too), else HTNOWHERE.
METHOD hitTest( nRow, nCol ) CLASS PushButtonControl
   IF nRow >= ::nRow .AND. nRow <= ::nRow + IIf( ::Boxed(), 2, 0 ) .AND. nCol >= ::nCol .AND. ;
      nCol < ::nCol + ::Width()
      RETURN HTCLIENT
   ENDIF
RETURN HTNOWHERE

// select( [nKey] ): with the focus, the button pressed: shown pressed, the keys nKey waiting (the key held down) taken,
// the state block evaluated, then shown released.
METHOD select( nKey ) CLASS PushButtonControl
   IF ::lFocus
      ::lBuffer := .T.
      ::display()
      IF ValType( nKey ) == "N"
         DO WHILE NextKey() == nKey .AND. nKey != 0
            Inkey()
         ENDDO
      ENDIF
      ::Changed()
      ::lBuffer := .F.
      ::display()
   ENDIF
RETURN Self

// In a READ, Space and Enter press the button (Enter staying in the GET), and so does a click on it.
METHOD KeyInRead( nKey ) CLASS PushButtonControl
   DO CASE
   CASE nKey == K_SPACE
      ::select( nKey )
   CASE nKey == K_ENTER
      ::select()
   OTHERWISE
      RETURN .F.
   ENDCASE
RETURN .T.

METHOD ClickInRead( nHit ) CLASS PushButtonControl
   IF nHit == HTCLIENT
      ::select( K_LBUTTONDOWN )
   ENDIF
RETURN NIL

// RadioButto( nRow, nCol, [cCaption] ) (RadioButton(), the name in full): a radio button of a RadioGroup, "(* )" by
// default, its caption four columns to the right; NIL without the row and the column. Colors: unselected and selected
// without the focus, then with it; the caption; its accelerator without the focus, with it.
FUNCTION RadioButto( nRow, nCol, cCaption )
   IF ValType( nRow ) != "N" .OR. ValType( nCol ) != "N"
      RETURN NIL
   ENDIF
RETURN RadioButtonControl():New( nRow, nCol, cCaption )

FUNCTION RadioButton( nRow, nCol, cCaption )
RETURN RadioButto( nRow, nCol, cCaption )

CLASS RadioButtonControl INHERIT Control
   EXPORTED:
   ACCESS bitmaps INLINE ::aBitmaps
   ASSIGN bitmaps( a ) INLINE ::aBitmaps := ::Typed( a, "A", ::aBitmaps )
   ACCESS buffer INLINE ::lBuffer
   ASSIGN buffer( l ) INLINE ::lBuffer
   ACCESS col INLINE ::nCol
   ASSIGN col( n ) INLINE ::nCol := ::Typed( n, "N", ::nCol )
   ACCESS row INLINE ::nRow
   ASSIGN row( n ) INLINE ::nRow := ::Typed( n, "N", ::nRow )
   METHOD New( nRow, nCol, cCaption )
   METHOD ClassName() INLINE "RADIOBUTTN"
   METHOD display()
   METHOD hitTest( nRow, nCol )
   METHOD isAccel( xKey )
   METHOD select( lState )
   PROTECTED:
   VAR aBitmaps INIT { "RADIO_F.BMU", "RADIO_E.BMU" }
   VAR lBuffer INIT .F.
   VAR nCol
   VAR nRow
ENDCLASS

METHOD New( nRow, nCol, cCaption ) CLASS RadioButtonControl
   ::nRow := ::nCapRow := nRow
   ::nCol := nCol
   ::nCapCol := nCol + CAPTION_OFFSET
   ::cCaption := IIf( ValType( cCaption ) == "C", cCaption, "" )
   ::cStyle := "(* )"
   ::nPairs := 7
   ::cColorSpec := DefaultColors( "RADIO", ::nPairs )
RETURN Self

METHOD display() CLASS RadioButtonControl
   LOCAL nRow := Row(), nCol := Col()
   LOCAL cColor := ::Color( IIf( ::lFocus, 3, 1 ) + IIf( ::lBuffer, 1, 0 ) )
   DispBegin()
   DispOutAt( ::nRow, ::nCol, CharSubStr( ::cStyle, 1, 1 ) + CharSubStr( ::cStyle, IIf( ::lBuffer, 2, 3 ), 1 ) + ;
              CharSubStr( ::cStyle, 4, 1 ), cColor )
   __CaptionShow( ::nCapRow, ::nCapCol, ::cCaption, ::Color( 5 ), ::Color( IIf( ::lFocus, 7, 6 ) ) )
   SetPos( nRow, nCol )
   DispEnd()
RETURN Self

// hitTest( nRow, nCol ): HTCLIENT on the button and on its caption's text, else HTNOWHERE.
METHOD hitTest( nRow, nCol ) CLASS RadioButtonControl
   IF nRow == ::nRow .AND. nCol >= ::nCol .AND. nCol <= ::nCol + 2
      RETURN HTCLIENT
   ENDIF
RETURN CaptionHit( nRow, nCol, ::nCapRow, ::nCapCol, ::cCaption, HTCLIENT )

// isAccel( xKey ): whether the key (a code, or a string's first character) types the caption's accelerator, in any
// case.
METHOD isAccel( xKey ) CLASS RadioButtonControl
   LOCAL cKey := __CaptionKey( ::cCaption )
RETURN ! cKey == "" .AND. __KeyChar( xKey ) == cKey

// select( [lState] ): selected or not as lState says, else the other way; when it changes, the state block evaluated
// (the group shows it).
METHOD select( lState ) CLASS RadioButtonControl
   LOCAL lNew := IIf( ValType( lState ) == "L", lState, ! ::lBuffer )
   IF lNew != ::lBuffer
      ::lBuffer := lNew
      ::Changed()
   ENDIF
RETURN Self

// RadioGroup( nTop, nLeft, nBottom, nRight ): a group of radio buttons in a box (single, double with the focus), its
// caption on the top side from two columns to the right of its left; NIL without the four numbers. Colors: the box, the
// caption, its accelerator.
FUNCTION RadioGroup( nTop, nLeft, nBottom, nRight )
   IF ValType( nTop ) != "N" .OR. ValType( nLeft ) != "N" .OR. ValType( nBottom ) != "N" .OR. ValType( nRight ) != "N"
      RETURN NIL
   ENDIF
RETURN RadioGroupControl():New( nTop, nLeft, nBottom, nRight )

CLASS RadioGroupControl INHERIT Control
   EXPORTED:
   ACCESS bottom INLINE ::nBottom
   ASSIGN bottom( n ) INLINE ::nBottom := ::Typed( n, "N", ::nBottom )
   ACCESS buffer INLINE ::xBuffer
   ASSIGN buffer( x ) INLINE ::xBuffer
   ACCESS coldBox INLINE ::cColdBox
   ASSIGN coldBox( c ) INLINE ::cColdBox := ::Typed( c, "C", ::cColdBox )
   ACCESS hotBox INLINE ::cHotBox
   ASSIGN hotBox( c ) INLINE ::cHotBox := ::Typed( c, "C", ::cHotBox )
   ACCESS itemCount INLINE Len( ::aItems )
   ASSIGN itemCount( n ) INLINE Len( ::aItems )
   ACCESS left INLINE ::nLeft
   ASSIGN left( n ) INLINE ::nLeft := ::Typed( n, "N", ::nLeft )
   ACCESS message INLINE ::cMessage
   ASSIGN message( c ) INLINE ::cMessage := ::Typed( c, "C", ::cMessage )
   ACCESS right INLINE ::nRight
   ASSIGN right( n ) INLINE ::nRight := ::Typed( n, "N", ::nRight )
   ACCESS textValue INLINE ::cTextValue
   ASSIGN textValue( c ) INLINE ::cTextValue
   ACCESS top INLINE ::nTop
   ASSIGN top( n ) INLINE ::nTop := ::Typed( n, "N", ::nTop )
   ACCESS typeOut INLINE Len( ::aItems ) == 0
   ASSIGN typeOut( l ) INLINE Len( ::aItems ) == 0
   ACCESS value INLINE ::nValue
   ASSIGN value( n ) INLINE ::nValue
   METHOD New( nTop, nLeft, nBottom, nRight )
   METHOD ClassName() INLINE "RADIOGROUP"
   METHOD addItem( oButton )
   METHOD delItem( nPos )
   METHOD display()
   METHOD getAccel( xKey )
   METHOD getItem( nPos )
   METHOD hitTest( nRow, nCol )
   METHOD insItem( nPos, oButton )
   METHOD killFocus()
   METHOD nextItem()
   METHOD prevItem()
   METHOD select( xValue )
   METHOD setColor( cColors )
   METHOD setFocus()
   METHOD setStyle( cStyle )
   METHOD KeyInRead( nKey )
   METHOD ClickInRead( nHit )
   PROTECTED:
   VAR aItems INIT {}
   VAR nBottom
   VAR xBuffer
   VAR cColdBox INIT B_SINGLE
   VAR cHotBox INIT B_DOUBLE
   VAR nLeft
   VAR cMessage INIT ""
   VAR nRight
   VAR cTextValue INIT ""
   VAR nTop
   VAR nValue INIT 0
ENDCLASS

METHOD New( nTop, nLeft, nBottom, nRight ) CLASS RadioGroupControl
   ::nTop := ::nCapRow := nTop
   ::nLeft := nLeft
   ::nBottom := nBottom
   ::nRight := nRight
   ::nCapCol := nLeft + 2
   ::nPairs := 3
   ::cColorSpec := DefaultColors( "GROUP", ::nPairs )
RETURN Self

METHOD addItem( oButton ) CLASS RadioGroupControl
   AAdd( ::aItems, oButton )
RETURN Self

// insItem( nPos, oButton ): the button inserted at nPos; the button.
METHOD insItem( nPos, oButton ) CLASS RadioGroupControl
   IF ValType( nPos ) == "N" .AND. nPos >= 1 .AND. nPos <= Len( ::aItems ) + 1
      AAdd( ::aItems, NIL )
      AIns( ::aItems, Int( nPos ) )
      ::aItems[ Int( nPos ) ] := oButton
   ENDIF
RETURN oButton

METHOD delItem( nPos ) CLASS RadioGroupControl
   IF ValType( nPos ) == "N" .AND. nPos >= 1 .AND. nPos <= Len( ::aItems )
      ADel( ::aItems, Int( nPos ) )
      ASize( ::aItems, Len( ::aItems ) - 1 )
   ENDIF
RETURN Self

METHOD getItem( nPos ) CLASS RadioGroupControl
   IF ValType( nPos ) == "N" .AND. nPos >= 1 .AND. nPos <= Len( ::aItems )
      RETURN ::aItems[ Int( nPos ) ]
   ENDIF
RETURN NIL

// display(): the box (its inside as it is), the caption on it, then each button; the cursor stays.
METHOD display() CLASS RadioGroupControl
   LOCAL nRow := Row(), nCol := Col()
   DispBegin()
   DispBox( ::nTop, ::nLeft, ::nBottom, ::nRight, IIf( ::lFocus, ::cHotBox, ::cColdBox ), ::Color( 1 ) )
   __CaptionShow( ::nCapRow, ::nCapCol, ::cCaption, ::Color( 2 ), ::Color( 3 ) )
   AEval( ::aItems, {| o | o:display() } )
   SetPos( nRow, nCol )
   DispEnd()
RETURN Self

// getAccel( xKey ): the first button whose accelerator the key types; 0 for none.
METHOD getAccel( xKey ) CLASS RadioGroupControl
RETURN AScan( ::aItems, {| o | o:isAccel( xKey ) } )

// hitTest( nRow, nCol ): the box's sides and corners; inside it, the button there, else HTCLIENT; else HTNOWHERE.
METHOD hitTest( nRow, nCol ) CLASS RadioGroupControl
   LOCAL nHit := __BoxHit( nRow, nCol, ::nTop, ::nLeft, ::nBottom, ::nRight )
   IF nHit == HTCLIENT
      nHit := AScan( ::aItems, {| o | o:hitTest( nRow, nCol ) != HTNOWHERE } )
      RETURN IIf( nHit == 0, HTCLIENT, nHit )
   ENDIF
RETURN nHit

// setFocus(), killFocus(): the group's and each button's focus, the box shown again; the group's cursor shape is the
// one it found.
METHOD setFocus() CLASS RadioGroupControl
   IF ! ::lFocus
      ::Super:setFocus()
      AEval( ::aItems, {| o | o:setFocus() } )
   ENDIF
RETURN Self

METHOD killFocus() CLASS RadioGroupControl
   IF ::lFocus
      AEval( ::aItems, {| o | o:killFocus() } )
      ::Super:killFocus()
   ENDIF
RETURN Self

// select( xValue ): a number selects that button, a string the first button whose caption shows it. The buffer takes
// the type of the first value selected and keeps it: a number is the button's position, a string its caption shown
// (a string that selects none, itself); value is the button's position and textValue its caption shown. Nothing for a
// value that selects no button.
METHOD select( xValue ) CLASS RadioGroupControl
   LOCAL nPos := 0, lText
   IF ValType( xValue ) == "C"
      nPos := AScan( ::aItems, {| o | __CaptionText( o:caption ) == xValue } )
   ELSEIF ValType( xValue ) == "N" .AND. xValue >= 1 .AND. xValue <= Len( ::aItems )
      nPos := Int( xValue )
   ELSE
      RETURN Self
   ENDIF
   lText := TextBuffer( ::xBuffer, xValue )
   IF nPos == 0
      IF lText
         ::xBuffer := xValue
      ENDIF
      RETURN Self
   ENDIF
   IF ::nValue != nPos .AND. ::nValue >= 1 .AND. ::nValue <= Len( ::aItems )
      ::aItems[ ::nValue ]:select( .F. )
      ::aItems[ ::nValue ]:display()
   ENDIF
   ::nValue := nPos
   ::cTextValue := __CaptionText( ::aItems[ nPos ]:caption )
   ::xBuffer := IIf( lText, ::cTextValue, nPos )
   ::aItems[ nPos ]:select( .T. )
   ::aItems[ nPos ]:display()
RETURN Self

// nextItem(), prevItem(): the button after or before the selected one, round; nothing while none is selected.
METHOD nextItem() CLASS RadioGroupControl
   IF ::nValue > 0 .AND. Len( ::aItems ) > 0
      ::select( IIf( ::nValue >= Len( ::aItems ), 1, ::nValue + 1 ) )
   ENDIF
RETURN Self

METHOD prevItem() CLASS RadioGroupControl
   IF ::nValue > 0 .AND. Len( ::aItems ) > 0
      ::select( IIf( ::nValue <= 1, Len( ::aItems ), ::nValue - 1 ) )
   ENDIF
RETURN Self

// In a READ, Up and Down select the button before or after, a button's accelerator selects it, and so does a click.
METHOD KeyInRead( nKey ) CLASS RadioGroupControl
   LOCAL nItem
   DO CASE
   CASE nKey == K_UP
      ::prevItem()
   CASE nKey == K_DOWN
      ::nextItem()
   CASE ( nItem := ::getAccel( nKey ) ) != 0
      ::select( nItem )
   OTHERWISE
      RETURN .F.
   ENDCASE
RETURN .T.

METHOD ClickInRead( nHit ) CLASS RadioGroupControl
   IF nHit > 0
      ::select( nHit )
   ENDIF
RETURN NIL

// setColor( cColors ), setStyle( cStyle ): every button's colorSpec or style.
METHOD setColor( cColors ) CLASS RadioGroupControl
   AEval( ::aItems, {| o | o:colorSpec := cColors } )
RETURN Self

METHOD setStyle( cStyle ) CLASS RadioGroupControl
   AEval( ::aItems, {| o | o:style := cStyle } )
RETURN Self

// Whether a radio group's or a list's buffer holds text: the type of the first value selected (the buffer, once it has
// one).
STATIC FUNCTION TextBuffer( xBuffer, xValue )
RETURN IIf( xBuffer == NIL, ValType( xValue ) == "C", ValType( xBuffer ) == "C" )

// __BoxHit( nRow, nCol, nTop, nLeft, nBottom, nRight ): where a position is on a box: a corner or a side (HTTOPLEFT
// ... HTLEFT), HTCLIENT inside it, HTNOWHERE outside.
FUNCTION __BoxHit( nRow, nCol, nTop, nLeft, nBottom, nRight )
   IF nRow < nTop .OR. nRow > nBottom .OR. nCol < nLeft .OR. nCol > nRight
      RETURN HTNOWHERE
   ENDIF
   DO CASE
   CASE nRow == nTop
      RETURN IIf( nCol == nLeft, HTTOPLEFT, IIf( nCol == nRight, HTTOPRIGHT, HTTOP ) )
   CASE nRow == nBottom
      RETURN IIf( nCol == nLeft, HTBOTTOMLEFT, IIf( nCol == nRight, HTBOTTOMRIGHT, HTBOTTOM ) )
   CASE nCol == nLeft
      RETURN HTLEFT
   CASE nCol == nRight
      RETURN HTRIGHT
   ENDCASE
RETURN HTCLIENT

// ListBox( nTop, nLeft, nBottom, nRight, [lDropDown] ): a list of items (a text and a datum each) in a box (single,
// double with the focus); a drop-down one shows the selected item on its top row with its button on the right, and its
// list in the box under it while open. NIL without the four numbers. Colors: an item and the selected one without the
// focus, then with it; the box; the caption, its accelerator; the drop-down button.
FUNCTION ListBox( nTop, nLeft, nBottom, nRight, lDropDown )
   IF ValType( nTop ) != "N" .OR. ValType( nLeft ) != "N" .OR. ValType( nBottom ) != "N" .OR. ValType( nRight ) != "N"
      RETURN NIL
   ENDIF
RETURN ListBoxControl():New( nTop, nLeft, nBottom, nRight, lDropDown == .T. )

CLASS ListBoxControl INHERIT Control
   EXPORTED:
   VAR bitmap INIT "dropbox.bmu"
   ACCESS bottom INLINE ::nBottom
   ASSIGN bottom( n ) INLINE ::nBottom := ::Typed( n, "N", ::nBottom )
   ACCESS buffer INLINE ::xBuffer
   ASSIGN buffer( x ) INLINE ::xBuffer
   ACCESS coldBox INLINE ::cColdBox
   ASSIGN coldBox( c ) INLINE ::cColdBox := ::Typed( c, "C", ::cColdBox )
   ACCESS dropDown INLINE ::lDropDown
   ASSIGN dropDown( l ) INLINE ::lDropDown
   ACCESS hotBox INLINE ::cHotBox
   ASSIGN hotBox( c ) INLINE ::cHotBox := ::Typed( c, "C", ::cHotBox )
   ACCESS isOpen INLINE ::lOpen
   ASSIGN isOpen( l ) INLINE ::lOpen
   ACCESS itemCount INLINE Len( ::aItems )
   ASSIGN itemCount( n ) INLINE Len( ::aItems )
   ACCESS left INLINE ::nLeft
   ASSIGN left( n ) INLINE ::nLeft := ::Typed( n, "N", ::nLeft )
   ACCESS message INLINE ::cMessage
   ASSIGN message( c ) INLINE ::cMessage := ::Typed( c, "C", ::cMessage )
   ACCESS right INLINE ::nRight
   ASSIGN right( n ) INLINE ::nRight := ::Typed( n, "N", ::nRight )
   ACCESS textValue INLINE ::cTextValue
   ASSIGN textValue( c ) INLINE ::cTextValue
   ACCESS top INLINE ::nTop
   ASSIGN top( n ) INLINE ::nTop := ::Typed( n, "N", ::nTop )
   ACCESS topItem INLINE ::nTopItem
   ASSIGN topItem( n ) INLINE ::nTopItem := ::Typed( n, "N", ::nTopItem )
   ACCESS typeOut INLINE Len( ::aItems ) == 0
   ASSIGN typeOut( l ) INLINE Len( ::aItems ) == 0
   ACCESS value INLINE ::nValue
   ASSIGN value( n ) INLINE ::nValue
   ACCESS vScroll INLINE ::oScroll
   ASSIGN vScroll( o ) INLINE ::oScroll := ::Typed( o, "OU", ::oScroll )
   METHOD New( nTop, nLeft, nBottom, nRight, lDropDown )
   METHOD ClassName() INLINE "LISTBOX"
   METHOD addItem( cText, xData )
   METHOD close()
   METHOD delItem( nPos )
   METHOD display()
   METHOD findText( cText, nPos, lCase, lExact )
   METHOD getData( nPos )
   METHOD getItem( nPos )
   METHOD getText( nPos )
   METHOD hitTest( nRow, nCol )
   METHOD insItem( nPos, cText, xData )
   METHOD nextItem()
   METHOD open()
   METHOD prevItem()
   METHOD scroll( nMethod )
   METHOD select( xValue )
   METHOD setData( nPos, xData )
   METHOD setItem( nPos, aItem )
   METHOD setText( nPos, cText )
   METHOD KeyInRead( nKey )
   METHOD ClickInRead( nHit )
   METHOD ReadEnded()
   PROTECTED:
   VAR aItems INIT {}
   VAR nBottom
   VAR xBuffer
   VAR cColdBox INIT B_SINGLE
   VAR lDropDown INIT .F.
   VAR cHotBox INIT B_DOUBLE
   VAR lOpen INIT .T.
   VAR nLeft
   VAR cMessage INIT ""
   VAR nRight
   VAR cSaved
   VAR cTextValue INIT ""
   VAR nTop
   VAR nTopItem INIT 0
   VAR nValue INIT 0
   VAR oScroll
   METHOD ListTop() INLINE ::nTop + IIf( ::lDropDown, 1, 0 )
   METHOD Rows() INLINE ::nBottom - ::ListTop() - 1
   METHOD Valid( nPos ) INLINE ValType( nPos ) == "N" .AND. nPos >= 1 .AND. nPos <= Len( ::aItems )
   METHOD ItemValue( nPos )
   METHOD ShowList()
   METHOD Scrolled()
ENDCLASS

METHOD New( nTop, nLeft, nBottom, nRight, lDropDown ) CLASS ListBoxControl
   ::nTop := ::nCapRow := nTop
   ::nLeft := ::nCapCol := nLeft
   ::nBottom := nBottom
   ::nRight := nRight
   ::lDropDown := lDropDown
   ::lOpen := ! lDropDown
   ::cStyle := "▼"
   ::nPairs := IIf( lDropDown, 8, 7 )
   ::cColorSpec := IIf( IsDefColor(), DefaultColors( "COMBO", 8 ), DefaultColors( "LIST", 7 ) )
RETURN Self

// What an item stands for: its datum, its text when it has none (textValue, and what a string selects).
METHOD ItemValue( nPos ) CLASS ListBoxControl
RETURN IIf( ::aItems[ nPos ][ ITEM_DATA ] == NIL, ::aItems[ nPos ][ ITEM_TEXT ], ::aItems[ nPos ][ ITEM_DATA ] )

METHOD addItem( cText, xData ) CLASS ListBoxControl
   IF ValType( cText ) == "C"
      AAdd( ::aItems, { cText, xData } )
      IF ::nTopItem == 0
         ::nTopItem := 1
      ENDIF
      ::Scrolled()
   ENDIF
RETURN Self

METHOD insItem( nPos, cText, xData ) CLASS ListBoxControl
   IF ValType( cText ) == "C" .AND. ValType( nPos ) == "N" .AND. nPos >= 1 .AND. nPos <= Len( ::aItems ) + 1
      AAdd( ::aItems, NIL )
      AIns( ::aItems, Int( nPos ) )
      ::aItems[ Int( nPos ) ] := { cText, xData }
      IF ::nTopItem == 0
         ::nTopItem := 1
      ENDIF
      ::Scrolled()
   ENDIF
RETURN Self

// delItem( nPos ): the item taken out; the last item selected and taken out selects the one before it.
METHOD delItem( nPos ) CLASS ListBoxControl
   IF ::Valid( nPos )
      ADel( ::aItems, Int( nPos ) )
      ASize( ::aItems, Len( ::aItems ) - 1 )
      IF ::nValue > Len( ::aItems )
         ::nValue := Len( ::aItems )
         IF ::nValue == 0
            ::xBuffer := IIf( ValType( ::xBuffer ) == "C", "", 0 )
            ::cTextValue := ""
         ELSE
            ::xBuffer := IIf( ValType( ::xBuffer ) == "C", ::aItems[ ::nValue ][ ITEM_TEXT ], ::nValue )
            ::cTextValue := ::ItemValue( ::nValue )
         ENDIF
      ENDIF
      IF Len( ::aItems ) == 0
         ::nTopItem := 0
      ENDIF
      ::Scrolled()
   ENDIF
RETURN Self

METHOD getData( nPos ) CLASS ListBoxControl
RETURN IIf( ::Valid( nPos ), ::aItems[ Int( nPos ) ][ ITEM_DATA ], NIL )

METHOD getItem( nPos ) CLASS ListBoxControl
RETURN IIf( ::Valid( nPos ), AClone( ::aItems[ Int( nPos ) ] ), NIL )

METHOD getText( nPos ) CLASS ListBoxControl
RETURN IIf( ::Valid( nPos ), ::aItems[ Int( nPos ) ][ ITEM_TEXT ], NIL )

METHOD setData( nPos, xData ) CLASS ListBoxControl
   IF ::Valid( nPos )
      ::aItems[ Int( nPos ) ][ ITEM_DATA ] := xData
   ENDIF
RETURN Self

METHOD setItem( nPos, aItem ) CLASS ListBoxControl
   IF ::Valid( nPos ) .AND. ValType( aItem ) == "A" .AND. Len( aItem ) >= 2 .AND. ValType( aItem[ 1 ] ) == "C"
      ::aItems[ Int( nPos ) ] := { aItem[ 1 ], aItem[ 2 ] }
   ENDIF
RETURN Self

METHOD setText( nPos, cText ) CLASS ListBoxControl
   IF ::Valid( nPos ) .AND. ValType( cText ) == "C"
      ::aItems[ Int( nPos ) ][ ITEM_TEXT ] := cText
   ENDIF
RETURN Self

// findText( cText, [nPos], [lCase], [lExact] ): the first item from nPos (1 by default) round to the one before it
// whose text is cText (case-sensitive by default; with lExact, SET EXACT's by default, the whole text, else its
// start); 0 for none.
METHOD findText( cText, nPos, lCase, lExact ) CLASS ListBoxControl
   LOCAL nCount := Len( ::aItems ), nAt, cItem, i
   IF ValType( cText ) != "C" .OR. nCount == 0
      RETURN 0
   ENDIF
   nAt := IIf( ValType( nPos ) == "N" .AND. nPos >= 1 .AND. nPos <= nCount, Int( nPos ), 1 )
   IF lCase == .F.
      cText := Upper( cText )
   ENDIF
   IF ValType( lExact ) != "L"
      lExact := Set( _SET_EXACT )
   ENDIF
   FOR i := 1 TO nCount
      cItem := ::aItems[ nAt ][ ITEM_TEXT ]
      IF lCase == .F.
         cItem := Upper( cItem )
      ENDIF
      IF IIf( lExact, cItem == cText, Left( cItem, Len( cText ) ) == cText )
         RETURN nAt
      ENDIF
      nAt := IIf( nAt == nCount, 1, nAt + 1 )
   NEXT
RETURN 0

// select( xValue ): a number selects that item, a string the first item whose datum (its text when it has none) is
// that string, else none. The buffer takes the type of the first value selected and keeps it: a number is the item's
// position (0 for none), a string its text (the string itself for none). The list shows the item (topItem moves as
// little as that takes), and the state block is evaluated when the selection changed; the position selected. Nothing
// for a number out of the items.
METHOD select( xValue ) CLASS ListBoxControl
   LOCAL nPos := 0, nWas := ::nValue, lText, i
   IF ValType( xValue ) == "C"
      FOR i := 1 TO Len( ::aItems )
         IF ValType( ::ItemValue( i ) ) $ "CM" .AND. ::ItemValue( i ) == xValue
            nPos := i
            EXIT
         ENDIF
      NEXT
   ELSEIF ::Valid( xValue )
      nPos := Int( xValue )
   ELSE
      RETURN ::nValue
   ENDIF
   lText := TextBuffer( ::xBuffer, xValue )
   ::nValue := nPos
   IF nPos == 0
      ::cTextValue := ""
      ::xBuffer := IIf( lText, xValue, 0 )
   ELSE
      ::cTextValue := ::ItemValue( nPos )
      ::xBuffer := IIf( lText, ::aItems[ nPos ][ ITEM_TEXT ], nPos )
      IF nPos < ::nTopItem
         ::nTopItem := nPos
      ELSEIF nPos > ::nTopItem + ::Rows() - 1
         ::nTopItem := Max( 1, nPos - ::Rows() + 1 )
      ENDIF
   ENDIF
   ::Scrolled()
   ::display()
   IF ::nValue != nWas
      ::Changed()
   ENDIF
RETURN ::nValue

// nextItem(), prevItem(): the item after or before the selected one; nothing at the last or the first, or while none
// is selected.
METHOD nextItem() CLASS ListBoxControl
   IF ::nValue > 0 .AND. ::nValue < Len( ::aItems )
      ::select( ::nValue + 1 )
   ENDIF
RETURN Self

METHOD prevItem() CLASS ListBoxControl
   IF ::nValue > 1
      ::select( ::nValue - 1 )
   ENDIF
RETURN Self

// scroll( nMethod ): the list moved by an item (HTSCROLLUNITDEC, HTSCROLLUNITINC) or by its rows
// (HTSCROLLBLOCKDEC, HTSCROLLBLOCKINC), within the items, and shown.
METHOD scroll( nMethod ) CLASS ListBoxControl
   LOCAL nTop := ::nTopItem
   SWITCH nMethod
   CASE HTSCROLLUNITDEC
      nTop--
      EXIT
   CASE HTSCROLLUNITINC
      nTop++
      EXIT
   CASE HTSCROLLBLOCKDEC
      nTop -= ::Rows()
      EXIT
   CASE HTSCROLLBLOCKINC
      nTop += ::Rows()
      EXIT
   ENDSWITCH
   ::nTopItem := Max( Min( nTop, Len( ::aItems ) - ::Rows() + 1 ), Min( 1, Len( ::aItems ) ) )
   ::Scrolled()
   ::display()
RETURN Self

// The scroll bar told the items and the first one shown: its current item stands among the total's first ones the bar
// can show as the first item shown stands among those that can be the first one; its thumb moved.
METHOD Scrolled() CLASS ListBoxControl
   LOCAL nCount := Len( ::aItems ), nFirsts := Len( ::aItems ) - ::Rows()
   IF ::oScroll != NIL
      ::oScroll:total := nCount
      ::oScroll:current := IIf( nFirsts > 0, ( Max( ::nTopItem, 1 ) - 1 ) * ( nCount - ::oScroll:barLength ) / ;
                                             nFirsts + 1, 1 )
      ::oScroll:update()
   ENDIF
RETURN NIL

// In a READ, Up and Down select the item before or after, Space opens a drop-down list, a character selects the next
// item whose text starts with it (in any case, round); a click selects its item, opens the list at its button,
// scrolls it on the scroll bar, and else closes a drop-down list open; the list closes when the READ of its GET ends.
METHOD KeyInRead( nKey ) CLASS ListBoxControl
   LOCAL nItem
   DO CASE
   CASE nKey == K_UP
      ::prevItem()
   CASE nKey == K_DOWN
      ::nextItem()
   CASE nKey == K_SPACE
      IF ::lDropDown
         ::open()
      ENDIF
   CASE ! __KeyChar( nKey ) == "" .AND. ( nItem := ::findText( __KeyText( nKey ), ::nValue + 1, .F., .F. ) ) != 0
      ::select( nItem )
   OTHERWISE
      RETURN .F.
   ENDCASE
RETURN .T.

METHOD ClickInRead( nHit ) CLASS ListBoxControl
   DO CASE
   CASE nHit > 0
      ::select( nHit )
   CASE nHit == HTDROPBUTTON .AND. ! ::lOpen
      ::open()
      RETURN NIL
   CASE nHit >= HTSCROLLFIRST .AND. nHit <= HTSCROLLLAST
      ::scroll( nHit )
      RETURN NIL
   ENDCASE
   IF ::lDropDown .AND. ::lOpen
      ::close()
      ::display()
   ENDIF
RETURN NIL

METHOD ReadEnded() CLASS ListBoxControl
RETURN ::close()

// open(), close(): a drop-down list shown under its top row, the screen there kept, and the screen put back.
METHOD open() CLASS ListBoxControl
   IF ::lDropDown .AND. ! ::lOpen
      ::cSaved := SaveScreen( ::nTop + 1, ::nLeft, ::nBottom, ::nRight )
      ::lOpen := .T.
      ::display()
   ENDIF
RETURN Self

METHOD close() CLASS ListBoxControl
   IF ::lDropDown .AND. ::lOpen
      RestScreen( ::nTop + 1, ::nLeft, ::nBottom, ::nRight, ::cSaved )
      ::cSaved := NIL
      ::lOpen := .F.
   ENDIF
RETURN Self

// display(): a drop-down list's top row (the selected item's text, in the focused color while the list is closed, and
// the button); the list when it shows: the box filled in its color, the items from topItem, the scroll bar; then the
// caption one column to the left of capCol, as Clipper's. The cursor stays.
METHOD display() CLASS ListBoxControl
   LOCAL nRow := Row(), nCol := Col()
   DispBegin()
   IF ::lDropDown
      DispOutAt( ::nTop, ::nLeft, __ScreenPad( IIf( ::nValue > 0, ::aItems[ ::nValue ][ ITEM_TEXT ], "" ), ;
                 ::nRight - ::nLeft ), ::Color( IIf( ::lFocus .AND. ! ::lOpen, 4, 2 ) ) )
      DispOutAt( ::nTop, ::nRight, ::cStyle, ::Color( 8 ) )
   ENDIF
   IF ::lOpen
      ::ShowList()
   ENDIF
   __CaptionShow( ::nCapRow, ::nCapCol - 1, ::cCaption, ::Color( 6 ), ::Color( 7 ) )
   SetPos( nRow, nCol )
   DispEnd()
RETURN Self

METHOD ShowList() CLASS ListBoxControl
   LOCAL nTop := ::ListTop(), nWidth := ::nRight - ::nLeft - 1, nItem, i
   DispBox( nTop, ::nLeft, ::nBottom, ::nRight, CharLeft( IIf( ::lFocus, ::cHotBox, ::cColdBox ), 8 ) + " ", ;
            ::Color( 5 ) )
   FOR i := 1 TO ::Rows()
      nItem := ::nTopItem + i - 1
      IF nItem >= 1 .AND. nItem <= Len( ::aItems )
         DispOutAt( nTop + i, ::nLeft + 1, __ScreenPad( ::aItems[ nItem ][ ITEM_TEXT ], nWidth ), ;
                    ::Color( IIf( ::lFocus, 3, 1 ) + IIf( nItem == ::nValue, 1, 0 ) ) )
      ENDIF
   NEXT
   IF ::oScroll != NIL
      ::oScroll:total := Len( ::aItems )
      ::oScroll:display()
   ENDIF
RETURN NIL

// hitTest( nRow, nCol ): the scroll bar's code on it; on a drop-down list's top row its button (HTDROPBUTTON) or
// HTCLIENT (while the list is open, its ends HTLEFT and HTRIGHT, as Clipper's); on the list shown, the box's sides and
// corners and, inside it, the item of that row (topItem's row first); the caption (HTCAPTION); else HTNOWHERE.
METHOD hitTest( nRow, nCol ) CLASS ListBoxControl
   LOCAL nHit
   IF ::lOpen .AND. ::oScroll != NIL .AND. ( nHit := ::oScroll:hitTest( nRow, nCol ) ) != HTNOWHERE
      RETURN nHit
   ENDIF
   IF ::lDropDown .AND. nRow == ::nTop .AND. nCol >= ::nLeft .AND. nCol <= ::nRight
      IF ::lOpen
         RETURN IIf( nCol == ::nLeft, HTLEFT, IIf( nCol == ::nRight, HTRIGHT, HTCLIENT ) )
      ENDIF
      RETURN IIf( nCol == ::nRight, HTDROPBUTTON, HTCLIENT )
   ENDIF
   IF ::lOpen
      nHit := __BoxHit( nRow, nCol, ::ListTop(), ::nLeft, ::nBottom, ::nRight )
      IF nHit == HTCLIENT
         RETURN ::nTopItem + nRow - ::ListTop() - 1
      ELSEIF nHit != HTNOWHERE
         RETURN nHit
      ENDIF
   ENDIF
RETURN CaptionHit( nRow, nCol, ::nCapRow, ::nCapCol, ::cCaption, HTCAPTION )

// ScrollBar( nStart, nEnd, nOffset, [bSBlock], [nOrient] ): a scroll bar from nStart to nEnd (rows of a vertical one,
// at column nOffset; columns of a horizontal one, at row nOffset), its arrows at both ends and the thumb between them;
// NIL without the three numbers or with an orientation that is neither. Colors: the area between the arrows; the
// arrows and the thumb.
FUNCTION ScrollBar( nStart, nEnd, nOffset, bSBlock, nOrient )
   IF ValType( nStart ) != "N" .OR. ValType( nEnd ) != "N" .OR. ValType( nOffset ) != "N"
      RETURN NIL
   ENDIF
   IF nOrient == NIL
      nOrient := SCROLL_VERTICAL
   ENDIF
   IF nOrient != SCROLL_VERTICAL .AND. nOrient != SCROLL_HORIZONTAL
      RETURN NIL
   ENDIF
RETURN ScrollBarControl():New( nStart, nEnd, nOffset, bSBlock, nOrient )

CLASS ScrollBarControl
   EXPORTED:
   VAR bitmaps
   VAR cargo
   VAR current INIT 1
   ACCESS end INLINE ::nEnd
   ASSIGN end( n ) INLINE ::nEnd := n
   VAR offset
   VAR orient
   VAR sBlock
   VAR start
   VAR style
   VAR thumbPos INIT 1
   VAR total INIT 100
   ACCESS barLength INLINE ::nEnd - ::start - 1
   ACCESS colorSpec INLINE ::cColorSpec
   ASSIGN colorSpec( c ) INLINE ::cColorSpec := IIf( __PairsOf( c, 2 ), c, ( __ControlError( "SCROLLBAR" ), ;
                                                                          ::cColorSpec ) )
   METHOD New( nStart, nEnd, nOffset, bSBlock, nOrient )
   METHOD ClassName() INLINE "SCROLLBAR"
   METHOD display()
   METHOD hitTest( nRow, nCol )
   METHOD update()
   HIDDEN:
   VAR cColorSpec
   VAR nEnd
   VAR nShown INIT 0
   METHOD Thumb()
   METHOD Cell( nPos, cChar, cColor )
ENDCLASS

METHOD New( nStart, nEnd, nOffset, bSBlock, nOrient ) CLASS ScrollBarControl
   ::start := nStart
   ::nEnd := nEnd
   ::offset := nOffset
   ::sBlock := bSBlock
   ::orient := nOrient
   IF nOrient == SCROLL_VERTICAL
      ::style := "↑░▓↓"
      ::bitmaps := { "arrow_u.bmu", "arrow_d.bmu", "arrow_e.bmu" }
   ELSE
      ::style := "←░▓→"
      ::bitmaps := { "arrow_l.bmu", "arrow_r.bmu", "arrow_e.bmu" }
   ENDIF
   ::cColorSpec := __ApplyDefaults( ",", { CLR_UNSELECTED + 1, CLR_ENHANCED + 1 } )
RETURN Self

// Where the thumb stands, from 1 to barLength: current among the total's items, as a list shows its first item among
// those that can be the first one (1 when they all fit).
METHOD Thumb() CLASS ScrollBarControl
   LOCAL nLength := ::barLength, nFirsts := ::total - nLength
   IF nFirsts <= 0 .OR. nLength < 1
      RETURN 1
   ENDIF
RETURN Max( 1, Min( nLength, 1 + Round( ( Max( ::current, 1 ) - 1 ) * ( nLength - 1 ) / nFirsts, 0 ) ) )

// A cell of the bar, nPos from its start.
METHOD Cell( nPos, cChar, cColor ) CLASS ScrollBarControl
   IF ::orient == SCROLL_VERTICAL
      DispOutAt( ::start + nPos, ::offset, cChar, cColor )
   ELSE
      DispOutAt( ::offset, ::start + nPos, cChar, cColor )
   ENDIF
RETURN NIL

// display(): the arrows, the area between them, the thumb at its place; the cursor stays; .T. A bar with less than two
// cells between its arrows shows nothing: .F.
METHOD display() CLASS ScrollBarControl
   LOCAL nRow := Row(), nCol := Col(), cArea := GetClrPair( ::cColorSpec, 1 ), cParts := GetClrPair( ::cColorSpec, 2 )
   LOCAL i
   IF ::barLength < 2
      RETURN .F.
   ENDIF
   DispBegin()
   ::thumbPos := ::nShown := ::Thumb()
   ::Cell( 0, CharSubStr( ::style, 1, 1 ), cParts )
   FOR i := 1 TO ::barLength
      ::Cell( i, CharSubStr( ::style, IIf( i == ::nShown, 3, 2 ), 1 ), IIf( i == ::nShown, cParts, cArea ) )
   NEXT
   ::Cell( ::nEnd - ::start, CharSubStr( ::style, 4, 1 ), cParts )
   SetPos( nRow, nCol )
   DispEnd()
RETURN .T.

// update(): the thumb moved where current puts it, when the bar shows and that is not where the thumb shows; whether
// it moved.
METHOD update() CLASS ScrollBarControl
   LOCAL nPos := ::Thumb(), nRow := Row(), nCol := Col()
   IF ::nShown == 0 .OR. ::barLength < 2
      ::thumbPos := nPos
      RETURN .F.
   ENDIF
   IF nPos == ::nShown
      RETURN .F.
   ENDIF
   DispBegin()
   IF ::nShown <= ::barLength
      ::Cell( ::nShown, CharSubStr( ::style, 2, 1 ), GetClrPair( ::cColorSpec, 1 ) )
   ENDIF
   ::thumbPos := ::nShown := nPos
   ::Cell( nPos, CharSubStr( ::style, 3, 1 ), GetClrPair( ::cColorSpec, 2 ) )
   SetPos( nRow, nCol )
   DispEnd()
RETURN .T.

// hitTest( nRow, nCol ): on the arrows HTSCROLLUNITDEC and HTSCROLLUNITINC, on the thumb HTSCROLLTHUMBDRAG, between
// them HTSCROLLBLOCKDEC and HTSCROLLBLOCKINC; else HTNOWHERE.
METHOD hitTest( nRow, nCol ) CLASS ScrollBarControl
   LOCAL lVertical := ::orient == SCROLL_VERTICAL
   LOCAL nAt := IIf( lVertical, nRow, nCol ), nAcross := IIf( lVertical, nCol, nRow )
   IF nAcross != ::offset .OR. nAt < ::start .OR. nAt > ::nEnd
      RETURN HTNOWHERE
   ENDIF
   DO CASE
   CASE nAt == ::start
      RETURN HTSCROLLUNITDEC
   CASE nAt == ::nEnd
      RETURN HTSCROLLUNITINC
   CASE nAt - ::start == ::thumbPos
      RETURN HTSCROLLTHUMBDRAG
   CASE nAt - ::start < ::thumbPos
      RETURN HTSCROLLBLOCKDEC
   ENDCASE
RETURN HTSCROLLBLOCKINC

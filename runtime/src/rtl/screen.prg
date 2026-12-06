// Screen functions written over the screen primitives (rtl/screen.c; docs/terminal.md).

// What SAVE SCREEN kept for RESTORE SCREEN: the screen and the cursor's row and column (NIL: nothing kept). The
// program's one place, which every thread shares.
STATIC s_aKept
// NoSnow()'s setting, the program's.
STATIC s_lNoSnow := .F.

// DevOutPict( xValue, cPicture, [cColor] ): the value as the picture formats it (Transform()), as DevOut() shows it.
FUNCTION DevOutPict( xValue, cPicture, cColor )
   DevOut( Transform( xValue, cPicture ), cColor )
RETURN NIL

// __ColorPair( nPair ): pair nPair of SetColor(), by color.ch's CLR_* (CLR_STANDARD, CLR_ENHANCED, ...).
FUNCTION __ColorPair( nPair )
RETURN __Split( SetColor(), "," )[ nPair + 1 ]

// __ScreenPad( cText, nCells ): cText cut to nCells screen columns (__ScreenLeft()) and blanks after it up to them.
FUNCTION __ScreenPad( cText, nCells )
   cText := __ScreenLeft( cText, nCells )
RETURN cText + Space( nCells - __ScreenCells( cText ) )

// __ScreenKeep(), __ScreenBack(): SAVE SCREEN keeps the whole screen and the cursor, RESTORE SCREEN brings them back,
// once.
FUNCTION __ScreenKeep()
   s_aKept := { SaveScreen( 0, 0, MaxRow(), MaxCol() ), Row(), Col() }
RETURN NIL

FUNCTION __ScreenBack()
   LOCAL aKept := s_aKept
   IF aKept != NIL
      s_aKept := NIL
      RestScreen( 0, 0, MaxRow(), MaxCol(), aKept[ 1 ] )
      SetPos( aKept[ 2 ], aKept[ 3 ] )
   ENDIF
RETURN NIL

// The pairs of a color string as Clipper 5.3's helpers read it: the texts between its commas, numbered from 1 (0 counts
// as 1), each as written, blanks included.

// GetPairPos( cColor, nPair ): where pair nPair starts in cColor; 0 when cColor has fewer pairs.
FUNCTION GetPairPos( cColor, nPair )
   LOCAL nAt := 1, nComma, i
   FOR i := 2 TO nPair
      IF ( nComma := At( ",", SubStr( cColor, nAt ) ) ) == 0
         RETURN 0
      ENDIF
      nAt += nComma
   NEXT
RETURN nAt

// GetPairLen( cColor, nPair ): the length of pair nPair of cColor; 0 when it has none.
FUNCTION GetPairLen( cColor, nPair )
   LOCAL nAt := GetPairPos( cColor, nPair ), nComma
   IF nAt == 0
      RETURN 0
   ENDIF
   nComma := At( ",", SubStr( cColor, nAt ) )
RETURN IIf( nComma == 0, Len( cColor ) - nAt + 1, nComma - 1 )

// GetClrPair( cColor, nPair ): pair nPair of cColor; "" when it has none.
FUNCTION GetClrPair( cColor, nPair )
   LOCAL nAt := GetPairPos( cColor, nPair )
RETURN IIf( nAt == 0, "", SubStr( cColor, nAt, GetPairLen( cColor, nPair ) ) )

// SetClrPair( cColor, nPair, cPair ): cColor with cPair in place of pair nPair; "" when it has none.
FUNCTION SetClrPair( cColor, nPair, cPair )
   LOCAL nAt := GetPairPos( cColor, nPair )
RETURN IIf( nAt == 0, "", Stuff( cColor, nAt, GetPairLen( cColor, nPair ), cPair ) )

// GetClrFore( cColor ): the text before cColor's first "/"; "" when it has none.
FUNCTION GetClrFore( cColor )
   LOCAL nAt := At( "/", cColor )
RETURN IIf( nAt == 0, "", Left( cColor, nAt - 1 ) )

// GetClrBack( cColor ): the text after cColor's first "/"; "" when it has none.
FUNCTION GetClrBack( cColor )
   LOCAL nAt := At( "/", cColor )
RETURN IIf( nAt == 0, "", SubStr( cColor, nAt + 1 ) )

// _GetNumCol( cColor ): the number of the foreground color cColor starts with (up to its first "/" or ","), when it is
// written as one of the names of the colors 1 to 15 below, in any case and with nothing else; 0 for any other text.
FUNCTION _GetNumCol( cColor )
   LOCAL nAt
   IF ValType( cColor ) != "C"
      RETURN 0
   ENDIF
   IF ( nAt := At( "/", cColor ) ) > 0
      cColor := Left( cColor, nAt - 1 )
   ENDIF
   IF ( nAt := At( ",", cColor ) ) > 0
      cColor := Left( cColor, nAt - 1 )
   ENDIF
   cColor := Upper( cColor )
RETURN AScan( { "B", "G", "BG", "R", "RB", "GR", "W", "N+", "B+", "G+", "BG+", "R+", "RB+", "GR+", "W+" }, ;
              {| c | c == cColor } )

// _IsGraphic(): .F.: the screen is a grid of characters, never a graphic video mode.
FUNCTION _IsGraphic()
RETURN .F.

// SetPosBS(): the cursor one column to the right, past the screen's edge too.
FUNCTION SetPosBS()
   SetPos( Row(), Col() + 1 )
RETURN NIL

// NoSnow( [lOn] ): the setting before the call, which a logical lOn changes; no screen shows a CGA adapter's snow, so
// it changes nothing else.
FUNCTION NoSnow( lOn )
   LOCAL lWas := s_lNoSnow
   IF ValType( lOn ) == "L"
      s_lNoSnow := lOn
   ENDIF
RETURN lWas

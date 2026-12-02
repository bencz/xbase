// A text's lines: split at each line feed, a carriage return before it dropped (files written on Windows); and the
// words of a line.
CLASS TextLines
   VAR aLines INIT {}
   METHOD Init( cText )
   METHOD Words( cLine )
ENDCLASS

METHOD Init( cText ) CLASS TextLines
   LOCAL nAt, cLine
   cText := IIf( ValType( cText ) == "C", cText, "" )
   DO WHILE ! Empty( cText )
      nAt := At( Chr( 10 ), cText )
      cLine := IIf( nAt == 0, cText, Left( cText, nAt - 1 ) )
      IF Right( cLine, 1 ) == Chr( 13 )
         cLine := Left( cLine, Len( cLine ) - 1 )
      ENDIF
      AAdd( ::aLines, cLine )
      cText := IIf( nAt == 0, "", SubStr( cText, nAt + 1 ) )
   ENDDO
RETURN Self

// The words of `cLine`, separated by blanks.
METHOD Words( cLine ) CLASS TextLines
   LOCAL aWords := {}, nAt
   cLine := AllTrim( cLine )
   DO WHILE ! Empty( cLine )
      nAt := At( " ", cLine )
      IF nAt == 0
         AAdd( aWords, cLine )
         EXIT
      ENDIF
      AAdd( aWords, Left( cLine, nAt - 1 ) )
      cLine := LTrim( SubStr( cLine, nAt + 1 ) )
   ENDDO
RETURN aWords

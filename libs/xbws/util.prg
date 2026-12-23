// What the server and the client share that is no stream's (docs/libraries.md#xbws): URL encoding, query strings,
// HTTP dates, the reasons of the statuses, media types by file name, and HttpJson, the one place JSON is written and
// read (the server's results, a request's Json(), the client's bodies).
#include "error.ch"
#include "json.ch"
#include "xbws.ch"

STATIC s_hReasons
STATIC s_hTypes
STATIC s_aDate        // { nUnixSecond, cHttpDate }: the Date header of the second, made once a second
STATIC s_aDays := { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }
STATIC s_aMonths := { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }
STATIC s_cHex := "0123456789ABCDEF"
STATIC s_nJsonDepth   // the levels JsonSerializer's default options allow (MaxDepth)

INIT PROCEDURE HttpUtilityInit()
   s_hReasons := { 100 => "Continue", 101 => "Switching Protocols", 103 => "Early Hints", 200 => "OK", ;
                   201 => "Created", 202 => "Accepted", 203 => "Non-Authoritative Information", 204 => "No Content", ;
                   205 => "Reset Content", 206 => "Partial Content", 300 => "Multiple Choices", ;
                   301 => "Moved Permanently", 302 => "Found", 303 => "See Other", 304 => "Not Modified", ;
                   307 => "Temporary Redirect", 308 => "Permanent Redirect", 400 => "Bad Request", ;
                   401 => "Unauthorized", 402 => "Payment Required", 403 => "Forbidden", 404 => "Not Found", ;
                   405 => "Method Not Allowed", 406 => "Not Acceptable", 408 => "Request Timeout", ;
                   409 => "Conflict", 410 => "Gone", 411 => "Length Required", 412 => "Precondition Failed", ;
                   413 => "Content Too Large", 414 => "URI Too Long", 415 => "Unsupported Media Type", ;
                   416 => "Range Not Satisfiable", 417 => "Expectation Failed", 422 => "Unprocessable Content", ;
                   426 => "Upgrade Required", 428 => "Precondition Required", 429 => "Too Many Requests", ;
                   431 => "Request Header Fields Too Large", 500 => "Internal Server Error", ;
                   501 => "Not Implemented", 502 => "Bad Gateway", 503 => "Service Unavailable", ;
                   504 => "Gateway Timeout", 505 => "HTTP Version Not Supported" }
   s_hTypes := { "html" => "text/html; charset=utf-8", "htm" => "text/html; charset=utf-8", ;
                 "txt" => "text/plain; charset=utf-8", "css" => "text/css; charset=utf-8", ;
                 "js" => "text/javascript; charset=utf-8", "mjs" => "text/javascript; charset=utf-8", ;
                 "json" => "application/json; charset=utf-8", "xml" => "application/xml", ;
                 "csv" => "text/csv; charset=utf-8", "md" => "text/markdown; charset=utf-8", ;
                 "png" => "image/png", "jpg" => "image/jpeg", "jpeg" => "image/jpeg", "gif" => "image/gif", ;
                 "svg" => "image/svg+xml", "ico" => "image/x-icon", "webp" => "image/webp", ;
                 "pdf" => "application/pdf", "zip" => "application/zip", "gz" => "application/gzip", ;
                 "wasm" => "application/wasm", "woff" => "font/woff", "woff2" => "font/woff2", ;
                 "mp3" => "audio/mpeg", "mp4" => "video/mp4", "webm" => "video/webm" }
   HCaseMatch( s_hTypes, .F. )
   s_aDate := { -1, "" }
   s_nJsonDepth := JsonSerializerOptions():MaxDepth
RETURN

CLASS HttpUtility
   EXPORTED:
   // The text of a URL's part: %XX as its byte, and with lPlus (a query or a form) "+" as a blank; NIL when a % is
   // not followed by two hexadecimal digits.
   METHOD UrlDecode( cText, lPlus )
   // The bytes outside A-Z a-z 0-9 - . _ ~ as %XX (a query's or a form's value, a path's segment).
   METHOD UrlEncode( cText )
   // A query string's or a form's pairs ("a=1&b=2&a=3") as a hash of each name to its values' array, in order.
   METHOD ParseQuery( cQuery )
   // The time nUnix (seconds since 1970-01-01 UTC; now without it) as HTTP writes dates:
   // "Sun, 06 Nov 1994 08:49:37 GMT"; NIL for a time IsSeconds() refuses.
   METHOD HttpDate( nUnix )
   // Whether a count of seconds can be written (a time HttpDate() writes, a Max-Age): an integer of 0 to
   // 253402300799 (UNIX_TIME_MOST, 9999-12-31 23:59:59 UTC).
   METHOD IsSeconds( nSeconds ) INLINE ValType( nSeconds ) == "N" .AND. nSeconds == Int( nSeconds ) .AND. ;
                                       nSeconds >= 0 .AND. nSeconds <= UNIX_TIME_MOST
   // The text of a status's reason ("Not Found"), "" for one without.
   METHOD Reason( nStatus ) INLINE HGetDef( s_hReasons, nStatus, "" )
   // The media type of a file's name, by its extension; application/octet-stream for one not known.
   METHOD MediaType( cFile )
   // A number as hexadecimal digits (a chunk's size), and the value of hexadecimal digits (NIL: not all are, or
   // past NUMBER_DIGITS_MOST of them).
   METHOD Hex( n )
   METHOD HexValue( cHex )
   // Raises the HTTP error of a status (subsystem HTTP, subCode nStatus): the server answers the request with it.
   METHOD Fail( nStatus, cDescription, cOperation )
   // Raises again what a CATCH caught: an Error through the error block, another value through Break().
   METHOD Raise( xError )
   // Whether a field's name is a token (letters, digits and !#$%&'*+-.^_`|~), a method too; whether a field's value
   // can be written: no CR, LF or NUL (a value with them would end the field, the head: a response split in two).
   METHOD IsToken( cText ) INLINE ValType( cText ) == "C" .AND. ! cText == "" .AND. ;
                                  ::TokenEnd( cText, 1 ) == Len( cText ) + 1
   // The position after the token characters from nFrom (nFrom itself when there is none).
   METHOD TokenEnd( cText, nFrom )
   // The position after the blanks and tabs (HTTP_BLANKS) from nFrom; the text without those around it.
   METHOD BlankEnd( cText, nFrom )
   METHOD TrimBlanks( cText )
   // The position after the quoted string that starts at nFrom ('"', its characters and \ pairs, '"'; no control but
   // a tab inside): 0 when none starts there.
   METHOD QuotedEnd( cText, nFrom )
   // The value of a length (Content-Length): decimal digits alone, NUMBER_DIGITS_MOST at most; NIL for anything
   // else (a value that is no string too).
   METHOD LengthValue( cText )
   // Whether a response of the status has no body (1xx, 204, 304; a HEAD request's is the caller's).
   METHOD HasNoBody( nStatus ) INLINE nStatus < 200 .OR. nStatus == 204 .OR. nStatus == 304
   // Whether a status is an interim response's: 1xx but 101 (whose response is final: the connection changes).
   METHOD IsInterim( nStatus ) INLINE nStatus >= 100 .AND. nStatus < 200 .AND. nStatus != 101
   // Whether a status can be written: an integer of 100 to 599.
   METHOD IsStatus( nStatus ) INLINE ValType( nStatus ) == "N" .AND. nStatus == Int( nStatus ) .AND. ;
                                     nStatus >= 100 .AND. nStatus <= 599
   // The port of a scheme's URLs by default: 443 for https, 80 for http.
   METHOD DefaultPort( cScheme ) INLINE IIF( Lower( cScheme ) == "https", 443, 80 )
   // An authority, host[:port] (a URL's, Host's, a listener's): { cHost, nPort }, the host without the brackets of an
   // IPv6 address, nPort NIL without a port; NIL when it is none. The host is a name (letters, digits, -._~,
   // %XX escapes and !$&'()*+,;=; "" too: the caller decides), an IPv4 address or a bracketed IPv6 one (RFC 3986's
   // IPv6address: no zone, no IPvFuture); the port up to 5 digits, 65535 at most.
   METHOD ParseAuthority( cAuthority )
   // Whether a text is an IPv6 address as RFC 3986 writes it: eight groups of 1 to 4 hexadecimal digits apart by
   // ":", one "::" standing for one or more groups of zeros, the last two groups possibly an IPv4 address.
   METHOD IsIPv6( cText )
   // Whether a text is an IPv4 address as RFC 3986 writes it: four numbers of 0 to 255 apart by ".", no leading 0.
   METHOD IsIPv4( cText )
   // Whether a request's target is visible ASCII alone (no blank, no control).
   METHOD IsVisible( cText )
   METHOD IsFieldValue( cValue ) INLINE ValType( cValue ) == "C" .AND. ! Chr( 13 ) $ cValue .AND. ;
                                        ! Chr( 10 ) $ cValue .AND. ! Chr( 0 ) $ cValue
   // The lines of fields { { cName, cValue }, ... } as a head writes them, each ended by CRLF; NIL when one cannot be
   // written (IsToken, IsFieldValue).
   METHOD FieldsText( aFields )
   // A status line: "HTTP/1.1 404 Not Found" and CRLF.
   METHOD StatusLine( nStatus ) INLINE "HTTP/1.1 " + LTrim( Str( nStatus ) ) + " " + ::Reason( nStatus ) + CRLF
   // The comma-separated tokens of a field's value (Connection's), trimmed and in lower case.
   METHOD Tokens( cValue )
   // The first value of the field named cName (any letter case) in aFields; NIL when there is none.
   METHOD FieldValue( aFields, cName )
   // Removes the fields named cName (any letter case) from aFields: aFields.
   METHOD RemoveField( aFields, cName )
   // The whole of what a source's ReadAsync( nMax, oToken ) gives until it ends: the bytes; NIL when it fails; 413
   // when it passes nMost bytes.
   ASYNC METHOD ReadAllAsync( oSource, nMost, oToken )
ENDCLASS

// One pass: the pieces between the escapes, each copied once (a long text with many escapes costs what it is).
METHOD UrlDecode( cText, lPlus ) CLASS HttpUtility
   LOCAL cOut, aPieces, i, cPiece, nByte
   IF lPlus == .T. .AND. "+" $ cText
      cText := StrTran( cText, "+", " " )
   ENDIF
   IF ! "%" $ cText
      RETURN cText
   ENDIF
   aPieces := cText:Split( "%" )
   cOut := aPieces[ 1 ]
   FOR i := 2 TO Len( aPieces )
      cPiece := aPieces[ i ]
      IF ( nByte := ::HexValue( Left( cPiece, 2 ) ) ) == NIL .OR. Len( cPiece ) < 2
         RETURN NIL
      ENDIF
      cOut += Chr( nByte )
      IF Len( cPiece ) > 2
         cOut += SubStr( cPiece, 3 )
      ENDIF
   NEXT
RETURN cOut

METHOD UrlEncode( cText ) CLASS HttpUtility
   LOCAL cOut := "", n, i
   FOR i := 1 TO Len( cText ) // bytes, whatever the codepage
      n := Asc( SubStr( cText, i, 1 ) )
      IF n >= 65 .AND. n <= 90 .OR. n >= 97 .AND. n <= 122 .OR. n >= 48 .AND. n <= 57 .OR. Chr( n ) $ "-._~"
         cOut += Chr( n )
      ELSE
         cOut += "%" + SubStr( s_cHex, Int( n / 16 ) + 1, 1 ) + SubStr( s_cHex, n % 16 + 1, 1 )
      ENDIF
   NEXT
RETURN cOut

METHOD ParseQuery( cQuery ) CLASS HttpUtility
   LOCAL hOut := { => }, cPair, nAt, cName, cValue
   IF Empty( cQuery )
      RETURN hOut
   ENDIF
   FOR EACH cPair IN cQuery:Split( "&" )
      IF cPair == ""
         LOOP
      ENDIF
      IF ( nAt := At( "=", cPair ) ) > 0
         cName := ::UrlDecode( Left( cPair, nAt - 1 ), .T. )
         cValue := ::UrlDecode( SubStr( cPair, nAt + 1 ), .T. )
      ELSE
         cName := ::UrlDecode( cPair, .T. )
         cValue := ""
      ENDIF
      IF cName == NIL .OR. cValue == NIL
         LOOP // a pair whose escapes are wrong is left out
      ENDIF
      IF cName $ hOut
         AAdd( hOut[ cName ], cValue )
      ELSE
         hOut[ cName ] := { cValue }
      ENDIF
   NEXT
RETURN hOut

// Days since 1970-01-01 as a date (SToD's), the weekday and the time of day from the seconds.
METHOD HttpDate( nUnix ) CLASS HttpUtility
   LOCAL aDate := s_aDate, nNow, dDay, nSecond
   IF nUnix != NIL .AND. ! ::IsSeconds( nUnix )
      RETURN NIL
   ELSEIF nUnix == NIL
      nNow := UnixTime()
      IF aDate[ 1 ] == nNow
         RETURN aDate[ 2 ]
      ENDIF
      nUnix := nNow
   ENDIF
   dDay := SToD( "19700101" ) + Int( nUnix / 86400 )
   nSecond := nUnix % 86400
   aDate := { nUnix, s_aDays[ DoW( dDay ) ] + ", " + StrZero( Day( dDay ), 2 ) + " " + ;
              s_aMonths[ Month( dDay ) ] + " " + StrZero( Year( dDay ), 4 ) + " " + ;
              StrZero( Int( nSecond / 3600 ), 2 ) + ":" + StrZero( Int( nSecond / 60 ) % 60, 2 ) + ":" + ;
              StrZero( nSecond % 60, 2 ) + " GMT" }
   IF nNow != NIL
      s_aDate := aDate // one array replaced whole: a reader on another thread sees the pair of one second
   ENDIF
RETURN aDate[ 2 ]

METHOD MediaType( cFile ) CLASS HttpUtility
   LOCAL nDot := RAt( ".", cFile )
RETURN IIF( nDot == 0, "application/octet-stream", ;
            HGetDef( s_hTypes, SubStr( cFile, nDot + 1 ), "application/octet-stream" ) )

METHOD Hex( n ) CLASS HttpUtility
   LOCAL cOut := ""
   DO WHILE .T.
      cOut := SubStr( s_cHex, n % 16 + 1, 1 ) + cOut
      n := Int( n / 16 )
      IF n == 0
         EXIT
      ENDIF
   ENDDO
RETURN cOut

METHOD HexValue( cHex ) CLASS HttpUtility
   LOCAL n := 0, i, nDigit
   IF cHex == "" .OR. Len( cHex ) > NUMBER_DIGITS_MOST
      RETURN NIL
   ENDIF
   FOR i := 1 TO Len( cHex )
      IF ( nDigit := At( Upper( SubStr( cHex, i, 1 ) ), s_cHex ) ) == 0
         RETURN NIL
      ENDIF
      n := n * 16 + nDigit - 1
   NEXT
RETURN n

METHOD Fail( nStatus, cDescription, cOperation ) CLASS HttpUtility
   LOCAL oError := ErrorNew()
   oError:severity := ES_ERROR
   oError:genCode := EG_ARG
   oError:subSystem := HTTP_SUBSYSTEM
   oError:subCode := nStatus
   oError:description := IIF( Empty( cDescription ), ::Reason( nStatus ), cDescription )
   oError:operation := IIF( cOperation == NIL, "", cOperation )
RETURN Eval( ErrorBlock(), oError )

METHOD Raise( xError ) CLASS HttpUtility
   IF ValType( xError ) == "O"
      RETURN Eval( ErrorBlock(), xError )
   ENDIF
   Break( xError )
RETURN NIL

METHOD TokenEnd( cText, nFrom ) CLASS HttpUtility
   LOCAL i, n, c
   FOR i := nFrom TO Len( cText )
      c := SubStr( cText, i, 1 )
      n := Asc( c )
      IF ! ( n >= 97 .AND. n <= 122 .OR. n >= 65 .AND. n <= 90 .OR. n >= 48 .AND. n <= 57 .OR. ;
             c $ "!#$%&'*+-.^_`|~" )
         RETURN i
      ENDIF
   NEXT
RETURN Max( nFrom, Len( cText ) + 1 )

METHOD BlankEnd( cText, nFrom ) CLASS HttpUtility
   LOCAL i
   FOR i := nFrom TO Len( cText )
      IF ! SubStr( cText, i, 1 ) $ HTTP_BLANKS
         RETURN i
      ENDIF
   NEXT
RETURN Max( nFrom, Len( cText ) + 1 )

METHOD TrimBlanks( cText ) CLASS HttpUtility
   LOCAL nFirst := ::BlankEnd( cText, 1 ), nLast := Len( cText )
   DO WHILE nLast >= nFirst .AND. SubStr( cText, nLast, 1 ) $ HTTP_BLANKS
      nLast--
   ENDDO
RETURN SubStr( cText, nFirst, nLast - nFirst + 1 )

METHOD QuotedEnd( cText, nFrom ) CLASS HttpUtility
   LOCAL i := nFrom + 1, n
   IF ! SubStr( cText, nFrom, 1 ) == '"'
      RETURN 0
   ENDIF
   DO WHILE i <= Len( cText )
      n := Asc( SubStr( cText, i, 1 ) )
      IF n == 34
         RETURN i + 1
      ELSEIF n == 92 // a quoted pair: the next character as it is
         i++
         n := Asc( SubStr( cText, i, 1 ) )
         IF i > Len( cText ) .OR. n < 32 .AND. n != 9 .OR. n == 127
            RETURN 0
         ENDIF
      ELSEIF n < 32 .AND. n != 9 .OR. n == 127
         RETURN 0
      ENDIF
      i++
   ENDDO
RETURN 0

METHOD LengthValue( cText ) CLASS HttpUtility
   LOCAL i
   IF ValType( cText ) != "C" .OR. cText == "" .OR. Len( cText ) > NUMBER_DIGITS_MOST
      RETURN NIL
   ENDIF
   FOR i := 1 TO Len( cText )
      IF ! IsDigit( SubStr( cText, i, 1 ) )
         RETURN NIL
      ENDIF
   NEXT
RETURN Val( cText )

METHOD ParseAuthority( cAuthority ) CLASS HttpUtility
   LOCAL cHost, cPort := "", nAt, i, c, nPort
   IF ValType( cAuthority ) != "C"
      RETURN NIL
   ENDIF
   IF Left( cAuthority, 1 ) == "["
      IF ( nAt := At( "]", cAuthority ) ) == 0
         RETURN NIL
      ENDIF
      cHost := SubStr( cAuthority, 2, nAt - 2 )
      cPort := SubStr( cAuthority, nAt + 1 )
      IF ! ::IsIPv6( cHost )
         RETURN NIL
      ENDIF
   ELSE
      nAt := At( ":", cAuthority )
      cHost := IIF( nAt == 0, cAuthority, Left( cAuthority, nAt - 1 ) )
      cPort := IIF( nAt == 0, "", SubStr( cAuthority, nAt ) )
      FOR i := 1 TO Len( cHost )
         c := SubStr( cHost, i, 1 )
         IF c == "%"
            IF i + 2 > Len( cHost ) .OR. ::HexValue( SubStr( cHost, i + 1, 2 ) ) == NIL
               RETURN NIL
            ENDIF
         ELSEIF ! ( ::TokenEnd( c, 1 ) == 2 .AND. ! c $ "#%^`|" .OR. c $ "()*,;=" )
            RETURN NIL
         ENDIF
      NEXT
   ENDIF
   IF cPort == ""
      RETURN { cHost, NIL }
   ELSEIF ! Left( cPort, 1 ) == ":"
      RETURN NIL
   ELSEIF cPort == ":"
      RETURN { cHost, NIL } // an empty port is the scheme's
   ENDIF
   IF Len( cPort ) > 6 .OR. ( nPort := ::LengthValue( SubStr( cPort, 2 ) ) ) == NIL .OR. nPort > 65535
      RETURN NIL
   ENDIF
RETURN { cHost, nPort }

METHOD IsIPv6( cText ) CLASS HttpUtility
   LOCAL nGap := At( "::", cText ), aGroups := {}, cGroup, nGroups := 0, i
   LOCAL lTail := nGap == 0 .OR. nGap + 1 < Len( cText ) // the last group ends the text: no "::" after it
   IF nGap > 0
      IF "::" $ SubStr( cText, nGap + 1 ) // a second one
         RETURN .F.
      ENDIF
      FOR EACH cGroup IN { Left( cText, nGap - 1 ), SubStr( cText, nGap + 2 ) }
         IF ! cGroup == ""
            AEval( cGroup:Split( ":" ), {| c | AAdd( aGroups, c ) } )
         ENDIF
      NEXT
   ELSE
      aGroups := cText:Split( ":" )
   ENDIF
   FOR i := 1 TO Len( aGroups )
      cGroup := aGroups[ i ]
      IF i == Len( aGroups ) .AND. lTail .AND. "." $ cGroup // the last 32 bits as an IPv4 address
         IF ! ::IsIPv4( cGroup )
            RETURN .F.
         ENDIF
         nGroups += 2
      ELSEIF Len( cGroup ) > 4 .OR. ::HexValue( cGroup ) == NIL
         RETURN .F.
      ELSE
         nGroups++
      ENDIF
   NEXT
RETURN IIF( nGap > 0, nGroups <= 7, nGroups == 8 )

METHOD IsIPv4( cText ) CLASS HttpUtility
   LOCAL aParts := cText:Split( "." ), cPart
   IF Len( aParts ) != 4
      RETURN .F.
   ENDIF
   FOR EACH cPart IN aParts
      IF Len( cPart ) > 3 .OR. ::LengthValue( cPart ) == NIL .OR. Val( cPart ) > 255 .OR. ;
         Len( cPart ) > 1 .AND. Left( cPart, 1 ) == "0"
         RETURN .F.
      ENDIF
   NEXT
RETURN .T.

METHOD IsVisible( cText ) CLASS HttpUtility
   LOCAL i, n
   FOR i := 1 TO Len( cText )
      IF ( n := Asc( SubStr( cText, i, 1 ) ) ) <= 32 .OR. n >= 127
         RETURN .F.
      ENDIF
   NEXT
RETURN .T.

METHOD FieldsText( aFields ) CLASS HttpUtility
   LOCAL cOut := "", a
   FOR EACH a IN aFields
      IF ! ::IsToken( a[ 1 ] ) .OR. ! ::IsFieldValue( a[ 2 ] )
         RETURN NIL
      ENDIF
      cOut += a[ 1 ] + ": " + a[ 2 ] + CRLF
   NEXT
RETURN cOut

METHOD Tokens( cValue ) CLASS HttpUtility
   LOCAL aOut := {}, cToken
   FOR EACH cToken IN Lower( cValue ):Split( "," )
      AAdd( aOut, AllTrim( cToken ) )
   NEXT
RETURN aOut

METHOD FieldValue( aFields, cName ) CLASS HttpUtility
   LOCAL a
   FOR EACH a IN aFields
      IF Lower( a[ 1 ] ) == Lower( cName )
         RETURN a[ 2 ]
      ENDIF
   NEXT
RETURN NIL

METHOD RemoveField( aFields, cName ) CLASS HttpUtility
   LOCAL i
   FOR i := Len( aFields ) TO 1 STEP -1
      IF Lower( aFields[ i ][ 1 ] ) == Lower( cName )
         ADel( aFields, i )
         ASize( aFields, Len( aFields ) - 1 )
      ENDIF
   NEXT
RETURN aFields

ASYNC METHOD ReadAllAsync( oSource, nMost, oToken ) CLASS HttpUtility
   LOCAL cAll := "", cPart
   DO WHILE .T.
      IF ( cPart := AWAIT oSource:ReadAsync( BODY_READ, oToken ) ) == NIL
         RETURN NIL
      ELSEIF cPart == ""
         RETURN cAll
      ELSEIF Len( cAll ) + Len( cPart ) > nMost
         RETURN 413
      ENDIF
      cAll += cPart
   ENDDO
RETURN cAll

// The one place the library writes and reads JSON: the server's results and the client's bodies (Encode), a request's
// and a response's Json() (Decode).
CLASS HttpJson
   EXPORTED:
   // The text of xValue: JsonSerializer's (its classes' declarations and attributes, as .NET's web APIs write
   // objects), written in one walk by __JsonEncodePlain() when the value holds no object and nests no deeper than
   // the serializer's MaxDepth (the same text), else by the serializer (which raises its errors).
   METHOD Encode( xValue )
   // The value of cText; given xTarget (an object to fill, a class's name, a type's form: "ARRAY OF CLASS Person"),
   // JsonSerializer's value of that type, else JsonDecode's. An error for text that is no JSON or does not fit.
   METHOD Decode( cText, xTarget ) INLINE IIF( xTarget == NIL, JsonDecode( cText ), ;
                                               JsonSerializer():Deserialize( cText, xTarget ) )
   // Whether an error of Decode( cText ) is the text's: no JSON (the reading's syntax, a number out of range,
   // nesting too deep) or JSON that does not fit the target (the serializer's data errors), not the program's (an
   // argument, a class or an attribute that is wrong, a converter's own error). The reading and the serializer give
   // the text as their error's first argument: an error about other text (a converter's own JsonDecode()) is not it.
   METHOD IsTextError( xError, cText )
ENDCLASS

METHOD Encode( xValue ) CLASS HttpJson
   LOCAL cText := __JsonEncodePlain( xValue, s_nJsonDepth )
RETURN IIF( cText == NIL, JsonSerializer():Serialize( xValue ), cText )

METHOD IsTextError( xError, cText ) CLASS HttpJson
   IF ! ( ValType( xError ) == "O" .AND. xError:ClassName() == "ERROR" .AND. xError:subSystem == "BASE" .AND. ;
          ValType( xError:args ) == "A" .AND. ! Empty( xError:args ) .AND. ValType( xError:args[ 1 ] ) == "C" .AND. ;
          xError:args[ 1 ] == cText )
      RETURN .F.
   ELSEIF xError:subCode == JSON_ERROR_DECODE
      RETURN AScan( { EG_SYNTAX, EG_NUMOVERFLOW, EG_LIMIT, EG_DATATYPE }, xError:genCode ) > 0
   ENDIF
RETURN xError:subCode == JSON_ERROR_DESERIALIZE .AND. ( xError:genCode == EG_DATATYPE .OR. xError:genCode == EG_LIMIT )

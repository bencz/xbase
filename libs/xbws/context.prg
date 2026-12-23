// What a handler sees of a request (docs/libraries.md#handlers): HttpContext, with its HttpRequest and HttpResponse,
// built on an exchange's methods alone (docs/libraries.md#exchanges), so that one handler serves HTTP/1.x and HTTP/2
// alike; and NextMiddleware, the rest of the middleware chain a middleware calls.
#include "xbws.ch"

STATIC s_oUtil
STATIC s_oJson

INIT PROCEDURE HttpContextInit()
   s_oUtil := HttpUtility()
   s_oJson := HttpJson()
RETURN

CLASS HttpContext
   EXPORTED:
   METHOD New( oApp, oExchange, oRequest, oResponse )
   METHOD Request() INLINE ::oRequest
   METHOD Response() INLINE ::oResponse
   METHOD Exchange() INLINE ::oExchange
   METHOD App() INLINE ::oApp
   // The application's services, a hash every request shares (a database, settings).
   METHOD Services() INLINE ::oApp:Services()
   // The request's own values, a hash middleware and handlers share.
   METHOD Items() INLINE ::hItems
   // The values of the route's parameters, by name; Route() one of them (xDefault, else NIL, when it is not there).
   METHOD RouteValues() INLINE ::hRoute
   METHOD Route( cName, xDefault ) INLINE HGetDef( ::hRoute, cName, xDefault )
   // The route that matched (a RouteEndpoint), NIL when none did.
   METHOD Endpoint() INLINE ::oEndpoint
   // Canceled when the client goes away or the server aborts the connection.
   METHOD Token() INLINE ::oExchange:Token()
   METHOD SetRoute( oEndpoint, hValues ) INLINE ::oEndpoint := oEndpoint, ::hRoute := hValues, NIL
   // The methods of the routes that matched the path but not the method (a 405's Allow).
   METHOD Allowed() INLINE ::aAllow
   METHOD SetAllowed( aAllow ) INLINE ::aAllow := aAllow, NIL
   HIDDEN:
   VAR oApp
   VAR oExchange
   VAR oRequest
   VAR oResponse
   VAR hItems
   VAR hRoute
   VAR oEndpoint
   VAR aAllow
ENDCLASS

METHOD New( oApp, oExchange, oRequest, oResponse ) CLASS HttpContext
   ::oApp := oApp
   ::oExchange := oExchange
   ::oRequest := oRequest
   ::oResponse := oResponse
   ::hItems := { => }
   ::hRoute := { => }
RETURN Self

// A request: its line, fields and body (read whole before the handlers run, up to the options' MaxBodySize).
CLASS HttpRequest
   EXPORTED:
   METHOD New( oExchange, cBody )
   METHOD Method() INLINE ::oExchange:Method()
   METHOD Version() INLINE ::oExchange:Version()
   METHOD Scheme() INLINE ::oExchange:Scheme()
   METHOD Host() INLINE ::oExchange:Authority()
   // The target as sent (the path and the query string, escaped); the path decoded (NIL: escapes that are wrong); the
   // query string without its "?".
   METHOD RawTarget() INLINE ::oExchange:Path()
   METHOD Path()
   // The path as sent, escaped (the router decodes it segment by segment).
   METHOD RawPath() INLINE ::cPath
   METHOD QueryString() INLINE ::cQuery
   // The first value of a query parameter (xDefault, else NIL, when there is none), all its values, all of them.
   METHOD Query( cName, xDefault )
   METHOD QueryValues( cName )
   METHOD QueryAll()
   // A field's first value (its name in any letter case; NIL when missing), the fields as { cName, cValue } in order.
   METHOD Header( cName ) INLINE ::oExchange:Header( cName )
   METHOD Headers() INLINE ::oExchange:Headers()
   METHOD ContentType() INLINE ::oExchange:Header( "Content-Type" )
   METHOD ContentLength() INLINE Len( ::cBody )
   // The body: its bytes; its JSON's value (of xTarget's type when it is given, HttpJson:Decode(); text that is no
   // JSON, or JSON that does not fit xTarget, is the HTTP error 400); a form's (application/x-www-form-urlencoded)
   // fields, each name's first value, and one of them.
   METHOD Body() INLINE ::cBody
   METHOD Json( xTarget )
   METHOD Form()
   METHOD FormValue( cName, xDefault ) INLINE HGetDef( ::Form(), cName, xDefault )
   // The cookies the request carries (Cookie: a=1; b=2), and one of them.
   METHOD Cookies()
   METHOD Cookie( cName, xDefault ) INLINE HGetDef( ::Cookies(), cName, xDefault )
   // { cAddress, nPort } of the client, when the transport tells it (NIL otherwise).
   METHOD RemoteAddress()
   HIDDEN:
   VAR oExchange
   VAR cBody
   VAR cPath
   VAR cQuery INIT ""
   VAR hQuery
   VAR hForm
   VAR hCookies
ENDCLASS

METHOD New( oExchange, cBody ) CLASS HttpRequest
   LOCAL cTarget := oExchange:Path(), nAt := At( "?", cTarget )
   ::oExchange := oExchange
   ::cBody := cBody
   IF nAt > 0
      ::cQuery := SubStr( cTarget, nAt + 1 )
      cTarget := Left( cTarget, nAt - 1 )
   ENDIF
   ::cPath := cTarget
RETURN Self

METHOD Path() CLASS HttpRequest
RETURN s_oUtil:UrlDecode( ::cPath, .F. )

METHOD Query( cName, xDefault ) CLASS HttpRequest
   LOCAL aValues := HGetDef( ::QueryAll(), cName, NIL )
RETURN IIF( aValues == NIL, xDefault, aValues[ 1 ] )

METHOD QueryValues( cName ) CLASS HttpRequest
RETURN AClone( HGetDef( ::QueryAll(), cName, {} ) )

METHOD QueryAll() CLASS HttpRequest
   IF ::hQuery == NIL
      ::hQuery := s_oUtil:ParseQuery( ::cQuery )
   ENDIF
RETURN ::hQuery

// The text's errors are the client's (400); the others, and a value Break() gave, go on as the program's (a 500).
METHOD Json( xTarget ) CLASS HttpRequest
   LOCAL xValue, xErr, lFailed := .F.
   TRY
      xValue := s_oJson:Decode( ::cBody, xTarget )
   CATCH xErr
      lFailed := .T.
   END
   IF ! lFailed
      RETURN xValue
   ELSEIF s_oJson:IsTextError( xErr, ::cBody )
      RETURN s_oUtil:Fail( 400, "the body is no JSON: " + xErr:Description, "HTTPREQUEST:JSON" )
   ENDIF
RETURN s_oUtil:Raise( xErr )

METHOD Form() CLASS HttpRequest
   LOCAL hPairs, cName
   IF ::hForm == NIL
      ::hForm := { => }
      IF Lower( Left( AllTrim( IIF( ::ContentType() == NIL, "", ::ContentType() ) ), 33 ) ) == ;
         "application/x-www-form-urlencoded"
         hPairs := s_oUtil:ParseQuery( ::cBody )
         FOR EACH cName IN HKeys( hPairs )
            ::hForm[ cName ] := hPairs[ cName ][ 1 ]
         NEXT
      ENDIF
   ENDIF
RETURN ::hForm

METHOD Cookies() CLASS HttpRequest
   LOCAL a, cPair, nAt
   IF ::hCookies == NIL
      ::hCookies := { => }
      FOR EACH a IN ::oExchange:Headers()
         IF Lower( a[ 1 ] ) == "cookie"
            FOR EACH cPair IN a[ 2 ]:Split( ";" )
               IF ( nAt := At( "=", cPair ) ) > 1
                  ::hCookies[ AllTrim( Left( cPair, nAt - 1 ) ) ] := AllTrim( SubStr( cPair, nAt + 1 ) )
               ENDIF
            NEXT
         ENDIF
      NEXT
   ENDIF
RETURN ::hCookies

METHOD RemoteAddress() CLASS HttpRequest
RETURN IIF( ObjHasMethod( ::oExchange, "REMOTEADDRESS" ), ::oExchange:RemoteAddress(), NIL )

// A response, kept until the handler ends (then written whole, with its Content-Length) unless the handler starts it
// (StartAsync(), WriteAsync(): the head goes out, the body follows as it is written, framed by the transport).
CLASS HttpResponse
   EXPORTED:
   VAR StatusCode INIT 200
   METHOD New( oExchange, oRequest, oApp )
   // Replaces a field (all its values), adds one more value, reads its first value, removes it; Self. A name that is
   // no token or a value with CR, LF or NUL (which would split the response) is the error HTTP/0.
   METHOD SetHeader( cName, cValue ) INLINE ::RemoveHeader( cName ):AddHeader( cName, cValue )
   METHOD AddHeader( cName, cValue )
   METHOD Header( cName )
   METHOD RemoveHeader( cName )
   METHOD Headers() INLINE ::aHeaders
   METHOD ContentType( cType ) INLINE IIF( cType == NIL, ::Header( "Content-Type" ), ;
                                           ::SetHeader( "Content-Type", cType ) )
   // A Set-Cookie field: hOptions "Path", "Domain", "MaxAge" (seconds), "Expires" (Unix seconds), "HttpOnly",
   // "Secure", "SameSite" ("Strict", "Lax", "None"). A cookie RFC 6265 does not allow is the error HTTP/0: a name
   // that is no token, a value with a blank, '"' (but around it), ",", ";", "\", a control or a byte past 126, a Path
   // with ";" or a control, a Domain that is no host name, a MaxAge or Expires that is no integer of 0 to
   // 253402300799 (9999-12-31 23:59:59 UTC: HttpUtility:IsSeconds()), another SameSite.
   METHOD SetCookie( cName, cValue, hOptions )
   METHOD DeleteCookie( cName, hOptions )
   // Adds text to the body kept (Self); the body kept.
   METHOD Write( cText ) INLINE ::cBody += cText, Self
   METHOD Body() INLINE ::cBody
   METHOD Redirect( cUrl, lPermanent ) INLINE ::StatusCode := IIF( lPermanent == .T., 301, 302 ), ;
                                              ::SetHeader( "Location", cUrl )
   // Back to an empty 200 (an error's response replaces what the handler made, when nothing was sent yet).
   METHOD Clear() INLINE ::StatusCode := 200, ::aHeaders := {}, ::cBody := "", Self
   METHOD HasStarted() INLINE ::oExchange:IsHeadWritten()
   // Sends the head now (without Content-Length: the body is streamed): a task of .T., .F. when the client is gone.
   ASYNC METHOD StartAsync()
   // Sends bytes of the body now (the head first): a task of the bytes written, -1 when the client is gone.
   ASYNC METHOD WriteAsync( cData )
   // Ends the response: the head and the body kept, or the end of a streamed body.
   ASYNC METHOD CompleteAsync()
   HIDDEN:
   VAR oExchange
   VAR oApp
   VAR lHead       // a HEAD request: no body is written
   VAR aHeaders INIT {}
   VAR cBody INIT ""
   METHOD HeadFields( lLength )
   // The head through the exchange: .T.; the error HTTP/0 for a status that is no final one (1xx but 101: interim
   // responses go through the exchange's own WriteHeadAsync()) or a head the exchange refused (a status, a field):
   // nothing was sent, so the handler's error is answered 500.
   ASYNC METHOD HeadAsync( lLength, cOperation )
ENDCLASS

ASYNC METHOD HeadAsync( lLength, cOperation ) CLASS HttpResponse
   IF ! ( s_oUtil:IsStatus( ::StatusCode ) .AND. ! s_oUtil:IsInterim( ::StatusCode ) ) .OR. ;
      ! ( AWAIT ::oExchange:WriteHeadAsync( ::StatusCode, ::HeadFields( lLength ) ) ) .OR. ! ::oExchange:IsHeadWritten()
      s_oUtil:Fail( 0, "a response head that cannot be written (status " + ;
                       IIF( ValType( ::StatusCode ) == "N", LTrim( Str( ::StatusCode ) ), ValType( ::StatusCode ) ) + ;
                       ")", cOperation )
   ENDIF
RETURN .T.

METHOD New( oExchange, oRequest, oApp ) CLASS HttpResponse
   ::oExchange := oExchange
   ::oApp := oApp
   ::lHead := oRequest:Method() == "HEAD"
RETURN Self

METHOD AddHeader( cName, cValue ) CLASS HttpResponse
   IF ! s_oUtil:IsToken( cName ) .OR. ! s_oUtil:IsFieldValue( cValue )
      s_oUtil:Fail( 0, "a response field that cannot be written: " + IIF( ValType( cName ) == "C", cName, "" ), ;
                    "HTTPRESPONSE:ADDHEADER" )
   ENDIF
   AAdd( ::aHeaders, { cName, cValue } )
RETURN Self

METHOD Header( cName ) CLASS HttpResponse
RETURN s_oUtil:FieldValue( ::aHeaders, cName )

METHOD RemoveHeader( cName ) CLASS HttpResponse
   s_oUtil:RemoveField( ::aHeaders, cName )
RETURN Self

METHOD SetCookie( cName, cValue, hOptions ) CLASS HttpResponse
   LOCAL cText, xValue, nAt
   IF hOptions == NIL
      hOptions := { => }
   ENDIF
   HCaseMatch( hOptions, .F. )
   IF ! s_oUtil:IsToken( cName ) .OR. ! IsCookieValue( cValue )
      RETURN CookieFail( cName )
   ENDIF
   cText := cName + "=" + cValue
   xValue := HGetDef( hOptions, "Path", "/" )
   IF ! IsCookieText( xValue )
      RETURN CookieFail( cName )
   ENDIF
   cText += "; Path=" + xValue
   IF ( xValue := HGetDef( hOptions, "Domain", NIL ) ) != NIL
      IF ! IsCookieDomain( xValue )
         RETURN CookieFail( cName )
      ENDIF
      cText += "; Domain=" + xValue
   ENDIF
   IF ( xValue := HGetDef( hOptions, "MaxAge", NIL ) ) != NIL
      IF ! s_oUtil:IsSeconds( xValue )
         RETURN CookieFail( cName )
      ENDIF
      cText += "; Max-Age=" + LTrim( Str( xValue ) )
   ENDIF
   IF ( xValue := HGetDef( hOptions, "Expires", NIL ) ) != NIL
      IF ( xValue := s_oUtil:HttpDate( xValue ) ) == NIL
         RETURN CookieFail( cName )
      ENDIF
      cText += "; Expires=" + xValue
   ENDIF
   IF HGetDef( hOptions, "Secure", .F. ) == .T.
      cText += "; Secure"
   ENDIF
   IF HGetDef( hOptions, "HttpOnly", .F. ) == .T.
      cText += "; HttpOnly"
   ENDIF
   IF ( xValue := HGetDef( hOptions, "SameSite", NIL ) ) != NIL
      IF ValType( xValue ) != "C" .OR. ( nAt := AScan( { "strict", "lax", "none" }, Lower( xValue ) ) ) == 0
         RETURN CookieFail( cName )
      ENDIF
      cText += "; SameSite=" + { "Strict", "Lax", "None" }[ nAt ]
   ENDIF
RETURN ::AddHeader( "Set-Cookie", cText )

METHOD DeleteCookie( cName, hOptions ) CLASS HttpResponse
   hOptions := IIF( hOptions == NIL, { => }, HClone( hOptions ) )
   hOptions[ "MaxAge" ] := 0
   hOptions[ "Expires" ] := 0
RETURN ::SetCookie( cName, "", hOptions )

// The fields of the head: the application's (Date, Server) first, then the handler's, and Content-Length of the body
// kept when lLength (but for the statuses that have no body).
METHOD HeadFields( lLength ) CLASS HttpResponse
   LOCAL aOut := AClone( ::oApp:StandardHeaders() ), a
   FOR EACH a IN ::aHeaders
      AAdd( aOut, a )
   NEXT
   IF lLength .AND. ! s_oUtil:HasNoBody( ::StatusCode ) .AND. ::Header( "Content-Length" ) == NIL
      AAdd( aOut, { "Content-Length", LTrim( Str( Len( ::cBody ) ) ) } )
   ENDIF
RETURN aOut

ASYNC METHOD StartAsync() CLASS HttpResponse
   IF ::oExchange:IsHeadWritten()
      RETURN .T.
   ENDIF
RETURN AWAIT ::HeadAsync( .F., "HTTPRESPONSE:STARTASYNC" )

ASYNC METHOD WriteAsync( cData ) CLASS HttpResponse
   LOCAL cKept
   IF ! ::oExchange:IsHeadWritten() .AND. ! ( AWAIT ::StartAsync() )
      RETURN -1
   ENDIF
   IF ! ::cBody == "" // what Write() kept goes first
      cKept := ::cBody
      ::cBody := ""
      IF ! ::lHead .AND. ( AWAIT ::oExchange:WriteAsync( cKept ) ) < 0
         RETURN -1
      ENDIF
   ENDIF
   IF ::lHead
      RETURN Len( cData )
   ENDIF
RETURN AWAIT ::oExchange:WriteAsync( cData )

ASYNC METHOD CompleteAsync() CLASS HttpResponse
   IF ! ::oExchange:IsHeadWritten()
      AWAIT ::HeadAsync( .T., "HTTPRESPONSE:COMPLETEASYNC" )
   ENDIF
   IF ! ::cBody == "" .AND. ! ::lHead
      IF ( AWAIT ::oExchange:WriteAsync( ::cBody ) ) < 0
         RETURN .F.
      ENDIF
   ENDIF
   ::cBody := ""
RETURN AWAIT ::oExchange:EndAsync()

// The rest of a middleware chain: Invoke( oCtx ) runs the next middleware, or at the chain's end its terminal's
// Dispatch(), and gives (a task of) the result. A middleware is a block or a function reference evaluated with
// ( oCtx, oNext ), or an object whose Invoke( oCtx, oNext ) runs it. A chain is made once, when the application starts.
CLASS NextMiddleware
   EXPORTED:
   // A link: the middleware xMiddleware, with oNext after it.
   METHOD New( xMiddleware, oNext ) INLINE ::xMiddleware := xMiddleware, ::oNext := oNext, Self
   // The first link of a chain of middleware before oTerminal.
   METHOD Chain( aMiddleware, oTerminal )
   ASYNC METHOD Invoke( oCtx )
   HIDDEN:
   VAR xMiddleware
   VAR oNext
ENDCLASS

METHOD Chain( aMiddleware, oTerminal ) CLASS NextMiddleware
   LOCAL oNext := NextTerminal():New( oTerminal ), i
   FOR i := Len( aMiddleware ) TO 1 STEP -1
      oNext := NextMiddleware():New( aMiddleware[ i ], oNext )
   NEXT
RETURN oNext

ASYNC METHOD Invoke( oCtx ) CLASS NextMiddleware
   IF ValType( ::xMiddleware ) == "O"
      RETURN AWAIT ::xMiddleware:Invoke( oCtx, ::oNext )
   ENDIF
RETURN AWAIT Eval( ::xMiddleware, oCtx, ::oNext )

// The end of a chain as a middleware's oNext: Invoke( oCtx ) runs the terminal (the routes, an endpoint's handler).
CLASS NextTerminal
   EXPORTED:
   METHOD New( oTerminal ) INLINE ::oTerminal := oTerminal, Self
   ASYNC METHOD Invoke( oCtx )
   HIDDEN:
   VAR oTerminal
ENDCLASS

ASYNC METHOD Invoke( oCtx ) CLASS NextTerminal
RETURN AWAIT ::oTerminal:Dispatch( oCtx )

// A cookie's value (RFC 6265 4.1.1): cookie octets (visible ASCII, HttpUtility:IsVisible(), but '"', ",", ";",
// "\\"), or those in quotes.
STATIC FUNCTION IsCookieValue( cValue )
   IF ValType( cValue ) != "C"
      RETURN .F.
   ENDIF
   IF Len( cValue ) >= 2 .AND. Left( cValue, 1 ) == '"' .AND. Right( cValue, 1 ) == '"'
      cValue := SubStr( cValue, 2, Len( cValue ) - 2 )
   ENDIF
RETURN s_oUtil:IsVisible( cValue ) .AND. ! '"' $ cValue .AND. ! "," $ cValue .AND. ! ";" $ cValue .AND. ;
       ! "\" $ cValue

// An attribute's value (Path): any byte but a control and ";".
STATIC FUNCTION IsCookieText( cValue )
   LOCAL i, n
   IF ValType( cValue ) != "C"
      RETURN .F.
   ENDIF
   FOR i := 1 TO Len( cValue )
      n := Asc( SubStr( cValue, i, 1 ) )
      IF n < 32 .OR. n == 127 .OR. n == 59
         RETURN .F.
      ENDIF
   NEXT
RETURN .T.

// A Domain: a host name (labels of letters, digits and "-" between "."), one "." before it allowed.
STATIC FUNCTION IsCookieDomain( cValue )
   LOCAL i, c
   IF ValType( cValue ) != "C"
      RETURN .F.
   ENDIF
   IF Left( cValue, 1 ) == "."
      cValue := SubStr( cValue, 2 )
   ENDIF
   IF cValue == "" .OR. Left( cValue, 1 ) == "." .OR. Right( cValue, 1 ) == "." .OR. ".." $ cValue
      RETURN .F.
   ENDIF
   FOR i := 1 TO Len( cValue )
      c := SubStr( cValue, i, 1 )
      IF ! ( c $ "-." .OR. IsDigit( c ) .OR. Asc( c ) < 128 .AND. IsAlpha( c ) )
         RETURN .F.
      ENDIF
   NEXT
RETURN .T.

STATIC FUNCTION CookieFail( cName )
RETURN s_oUtil:Fail( 0, "a cookie that cannot be set: " + IIF( ValType( cName ) == "C" .AND. ;
                        s_oUtil:IsToken( cName ), cName, "(a name that is no token)" ), "HTTPRESPONSE:SETCOOKIE" )

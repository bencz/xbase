// HttpClient (docs/libraries.md#httpclient): HTTP/1.1 (or 1.0) requests over the runtime's asynchronous sockets, the
// connections kept per scheme, host and port for the next requests, redirects followed, a time limit per request.
// An https URL's connection goes through the stream UseHttps() makes of its socket (a TLS stream). A request
// that fails raises an Error of the subsystem HTTP (its codes: docs/libraries.md#httpclient); the caller's token
// canceled raises its cancellation (BASE/9028, ThrowIfCancellationRequested()'s).
#include "error.ch"
#include "socket.ch"
#include "xbws.ch"

#define U_SCHEME    1
#define U_HOST      2
#define U_PORT      3
#define U_TARGET    4 // the path and the query
#define U_AUTHORITY 5 // Host's value: the host, with its port when it is not the scheme's own

#define RESPONSE_HEAD_MOST  65536
#define RESPONSE_FIELDS_MOST 1000

STATIC s_oUtil
STATIC s_oJson

INIT PROCEDURE HttpClientInit()
   s_oUtil := HttpUtility()
   s_oJson := HttpJson()
RETURN

CLASS HttpClient
   EXPORTED:
   VAR Timeout INIT DEFAULT_CLIENT_TIMEOUT          // ms for a request, its redirects included
   VAR MaxRedirects INIT DEFAULT_MAX_REDIRECTS      // 0: a redirect is the response
   VAR MaxResponseSize INIT DEFAULT_MAX_RESPONSE_SIZE
   VAR PoolSize INIT DEFAULT_POOL_SIZE              // idle connections kept per scheme, host and port
   VAR Version INIT "HTTP/1.1"                      // "HTTP/1.0": a connection per request, no chunked bodies
   VAR UserAgent INIT DEFAULT_USER_AGENT
   METHOD New()
   // Fields sent with every request (one the request sets itself wins): Self.
   METHOD SetDefaultHeader( cName, cValue )
   // The stream of an https URL's connection: bWrap evaluated with ( oSocket, cHost ) gives it, or a task of it: Self.
   METHOD UseHttps( bWrap ) INLINE ::bHttps := bWrap, Self
   // Tasks of an HttpResponseMessage. xBody: a string as it is (text/plain unless cContentType), NIL none, another
   // value as JSON.
   METHOD GetAsync( cUrl, oToken ) INLINE ::SendAsync( HttpRequestMessage():New( "GET", cUrl ), oToken )
   METHOD PostAsync( cUrl, xBody, cContentType, oToken ) INLINE ;
      ::SendAsync( HttpRequestMessage():New( "POST", cUrl, xBody, cContentType ), oToken )
   METHOD PutAsync( cUrl, xBody, cContentType, oToken ) INLINE ;
      ::SendAsync( HttpRequestMessage():New( "PUT", cUrl, xBody, cContentType ), oToken )
   METHOD DeleteAsync( cUrl, oToken ) INLINE ::SendAsync( HttpRequestMessage():New( "DELETE", cUrl ), oToken )
   ASYNC METHOD SendAsync( oRequest, oToken )
   // The same, waiting.
   METHOD Get( cUrl ) INLINE ( ::GetAsync( cUrl ) ):Result
   METHOD Post( cUrl, xBody, cContentType ) INLINE ( ::PostAsync( cUrl, xBody, cContentType ) ):Result
   METHOD Put( cUrl, xBody, cContentType ) INLINE ( ::PutAsync( cUrl, xBody, cContentType ) ):Result
   METHOD Delete( cUrl ) INLINE ( ::DeleteAsync( cUrl ) ):Result
   METHOD Send( oRequest ) INLINE ( ::SendAsync( oRequest ) ):Result
   // The idle connections kept (all of them, or those of one "scheme://host:port").
   METHOD IdleConnections( cKey )
   // Closes the idle connections.
   METHOD Close()
   METHOD Dispose() INLINE ::Close()
   HIDDEN:
   VAR bHttps
   VAR aDefaults INIT {}
   VAR hPool
   VAR oLock
   ASYNC METHOD FollowAsync( oRequest, oToken )
   ASYNC METHOD OnceAsync( aUrl, cMethod, cBody, aHeaders, lCrossed, oToken )
   ASYNC METHOD ExchangeAsync( aUrl, cMethod, cBody, aHeaders, lCrossed, oToken, aConn )
   ASYNC METHOD ConnectAsync( aUrl, oToken )
   METHOD Acquire( cKey )
   METHOD Release( cKey, oConn )
   METHOD RequestText( aUrl, cMethod, cBody, aHeaders, lCrossed )
   METHOD ParseUrl( cUrl )
   METHOD Resolve( aBase, cLocation )
ENDCLASS

METHOD New() CLASS HttpClient
   ::hPool := { => }
   ::oLock := Mutex()
RETURN Self

METHOD SetDefaultHeader( cName, cValue ) CLASS HttpClient
   AAdd( ::aDefaults, { cName, cValue } )
RETURN Self

// The time limit is a source linked to the caller's token: its cancellation ends whatever the request waits on, and
// the failure that follows is the time limit's (HTTP_ETIMEOUT) unless the caller's token was canceled.
ASYNC METHOD SendAsync( oRequest, oToken ) CLASS HttpClient
   LOCAL oSource, oResponse, oErr, lFailed := .F.
   oSource := IIF( oToken == NIL, CancellationTokenSource(), CancellationTokenSource( oToken ) )
   oSource:CancelAfter( ::Timeout )
   TRY
      oResponse := AWAIT ::FollowAsync( oRequest, oSource:Token )
   CATCH oErr
      lFailed := .T.
   END
   oSource:Dispose()
   IF lFailed
      IF oToken != NIL .AND. oToken:IsCancellationRequested
         oToken:ThrowIfCancellationRequested() // whatever failed when the token ended the waits
      ELSEIF oSource:IsCancellationRequested
         RETURN s_oUtil:Fail( HTTP_ETIMEOUT, "the request timed out", "HTTPCLIENT:SEND" )
      ENDIF
      RETURN s_oUtil:Raise( oErr )
   ENDIF
RETURN oResponse

// Redirects: 301, 302, 303, 307 and 308 with a Location; 303 (and 301 and 302 after a POST) asks again with GET and
// no body, 307 and 308 with the same method and body. Once a redirect went to another origin (scheme, host, port) the
// credentials (Authorization, Proxy-Authorization, Cookie), the request's and the defaults', are no longer sent, on
// that hop and every later one; a redirect from https to http is not followed: it is the response.
ASYNC METHOD FollowAsync( oRequest, oToken ) CLASS HttpClient
   LOCAL cUrl := oRequest:Url(), cMethod := oRequest:Method(), cBody := oRequest:Body()
   LOCAL aHeaders := AClone( oRequest:Headers() ), aUrl, oResponse, nHop, nStatus, cLocation, aNext, lCrossed := .F.
   IF ! s_oUtil:IsToken( cMethod )
      RETURN s_oUtil:Fail( HTTP_EREQUEST, "not a method: " + IIF( ValType( cMethod ) == "C", cMethod, "" ), ;
                           "HTTPCLIENT:SEND" )
   ENDIF
   cMethod := Upper( cMethod )
   IF ( aUrl := ::ParseUrl( cUrl ) ) == NIL
      RETURN s_oUtil:Fail( HTTP_EURL, "not a URL: " + IIF( ValType( cUrl ) == "C", cUrl, "" ), "HTTPCLIENT:SEND" )
   ENDIF
   FOR nHop := 0 TO Max( ::MaxRedirects, 0 )
      oResponse := AWAIT ::OnceAsync( aUrl, cMethod, cBody, aHeaders, lCrossed, oToken )
      oResponse:SetUrl( cUrl )
      nStatus := oResponse:StatusCode()
      cLocation := oResponse:Header( "Location" )
      IF ::MaxRedirects <= 0 .OR. cLocation == NIL .OR. AScan( { 301, 302, 303, 307, 308 }, nStatus ) == 0
         RETURN oResponse
      ENDIF
      IF nHop == ::MaxRedirects
         RETURN s_oUtil:Fail( HTTP_EREDIRECTS, "more than " + LTrim( Str( ::MaxRedirects ) ) + " redirects", ;
                              "HTTPCLIENT:SEND" )
      ENDIF
      IF ( aNext := ::ParseUrl( ::Resolve( aUrl, cLocation ) ) ) == NIL
         RETURN s_oUtil:Fail( HTTP_EURL, "a redirect to no URL: " + cLocation, "HTTPCLIENT:SEND" )
      ELSEIF aUrl[ U_SCHEME ] == "https" .AND. aNext[ U_SCHEME ] == "http"
         RETURN oResponse
      ENDIF
      IF ! ( aNext[ U_SCHEME ] == aUrl[ U_SCHEME ] .AND. Lower( aNext[ U_AUTHORITY ] ) == Lower( aUrl[ U_AUTHORITY ] ) )
         lCrossed := .T.
      ENDIF
      cUrl := ::Resolve( aUrl, cLocation )
      aUrl := aNext
      IF nStatus == 303 .AND. ! cMethod == "HEAD" .OR. ( nStatus == 301 .OR. nStatus == 302 ) .AND. cMethod == "POST"
         cMethod := "GET"
         cBody := NIL
         s_oUtil:RemoveField( aHeaders, "Content-Type" )
      ENDIF
   NEXT
RETURN oResponse

// One request (lCrossed: without credentials); whatever fails (a cancellation too) closes the connection it was on.
ASYNC METHOD OnceAsync( aUrl, cMethod, cBody, aHeaders, lCrossed, oToken ) CLASS HttpClient
   LOCAL aConn := { NIL }, oResponse, oErr
   TRY
      oResponse := AWAIT ::ExchangeAsync( aUrl, cMethod, cBody, aHeaders, lCrossed, oToken, aConn )
   CATCH oErr
      IF aConn[ 1 ] != NIL
         aConn[ 1 ]:Close()
      ENDIF
      RETURN s_oUtil:Raise( oErr )
   END
RETURN oResponse

// The request on a connection of the pool (or a new one), put in aConn[ 1 ]. A kept connection the server ended while
// it waited is passed over. One the server closes as the request goes fails before any byte of the response: a
// request of an idempotent method goes again, once, on a new connection; another's fails (it may have been done).
ASYNC METHOD ExchangeAsync( aUrl, cMethod, cBody, aHeaders, lCrossed, oToken, aConn ) CLASS HttpClient
   LOCAL cKey := aUrl[ U_SCHEME ] + "://" + aUrl[ U_HOST ] + ":" + LTrim( Str( aUrl[ U_PORT ] ) )
   LOCAL cText := ::RequestText( aUrl, cMethod, cBody, aHeaders, lCrossed )
   LOCAL oConn, lReused, xHead, aLines, aStatus, nStatus
   LOCAL xFields, oBody, cBodyIn, lKeep, cVersion, oReader, lFresh := .F.
   LOCAL lRetry := AScan( { "GET", "HEAD", "OPTIONS", "PUT", "DELETE", "TRACE" }, cMethod ) > 0
   IF cText == NIL
      RETURN s_oUtil:Fail( HTTP_EREQUEST, "a request field that cannot be sent", "HTTPCLIENT:SEND" )
   ENDIF
   DO WHILE .T.
      lReused := ! lFresh .AND. ( oConn := ::Acquire( cKey ) ) != NIL
      IF lReused .AND. ( AWAIT oConn:IsStaleAsync() )
         oConn:Close()
         LOOP
      ENDIF
      IF ! lReused
         oConn := AWAIT ::ConnectAsync( aUrl, oToken )
      ENDIF
      aConn[ 1 ] := oConn
      oReader := oConn:Reader()
      IF ( AWAIT oConn:Stream():SendAsync( cText, oToken ) ) != Len( cText )
         oConn:Close()
         IF lReused .AND. lRetry
            lFresh := .T.
            LOOP
         ENDIF
         RETURN s_oUtil:Fail( HTTP_ECLOSED, "the request could not be sent", "HTTPCLIENT:SEND" )
      ENDIF
      DO WHILE .T. // interim responses (100 Continue, 103) before the final one
         xHead := AWAIT oReader:ReadHeadAsync( RESPONSE_HEAD_MOST, RESPONSE_HEAD_MOST, oToken )
         IF ValType( xHead ) != "C"
            EXIT
         ENDIF
         aLines := xHead:Split( CRLF )
         aStatus := aLines[ 1 ]:Split( " " )
         IF Len( aStatus ) < 2 .OR. ! Left( aStatus[ 1 ], 7 ) == "HTTP/1." .OR. Len( aStatus[ 2 ] ) != 3 .OR. ;
            ( nStatus := Val( aStatus[ 2 ] ) ) < 100
            oConn:Close()
            RETURN s_oUtil:Fail( HTTP_EPROTOCOL, "not an HTTP/1.x response: " + Left( aLines[ 1 ], 80 ), ;
                                 "HTTPCLIENT:SEND" )
         ENDIF
         IF ! s_oUtil:IsInterim( nStatus )
            EXIT
         ENDIF
      ENDDO
      IF xHead == NIL .AND. lReused .AND. lRetry .AND. ! oReader:TimedOut() .AND. oReader:Pending() == 0
         oConn:Close()
         lFresh := .T.
         LOOP
      ENDIF
      EXIT
   ENDDO
   IF ValType( xHead ) != "C"
      oConn:Close()
      RETURN s_oUtil:Fail( IIF( xHead == NIL, HTTP_ECLOSED, HTTP_EPROTOCOL ), ;
                           IIF( xHead == NIL, "the connection ended before the response", ;
                                IIF( xHead == 400, "empty lines in place of a response", ;
                                     "a response head too large" ) ), ;
                           "HTTPCLIENT:SEND" )
   ENDIF
   cVersion := aStatus[ 1 ]
   IF ValType( xFields := oReader:ParseFields( aLines, 2, RESPONSE_FIELDS_MOST ) ) == "N"
      oConn:Close()
      RETURN s_oUtil:Fail( HTTP_EPROTOCOL, "a response field that is no field", "HTTPCLIENT:SEND" )
   ENDIF
   IF cMethod == "HEAD" .OR. s_oUtil:HasNoBody( nStatus )
      oBody := HttpBody():New( oReader, 0 )
   ELSEIF ( oBody := HttpBody():FromFields( oReader, xFields[ 1 ], .T. ) ) == NIL
      oConn:Close()
      RETURN s_oUtil:Fail( HTTP_EPROTOCOL, "a response body framed wrongly", "HTTPCLIENT:SEND" )
   ENDIF
   IF ( cBodyIn := AWAIT oBody:ReadAllAsync( ::MaxResponseSize, oToken ) ) == NIL
      oConn:Close()
      RETURN s_oUtil:Fail( IIF( oBody:Failure() == 413, HTTP_ETOOLARGE, HTTP_ECLOSED ), ;
                           IIF( oBody:Failure() == 413, "a response body past MaxResponseSize", ;
                                "the connection ended before the response's body" ), "HTTPCLIENT:SEND" )
   ENDIF
   // The connection is kept for the next request when both sides keep it and the body had a length of its own.
   lKeep := cVersion == "HTTP/1.1" .AND. ::Version == "HTTP/1.1" .AND. ( oBody:Length() >= 0 .OR. oBody:IsChunked() ;
            .OR. oBody:IsEmpty() ) .AND. nStatus != 101
   IF AScan( s_oUtil:Tokens( HGetDef( xFields[ 2 ], "Connection", "" ) ), "close" ) > 0
      lKeep := .F.
   ENDIF
   IF lKeep .AND. oReader:Pending() == 0
      ::Release( cKey, oConn )
   ELSE
      oConn:Close()
   ENDIF
RETURN HttpResponseMessage():New( cVersion, nStatus, SubStr( aLines[ 1 ], Len( cVersion ) + 6 ), xFields[ 1 ], ;
                                  xFields[ 2 ], cBodyIn )

// A new connection; its socket is closed when connecting fails or is canceled.
ASYNC METHOD ConnectAsync( aUrl, oToken ) CLASS HttpClient
   LOCAL oSocket := Socket():New(), oStream, lConnected, oErr, oLimit, lLate := .F.
   IF aUrl[ U_SCHEME ] == "https" .AND. ::bHttps == NIL
      RETURN s_oUtil:Fail( HTTP_ESCHEME, "https needs UseHttps()", "HTTPCLIENT:SEND" )
   ENDIF
   TRY
      lConnected := AWAIT oSocket:ConnectAsync( aUrl[ U_HOST ], aUrl[ U_PORT ], oToken )
      IF lConnected
         oSocket:SetOption( SOCKET_NODELAY, .T. )
         oStream := oSocket
         IF aUrl[ U_SCHEME ] == "https" // the request's token (its Timeout) ends the hook: the socket closed
            oLimit := CancellationTokenSource( oToken )
            oLimit:Token:Register( {|| oSocket:Close() } )
            oStream := AWAIT Eval( ::bHttps, oSocket, aUrl[ U_HOST ], oLimit:Token )
            lLate := oLimit:IsCancellationRequested
            oLimit:Dispose()
         ENDIF
      ENDIF
   CATCH oErr
      oSocket:Close()
      IF oLimit != NIL
         oLimit:Dispose()
      ENDIF
      RETURN s_oUtil:Raise( oErr )
   END
   IF lLate
      IF oStream != NIL
         oStream:Close()
      ENDIF
      oToken:ThrowIfCancellationRequested()
   ENDIF
   IF ! lConnected
      oSocket:Close()
      RETURN s_oUtil:Fail( HTTP_ECONNECT, "cannot connect to " + aUrl[ U_AUTHORITY ] + ": " + oSocket:ErrorText(), ;
                           "HTTPCLIENT:SEND" )
   ELSEIF oStream == NIL
      oSocket:Close()
      RETURN s_oUtil:Fail( HTTP_ECONNECT, "no secure stream to " + aUrl[ U_AUTHORITY ], "HTTPCLIENT:SEND" )
   ENDIF
RETURN HttpClientConnection():New( oStream )

METHOD Acquire( cKey ) CLASS HttpClient
   LOCAL aIdle, oConn
   SYNCHRONIZED ::oLock
      IF ( aIdle := HGetDef( ::hPool, cKey, NIL ) ) != NIL .AND. Len( aIdle ) > 0
         oConn := ATail( aIdle )
         ASize( aIdle, Len( aIdle ) - 1 )
      ENDIF
   END
RETURN oConn

METHOD Release( cKey, oConn ) CLASS HttpClient
   LOCAL lKept := .F.
   SYNCHRONIZED ::oLock
      IF ! cKey $ ::hPool
         ::hPool[ cKey ] := {}
      ENDIF
      IF Len( ::hPool[ cKey ] ) < ::PoolSize
         AAdd( ::hPool[ cKey ], oConn )
         lKept := .T.
      ENDIF
   END
   IF ! lKept
      oConn:Close()
   ENDIF
RETURN NIL

METHOD IdleConnections( cKey ) CLASS HttpClient
   LOCAL nCount := 0, aIdle
   SYNCHRONIZED ::oLock
      IF cKey == NIL
         FOR EACH aIdle IN ::hPool
            nCount += Len( aIdle )
         NEXT
      ELSE
         nCount := Len( HGetDef( ::hPool, cKey, {} ) )
      ENDIF
   END
RETURN nCount

METHOD Close() CLASS HttpClient
   LOCAL aAll := {}, aIdle, oConn
   SYNCHRONIZED ::oLock
      FOR EACH aIdle IN ::hPool
         FOR EACH oConn IN aIdle
            AAdd( aAll, oConn )
         NEXT
      NEXT
      ::hPool := { => }
   END
   AEval( aAll, {| o | o:Close() } )
RETURN NIL

// The request line, Host, the defaults, the request's fields, Content-Length (of a body, or 0 for a method that
// carries one), Connection: close for HTTP/1.0, the body; NIL when a field cannot be sent (HttpUtility:FieldsText()).
// lCrossed: a redirect went to another origin, the credentials stay out.
METHOD RequestText( aUrl, cMethod, cBody, aHeaders, lCrossed ) CLASS HttpClient
   LOCAL cFields, cName, a, aAll := {}, lAgent := .F., lAccept := .F.
   FOR EACH a IN aHeaders
      AAdd( aAll, a )
   NEXT
   FOR EACH a IN ::aDefaults
      IF s_oUtil:FieldValue( aHeaders, a[ 1 ] ) == NIL
         AAdd( aAll, a )
      ENDIF
   NEXT
   FOR EACH cName IN { "Host", "Content-Length", "Transfer-Encoding", "Connection" }
      s_oUtil:RemoveField( aAll, cName )
   NEXT
   IF lCrossed
      FOR EACH cName IN { "Authorization", "Proxy-Authorization", "Cookie" }
         s_oUtil:RemoveField( aAll, cName )
      NEXT
   ENDIF
   AIns( ASize( aAll, Len( aAll ) + 1 ), 1 )
   aAll[ 1 ] := { "Host", aUrl[ U_AUTHORITY ] }
   FOR EACH a IN aAll
      lAgent := lAgent .OR. Lower( a[ 1 ] ) == "user-agent"
      lAccept := lAccept .OR. Lower( a[ 1 ] ) == "accept"
   NEXT
   IF ! lAgent .AND. ! Empty( ::UserAgent )
      AAdd( aAll, { "User-Agent", ::UserAgent } )
   ENDIF
   IF ! lAccept
      AAdd( aAll, { "Accept", "*/*" } )
   ENDIF
   IF cBody != NIL .OR. AScan( { "POST", "PUT", "PATCH" }, cMethod ) > 0
      AAdd( aAll, { "Content-Length", LTrim( Str( IIF( cBody == NIL, 0, Len( cBody ) ) ) ) } )
   ENDIF
   IF ::Version == "HTTP/1.0"
      AAdd( aAll, { "Connection", "close" } )
   ENDIF
   IF ( cFields := s_oUtil:FieldsText( aAll ) ) == NIL
      RETURN NIL
   ENDIF
RETURN cMethod + " " + aUrl[ U_TARGET ] + " " + ::Version + CRLF + cFields + CRLF + IIF( cBody == NIL, "", cBody )

// scheme://[user@]host[:port][/path][?query][#fragment] as { scheme, host, port, path and query, authority }; NIL for
// a URL that is not one (another scheme, no host, a port that is no number, a blank or a control character).
METHOD ParseUrl( cUrl ) CLASS HttpClient
   LOCAL nAt, cScheme, cRest, cAuthority, cTarget, cHost, nPort, aAuthority
   IF ValType( cUrl ) != "C" .OR. ! s_oUtil:IsVisible( cUrl ) .OR. ( nAt := At( "://", cUrl ) ) == 0
      RETURN NIL
   ENDIF
   cScheme := Lower( Left( cUrl, nAt - 1 ) )
   IF ! ( cScheme == "http" .OR. cScheme == "https" )
      RETURN NIL
   ENDIF
   cRest := SubStr( cUrl, nAt + 3 )
   IF ( nAt := At( "#", cRest ) ) > 0
      cRest := Left( cRest, nAt - 1 )
   ENDIF
   nAt := At( "/", cRest )
   IF ( nAt == 0 .OR. At( "?", cRest ) > 0 .AND. At( "?", cRest ) < nAt )
      nAt := At( "?", cRest )
   ENDIF
   cAuthority := IIF( nAt == 0, cRest, Left( cRest, nAt - 1 ) )
   cTarget := IIF( nAt == 0, "/", SubStr( cRest, nAt ) )
   IF Left( cTarget, 1 ) == "?"
      cTarget := "/" + cTarget
   ENDIF
   IF ( nAt := RAt( "@", cAuthority ) ) > 0
      cAuthority := SubStr( cAuthority, nAt + 1 )
   ENDIF
   IF ( aAuthority := s_oUtil:ParseAuthority( cAuthority ) ) == NIL .OR. ( cHost := aAuthority[ 1 ] ) == "" .OR. ;
      aAuthority[ 2 ] == 0
      RETURN NIL
   ENDIF
   nPort := IIF( aAuthority[ 2 ] == NIL, s_oUtil:DefaultPort( cScheme ), aAuthority[ 2 ] )
   cAuthority := IIF( ":" $ cHost, "[" + cHost + "]", cHost ) + ;
                 IIF( nPort == s_oUtil:DefaultPort( cScheme ), "", ":" + LTrim( Str( nPort ) ) )
RETURN { cScheme, cHost, nPort, cTarget, cAuthority }

// A Location against the URL it answered: a whole URL (a scheme, then ":"), one without its scheme (//host/...), a
// path, a query (the base's path with it), or a path from the base's folder.
METHOD Resolve( aBase, cLocation ) CLASS HttpClient
   LOCAL cOrigin := aBase[ U_SCHEME ] + "://" + aBase[ U_AUTHORITY ], cPath, nAt
   IF IsScheme( Left( cLocation, At( ":", cLocation ) - 1 ) )
      RETURN cLocation
   ELSEIF Left( cLocation, 2 ) == "//"
      RETURN aBase[ U_SCHEME ] + ":" + cLocation
   ELSEIF Left( cLocation, 1 ) == "/"
      RETURN cOrigin + cLocation
   ENDIF
   cPath := aBase[ U_TARGET ]
   IF ( nAt := At( "?", cPath ) ) > 0
      cPath := Left( cPath, nAt - 1 )
   ENDIF
   IF Left( cLocation, 1 ) == "?"
      RETURN cOrigin + cPath + cLocation
   ENDIF
RETURN cOrigin + Left( cPath, RAt( "/", cPath ) ) + cLocation

// A request HttpClient sends.
CLASS HttpRequestMessage
   EXPORTED:
   // xBody: a string as it is (text/plain; charset=utf-8 unless cContentType), NIL none, another value as JSON.
   METHOD New( cMethod, cUrl, xBody, cContentType )
   METHOD Method() INLINE ::cMethod
   METHOD Url() INLINE ::cUrl
   METHOD Body() INLINE ::cBody
   METHOD Headers() INLINE ::aHeaders
   // Replaces a field (Self); adds one more value (Self).
   METHOD SetHeader( cName, cValue )
   METHOD AddHeader( cName, cValue ) INLINE AAdd( ::aHeaders, { cName, cValue } ), Self
   HIDDEN:
   VAR cMethod
   VAR cUrl
   VAR cBody
   VAR aHeaders INIT {}
ENDCLASS

METHOD New( cMethod, cUrl, xBody, cContentType ) CLASS HttpRequestMessage
   ::cMethod := cMethod
   ::cUrl := cUrl
   IF xBody != NIL
      IF ValType( xBody ) == "C"
         ::cBody := xBody
         ::SetHeader( "Content-Type", IIF( cContentType == NIL, TEXT_TYPE, cContentType ) )
      ELSE
         ::cBody := s_oJson:Encode( xBody )
         ::SetHeader( "Content-Type", IIF( cContentType == NIL, JSON_TYPE, cContentType ) )
      ENDIF
   ENDIF
RETURN Self

METHOD SetHeader( cName, cValue ) CLASS HttpRequestMessage
   s_oUtil:RemoveField( ::aHeaders, cName )
   AAdd( ::aHeaders, { cName, cValue } )
RETURN Self

// A response HttpClient received.
CLASS HttpResponseMessage
   EXPORTED:
   METHOD New( cVersion, nStatus, cReason, aHeaders, hFirst, cBody )
   METHOD Version() INLINE ::cVersion
   METHOD StatusCode() INLINE ::nStatus
   METHOD Reason() INLINE ::cReason
   METHOD IsSuccess() INLINE ::nStatus >= 200 .AND. ::nStatus <= 299
   // The fields as { cName, cValue } in order; a field's first value (its name in any letter case; NIL: missing).
   METHOD Headers() INLINE ::aHeaders
   METHOD Header( cName ) INLINE HGetDef( ::hFirst, cName, NIL )
   // The Set-Cookie fields' values.
   METHOD Cookies()
   // The body: its bytes, the same as text, its JSON's value (of xTarget's type when it is given, HttpJson:Decode();
   // an error for text that is no JSON or does not fit).
   METHOD Body() INLINE ::cBody
   METHOD Text() INLINE ::cBody
   METHOD Json( xTarget ) INLINE s_oJson:Decode( ::cBody, xTarget )
   // The URL that answered (the last one, after redirects).
   METHOD Url() INLINE ::cUrl
   METHOD SetUrl( cUrl ) INLINE ::cUrl := cUrl, Self
   HIDDEN:
   VAR cVersion
   VAR nStatus
   VAR cReason
   VAR aHeaders
   VAR hFirst
   VAR cBody
   VAR cUrl
ENDCLASS

METHOD New( cVersion, nStatus, cReason, aHeaders, hFirst, cBody ) CLASS HttpResponseMessage
   ::cVersion := cVersion
   ::nStatus := nStatus
   ::cReason := cReason
   ::aHeaders := aHeaders
   ::hFirst := hFirst
   ::cBody := cBody
RETURN Self

METHOD Cookies() CLASS HttpResponseMessage
   LOCAL aOut := {}, a
   FOR EACH a IN ::aHeaders
      IF Lower( a[ 1 ] ) == "set-cookie"
         AAdd( aOut, a[ 2 ] )
      ENDIF
   NEXT
RETURN aOut

// A connection of the client's: its stream and what was received past the last response.
CLASS HttpClientConnection
   EXPORTED:
   METHOD New( oStream ) INLINE ::oStream := oStream, ::oReader := HttpReader():New( oStream ), Self
   METHOD Stream() INLINE ::oStream
   METHOD Reader() INLINE ::oReader
   METHOD Close() INLINE ::oStream:Close(), NIL
   // Whether the server ended the connection (or sent bytes no request asked for) while it waited in the pool.
   ASYNC METHOD IsStaleAsync()
   HIDDEN:
   VAR oStream
   VAR oReader
ENDCLASS

// A receive that can end at once ends in the call (the stream contract's): one that would wait is canceled, which
// cancels a native receive's task (a Socket's) and fails an ASYNC method's that awaited it (a TlsStream's, which
// read the records it had first: TLS 1.3's tickets). Either is a connection that still waits.
ASYNC METHOD IsStaleAsync() CLASS HttpClientConnection
   LOCAL oStop := CancellationTokenSource(), oTask, lCanceled := .F.
   oTask := ::oStream:ReceiveAsync( 1, oStop:Token )
   IF ! oTask:IsCompleted
      oStop:Cancel()
      lCanceled := .T.
   ENDIF
   AWAIT TaskWhenAny( { oTask } )
   oStop:Dispose()
RETURN ! ( oTask:IsCanceled .OR. lCanceled .AND. oTask:IsFailed )

// A URL's scheme (RFC 3986 3.1): a letter, then letters, digits, "+", "-" and ".".
STATIC FUNCTION IsScheme( cText )
   LOCAL i, c
   IF cText == "" .OR. ! ( IsAlpha( Left( cText, 1 ) ) .AND. Asc( cText ) < 128 )
      RETURN .F.
   ENDIF
   FOR i := 2 TO Len( cText )
      c := SubStr( cText, i, 1 )
      IF ! ( Asc( c ) < 128 .AND. ( IsAlpha( c ) .OR. IsDigit( c ) ) .OR. c $ "+-." )
         RETURN .F.
      ENDIF
   NEXT
RETURN .T.

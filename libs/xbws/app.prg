// The web server (docs/libraries.md#xbws): WebApplication holds the routes and the middleware, listens on its URLs,
// serves each connection as one task (HttpConnection, or the handler of another protocol), and answers each request
// of any transport through HandleAsync( oExchange ). RouteGroup maps routes under a prefix with middleware of its own;
// WebServerOptions holds the limits.
#include "error.ch"
#include "socket.ch"
#include "xbws.ch"

// A server's state, changed under its lock alone: a start or a stop claims it first, so two never mix.
#define SERVER_STOPPED  0
#define SERVER_STARTING 1
#define SERVER_RUNNING  2
#define SERVER_STOPPING 3 // StopAsync() under way: Start() refuses

STATIC s_oUtil

INIT PROCEDURE WebApplicationInit()
   s_oUtil := HttpUtility()
RETURN

// The limits and settings of a server, in bytes and milliseconds; change them before the server starts.
CLASS WebServerOptions
   EXPORTED:
   VAR MaxRequestLineSize INIT DEFAULT_MAX_REQUEST_LINE  // past it: 414
   VAR MaxHeaderSize INIT DEFAULT_MAX_HEADER_SIZE        // the whole head; past it: 431
   VAR MaxHeaderCount INIT DEFAULT_MAX_HEADER_COUNT      // past it: 431
   VAR MaxBodySize INIT DEFAULT_MAX_BODY_SIZE            // past it: 413
   VAR KeepAliveTimeout INIT DEFAULT_KEEPALIVE_TIMEOUT   // an idle connection's wait for its next request
   VAR HeaderTimeout INIT DEFAULT_HEADER_TIMEOUT         // a head's time from its first byte (and a new connection's
                                                         // wait for it); past it: 408
   VAR BodyTimeout INIT DEFAULT_BODY_TIMEOUT             // each wait for a body's bytes; past it: 408
   VAR WriteTimeout INIT DEFAULT_WRITE_TIMEOUT           // each send's; past it the connection ends
   VAR MinDataRate INIT DEFAULT_MIN_DATA_RATE            // bytes a second a body's reads and a connection's sends
                                                         // keep up on average after the grace (0: no rate)
   VAR MinDataRateGrace INIT DEFAULT_MIN_RATE_GRACE      // the time the rate is not asked for
   VAR MaxConnections INIT DEFAULT_MAX_CONNECTIONS       // past it a new connection is closed when accepted
   VAR HandshakeTimeout INIT DEFAULT_HANDSHAKE_TIMEOUT   // UseHttps()'s stream's making; past it the connection ends
   VAR ShutdownTimeout INIT DEFAULT_SHUTDOWN_TIMEOUT     // Stop()'s wait for the requests under way
   VAR ServerName INIT DEFAULT_SERVER_NAME               // the Server field ("": none)
   VAR Development INIT .F.                              // a 500's body tells the error
   VAR Backlog INIT DEFAULT_BACKLOG                      // a listener's queue of connections not accepted yet
ENDCLASS

CLASS WebApplication
   EXPORTED:
   METHOD New( oOptions )
   METHOD Options() INLINE ::oOptions
   METHOD Services() INLINE ::hServices
   // Middleware, run in the order added for every request (a block or function reference evaluated with ( oCtx,
   // oNext ), or an object answering Invoke( oCtx, oNext )): Self.
   METHOD Use( xMiddleware )
   // A route for methods ("GET", "GET,POST", "*" or "": any), a pattern and a handler: its RouteEndpoint.
   METHOD Map( cMethods, cPattern, xHandler )
   METHOD Get( cPattern, xHandler ) INLINE ::Map( "GET", cPattern, xHandler )
   METHOD Post( cPattern, xHandler ) INLINE ::Map( "POST", cPattern, xHandler )
   METHOD Put( cPattern, xHandler ) INLINE ::Map( "PUT", cPattern, xHandler )
   METHOD Delete( cPattern, xHandler ) INLINE ::Map( "DELETE", cPattern, xHandler )
   METHOD Patch( cPattern, xHandler ) INLINE ::Map( "PATCH", cPattern, xHandler )
   // Routes under a prefix, with middleware of their own: a RouteGroup.
   METHOD Group( cPrefix ) INLINE RouteGroup():New( Self, NIL, cPrefix )
   METHOD Router() INLINE ::oRouter
   // The stream of an accepted connection of an https:// URL: bWrap evaluated with ( oSocket, oApp, oToken ) gives it
   // (or a task of it; NIL: the connection is closed), a stream that follows the stream contract (a TLS stream); oToken
   // is canceled at HandshakeTimeout or a stop, the socket closed then. Self.
   METHOD UseHttps( bWrap ) INLINE ::bHttps := bWrap, Self
   // Another protocol of the connections: bServe evaluated with ( oStream, cAlreadyRead, oApp ) gives the task of the
   // connection's life. "h2": a TLS stream whose NegotiatedProtocol() is "h2", and a cleartext connection that starts
   // with HTTP/2's preface. Self.
   METHOD AddProtocol( cName, bServe ) INLINE ::hProtocols[ cName ] := bServe, Self
   METHOD Protocol( cName ) INLINE HGetDef( ::hProtocols, cName, NIL )
   // Whether cName, a protocol ALPN chose that no AddProtocol() serves, is refused for the first time: each of its
   // connections is closed, the error reported once.
   METHOD FirstRefusal( cName )
   // The report of an error no handler took (a 500): bReport evaluated with ( oError, oCtx ); by default a line on
   // the standard error. Self.
   METHOD OnError( bReport ) INLINE ::bOnError := bReport, Self
   METHOD ReportError( oError, oCtx )
   // Listens on the URLs (a string or an array: "http://127.0.0.1:8080", "http://*:80", "https://[::1]:0"; port 0:
   // one the system picks) and accepts connections in the background: .T., or .F. when one cannot listen (ErrorText()).
   METHOD Start( xUrls )
   // Starts, then a task that ends when the server has stopped; Run() waits for it.
   ASYNC METHOD RunAsync( xUrls )
   METHOD Run( xUrls ) INLINE ( ::RunAsync( xUrls ) ):Result
   // Stops: no new connection, idle ones closed, the requests under way given nTimeout ms (ShutdownTimeout) to end,
   // then the others aborted. A task of .T. when all ended in time (or the server was not running), .F. when some
   // were aborted or a Start() on another flow is under way. A stop while another runs brings the end of the wait
   // forward to its own nTimeout when that is earlier (never later), waits for the server to stop and gives the same
   // result. Stop() waits for the task.
   ASYNC METHOD StopAsync( nTimeout )
   METHOD Stop( nTimeout ) INLINE ( ::StopAsync( nTimeout ) ):Result
   // The addresses listened on: { { cScheme, cHost, nPort }, ... }; Port() the first one's port.
   METHOD Addresses() INLINE AClone( ::aAddresses )
   METHOD Port() INLINE IIF( Empty( ::aAddresses ), 0, ::aAddresses[ 1 ][ 3 ] )
   METHOD ErrorText() INLINE ::cError
   METHOD IsRunning() INLINE ::nState == SERVER_RUNNING
   // The connections open now.
   METHOD Connections() INLINE ::oCount:Value
   // Canceled once Stop begins (a protocol's connections end their idle waits), and once it aborts.
   METHOD StoppingToken() INLINE ::oStopping:Token
   METHOD AbortToken() INLINE ::oAbort:Token
   // Answers one request of any transport: the body read, the route found, the middleware and the handler run, the
   // result written through the exchange (docs/libraries.md#exchanges). A task.
   ASYNC METHOD HandleAsync( oExchange )
   // The terminal of the middleware chain: the endpoint (its groups' middleware, its handler), or 404 / 405.
   METHOD Dispatch( oCtx )
   // The fields every response carries: Date, and Server unless the option is empty.
   METHOD StandardHeaders()
   METHOD Register( oConn )
   METHOD Unregister( oConn )
   HIDDEN:
   VAR oOptions
   VAR hServices
   VAR aMiddleware INIT {}
   VAR oRouter
   VAR oFirst
   VAR bHttps
   VAR hProtocols
   VAR bOnError
   VAR aListeners INIT {}
   VAR aAddresses INIT {}
   VAR aAccepting INIT {}
   VAR cError INIT ""
   VAR nState INIT SERVER_STOPPED
   VAR oStopping
   VAR oAbort
   VAR oDone            // TaskCompletionSource: the server has stopped
   VAR nStopEnd         // ElapsedMs() at which a stop under way aborts the connections left (under the lock)
   VAR hRefused         // the protocols FirstRefusal() was asked about
   VAR hConnections
   VAR oLock
   VAR oCount
   VAR oIds
   METHOD BuildChains()
   METHOD StopEnd()
   METHOD Listen( cUrl )
   ASYNC METHOD AcceptAsync( oListener, cScheme )
   ASYNC METHOD ConnectionAsync( oSocket, cScheme )
   ASYNC METHOD HandshakeAsync( oSocket )
   ASYNC METHOD ApplyAsync( oCtx, xResult )
   ASYNC METHOD FailAsync( oCtx, nStatus, cText )
ENDCLASS

METHOD New( oOptions ) CLASS WebApplication
   ::oOptions := IIF( oOptions == NIL, WebServerOptions(), oOptions )
   ::hServices := { => }
   ::hProtocols := { => }
   ::hRefused := { => }
   ::oRouter := Router():New()
   ::hConnections := { => }
   ::oLock := Mutex()
   ::oCount := AtomicInt()
   ::oIds := AtomicInt()
   ::oStopping := CancellationTokenSource()
   ::oAbort := CancellationTokenSource()
RETURN Self

METHOD Use( xMiddleware ) CLASS WebApplication
   AAdd( ::aMiddleware, xMiddleware )
RETURN Self

METHOD Map( cMethods, cPattern, xHandler ) CLASS WebApplication
RETURN ::oRouter:Add( cMethods, cPattern, xHandler, NIL )

// The chains: the application's middleware before the routes, each endpoint's groups' middleware before its handler.
METHOD BuildChains() CLASS WebApplication
   LOCAL oEndpoint
   ::oFirst := NextMiddleware():Chain( ::aMiddleware, Self )
   FOR EACH oEndpoint IN ::oRouter:Endpoints()
      oEndpoint:PrepareChain( IIF( oEndpoint:ParentGroup() == NIL, {}, oEndpoint:ParentGroup():Middleware() ) )
   NEXT
RETURN NIL

METHOD Start( xUrls ) CLASS WebApplication
   LOCAL cUrl, nWas
   SYNCHRONIZED ::oLock
      IF ( nWas := ::nState ) == SERVER_STOPPED
         ::nState := SERVER_STARTING
      ENDIF
   END
   IF nWas != SERVER_STOPPED
      ::cError := IIF( nWas == SERVER_STOPPING, "the server is stopping", "the server is running already" )
      RETURN .F.
   ENDIF
   IF ::oStopping:IsCancellationRequested // stopped before: a new start begins afresh
      ::oStopping := CancellationTokenSource()
      ::oAbort := CancellationTokenSource()
   ENDIF
   ::BuildChains()
   ::aListeners := {}
   ::aAddresses := {}
   ::aAccepting := {}
   ::cError := ""
   FOR EACH cUrl IN IIF( ValType( xUrls ) == "A", xUrls, { IIF( Empty( xUrls ), "http://127.0.0.1:8080", xUrls ) } )
      IF ! ::Listen( cUrl )
         AEval( ::aListeners, {| a | a[ 1 ]:Close() } )
         ::aListeners := {}
         ::aAddresses := {}
         SYNCHRONIZED ::oLock
            ::nState := SERVER_STOPPED
         END
         RETURN .F.
      ENDIF
   NEXT
   ::oDone := TaskCompletionSource()
   // The accepts start outside the lock (a connection that comes at once registers under it), before the state says
   // running: a stop sees them all.
   AEval( ::aListeners, {| a | AAdd( ::aAccepting, ::AcceptAsync( a[ 1 ], a[ 2 ] ) ) } )
   SYNCHRONIZED ::oLock
      ::nState := SERVER_RUNNING
   END
RETURN .T.

// scheme://host[:port][/]: host "*", "+" or "" any IPv4 address, "[::]" any IPv6 one, a bracketed IPv6 address, a
// name or an IPv4 address (HttpUtility:ParseAuthority()); the scheme's port by default.
METHOD Listen( cUrl ) CLASS WebApplication
   LOCAL cScheme, cRest, cHost, nPort, nAt, oSocket, nFamily := SOCKET_ANY, aLocal, aAuthority
   IF ValType( cUrl ) != "C" .OR. ( nAt := At( "://", cUrl ) ) == 0
      ::cError := "not a URL: " + IIF( ValType( cUrl ) == "C", cUrl, ValType( cUrl ) )
      RETURN .F.
   ENDIF
   cScheme := Lower( Left( cUrl, nAt - 1 ) )
   cRest := SubStr( cUrl, nAt + 3 )
   IF Right( cRest, 1 ) == "/"
      cRest := Left( cRest, Len( cRest ) - 1 )
   ENDIF
   IF ! ( cScheme == "http" .OR. cScheme == "https" )
      ::cError := "a scheme not served: " + cUrl
      RETURN .F.
   ENDIF
   IF cScheme == "https" .AND. ::bHttps == NIL
      ::cError := "https needs UseHttps(): " + cUrl
      RETURN .F.
   ENDIF
   IF ( aAuthority := s_oUtil:ParseAuthority( cRest ) ) == NIL
      ::cError := "not a URL: " + cUrl
      RETURN .F.
   ENDIF
   cHost := aAuthority[ 1 ]
   nPort := IIF( aAuthority[ 2 ] == NIL, s_oUtil:DefaultPort( cScheme ), aAuthority[ 2 ] )
   IF ":" $ cHost
      nFamily := SOCKET_IPV6
      IF cHost == "::"
         cHost := ""
      ENDIF
   ELSEIF cHost == "*" .OR. cHost == "+" .OR. cHost == "0.0.0.0" .OR. cHost == ""
      cHost := ""
      nFamily := SOCKET_IPV4
   ENDIF
   oSocket := Socket():New( nFamily )
   IF ! oSocket:Listen( cHost, nPort, ::oOptions:Backlog )
      ::cError := "cannot listen on " + cUrl + ": " + oSocket:ErrorText()
      oSocket:Close()
      RETURN .F.
   ENDIF
   aLocal := oSocket:LocalAddress()
   AAdd( ::aListeners, { oSocket, cScheme } )
   AAdd( ::aAddresses, { cScheme, aLocal[ 1 ], aLocal[ 2 ] } )
RETURN .T.

ASYNC METHOD RunAsync( xUrls ) CLASS WebApplication
   IF ! ::IsRunning() .AND. ! ::Start( xUrls )
      RETURN .F.
   ENDIF
   AWAIT ::oDone:Task
RETURN .T.

// Accepts until the server stops (the token) or the listener closes; a failed accept (no descriptors left, a
// connection gone before it was taken) waits a moment and goes on. A connection past MaxConnections is closed at
// once.
ASYNC METHOD AcceptAsync( oListener, cScheme ) CLASS WebApplication
   LOCAL oSocket, oErr, oToken := ::oStopping:Token
   DO WHILE ! oToken:IsCancellationRequested
      TRY
         oSocket := AWAIT oListener:AcceptAsync( oToken )
      CATCH oErr
         EXIT
      END
      IF oSocket == NIL
         IF ! oListener:IsOpen()
            EXIT
         ENDIF
         TRY
            AWAIT TaskDelay( 10, oToken )
         CATCH oErr
            EXIT
         END
         LOOP
      ENDIF
      IF ::oCount:Value >= ::oOptions:MaxConnections
         oSocket:Close()
         LOOP
      ENDIF
      oSocket:SetOption( SOCKET_NODELAY, .T. )
      ::ConnectionAsync( oSocket, cScheme )
   ENDDO
RETURN NIL

// A connection's life: its stream (UseHttps()'s for https), then HttpConnection's loop. Never fails: a failure ends
// the connection.
ASYNC METHOD ConnectionAsync( oSocket, cScheme ) CLASS WebApplication
   LOCAL oStream := oSocket, oErr, oConn
   TRY
      IF cScheme == "https"
         oStream := AWAIT ::HandshakeAsync( oSocket )
      ENDIF
      IF oStream == NIL
         oSocket:Close()
      ELSE
         oConn := HttpConnection():New( Self, oStream, cScheme )
         AWAIT oConn:RunAsync()
      ENDIF
   CATCH oErr
      oSocket:Close()
      ::ReportError( oErr, NIL )
   END
RETURN NIL

// UseHttps()'s stream of an accepted socket: counted among the connections while it is made, and given
// HandshakeTimeout; the server's stop ends it. Closing the socket ends a handshake that waits on it. NIL when it was
// not made in time.
ASYNC METHOD HandshakeAsync( oSocket ) CLASS WebApplication
   LOCAL oLimit := CancellationTokenSource( ::oStopping:Token ), oStream, lLate
   ::oCount:Add( 1 )
   TRY
      oLimit:CancelAfter( ::oOptions:HandshakeTimeout )
      oLimit:Token:Register( {|| oSocket:Close() } )
      oStream := AWAIT Eval( ::bHttps, oSocket, Self, oLimit:Token )
   FINALLY
      oLimit:Dispose()
      ::oCount:Add( -1 )
   END
   lLate := oLimit:IsCancellationRequested // the socket is closed, or about to be
   IF lLate .AND. oStream != NIL
      oStream:Close()
   ENDIF
RETURN IIF( lLate, NIL, oStream )

METHOD Register( oConn ) CLASS WebApplication
   LOCAL nId := ::oIds:Add( 1 )
   SYNCHRONIZED ::oLock
      ::hConnections[ nId ] := oConn
   END
   ::oCount:Add( 1 )
   IF ::oStopping:IsCancellationRequested
      oConn:Stop()
   ENDIF
RETURN nId

// Once per connection: when it ends, or when it is aborted (its handler may still run, on a closed stream).
METHOD Unregister( oConn ) CLASS WebApplication
   LOCAL lHad := .F.
   SYNCHRONIZED ::oLock
      IF oConn:Id() $ ::hConnections
         HDel( ::hConnections, oConn:Id() )
         lHad := .T.
      ENDIF
   END
   IF lHad
      ::oCount:Add( -1 )
   ENDIF
RETURN NIL

// The stop claims the state under the lock, then takes what it ends (the listeners, the sources, the task of the
// end, whose result is the stop's); Start() refuses until it ended, so a new start never mixes with it, and a stop
// meanwhile waits for it.
ASYNC METHOD StopAsync( nTimeout ) CLASS WebApplication
   LOCAL a, oConn, aConns, lInTime := .F., oStopping, oAbort, oDone, aListeners, aAccepting, nWas, nEnd
   IF ValType( nTimeout ) != "N"
      nTimeout := ::oOptions:ShutdownTimeout
   ENDIF
   nEnd := ElapsedMs() + nTimeout
   SYNCHRONIZED ::oLock
      IF ( nWas := ::nState ) == SERVER_RUNNING
         ::nState := SERVER_STOPPING
         ::nStopEnd := nEnd
      ELSEIF nWas == SERVER_STOPPING
         ::nStopEnd := Min( ::nStopEnd, nEnd )
      ENDIF
      oDone := ::oDone
   END
   IF nWas == SERVER_STOPPING // another stop runs: its end, and its result
      RETURN AWAIT oDone:Task
   ELSEIF nWas != SERVER_RUNNING
      RETURN nWas != SERVER_STARTING
   ENDIF
   oStopping := ::oStopping
   oAbort := ::oAbort
   aListeners := ::aListeners
   aAccepting := ::aAccepting
   TRY
      oStopping:Cancel()
      FOR EACH a IN aListeners
         a[ 1 ]:Close()
      NEXT
      AWAIT TaskWhenAll( aAccepting )
      SYNCHRONIZED ::oLock
         aConns := HValues( ::hConnections )
      END
      FOR EACH oConn IN aConns
         oConn:Stop()
      NEXT
      DO WHILE ::oCount:Value > 0 .AND. ElapsedMs() < ::StopEnd()
         AWAIT TaskDelay( 10 )
      ENDDO
      lInTime := ::oCount:Value == 0
      IF ! lInTime
         oAbort:Cancel()
         SYNCHRONIZED ::oLock
            aConns := HValues( ::hConnections )
         END
         FOR EACH oConn IN aConns
            oConn:Abort()
         NEXT
      ENDIF
   FINALLY
      SYNCHRONIZED ::oLock
         ::nState := SERVER_STOPPED
      END
      oDone:TrySetResult( lInTime )
   END
RETURN lInTime

// The end of the wait of the stop under way, which a later stop may bring forward.
METHOD StopEnd() CLASS WebApplication
   LOCAL nEnd
   SYNCHRONIZED ::oLock
      nEnd := ::nStopEnd
   END
RETURN nEnd

METHOD FirstRefusal( cName ) CLASS WebApplication
   LOCAL lFirst
   SYNCHRONIZED ::oLock
      lFirst := ! cName $ ::hRefused
      ::hRefused[ cName ] := .T.
   END
RETURN lFirst

// The body is read whole first (a Content-Length past MaxBodySize refused before any byte is read); then the route,
// the middleware chain, the handler; its result is written into the response, which is then completed. An error the
// handler did not take is a 500 (the HTTP error of a status that status) when nothing was sent yet; after the head
// went out the response is cut short (the transport ends the connection).
ASYNC METHOD HandleAsync( oExchange ) CLASS WebApplication
   LOCAL nLength := s_oUtil:LengthValue( oExchange:Header( "Content-Length" ) ), xBody := "", oReq, oResp, oCtx
   LOCAL nMax := ::oOptions:MaxBodySize, xRoute, xResult, oErr, nStatus := 0
   IF nLength != NIL .AND. nLength > nMax
      nStatus := 413
   ELSEIF ( xBody := AWAIT s_oUtil:ReadAllAsync( oExchange, nMax ) ) == NIL
      nStatus := IIF( ObjHasMethod( oExchange, "READFAILURE" ), oExchange:ReadFailure(), 400 )
   ELSEIF ValType( xBody ) == "N"
      nStatus := xBody
   ENDIF
   IF nStatus != 0
      xBody := ""
   ENDIF
   oReq := HttpRequest():New( oExchange, xBody )
   oResp := HttpResponse():New( oExchange, oReq, Self )
   oCtx := HttpContext():New( Self, oExchange, oReq, oResp )
   IF nStatus == 0 .AND. Left( oReq:RawPath(), 1 ) == "/" // OPTIONS *, the server's, has no route
      xRoute := ::oRouter:Match( oReq:Method(), oReq:RawPath() )
      IF ValType( xRoute ) == "N"
         nStatus := xRoute
      ELSEIF xRoute != NIL
         IF xRoute[ 1 ] == NIL
            oCtx:SetAllowed( xRoute[ 2 ] )
         ELSE
            oCtx:SetRoute( xRoute[ 1 ], xRoute[ 2 ] )
         ENDIF
      ENDIF
   ENDIF
   IF nStatus != 0
      AWAIT ::FailAsync( oCtx, nStatus )
      RETURN NIL
   ENDIF
   TRY
      xResult := AWAIT ::oFirst:Invoke( oCtx )
      AWAIT ::ApplyAsync( oCtx, xResult )
      AWAIT oResp:CompleteAsync() // a head the exchange refuses fails here, still in time for a 500
   CATCH oErr
      IF ValType( oErr ) == "O" .AND. oErr:ClassName() == "ERROR" .AND. oErr:subSystem == HTTP_SUBSYSTEM .AND. ;
         ValType( oErr:subCode ) == "N" .AND. oErr:subCode >= 400 .AND. oErr:subCode <= 599
         IF ! oResp:HasStarted()
            AWAIT ::FailAsync( oCtx, oErr:subCode, oErr:description )
            RETURN NIL
         ENDIF
      ELSE
         ::ReportError( oErr, oCtx )
         IF ! oResp:HasStarted()
            AWAIT ::FailAsync( oCtx, 500, IIF( ::oOptions:Development, ErrorText( oErr ), NIL ) )
            RETURN NIL
         ENDIF
      ENDIF
      RETURN NIL // the head went out: the transport ends the response short
   END
RETURN NIL

METHOD Dispatch( oCtx ) CLASS WebApplication
   IF oCtx:Endpoint() != NIL
      RETURN oCtx:Endpoint():Invoke( oCtx )
   ENDIF
   IF oCtx:Allowed() != NIL
      RETURN HttpResult():New( 405, s_oUtil:Reason( 405 ) ):WithHeader( "Allow", ArrayJoin( oCtx:Allowed(), ", " ) )
   ENDIF
   IF oCtx:Request():RawPath() == "*"
      RETURN HttpResult():New( 200 ) // OPTIONS *: the server answers, without a body
   ENDIF
RETURN HttpResult():New( 404, s_oUtil:Reason( 404 ) )

// The handler's result into the response: NIL leaves it as the handler made it; a string is text; an object that
// answers ExecuteAsync() writes it; another value is JSON.
ASYNC METHOD ApplyAsync( oCtx, xResult ) CLASS WebApplication
   IF xResult == NIL
      RETURN NIL
   ELSEIF ValType( xResult ) == "O" .AND. ObjHasMethod( xResult, "EXECUTEASYNC" )
      AWAIT xResult:ExecuteAsync( oCtx )
   ELSEIF ValType( xResult ) == "C"
      AWAIT HttpResult():New( oCtx:Response():StatusCode, xResult ):ExecuteAsync( oCtx )
   ELSE
      AWAIT HttpResult():New( oCtx:Response():StatusCode, xResult, NIL, .T. ):ExecuteAsync( oCtx )
   ENDIF
RETURN NIL

// A status's response in place of anything the handler made: its reason (or cText) as text.
ASYNC METHOD FailAsync( oCtx, nStatus, cText ) CLASS WebApplication
   LOCAL oResp := oCtx:Response()
   oResp:Clear()
   oResp:StatusCode := nStatus
   oResp:ContentType( TEXT_TYPE )
   oResp:Write( IIF( Empty( cText ), s_oUtil:Reason( nStatus ), cText ) )
   IF nStatus == 405 .AND. oCtx:Allowed() != NIL
      oResp:SetHeader( "Allow", ArrayJoin( oCtx:Allowed(), ", " ) )
   ENDIF
RETURN AWAIT oResp:CompleteAsync()

METHOD StandardHeaders() CLASS WebApplication
   IF Empty( ::oOptions:ServerName )
      RETURN { { "Date", s_oUtil:HttpDate() } }
   ENDIF
RETURN { { "Date", s_oUtil:HttpDate() }, { "Server", ::oOptions:ServerName } }

// Never fails: an OnError() block that fails is reported on the standard error with the error it was given, and the
// server goes on.
METHOD ReportError( oError, oCtx ) CLASS WebApplication
   LOCAL cWhere := "", oFailed
   IF ::bOnError != NIL
      TRY
         Eval( ::bOnError, oError, oCtx )
         RETURN NIL
      CATCH oFailed
         OutErr( "xbws: OnError failed: " + ErrorText( oFailed ) + Chr( 10 ) )
      END
   ENDIF
   IF oCtx != NIL
      cWhere := " in " + oCtx:Request():Method() + " " + oCtx:Request():RawTarget()
   ENDIF
   OutErr( "xbws: " + ErrorText( oError ) + cWhere + Chr( 10 ) )
RETURN NIL

// Routes under a prefix, with middleware of their own that runs, after the application's, for them alone (and for
// the routes of the groups made from it, after its own).
CLASS RouteGroup
   EXPORTED:
   METHOD New( oApp, oParent, cPrefix )
   METHOD Use( xMiddleware ) INLINE AAdd( ::aMiddleware, xMiddleware ), Self
   METHOD Map( cMethods, cPattern, xHandler )
   METHOD Get( cPattern, xHandler ) INLINE ::Map( "GET", cPattern, xHandler )
   METHOD Post( cPattern, xHandler ) INLINE ::Map( "POST", cPattern, xHandler )
   METHOD Put( cPattern, xHandler ) INLINE ::Map( "PUT", cPattern, xHandler )
   METHOD Delete( cPattern, xHandler ) INLINE ::Map( "DELETE", cPattern, xHandler )
   METHOD Patch( cPattern, xHandler ) INLINE ::Map( "PATCH", cPattern, xHandler )
   METHOD Group( cPrefix ) INLINE RouteGroup():New( ::oApp, Self, cPrefix )
   METHOD Prefix() INLINE ::cPrefix
   // The middleware of the group and of the groups it was made from, outermost first.
   METHOD Middleware()
   HIDDEN:
   VAR oApp
   VAR oParent
   VAR cPrefix
   VAR aMiddleware INIT {}
ENDCLASS

METHOD New( oApp, oParent, cPrefix ) CLASS RouteGroup
   ::oApp := oApp
   ::oParent := oParent
   IF Right( cPrefix, 1 ) == "/"
      cPrefix := Left( cPrefix, Len( cPrefix ) - 1 )
   ENDIF
   ::cPrefix := IIF( oParent == NIL, "", oParent:Prefix() ) + cPrefix
RETURN Self

METHOD Map( cMethods, cPattern, xHandler ) CLASS RouteGroup
RETURN ::oApp:Router():Add( cMethods, ::cPrefix + IIF( cPattern == "/", "", cPattern ), xHandler, Self )

METHOD Middleware() CLASS RouteGroup
   LOCAL aOut := IIF( ::oParent == NIL, {}, ::oParent:Middleware() ), x
   FOR EACH x IN ::aMiddleware
      AAdd( aOut, x )
   NEXT
RETURN aOut

STATIC FUNCTION ArrayJoin( aItems, cSeparator )
   LOCAL cOut := "", i
   FOR i := 1 TO Len( aItems )
      cOut += IIF( i == 1, "", cSeparator ) + aItems[ i ]
   NEXT
RETURN cOut

// An error as one line: SUBSYSTEM/code description (operation); a value Break() gave that is no Error object:
// BREAK and its class or its type. An Error's parts of another type than theirs count as empty.
STATIC FUNCTION ErrorText( oErr )
   IF ValType( oErr ) != "O"
      RETURN "BREAK " + ValType( oErr )
   ELSEIF ! oErr:ClassName() == "ERROR"
      RETURN "BREAK " + oErr:ClassName()
   ENDIF
RETURN TextOf( oErr:subSystem ) + "/" + IIF( ValType( oErr:subCode ) == "N", LTrim( Str( oErr:subCode ) ), "" ) + ;
       " " + TextOf( oErr:description ) + IIF( Empty( TextOf( oErr:operation ) ), "", " (" + oErr:operation + ")" )

STATIC FUNCTION TextOf( xValue )
RETURN IIF( ValType( xValue ) == "C", xValue, "" )

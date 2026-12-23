// HttpClient (docs/libraries.md#httpclient) against the web server on loopback, and against a server written by hand
// on a raw Socket for the responses xbws never writes (HTTP/1.0 bodies delimited by the connection's end, interim
// responses, malformed ones). Redirects (relative and absolute, 303 and 307, the limit), chunked and Content-Length
// bodies, the connections kept and reused (a kept one the server closed meanwhile), HTTP/1.0 requests, the time
// limit and the caller's token, the errors of a request that fails (requests that cannot be sent among them), the
// credentials dropped by a redirect to another origin, the https hooks of both sides with a stream that only follows
// the stream contract (and a redirect from https to http, not followed), the codes of the public http.ch.
#include "http.ch"
#include "socket.ch"

#define CR_LF ( Chr( 13 ) + Chr( 10 ) )

PROCEDURE Main()
   LOCAL oApp := WebApplication():New(), oClient := HttpClient():New(), cBase, nClosed, oTls
   oApp:Get( "/hello", {| oCtx | "hello " + oCtx:Request():Version() + " " + oCtx:Request():Header( "User-Agent" ) } )
   oApp:Get( "/port", {| oCtx | LTrim( Str( oCtx:Request():RemoteAddress()[ 2 ] ) ) } )
   oApp:Get( "/slowport", @SlowPort() )
   oApp:Get( "/r1", {|| Results():Redirect( "/r2" ) } )
   oApp:Get( "/r2", {| oCtx | Results():Redirect( "http://" + oCtx:Request():Host() + "/hello" ) } )
   oApp:Get( "/loop", {|| Results():Redirect( "/loop" ) } )
   oApp:Post( "/see-other", {|| Results():Status( 303 ):WithHeader( "Location", "/method" ) } )
   oApp:Post( "/temporary", {|| Results():Redirect( "/method", .F., .T. ) } )
   oApp:Map( "GET,POST", "/method", {| oCtx | oCtx:Request():Method() + " [" + oCtx:Request():Body() + "] " + ;
                                               IIF( oCtx:Request():ContentType() == NIL, "no type", "typed" ) } )
   oApp:Get( "/chunked", {|| Results():Stream( { "alpha,", "beta,", Replicate( "g", 70000 ) } ) } )
   oApp:Get( "/big", {|| Replicate( "b", 2000 ) } )
   oApp:Post( "/json", {| oCtx | { "got" => oCtx:Request():Json(), "type" => oCtx:Request():ContentType() } } )
   oApp:Get( "/slow", @Slow() )
   oApp:Get( "/head", {|| "body of GET" } )
   oApp:Get( "/auth", @Auth() )
   oApp:Get( "/near", {|| Results():Redirect( "/auth" ) } )
   oApp:Get( "/qloc", {| oCtx | IIF( oCtx:Request():QueryString() == "", Results():Redirect( "?step=2" ), ;
                                     "query " + oCtx:Request():QueryString() + " at " + oCtx:Request():Path() ) } )
   oApp:Get( "/q", {| oCtx | "q " + oCtx:Request():QueryString() } )
   oApp:Get( "/odd", {|| Results():Redirect( "/q?b=c://d" ) } )
   ? "start", oApp:Start( "http://127.0.0.1:0" )
   cBase := "http://127.0.0.1:" + LTrim( Str( oApp:Port() ) )
   oClient:SetDefaultHeader( "User-Agent", "tester" )
   ? "codes of http.ch:", HTTP_SUBSYSTEM, HTTP_ECONNECT, HTTP_EURL, HTTP_EREQUEST

   Requests( oClient, cBase )
   Methods( oClient, cBase )
   Redirects( oClient, cBase )
   Kept( oClient, cBase, oApp:Port() )
   Old( oClient, cBase )
   nClosed := Raw( oClient )
   Failures( oClient, cBase, nClosed )
   oTls := Https( cBase )
   ? "stop", oTls:Stop( 2000 ), oApp:Stop( 3000 ), oApp:Connections()
RETURN

STATIC PROCEDURE Requests( oClient, cBase )
   LOCAL oResp
   ? "-- requests"
   oResp := oClient:Get( cBase + "/hello" )
   ? oResp:StatusCode(), oResp:Reason(), oResp:Version(), oResp:IsSuccess(), oResp:Body(), ;
     oResp:Url() == cBase + "/hello"
   ? "  fields:", Len( oResp:Headers() ) >= 4, oResp:Header( "content-length" ), oResp:Header( "SERVER" ), ;
     oResp:Header( "X-None" )
   oResp := oClient:Post( cBase + "/json", { "a" => { 1, 2 } } )
   ? oResp:StatusCode(), oResp:Body(), oResp:Json()[ "got" ][ "a" ][ 2 ]
   oResp := oClient:Post( cBase + "/json", '{"raw":true}', "application/json" )
   ? oResp:StatusCode(), oResp:Text()

RETURN

STATIC PROCEDURE Methods( oClient, cBase )
   LOCAL oResp
   oResp := oClient:Send( HttpRequestMessage():New( "HEAD", cBase + "/head" ) )
   ? oResp:StatusCode(), oResp:Header( "Content-Length" ), "[" + oResp:Body() + "]"
   oResp := oClient:Put( cBase + "/hello", "x" )
   ? oResp:StatusCode(), oResp:Header( "Allow" )
   oResp := oClient:Delete( cBase + "/nothing" )
   ? oResp:StatusCode(), oResp:IsSuccess()
   oResp := oClient:Get( cBase + "/chunked" )
   ? oResp:StatusCode(), oResp:Header( "Transfer-Encoding" ), Len( oResp:Body() ), Left( oResp:Body(), 11 )
   oResp := oClient:Get( cBase + "/big" )
   ? oResp:StatusCode(), Len( oResp:Body() )

RETURN

STATIC PROCEDURE Redirects( oClient, cBase )
   LOCAL oResp, oOther := WebApplication():New(), oRequest
   ? "-- redirects"
   oResp := oClient:Get( cBase + "/r1" )
   ? oResp:StatusCode(), oResp:Body(), oResp:Url() == cBase + "/hello"
   oResp := oClient:Post( cBase + "/see-other", "data" )
   ? oResp:StatusCode(), oResp:Body()
   oResp := oClient:Post( cBase + "/temporary", "data" )
   ? oResp:StatusCode(), oResp:Body()
   Fails( {|| oClient:Get( cBase + "/loop" ) } )
   oClient:MaxRedirects := 0
   oResp := oClient:Get( cBase + "/r1" )
   ? oResp:StatusCode(), oResp:Header( "Location" )
   oClient:MaxRedirects := 10
   oResp := oClient:Get( cBase + "/qloc" )
   ? oResp:StatusCode(), oResp:Body()
   // the credentials go on a redirect within the origin, not to another (here another port)
   oOther:Get( "/away", {|| Results():Redirect( cBase + "/auth" ) } )
   oOther:Get( "/back", {|| Results():Redirect( cBase + "/near" ) } )
   oOther:Start( "http://127.0.0.1:0" )
   oRequest := HttpRequestMessage():New( "GET", cBase + "/near" ):SetHeader( "Authorization", "Bearer t" )
   ? "  within:", oClient:Send( oRequest:SetHeader( "Cookie", "c=1" ) ):Body()
   oRequest := HttpRequestMessage():New( "GET", "http://127.0.0.1:" + LTrim( Str( oOther:Port() ) ) + "/away" )
   ? "  to another origin:", oClient:Send( oRequest:SetHeader( "Authorization", "Bearer t" ) ):Body()
   Defaults( cBase, "http://127.0.0.1:" + LTrim( Str( oOther:Port() ) ) )
   oOther:Stop( 1000 )
   // a Location whose query holds "://" is a path, not a URL
   oResp := oClient:Get( cBase + "/odd" )
   ? "  a path with :// in its query:", oResp:StatusCode(), oResp:Body()

RETURN

STATIC PROCEDURE Kept( oClient, cBase, nPort )
   LOCAL aPorts := {}, i, aTask, oQuick
   ? "-- connections kept"
   oClient:Close()
   FOR i := 1 TO 4
      AAdd( aPorts, oClient:Get( cBase + "/port" ):Body() )
   NEXT
   ? "  one connection:", ;
     aPorts[ 1 ] == aPorts[ 2 ] .AND. aPorts[ 2 ] == aPorts[ 3 ] .AND. aPorts[ 3 ] == aPorts[ 4 ], ;
     oClient:IdleConnections(), oClient:IdleConnections( "http://127.0.0.1:" + LTrim( Str( nPort ) ) ), ;
     oClient:IdleConnections( "http://example.com:80" )
   aTask := { oClient:GetAsync( cBase + "/slowport" ), oClient:GetAsync( cBase + "/slowport" ), ;
              oClient:GetAsync( cBase + "/slowport" ) }
   TaskWhenAll( aTask ):Wait()
   ? "  three at once:", ! aTask[ 1 ]:Result:Body() == aTask[ 2 ]:Result:Body() .AND. ;
     ! aTask[ 2 ]:Result:Body() == aTask[ 3 ]:Result:Body(), oClient:IdleConnections()
   oClient:PoolSize := 1
   aTask := { oClient:GetAsync( cBase + "/slowport" ), oClient:GetAsync( cBase + "/slowport" ) }
   TaskWhenAll( aTask ):Wait()
   ? "  pool of one:", oClient:IdleConnections()
   oClient:PoolSize := 16
   oClient:Close()
   ? "  closed:", oClient:IdleConnections()

   oQuick := WebApplication():New()
   oQuick:Options():KeepAliveTimeout := 100
   oQuick:Map( "GET,POST", "/port", {| oCtx | LTrim( Str( oCtx:Request():RemoteAddress()[ 2 ] ) ) } )
   oQuick:Start( "http://127.0.0.1:0" )
   aPorts := { oClient:Get( "http://127.0.0.1:" + LTrim( Str( oQuick:Port() ) ) + "/port" ):Body() }
   TaskDelay( 400 ):Wait()
   AAdd( aPorts, oClient:Get( "http://127.0.0.1:" + LTrim( Str( oQuick:Port() ) ) + "/port" ):Body() )
   ? "  the server closed the kept one, a new one:", ! aPorts[ 1 ] == aPorts[ 2 ], oClient:IdleConnections()
   TaskDelay( 400 ):Wait()
   AAdd( aPorts, oClient:Post( "http://127.0.0.1:" + LTrim( Str( oQuick:Port() ) ) + "/port", "x" ):Body() )
   ? "  a POST after it closed the kept one, a new one:", ! aPorts[ 2 ] == aPorts[ 3 ], oClient:IdleConnections()
   oQuick:Stop( 1000 )
   oClient:Close()

RETURN

STATIC PROCEDURE Old( oClient, cBase )
   LOCAL oResp
   ? "-- HTTP/1.0"
   oClient:Version := "HTTP/1.0"
   oResp := oClient:Get( cBase + "/hello" )
   ? oResp:StatusCode(), oResp:Body(), oResp:Header( "Connection" ), oClient:IdleConnections()
   oResp := oClient:Get( cBase + "/chunked" )
   ? oResp:StatusCode(), oResp:Header( "Transfer-Encoding" ), Len( oResp:Body() )
   oClient:Version := "HTTP/1.1"

RETURN

STATIC FUNCTION Raw( oClient )
   LOCAL oResp, oRaw, nRaw, cRawBase, aTask
   oRaw := Socket():New()
   oRaw:Listen( "127.0.0.1", 0 )
   nRaw := oRaw:LocalAddress()[ 2 ]
   cRawBase := "http://127.0.0.1:" + LTrim( Str( nRaw ) )
   aTask := Scripted( oRaw, { ;
      "HTTP/1.0 200 OK" + CR_LF + "Content-Type: text/plain" + CR_LF + CR_LF + "until the end", ;
      "HTTP/1.1 200 OK" + CR_LF + "Content-Length: 4" + CR_LF + "Connection: close" + CR_LF + CR_LF + "four", ;
      "HTTP/1.1 100 Continue" + CR_LF + CR_LF + "HTTP/1.1 103 Early Hints" + CR_LF + "Link: </a>" + CR_LF + CR_LF + ;
         "HTTP/1.1 200 OK" + CR_LF + "Content-Length: 5" + CR_LF + CR_LF + "final", ;
      "HTTP/1.1 200 OK" + CR_LF + "Transfer-Encoding: chunked" + CR_LF + "Connection: close" + CR_LF + CR_LF + ;
         "3;x=y" + CR_LF + "abc" + CR_LF + "0" + CR_LF + "Trailer: 1" + CR_LF + CR_LF, ;
      "nonsense" + CR_LF + CR_LF, ;
      "", ;
      "HTTP/1.1 200 OK" + CR_LF + "Content-Length: 10" + CR_LF + CR_LF + "short", ;
      "HTTP/1.1 200 OK" + CR_LF + "Content-Length: 4" + CR_LF + "Transfer-Encoding: chunked" + CR_LF + CR_LF + "0" + ;
         CR_LF + CR_LF, ;
      "HTTP/1.1 200 OK" + CR_LF + "Content-Length: 3000" + CR_LF + CR_LF + Replicate( "x", 3000 ), ;
      "HTTP/1.1 200 OK" + CR_LF + "Bad field" + CR_LF + CR_LF, ;
      "HTTP/1.1 200 OK" + CR_LF + "Transfer-Encoding: gzip" + CR_LF + CR_LF + "coded to the end" } )
   oResp := oClient:Get( cRawBase + "/a" )
   ? oResp:StatusCode(), oResp:Version(), oResp:Body()
   oResp := oClient:Get( cRawBase + "/a" )
   ? oResp:StatusCode(), oResp:Body(), oClient:IdleConnections()
   oResp := oClient:Get( cRawBase + "/a" )
   ? oResp:StatusCode(), oResp:Body()
   oClient:Close()
   oResp := oClient:Get( cRawBase + "/a" )
   ? oResp:StatusCode(), oResp:Body()
   Fails( {|| oClient:Get( cRawBase + "/a" ) } )
   Fails( {|| oClient:Get( cRawBase + "/a" ) } )
   Fails( {|| oClient:Get( cRawBase + "/a" ) } )
   Fails( {|| oClient:Get( cRawBase + "/a" ) } )
   oClient:MaxResponseSize := 2000
   Fails( {|| oClient:Get( cRawBase + "/a" ) } )
   oClient:MaxResponseSize := 100000000
   Fails( {|| oClient:Get( cRawBase + "/a" ) } )
   oResp := oClient:Get( cRawBase + "/a" )
   ? oResp:StatusCode(), oResp:Header( "Transfer-Encoding" ), oResp:Body(), oClient:IdleConnections()
   ? "  requests the raw server read:"
   aTask:Wait()
   AEval( aTask:Result, {| c | QOut( "   ", c ) } )
   oRaw:Close()

RETURN nRaw

STATIC PROCEDURE Failures( oClient, cBase, nRaw )
   LOCAL oResp, oSource
   ? "-- failures"
   Fails( {|| oClient:Get( "http://127.0.0.1:" + LTrim( Str( nRaw ) ) + "/closed" ) }, LTrim( Str( nRaw ) ) )
   Fails( {|| oClient:Get( "ftp://127.0.0.1/" ) } )
   Fails( {|| oClient:Get( "not a url" ) } )
   Fails( {|| oClient:Get( "http://127.0.0.1:99999/" ) } )
   Fails( {|| oClient:Get( "https://127.0.0.1:1/" ) } )
   Fails( {|| oClient:Get( cBase + "/a b" ) }, SubStr( cBase, RAt( ":", cBase ) + 1 ) )
   Fails( {|| oClient:Send( HttpRequestMessage():New( "GE T", cBase + "/hello" ) ) } )
   Fails( {|| oClient:Send( HttpRequestMessage():New( "GET", cBase + "/hello" ):SetHeader( "X-Split", ;
                                                      "a" + CR_LF + "Host: evil" ) ) } )
   Fails( {|| oClient:Send( HttpRequestMessage():New( "GET", cBase + "/hello" ):SetHeader( "Bad Name", "x" ) ) } )
   oClient:Timeout := 200
   Fails( {|| oClient:Get( cBase + "/slow" ) } )
   oClient:Timeout := 100000
   oSource := CancellationTokenSource()
   oSource:CancelAfter( 100 )
   Fails( {|| oClient:GetAsync( cBase + "/slow", oSource:Token ):Result } )
   oSource:Dispose()
   oResp := oClient:Get( cBase + "/hello" )
   ? "  afterwards:", oResp:StatusCode()

RETURN

STATIC FUNCTION Https( cBase )
   LOCAL oTls := WebApplication():New(), oTlsClient := HttpClient():New(), oResp
   ? "-- https hooks with a stream of the contract only"
   oTls:UseHttps( {| oSocket, oServer | Wrapped():New( oSocket, oServer:IsRunning() ) } )
   oTls:Get( "/", {| oCtx | "over " + oCtx:Request():Scheme() + " from " + oCtx:Request():RemoteAddress()[ 1 ] } )
   oTls:Post( "/echo", {| oCtx | oCtx:Request():Body() } )
   oTls:Get( "/down", {|| Results():Redirect( cBase + "/hello" ) } )
   ? "start https", oTls:Start( "https://127.0.0.1:0" ), oTls:Addresses()[ 1 ][ 1 ]
   oTlsClient:UseHttps( {| oSocket, cHost | Wrapped():New( oSocket, cHost == "127.0.0.1" ) } )
   oResp := oTlsClient:Get( "https://127.0.0.1:" + LTrim( Str( oTls:Port() ) ) + "/" )
   ? oResp:StatusCode(), oResp:Body()
   oResp := oTlsClient:Post( "https://127.0.0.1:" + LTrim( Str( oTls:Port() ) ) + "/echo", Replicate( "e", 50000 ) )
   ? oResp:StatusCode(), Len( oResp:Body() ), oTlsClient:IdleConnections()
   oResp := oTlsClient:Get( "https://127.0.0.1:" + LTrim( Str( oTls:Port() ) ) + "/down" )
   ? "  https to http not followed:", oResp:StatusCode(), oResp:Header( "Location" ) == cBase + "/hello"
   oTlsClient:Close()
   ? "  without the hook:", WebApplication():New():Start( "https://127.0.0.1:0" )
RETURN oTls


// A failing request's error: its subsystem, code (docs/libraries.md#httpclient) and description.
// A port the system picked (cPort) shows as "<port>".
STATIC PROCEDURE Fails( bRequest, cPort )
   LOCAL oErr
   TRY
      ? "  no error:", Eval( bRequest ):StatusCode()
   CATCH oErr
      ? "  failed:", oErr:subSystem, oErr:subCode, ;
        IIF( cPort == NIL, oErr:description, StrTran( oErr:description, cPort, "<port>" ) )
   END
RETURN

// The defaults' credentials go within the origin, not to another, nor on any hop after the redirect that left it (the
// one back to the first origin too).
STATIC PROCEDURE Defaults( cBase, cOther )
   LOCAL oClient := HttpClient():New()
   oClient:SetDefaultHeader( "Authorization", "Bearer d" ):SetDefaultHeader( "Cookie", "d=1" )
   ? "  defaults within:", oClient:Get( cBase + "/near" ):Body()
   ? "  defaults to another origin:", oClient:Get( cOther + "/away" ):Body()
   ? "  defaults on the hops after it:", oClient:Get( cOther + "/back" ):Body()
   oClient:Close()
RETURN

// The credentials the request came with.
STATIC FUNCTION Auth( oCtx )
   LOCAL oReq := oCtx:Request()
RETURN "auth " + IIF( oReq:Header( "Authorization" ) == NIL, "none", oReq:Header( "Authorization" ) ) + ;
       " cookie " + IIF( oReq:Header( "Cookie" ) == NIL, "none", oReq:Header( "Cookie" ) )

STATIC ASYNC FUNCTION SlowPort( oCtx )
   AWAIT TaskDelay( 100 )
RETURN LTrim( Str( oCtx:Request():RemoteAddress()[ 2 ] ) )

STATIC ASYNC FUNCTION Slow()
   AWAIT TaskDelay( 1000 )
RETURN "slow"

// A server of one connection after another: each reads a request's head, sends the next scripted response ("": none)
// and closes. A task of the request lines read.
STATIC ASYNC FUNCTION Scripted( oListener, aResponses )
   LOCAL aSeen := {}, cResponse, oConn, cGot, c
   FOR EACH cResponse IN aResponses
      oConn := AWAIT oListener:AcceptAsync()
      cGot := ""
      DO WHILE ! CR_LF + CR_LF $ cGot .AND. ( c := AWAIT oConn:ReceiveAsync( 4096 ) ) != NIL .AND. ! c == ""
         cGot += c
      ENDDO
      AAdd( aSeen, Left( cGot, At( CR_LF, cGot ) - 1 ) + IIF( "Connection: close" $ cGot, " (close)", "" ) )
      IF ! cResponse == ""
         AWAIT oConn:SendAsync( cResponse )
      ENDIF
      oConn:Close()
   NEXT
RETURN aSeen

// A stream that only follows the stream contract (docs/libraries.md#the-stream-contract), over a socket: what an https
// hook gives. Any other message would fail.
CLASS Wrapped
   EXPORTED:
   METHOD New( oSocket, lCheck ) INLINE ::oSocket := IIF( lCheck, oSocket, NIL ), Self
   METHOD ReceiveAsync( nMax, oToken ) INLINE ::oSocket:ReceiveAsync( nMax, oToken )
   METHOD SendAsync( cData, oToken ) INLINE ::oSocket:SendAsync( cData, oToken )
   METHOD Receive( nMax, nTimeout ) INLINE ::oSocket:Receive( nMax, nTimeout )
   METHOD Send( cData, nTimeout ) INLINE ::oSocket:Send( cData, nTimeout )
   METHOD Shutdown( nHow ) INLINE ::oSocket:Shutdown( nHow )
   METHOD Close() INLINE ::oSocket:Close()
   METHOD IsOpen() INLINE ::oSocket:IsOpen()
   METHOD Error() INLINE ::oSocket:Error()
   METHOD SystemError() INLINE ::oSocket:SystemError()
   METHOD ErrorText() INLINE ::oSocket:ErrorText()
   METHOD LocalAddress() INLINE ::oSocket:LocalAddress()
   METHOD RemoteAddress() INLINE ::oSocket:RemoteAddress()
   METHOD NegotiatedProtocol() INLINE ""
   HIDDEN:
   VAR oSocket
ENDCLASS

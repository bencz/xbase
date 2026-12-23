// HTTPS with the tls library (docs/libraries.md#https): a WebApplication over https://127.0.0.1:0 whose UseHttps() hook
// makes a TlsStream of each socket (TlsServerContext:WrapAsync(), the certificates of libs/tls/tests/certs/) and an
// HttpClient whose hook makes the client's (TlsClientContext:WrapAsync(), trusting the tests' authority alone): a GET,
// a POST with a body, the connection kept for the next request (one handshake, the same client port; a handler's token,
// whose watch of the connection is stopped after each request, keeps it too), a server whose certificate is for another
// name refused, ALPN (the server offers http/1.1, the client gets it), a server that offers h2 without AddProtocol(
// "h2" ) to a client that offers only h2 (each connection ended, no HTTP/1.x spoken on it, the mistake reported once),
// and a server that never answers the handshake: the request ends at the client's Timeout, the hook given the request's
// token. Skipped where OpenSSL cannot be loaded.
#include "tls.ch"
#include "../../tls/tests/tlstest.ch"

STATIC s_aHandshakes // the client's: { cHost, cProtocol } of each

PROCEDURE Main( cDir )
   LOCAL cCerts := IIF( cDir == NIL, "", cDir + "/" ) + "../../tls/tests/certs/"
   LOCAL oServerCtx, oOtherCtx, oClientCtx, oApp, oOther, oClient, oResp, cBase, oErr, cFirst
   s_aHandshakes := {}
   oServerCtx := TlsServerContext():New( cCerts + "server.pem", cCerts + "server.key", ;
                                         { "ALPN" => { "http/1.1" } } )
   SKIP_WITHOUT_OPENSSL( oServerCtx )
   oOtherCtx := TlsServerContext():New( cCerts + "other.pem", cCerts + "other.key" )
   oClientCtx := TlsClientContext():New( { "CAFILE" => cCerts + "ca.pem", "ALPN" => { "http/1.1" } } )
   ? "contexts:", oServerCtx:IsValid(), oOtherCtx:IsValid(), oClientCtx:IsValid()

   oApp := WebApplication():New()
   oApp:UseHttps( {| oSocket, oServer, oToken | oServerCtx:WrapAsync( oSocket, oToken ) } )
   oApp:Get( "/hello", {| oCtx | "hello " + oCtx:Request():Scheme() + " " + oCtx:Request():Version() } )
   oApp:Post( "/echo", {| oCtx | "got " + oCtx:Request():Body() } )
   oApp:Get( "/port", {| oCtx | LTrim( Str( oCtx:Request():RemoteAddress()[ 2 ] ) ) } )
   oApp:Get( "/token", {| oCtx | IIF( oCtx:Token():IsCancellationRequested, "canceled", "live" ) } )
   ? "start", oApp:Start( "https://127.0.0.1:0" )
   oOther := WebApplication():New()
   oOther:UseHttps( {| oSocket, oServer, oToken | oOtherCtx:WrapAsync( oSocket, oToken ) } )
   oOther:Get( "/hello", {|| "other" } )
   ? "start other", oOther:Start( "https://127.0.0.1:0" )

   oClient := HttpClient():New()
   oClient:UseHttps( {| oSocket, cHost, oToken | Wrapped( oClientCtx, oSocket, cHost, oToken ) } )
   cBase := "https://127.0.0.1:" + LTrim( Str( oApp:Port() ) )

   oResp := oClient:Get( cBase + "/hello" )
   ? "GET:", oResp:StatusCode(), oResp:Version(), oResp:Body()
   oResp := oClient:Post( cBase + "/echo", Replicate( "b", 100000 ), "text/plain" )
   ? "POST:", oResp:StatusCode(), Len( oResp:Body() ), Left( oResp:Body(), 6 )
   cFirst := oClient:Get( cBase + "/port" ):Body()
   ? "kept:", oClient:Get( cBase + "/port" ):Body() == cFirst, "handshakes:", Len( s_aHandshakes ), ;
     "idle:", oClient:IdleConnections()
   ? "ALPN:", s_aHandshakes[ 1 ][ 1 ], s_aHandshakes[ 1 ][ 2 ]
   ? "a handler's token, twice:", oClient:Get( cBase + "/token" ):Body(), oClient:Get( cBase + "/token" ):Body(), ;
     "handshakes:", Len( s_aHandshakes ), "the server's connections:", oApp:Connections()

   TRY
      oClient:Get( "https://127.0.0.1:" + LTrim( Str( oOther:Port() ) ) + "/hello" )
      ? "another name: served"
   CATCH oErr
      ? "another name:", oErr:subSystem, oErr:subCode, "handshakes:", Len( s_aHandshakes ), ;
        "kept by the client:", ATail( s_aHandshakes )[ 2 ], "the context's error:", ;
        oClientCtx:HandshakeError()[ 1 ] == TLS_ENAME, ! oClientCtx:HandshakeError()[ 3 ] == ""
   END
   ? "the server's connections after it:", WaitConnections( oOther )

   oClient:Close()
   ? "stop", oApp:Stop( 2000 ), oOther:Stop( 2000 )
   H2WithoutProtocol( cCerts )
   Silent( oClientCtx )
RETURN

// ALPN chose h2 (the server offers it first, the client offers nothing else) but the application serves no h2: each
// connection is closed, the client gets no response, and the mistake (the context's list) is reported once.
STATIC PROCEDURE H2WithoutProtocol( cCerts )
   LOCAL oCtx, oH2Ctx, oApp := WebApplication():New(), oClient := HttpClient():New(), aReports := {}, oErr, i
   oCtx := TlsServerContext():New( cCerts + "server.pem", cCerts + "server.key", { "ALPN" => { "h2", "http/1.1" } } )
   oH2Ctx := TlsClientContext():New( { "CAFILE" => cCerts + "ca.pem", "ALPN" => { "h2" } } )
   oApp:UseHttps( {| oSocket, oServer, oToken | oCtx:WrapAsync( oSocket, oToken ) } )
   oApp:OnError( {| oError | AAdd( aReports, oError:subSystem + "/" + LTrim( Str( oError:subCode ) ) + " " + ;
                                             oError:description ) } )
   oApp:Get( "/hello", {|| "HTTP/1.x" } )
   ? "start h2", oApp:Start( "https://127.0.0.1:0" )
   oClient:UseHttps( {| oSocket, cHost, oToken | oH2Ctx:WrapAsync( oSocket, cHost, oToken ) } )
   FOR i := 1 TO 2
      TRY
         ? "h2 without a protocol: served", ;
           oClient:Get( "https://127.0.0.1:" + LTrim( Str( oApp:Port() ) ) + "/hello" ):Body()
      CATCH oErr
         ? "h2 without a protocol:", oErr:subSystem, oErr:subCode
      END
   NEXT
   ? "  reported once:", WaitConnections( oApp ), Len( aReports ), IIF( Empty( aReports ), "nothing", aReports[ 1 ] )
   ? "stop h2", oApp:Stop( 2000 )
RETURN

// A listener that never accepts: the TCP connection is made, the handshake waits for an answer that never comes.
// The request ends at the client's Timeout (the hook's token closes the socket), well before the test's patience.
STATIC PROCEDURE Silent( oClientCtx )
   LOCAL oQuiet := Socket():New(), oClient := HttpClient():New(), nStart, oErr, lToken := .F.
   oQuiet:Listen( "127.0.0.1", 0 )
   oClient:Timeout := 300
   oClient:UseHttps( {| oSocket, cHost, oToken | lToken := ValType( oToken ) == "O", ;
                                                  oClientCtx:WrapAsync( oSocket, cHost, oToken ) } )
   nStart := ElapsedMs()
   TRY
      oClient:Get( "https://127.0.0.1:" + LTrim( Str( oQuiet:LocalAddress()[ 2 ] ) ) + "/" )
      ? "a silent server: answered"
   CATCH oErr
      ? "a silent server:", oErr:subSystem, oErr:subCode, "the hook's token:", lToken, ;
        "within 3 s:", ElapsedMs() - nStart < 3000
   END
   oQuiet:Close()
RETURN

// The client's hook: the TLS stream, its handshake kept (the host, the protocol ALPN chose; "failed" for none).
STATIC ASYNC FUNCTION Wrapped( oContext, oSocket, cHost, oToken )
   LOCAL oTls := AWAIT oContext:WrapAsync( oSocket, cHost, oToken )
   AAdd( s_aHandshakes, { cHost, IIF( oTls == NIL, "failed", oTls:NegotiatedProtocol() ) } )
RETURN oTls

// The connections of a server once the refused one ended (3 s at most).
STATIC FUNCTION WaitConnections( oApp )
   LOCAL nEnd := ElapsedMs() + 3000
   DO WHILE oApp:Connections() > 0 .AND. ElapsedMs() < nEnd
      TaskDelay( 10 ):Wait()
   ENDDO
RETURN oApp:Connections()


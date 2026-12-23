// HTTPS with the tls library (docs/libraries.md#https): a WebApplication over https://127.0.0.1:0 whose UseHttps() hook
// makes a TlsStream of each socket (TlsServerContext:WrapAsync(), the certificates of libs/tls/tests/certs/) and an
// HttpClient whose hook makes the client's (TlsClientContext:WrapAsync(), trusting the tests' authority alone): a GET,
// a POST with a body, the connection kept for the next request (one handshake, the same client port; a handler's
// token, whose watch of the connection is stopped after each request, keeps it too), a server whose
// certificate is for another name refused, and ALPN: the server offers h2 and http/1.1, a client that offers only
// http/1.1 gets it and speaks HTTP/1.1. Skipped where OpenSSL cannot be loaded.
#include "tls.ch"
#include "../../tls/tests/tlstest.ch"

STATIC s_aHandshakes // the client's: { cHost, cProtocol } of each

PROCEDURE Main( cDir )
   LOCAL cCerts := IIF( cDir == NIL, "", cDir + "/" ) + "../../tls/tests/certs/"
   LOCAL oServerCtx, oOtherCtx, oClientCtx, oApp, oOther, oClient, oResp, cBase, oErr, cFirst
   s_aHandshakes := {}
   oServerCtx := TlsServerContext():New( cCerts + "server.pem", cCerts + "server.key", ;
                                         { "ALPN" => { "h2", "http/1.1" } } )
   SKIP_WITHOUT_OPENSSL( oServerCtx )
   oOtherCtx := TlsServerContext():New( cCerts + "other.pem", cCerts + "other.key" )
   oClientCtx := TlsClientContext():New( { "CAFILE" => cCerts + "ca.pem", "ALPN" => { "http/1.1" } } )
   ? "contexts:", oServerCtx:IsValid(), oOtherCtx:IsValid(), oClientCtx:IsValid()

   oApp := WebApplication():New()
   oApp:UseHttps( {| oSocket | oServerCtx:WrapAsync( oSocket ) } )
   oApp:Get( "/hello", {| oCtx | "hello " + oCtx:Request():Scheme() + " " + oCtx:Request():Version() } )
   oApp:Post( "/echo", {| oCtx | "got " + oCtx:Request():Body() } )
   oApp:Get( "/port", {| oCtx | LTrim( Str( oCtx:Request():RemoteAddress()[ 2 ] ) ) } )
   oApp:Get( "/token", {| oCtx | IIF( oCtx:Token():IsCancellationRequested, "canceled", "live" ) } )
   ? "start", oApp:Start( "https://127.0.0.1:0" )
   oOther := WebApplication():New()
   oOther:UseHttps( {| oSocket | oOtherCtx:WrapAsync( oSocket ) } )
   oOther:Get( "/hello", {|| "other" } )
   ? "start other", oOther:Start( "https://127.0.0.1:0" )

   oClient := HttpClient():New()
   oClient:UseHttps( {| oSocket, cHost | Wrapped( oClientCtx, oSocket, cHost ) } )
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
        "kept by the client:", ATail( s_aHandshakes )[ 2 ]
   END
   ? "the server's connections after it:", WaitConnections( oOther )

   oClient:Close()
   ? "stop", oApp:Stop( 2000 ), oOther:Stop( 2000 )
RETURN

// The client's hook: the TLS stream, its handshake kept (the host, the protocol ALPN chose; "failed" for none).
STATIC ASYNC FUNCTION Wrapped( oContext, oSocket, cHost )
   LOCAL oTls := AWAIT oContext:WrapAsync( oSocket, cHost )
   AAdd( s_aHandshakes, { cHost, IIF( oTls == NIL, "failed", oTls:NegotiatedProtocol() ) } )
RETURN oTls

// The connections of a server once the refused one ended (3 s at most).
STATIC FUNCTION WaitConnections( oApp )
   LOCAL nEnd := ElapsedMs() + 3000
   DO WHILE oApp:Connections() > 0 .AND. ElapsedMs() < nEnd
      TaskDelay( 10 ):Wait()
   ENDDO
RETURN oApp:Connections()


// HTTP/1.x on the wire (docs/libraries.md#xbws): requests written by hand on a raw Socket to a server on loopback, the
// responses shown as they come (the Date field's value checked, then masked). Keep-alive and pipelining (responses in
// the requests' order), bodies by Content-Length and chunked (sent at once and in pieces, empty, large), Expect:
// 100-continue, the limits (414, 431, 413), malformed requests (400, 417, 505), HTTP/1.0 (no chunked, keep-alive only
// when asked, Host optional), HEAD, the absolute form of a target, OPTIONS *, the time limits (408 and an idle
// connection closed), a connection handed to another protocol by HTTP/2's preface, an Upgrade taking the stream, and
// responses a handler gets wrong (a field that would split the response, a body past its length, a failure after the
// head went out).
#include "socket.ch"

#define CR_LF ( Chr( 13 ) + Chr( 10 ) )

PROCEDURE Main()
   LOCAL oApp := WebApplication():New(), oSmall := WebApplication():New(), nPort, nSmall, c, oSock, cGot, i
   LOCAL aErrors := {}

   oApp:Get( "/", {| oCtx | oCtx:Request():Host() + " ?" + oCtx:Request():QueryString() } )
   oApp:Get( "/a", {|| "A" } )
   oApp:Get( "/b", {|| "B" } )
   oApp:Post( "/echo", {| oCtx | oCtx:Request():Body() } )
   oApp:Post( "/len", {| oCtx | LTrim( Str( oCtx:Request():ContentLength() ) ) + " " + ;
                                Right( oCtx:Request():Body(), 3 ) } )
   oApp:Get( "/slow", @Slow() )
   oApp:Get( "/fast", {|| "fast" } )
   oApp:Get( "/stream", {|| Results():Stream( { "x", "yz" } ) } )
   oApp:Get( "/upgrade", @Upgrade() )
   oApp:Get( "/watched", @Watched() )
   oApp:Get( "/inject", {| oCtx | oCtx:Response():AddHeader( "X-Split", "a" + CR_LF + "Set-Cookie: evil=1" ), "no" } )
   oApp:Get( "/badname", {| oCtx | oCtx:Response():SetHeader( "Bad Name", "x" ), "no" } )
   oApp:Get( "/over", @Over() )
   oApp:Get( "/cut", @Cut() )
   oApp:OnError( {| oError | AAdd( aErrors, oError:description ) } )
   ? "start", oApp:Start( "http://127.0.0.1:0" )
   nPort := oApp:Port()

   ? "-- keep-alive"
   Show( Talk( nPort, Get( "/a" ) + Get( "/b", "Connection: close" ) ) )
   ? "-- pipelining: three requests in one write, the first one slow"
   Show( Talk( nPort, Get( "/slow" ) + Post( "/echo", "piped" ) + Get( "/fast", "Connection: close" ) ) )
   ? "-- bodies"
   Show( Talk( nPort, "POST /echo HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Transfer-Encoding: chunked" + CR_LF + ;
                      "Connection: close" + CR_LF + CR_LF + "5;name=value" + CR_LF + "hello" + CR_LF + "6" + CR_LF + ;
                      " world" + CR_LF + "0" + CR_LF + "Trailer-Field: x" + CR_LF + CR_LF ) )
   Show( Talk( nPort, { "POST /echo HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Transfer-Encoding: chunked" + CR_LF + ;
                        "Connection: close" + CR_LF + CR_LF + "3" + CR_LF + "ab", "c" + CR_LF + "A", ;
                        CR_LF + "0123456789" + CR_LF, "0" + CR_LF, CR_LF } ) )
   Show( Talk( nPort, "POST /len HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Content-Length: 0" + CR_LF + ;
                      "Connection: close" + CR_LF + CR_LF ) )
   Show( Talk( nPort, "POST /len HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Connection: close" + CR_LF + CR_LF ) )
   Show( Talk( nPort, Post( "/len", Replicate( "0123456789", 100000 ) + "end", "Connection: close" ) ) )
   c := "POST /len HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Transfer-Encoding: chunked" + CR_LF + ;
        "Connection: close" + CR_LF + CR_LF
   FOR i := 1 TO 100
      c += "2710" + CR_LF + Replicate( Chr( 64 + i % 26 ), 10000 ) + CR_LF
   NEXT
   Show( Talk( nPort, c + "0" + CR_LF + CR_LF ) )

   ? "-- Expect: 100-continue"
   oSock := Socket():New()
   oSock:Connect( "127.0.0.1", nPort, 5000 )
   oSock:Send( "POST /echo HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Content-Length: 4" + CR_LF + ;
               "Expect: 100-continue" + CR_LF + "Connection: close" + CR_LF + CR_LF )
   cGot := oSock:Receive( 4096, 5000 )
   ? "  interim:", Lines( cGot )
   oSock:Send( "body" )
   Show( cGot + ReadAll( oSock ) )
   oSock:Close()
   Show( Talk( nPort, "POST /echo HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Content-Length: 99999999999" + CR_LF + ;
                      "Expect: 100-continue" + CR_LF + CR_LF ) )

   ? "-- malformed requests"
   Show( Talk( nPort, "GARBAGE" + CR_LF + CR_LF ) )
   Show( Talk( nPort, "GET / HTTP/1.1 extra" + CR_LF + "Host: t" + CR_LF + CR_LF ) )
   Show( Talk( nPort, "GET /a HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "No colon here" + CR_LF + CR_LF ) )
   Show( Talk( nPort, "GET /a HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Name : space" + CR_LF + CR_LF ) )
   Show( Talk( nPort, "GET /a HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "X: a" + CR_LF + " folded" + CR_LF + CR_LF ) )
   Show( Talk( nPort, "GET /a HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "X: a" + Chr( 10 ) + "Y: b" + CR_LF + CR_LF ) )
   Show( Talk( nPort, "GET /a HTTP/1.1" + CR_LF + CR_LF ) )
   Show( Talk( nPort, "GET /a HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Host: u" + CR_LF + CR_LF ) )
   Show( Talk( nPort, "POST /echo HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Content-Length: 3" + CR_LF + ;
                      "Content-Length: 4" + CR_LF + CR_LF + "abcd" ) )
   Show( Talk( nPort, "POST /echo HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Content-Length: -1" + CR_LF + CR_LF ) )
   Show( Talk( nPort, "POST /echo HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Content-Length: 3" + CR_LF + ;
                      "Transfer-Encoding: chunked" + CR_LF + CR_LF + "0" + CR_LF + CR_LF ) )
   Show( Talk( nPort, "POST /echo HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Transfer-Encoding: gzip" + CR_LF + CR_LF ) )
   Show( Talk( nPort, "POST /echo HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Transfer-Encoding: chunked" + CR_LF + ;
                      CR_LF + "zz" + CR_LF + "ab" + CR_LF ) )
   Show( Talk( nPort, "POST /echo HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Transfer-Encoding: chunked" + CR_LF + ;
                      CR_LF + "2" + CR_LF + "abX" + CR_LF ) )
   Show( Talk( nPort, "GET /a HTTP/2.0" + CR_LF + "Host: t" + CR_LF + CR_LF ) )
   Show( Talk( nPort, "GET /a HTTP/1.x" + CR_LF + "Host: t" + CR_LF + CR_LF ) )
   Show( Talk( nPort, "GET /a HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Expect: 200-ok" + CR_LF + CR_LF ) )
   Show( Talk( nPort, "GET a HTTP/1.1" + CR_LF + "Host: t" + CR_LF + CR_LF ) )
   Show( Talk( nPort, "GET /a%zz HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Connection: close" + CR_LF + CR_LF ) )
   Show( Talk( nPort, "PRI * HTTP/2.0" + CR_LF + CR_LF + "SM" + CR_LF + CR_LF ) )
   Show( Talk( nPort, "GET /a" + Chr( 1 ) + "b HTTP/1.1" + CR_LF + "Host: t" + CR_LF + CR_LF ) )
   Show( Talk( nPort, "GE(T /a HTTP/1.1" + CR_LF + "Host: t" + CR_LF + CR_LF ) )
   Show( Talk( nPort, "GET /a HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "X@Y: 1" + CR_LF + CR_LF ) )
   Show( Talk( nPort, "GET /a HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "X: a" + Chr( 0 ) + "b" + CR_LF + CR_LF ) )
   Show( Talk( nPort, "GET * HTTP/1.1" + CR_LF + "Host: t" + CR_LF + CR_LF ) )

   ? "-- HTTP/1.0"
   Show( Talk( nPort, "GET /a HTTP/1.0" + CR_LF + CR_LF ) )
   Show( Talk( nPort, "GET /a HTTP/1.0" + CR_LF + "Connection: keep-alive" + CR_LF + CR_LF + ;
                      "GET /b HTTP/1.0" + CR_LF + CR_LF ) )
   Show( Talk( nPort, "GET /stream HTTP/1.0" + CR_LF + "Host: t" + CR_LF + "Connection: keep-alive" + CR_LF + CR_LF ) )
   Show( Talk( nPort, "POST /echo HTTP/1.0" + CR_LF + "Content-Length: 3" + CR_LF + CR_LF + "old" ) )
   Show( Talk( nPort, "POST /echo HTTP/1.0" + CR_LF + "Transfer-Encoding: chunked" + CR_LF + CR_LF + "3" + CR_LF + ;
                      "old" + CR_LF + "0" + CR_LF + CR_LF ) )

   ? "-- HEAD, streams, the absolute form"
   Show( Talk( nPort, "HEAD /a HTTP/1.1" + CR_LF + "Host: t" + CR_LF + CR_LF + Get( "/stream" ) + ;
                      "HEAD /stream HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Connection: close" + CR_LF + CR_LF ) )
   Show( Talk( nPort, "GET http://example.com/a HTTP/1.1" + CR_LF + "Host: other" + CR_LF + ;
                      "Connection: close" + CR_LF + CR_LF ) )
   Show( Talk( nPort, CR_LF + CR_LF + Get( "/a", "Connection: close" ) ) )
   Show( Talk( nPort, "GET http://example.com?x=1 HTTP/1.1" + CR_LF + "Host: other" + CR_LF + ;
                      "Connection: close" + CR_LF + CR_LF ) )
   Show( Talk( nPort, "OPTIONS * HTTP/1.1" + CR_LF + "Host: t" + CR_LF + CR_LF + Get( "/a", "Connection: close" ) ) )

   ? "-- responses a handler gets wrong"
   Show( Talk( nPort, Get( "/inject" ) + Get( "/badname" ) + Get( "/a", "Connection: close" ) ) )
   Show( Talk( nPort, Get( "/over" ) + Get( "/a", "Connection: close" ) ) )
   Show( Talk( nPort, Get( "/cut" ) + Get( "/a", "Connection: close" ) ) )
   ? "  errors", Len( aErrors )
   FOR EACH c IN aErrors
      ? "   ", c
   NEXT

   ? "-- another protocol, an Upgrade"
   oApp:AddProtocol( "h2", {| oStream, cRead, oServer | Prior( oStream, cRead, oServer ) } )
   Show( Talk( nPort, "PRI * HTTP/2.0" + CR_LF + CR_LF + "SM" + CR_LF + CR_LF + "frames" ) )
   Show( Talk( nPort, Get( "/a" ) + "PRI * HTTP/2.0" + CR_LF + CR_LF + "SM" + CR_LF + CR_LF ) )
   Show( Talk( nPort, "GET /upgrade HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Upgrade: echo" + CR_LF + ;
                      "Connection: Upgrade" + CR_LF + CR_LF + "PING" ) )
   Show( Talk( nPort, Get( "/a", "Connection: close" ) ) )
   Show( Talk( nPort, { Get( "/watched" ), "late bytes" } ) )

   ? "-- limits"
   oSmall:Options():MaxRequestLineSize := 100
   oSmall:Options():MaxHeaderSize := 1000
   oSmall:Options():MaxHeaderCount := 10
   oSmall:Options():MaxBodySize := 2000
   oSmall:Options():ServerName := ""
   oSmall:Options():HeaderTimeout := 300
   oSmall:Options():KeepAliveTimeout := 300
   oSmall:Options():BodyTimeout := 300
   oSmall:Post( "/echo", {| oCtx | oCtx:Request():Body() } )
   oSmall:Get( "/a", {|| "small A" } )
   ? "start small", oSmall:Start( "http://127.0.0.1:0" )
   nSmall := oSmall:Port()
   Show( Talk( nSmall, Get( "/a", "Connection: close" ) ) )
   Show( Talk( nSmall, Get( "/" + Replicate( "x", 100 ) ) ) )
   Show( Talk( nSmall, Get( "/" + Replicate( "x", 86 ), "Connection: close" ) ) )
   Show( Talk( nSmall, Get( "/" + Replicate( "x", 87 ), "Connection: close" ) ) )
   Show( Talk( nSmall, Get( "/a", "X-Big: " + Replicate( "y", 1000 ) ) ) )
   c := ""
   FOR i := 1 TO 10
      c += "X-" + LTrim( Str( i ) ) + ": v" + CR_LF
   NEXT
   Show( Talk( nSmall, "GET /a HTTP/1.1" + CR_LF + "Host: t" + CR_LF + c + CR_LF ) )
   Show( Talk( nSmall, "GET /a HTTP/1.1" + CR_LF + "Host: t" + CR_LF + Left( c, Len( c ) - 17 ) + ;
                       "Connection: close" + CR_LF + CR_LF ) )
   Show( Talk( nSmall, Post( "/echo", Replicate( "z", 2001 ) ) ) )
   Show( Talk( nSmall, Post( "/echo", Replicate( "z", 2000 ), "Connection: close" ) ) )
   Show( Talk( nSmall, "POST /echo HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Transfer-Encoding: chunked" + CR_LF + ;
                       CR_LF + "7d0" + CR_LF + Replicate( "z", 2000 ) + CR_LF + "1" + CR_LF + "z" + CR_LF + "0" + ;
                       CR_LF + CR_LF ) )
   // trailer fields past MaxHeaderSize, in lines each short enough
   c := ""
   FOR i := 1 TO 12
      c += "T-" + LTrim( Str( i ) ) + ": " + Replicate( "t", 90 ) + CR_LF
   NEXT
   Show( Talk( nSmall, "POST /echo HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Transfer-Encoding: chunked" + CR_LF + ;
                       CR_LF + "1" + CR_LF + "z" + CR_LF + "0" + CR_LF + c + CR_LF ) )
   Show( Talk( nSmall, "POST /echo HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Transfer-Encoding: chunked" + CR_LF + ;
                       "Connection: close" + CR_LF + CR_LF + "1" + CR_LF + "z" + CR_LF + "0" + CR_LF + ;
                       Left( c, 300 ) + CR_LF + CR_LF ) )

   ? "-- time limits"
   Show( Talk( nSmall, "GET /a HTTP/1.1" + CR_LF + "Host:" ) )
   Show( Talk( nSmall, Get( "/a" ) ) )
   Show( Talk( nSmall, "" ) )
   Show( Talk( nSmall, "POST /echo HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Content-Length: 10" + CR_LF + CR_LF + ;
                       "12345" ) )
   ? "stop", oApp:Stop( 2000 ), oSmall:Stop( 2000 ), oApp:Connections(), oSmall:Connections()
RETURN

STATIC FUNCTION Get( cPath, cField )
RETURN "GET " + cPath + " HTTP/1.1" + CR_LF + "Host: test" + CR_LF + IIF( cField == NIL, "", cField + CR_LF ) + CR_LF

STATIC FUNCTION Post( cPath, cBody, cField )
RETURN "POST " + cPath + " HTTP/1.1" + CR_LF + "Host: test" + CR_LF + ;
       "Content-Length: " + LTrim( Str( Len( cBody ) ) ) + ;
       CR_LF + IIF( cField == NIL, "", cField + CR_LF ) + CR_LF + cBody

// Sends the bytes (an array: each piece 30 ms after the one before), then reads until the server closes the
// connection (10 s at most).
STATIC FUNCTION Talk( nPort, xSend )
   LOCAL oSock := Socket():New(), cGot, c
   oSock:Connect( "127.0.0.1", nPort, 5000 )
   FOR EACH c IN IIF( ValType( xSend ) == "A", xSend, { xSend } )
      IF ! c == ""
         oSock:Send( c )
      ENDIF
      IF ValType( xSend ) == "A"
         TaskDelay( 30 ):Wait()
      ENDIF
   NEXT
   cGot := ReadAll( oSock )
   oSock:Close()
RETURN cGot

STATIC FUNCTION ReadAll( oSock )
   LOCAL cGot := "", c, nEnd := ElapsedMs() + 10000
   DO WHILE ElapsedMs() < nEnd .AND. ( c := oSock:Receive( 65536, 10000 ) ) != NIL .AND. ! c == ""
      cGot += c
   ENDDO
RETURN cGot

// The responses' lines; a body longer than 60 bytes as its length and ends; the Date field's value checked (an
// HTTP date: 29 characters ending in GMT) and masked.
STATIC PROCEDURE Show( cGot )
   ? "  ->", IIF( cGot == "", "(closed, nothing sent)", "" )
   ? "    " + Lines( cGot )
RETURN

STATIC FUNCTION Lines( cGot )
   LOCAL cOut := "", cLine
   FOR EACH cLine IN cGot:Split( CR_LF )
      IF Left( cLine, 6 ) == "handed"
         // a handed over connection's report, whole
      ELSEIF Left( cLine, 6 ) == "Date: "
         cLine := "Date: " + IIF( Len( cLine ) == 35 .AND. Right( cLine, 3 ) == "GMT" .AND. ;
                                  SubStr( cLine, 10, 1 ) == ",", ;
                                  "(an HTTP date)", "(wrong: " + cLine + ")" )
      ELSEIF Len( cLine ) > 60
         cLine := "(" + LTrim( Str( Len( cLine ) ) ) + " bytes: " + Left( cLine, 6 ) + "..." + Right( cLine, 6 ) + ")"
      ENDIF
      cOut += cLine + " / "
   NEXT
RETURN cOut

STATIC ASYNC FUNCTION Slow()
   AWAIT TaskDelay( 50 )
RETURN "slow"

// An Upgrade: the 101 head written through the exchange, then the stream taken from the connection and served by
// hand: what follows the request on it is answered "PONG:" and the stream closed.
STATIC ASYNC FUNCTION Upgrade( oCtx )
   LOCAL oEx := oCtx:Exchange(), aTaken, cData
   AWAIT oEx:WriteHeadAsync( 101, { { "Upgrade", "echo" }, { "Connection", "Upgrade" } } )
   aTaken := AWAIT oEx:TakeStreamAsync()
   cData := aTaken[ 2 ]
   IF cData == ""
      cData := AWAIT aTaken[ 1 ]:ReceiveAsync( 100 )
   ENDIF
   AWAIT aTaken[ 1 ]:SendAsync( "PONG:" + cData )
   aTaken[ 1 ]:Close()
RETURN NIL

// Token() watches the connection while the handler waits; the bytes the client sends meanwhile (after the request,
// 30 ms later) stay the connection's: the stream taken after holds them.
STATIC ASYNC FUNCTION Watched( oCtx )
   LOCAL oEx := oCtx:Exchange(), aTaken
   oCtx:Token()
   AWAIT TaskDelay( 150 )
   AWAIT oEx:WriteHeadAsync( 101, { { "Upgrade", "echo" }, { "Connection", "Upgrade" } } )
   aTaken := AWAIT oEx:TakeStreamAsync()
   AWAIT aTaken[ 1 ]:SendAsync( "kept:" + aTaken[ 2 ] )
   aTaken[ 1 ]:Close()
RETURN NIL

// A head that says 3 bytes, then 10 written: 3 go out, and the connection ends after the response.
STATIC ASYNC FUNCTION Over( oCtx )
   LOCAL oResp := oCtx:Response()
   oResp:SetHeader( "Content-Length", "3" )
   ? "  over wrote", AWAIT oResp:WriteAsync( "abcdefghij" ), AWAIT oResp:WriteAsync( "more" )
RETURN NIL

// A streamed (chunked) response whose handler fails after the head went out: the body is left without its last
// chunk and the connection ends, so the client cannot take the part for the whole.
STATIC ASYNC FUNCTION Cut( oCtx )
   LOCAL oResp := oCtx:Response()
   AWAIT oResp:WriteAsync( "part" )
RETURN 1 + oResp:StatusCode + "x"

// The connection after HTTP/2's preface, as the "h2" protocol's handler gets it: the bytes read already.
STATIC ASYNC FUNCTION Prior( oStream, cRead, oServer )
   AWAIT oStream:SendAsync( "handed over with " + LTrim( Str( Len( cRead ) ) ) + " bytes: " + ;
                            StrTran( StrTran( cRead, Chr( 13 ), "\r" ), Chr( 10 ), "\n" ) + ;
                            IIF( oServer:IsRunning(), " (running)", "" ) )
   oStream:Close()
RETURN NIL

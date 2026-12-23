// The server's defenses (docs/libraries.md#xbws), requests written by hand on a raw Socket: a body of many tiny
// chunks read in linear time, empty lines before a head bounded, the chunk grammar (sizes, extensions, trailers) and
// Transfer-Encoding checked strictly, UrlDecode in one pass, files served under a root only (traversal, NUL, a
// folder, a download name), the heads a handler gets wrong (Content-Length, statuses, interim responses, a 101 nobody
// takes), cookies RFC 6265 allows, Host and the absolute form's authority, a refused request's response read whole
// (its connection drained), Expect of HTTP/1.0 ignored, the minimum data rate both ways, WriteTimeout, MaxConnections,
// UseHttps()'s handshake time limit and stop, Start() refused while a stop runs, an OnError() block that fails.
#include "socket.ch"

#define CR_LF ( Chr( 13 ) + Chr( 10 ) )

STATIC s_oCut      // a /big response's end: 1 its write failed, 2 all of it written
STATIC s_aCookies  // SetCookie()'s arguments of each case of /cookie

PROCEDURE Main()
   LOCAL oApp := WebApplication():New(), nPort, aErrors := {}, c

   s_oCut := AtomicInt( 0 )
   s_aCookies := CookieCases()
   oApp:Get( "/a", {| oCtx | "A " + oCtx:Request():Scheme() } )
   oApp:Post( "/len", {| oCtx | LTrim( Str( Len( oCtx:Request():Body() ) ) ) + " " + ;
                                Right( oCtx:Request():Body(), 3 ) } )
   oApp:Get( "/fq", {| oCtx | Results():FileIn( "files", oCtx:Request():Query( "p", "" ) ) } )
   oApp:Get( "/plain", {| oCtx | Results():File( oCtx:Request():Query( "p", "" ) ) } )
   oApp:Get( "/dl", {| oCtx | Results():FileIn( "files", "a.txt", NIL, oCtx:Request():Query( "n" ) ) } )
   oApp:Get( "/cl-bad", {| oCtx | oCtx:Response():SetHeader( "Content-Length", "abc" ), "x" } )
   oApp:Get( "/cl-two", {| oCtx | oCtx:Response():AddHeader( "Content-Length", "1" ):AddHeader( "Content-Length", ;
                                                                                                 "1" ), "x" } )
   oApp:Get( "/cl-ok", {| oCtx | oCtx:Response():SetHeader( "Content-Length", "1" ), "x" } )
   oApp:Get( "/st-999", {| oCtx | oCtx:Response():StatusCode := 999, "x" } )
   oApp:Get( "/st-frac", {| oCtx | oCtx:Response():StatusCode := 200.5, "x" } )
   oApp:Get( "/st-103", {| oCtx | oCtx:Response():StatusCode := 103, "x" } )
   oApp:Get( "/early", @Early() )
   oApp:Get( "/hundred", @Hundred() )
   oApp:Get( "/up-only", @UpOnly() )
   oApp:Get( "/cookie", @Cookie() )
   oApp:OnError( {| oError | AAdd( aErrors, oError:description ) } )
   ? "start", oApp:Start( "http://127.0.0.1:0" )
   nPort := oApp:Port()

   Reading( nPort )
   Chunks( nPort )
   Utility()
   Files( nPort )
   Heads( nPort )
   ? "  errors", Len( aErrors )
   FOR EACH c IN aErrors
      ? "   ", c
   NEXT
   Cookies( nPort )
   Hosts( nPort )
   Refused( nPort )
   Rates( nPort )
   Connections()
   Handshakes()
   Stopping()
   Failing()
   ? "stop", oApp:Stop( 2000 ), oApp:Connections()
RETURN

STATIC PROCEDURE Reading( nPort )
   LOCAL c := "", i, nStart, cGot
   ? "-- a body of 100000 chunks of 1 byte"
   FOR i := 1 TO 100000
      c += "1" + CR_LF + Chr( 65 + i % 26 ) + CR_LF
   NEXT
   nStart := ElapsedMs()
   cGot := Talk( nPort, "POST /len HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Transfer-Encoding: chunked" + CR_LF + ;
                        "Connection: close" + CR_LF + CR_LF + c + "0" + CR_LF + CR_LF )
   ? "  in time:", ElapsedMs() - nStart < 8000
   Show( cGot )
   ? "-- empty lines before a head: 8 skipped, 9 refused"
   Show( Talk( nPort, Replicate( CR_LF, 8 ) + Get( "/a", "Connection: close" ) ) )
   Show( Talk( nPort, Replicate( CR_LF, 9 ) + Get( "/a", "Connection: close" ) ) )
   Show( Talk( nPort, { CR_LF, CR_LF, Chr( 13 ), Chr( 10 ) + Get( "/a", "Connection: close" ) } ) )
RETURN

STATIC PROCEDURE Chunks( nPort )
   LOCAL c
   ? "-- the chunk grammar"
   FOR EACH c IN { "5", "5;a", "5;a=b", "5 ; a = b ;c", "5;a=" + '"q\"x;y"', "05", ;
                   " 5", "5 ", "5;", "5;=b", "5;a=", "5;a b", "5;a" + Chr( 10 ) + "b", "5;a" + Chr( 13 ) + "b", ;
                   "5;a" + Chr( 1 ), "5;a=" + '"q', "5;a=" + '"q' + Chr( 0 ) + '"', "0x5", "5" + Chr( 9 ), "", ;
                   "10000000000000000" }
      ? "  [" + Printable( c ) + "]", ;
        Status( Talk( nPort, Chunked( c + CR_LF + "hello" + CR_LF + "0" + CR_LF + CR_LF ) ) )
   NEXT
   ? "-- trailers"
   FOR EACH c IN { "T: v", "T: v" + CR_LF + "U: w", "Bad Trailer", "T : v", "T: a" + Chr( 0 ) + "b", " folded", ;
                   "T@: v" }
      ? "  [" + Printable( c ) + "]", Status( Talk( nPort, Chunked( "5" + CR_LF + "hello" + CR_LF + "0" + CR_LF + c + ;
                                                                    CR_LF + CR_LF ) ) )
   NEXT
   ? "-- Transfer-Encoding"
   FOR EACH c IN { "chunked", ", chunked", "gzip, chunked", "chunked, chunked", "chunked, gzip", "chunked,", ",", ;
                   "chunked" + CR_LF + "Transfer-Encoding: chunked" }
      ? "  [" + Printable( c ) + "]", ;
        Status( Talk( nPort, Chunked( "5" + CR_LF + "hello" + CR_LF + "0" + CR_LF + CR_LF, c ) ) )
   NEXT
RETURN

STATIC PROCEDURE Utility()
   LOCAL oUtil := HttpUtility(), c, nStart, x
   ? "-- HttpUtility"
   FOR EACH c IN { "a%2Fb+c", "%41%42x", "", "plain", "%", "abc%", "%4", "%zz", "%4g", "50%25", "%e2%82%ac" }
      x := oUtil:UrlDecode( c, .T. )
      ? "  UrlDecode [" + c + "]", IIF( x == NIL, "NIL", "[" + Printable( x ) + "]" )
   NEXT
   c := Replicate( "%41", 300000 ) + "z"
   nStart := ElapsedMs()
   x := oUtil:UrlDecode( c )
   ? "  300000 escapes:", Len( x ), x == Replicate( "A", 300000 ) + "z", "in time:", ElapsedMs() - nStart < 5000
   FOR EACH c IN { "h", "h:8080", "h:", "[::1]", "[::1]:443", "127.0.0.1:65535", "%41.b", "a-b.c_d~e!$&'()*+,;=", ;
                   "", "a b", "h:65536", "h:-1", "h:+1", "h:123456", "u@h", "[zz]", "[::1", "[1.2]", "a:b", "%4", ;
                   "%zz", "h/x", "h:1:2" }
      x := oUtil:ParseAuthority( c )
      ? "  ParseAuthority [" + c + "]", IIF( x == NIL, "NIL", "[" + x[ 1 ] + "] " + IIF( x[ 2 ] == NIL, "NIL", ;
                                                                                   LTrim( Str( x[ 2 ] ) ) ) )
   NEXT
   FOR EACH c IN { "0", "12", "007", "999999999999999", "1000000000000000", "", "1.5", " 1", "1 ", "-1", "+1", "1e3", ;
                   "abc" }
      x := oUtil:LengthValue( c )
      ? "  LengthValue [" + c + "]", IIF( x == NIL, "NIL", LTrim( Str( x ) ) )
   NEXT
   FOR EACH c IN { 99, 100, 103, 200, 599, 600, 200.5, "200", NIL }
      ? "  IsStatus", c, oUtil:IsStatus( c )
   NEXT
RETURN

STATIC PROCEDURE Files( nPort )
   LOCAL c, oUtil := HttpUtility()
   ? "-- files under a root"
   MakeDir( "files" )
   MakeDir( "files" + "/sub" )
   WriteFile( "files/a.txt", "alpha" )
   WriteFile( "files/sub/b.txt", "beta" )
   WriteFile( "secret.txt", "secret" )
   FOR EACH c IN { "a.txt", "sub/b.txt", "sub%5Cb.txt", "./a.txt", "sub//b.txt", "sub/./b.txt", "../secret.txt", ;
                   "..%2Fsecret.txt", "sub/../../secret.txt", "sub/..", "sub/%2E%2E/a.txt", "..", "%2Fetc%2Fhosts", ;
                   "%5Csecret.txt", "C:secret.txt", "a.txt%00.png", "a.txt%0A", "sub", "", ".", "nothing.txt" }
      ? "  FileIn [" + c + "]", Status( Talk( nPort, Get( "/fq?p=" + c, "Connection: close" ) ) )
   NEXT
   FOR EACH c IN { "files/a.txt", "files/a.txt%00.png", "files/sub", "files", "nothing" }
      ? "  File [" + c + "]", Status( Talk( nPort, Get( "/plain?p=" + c, "Connection: close" ) ) )
   NEXT
   FOR EACH c IN { "report.txt", 'r"e\p' + Chr( 1 ) + "o" + Chr( 195 ) + Chr( 169 ) + "rt.txt", ;
                   "x" + CR_LF + "Set-Cookie: a=b" }
      ? "  download [" + Printable( c ) + "]", ;
        FieldOf( Talk( nPort, Get( "/dl?n=" + oUtil:UrlEncode( c ), "Connection: close" ) ), "Content-Disposition" )
   NEXT
   FErase( "files/sub/b.txt" )
   FErase( "files/a.txt" )
   FErase( "secret.txt" )
   DirRemove( "files/sub" )
   DirRemove( "files" )
RETURN

STATIC PROCEDURE Heads( nPort )
   ? "-- heads a handler gets wrong"
   Show( Talk( nPort, Get( "/cl-bad" ) + Get( "/cl-two" ) + Get( "/cl-ok" ) + Get( "/st-999" ) + Get( "/st-frac" ) + ;
                      Get( "/st-103", "Connection: close" ) ) )
   ? "-- interim responses"
   Show( Talk( nPort, Get( "/early" ) + Get( "/hundred", "Connection: close" ) ) )
   Show( Talk( nPort, "GET /early HTTP/1.0" + CR_LF + CR_LF ) )
   ? "-- a 101 whose stream nobody takes: the connection ends"
   Show( Talk( nPort, Get( "/up-only" ) + Get( "/a", "Connection: close" ) ) )
RETURN

STATIC PROCEDURE Cookies( nPort )
   LOCAL i
   ? "-- cookies"
   FOR i := 1 TO Len( s_aCookies ) + 1
      ? "  case", LTrim( Str( i ) ), ;
        FieldOf( Talk( nPort, Get( "/cookie?case=" + LTrim( Str( i ) ), "Connection: close" ) ), "Set-Cookie" )
   NEXT
RETURN

STATIC PROCEDURE Hosts( nPort )
   LOCAL c
   ? "-- Host"
   FOR EACH c IN { "t", "[::1]:8080", "127.0.0.1:65535", "example.com:", "", "%41.com", "a b", "127.0.0.1:99999", ;
                   "ex@mple", "[zz]", "[::1", "a:b", "h:+80", "%4", "h/x" }
      ? "  [" + c + "]", Status( Talk( nPort, "GET /a HTTP/1.1" + CR_LF + "Host: " + c + CR_LF + ;
                                              "Connection: close" + CR_LF + CR_LF ) )
   NEXT
   ? "  none", Status( Talk( nPort, "GET /a HTTP/1.1" + CR_LF + "Connection: close" + CR_LF + CR_LF ) )
   ? "  none, 1.0", Status( Talk( nPort, "GET /a HTTP/1.0" + CR_LF + CR_LF ) )
   ? "-- the absolute form"
   FOR EACH c IN { "http://h:80/a", "http://[::1]/a", "http://user@h/a", "http:///a", "http://h:x/a", "http://h h/a" }
      ? "  [" + c + "]", Status( Talk( nPort, "GET " + c + " HTTP/1.1" + CR_LF + "Host: t" + CR_LF + ;
                                              "Connection: close" + CR_LF + CR_LF ) )
   NEXT
RETURN

// A refused request's response reaches the client whole though the request's bytes were still coming (its
// connection drained before it closes); Expect of an HTTP/1.0 request counts for nothing.
STATIC PROCEDURE Refused( nPort )
   LOCAL oSmall := WebApplication():New(), nSmall
   ? "-- refused requests, read whole"
   oSmall:Options():MaxBodySize := 2000
   oSmall:Options():MaxHeaderSize := 1000
   oSmall:Post( "/len", {| oCtx | LTrim( Str( Len( oCtx:Request():Body() ) ) ) } )
   ? "start small", oSmall:Start( "http://127.0.0.1:0" )
   nSmall := oSmall:Port()
   Show( Talk( nSmall, Post( "/len", Replicate( "z", 50000 ) ) ) )
   Show( Talk( nSmall, "POST /len HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Transfer-Encoding: chunked" + CR_LF + ;
                       CR_LF + "c350" + CR_LF + Replicate( "z", 50000 ) + CR_LF + "0" + CR_LF + CR_LF ) )
   Show( Talk( nSmall, Get( "/len", "X-Big: " + Replicate( "y", 1000 ) ) + Replicate( "more", 10000 ) ) )
   Show( Talk( nSmall, "GARBAGE" + CR_LF + CR_LF + Replicate( "more", 10000 ) ) )
   ? "-- Expect of HTTP/1.0"
   Show( Talk( nPort, "POST /len HTTP/1.0" + CR_LF + "Content-Length: 3" + CR_LF + "Expect: 100-continue" + CR_LF + ;
                      CR_LF + "old" ) )
   Show( Talk( nPort, "POST /len HTTP/1.0" + CR_LF + "Content-Length: 3" + CR_LF + "Expect: weird" + CR_LF + CR_LF + ;
                      "old" ) )
   ? "stop small", oSmall:Stop( 2000 )
RETURN

// The minimum data rate: a body that trickles is refused (408) once the grace passed, where the default rate takes
// it; a client that reads nothing ends a response, by the rate or by WriteTimeout.
STATIC PROCEDURE Rates( nPort )
   LOCAL oRate := WebApplication():New(), oWrite := WebApplication():New(), aSlow := {}, i
   ? "-- the minimum data rate, WriteTimeout"
   oRate:Options():MinDataRate := 50000000
   oRate:Options():MinDataRateGrace := 200
   oRate:Post( "/len", {| oCtx | LTrim( Str( Len( oCtx:Request():Body() ) ) ) } )
   oRate:Get( "/big", @Big() )
   oWrite:Options():MinDataRate := 0
   oWrite:Options():WriteTimeout := 300
   oWrite:Get( "/big", @Big() )
   ? "start", oRate:Start( "http://127.0.0.1:0" ), oWrite:Start( "http://127.0.0.1:0" )
   AAdd( aSlow, "POST /len HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Content-Length: 20" + CR_LF + ;
                "Connection: close" + CR_LF + CR_LF )
   FOR i := 1 TO 20
      AAdd( aSlow, Chr( 96 + i ) )
   NEXT
   Show( Talk( oRate:Port(), aSlow ) )
   Show( Talk( nPort, aSlow ) )
   ? "  rate: cut", Unread( oRate:Port() )
   ? "  WriteTimeout: cut", Unread( oWrite:Port() )
   ? "stop", oRate:Stop( 2000 ), oWrite:Stop( 2000 )
RETURN

// MaxConnections: with two open, a third is closed when accepted; once they closed, a new one is served.
STATIC PROCEDURE Connections()
   LOCAL oFew := WebApplication():New(), aSocks := { Socket():New(), Socket():New() }, oSock, nStart, cGot
   ? "-- MaxConnections"
   oFew:Options():MaxConnections := 2
   oFew:Get( "/a", {|| "few" } )
   ? "start", oFew:Start( "http://127.0.0.1:0" )
   FOR EACH oSock IN aSocks
      oSock:Connect( "127.0.0.1", oFew:Port(), 5000 )
   NEXT
   WaitFor( {|| oFew:Connections() == 2 } )
   ? "  open:", oFew:Connections()
   nStart := ElapsedMs()
   cGot := Talk( oFew:Port(), Get( "/a", "Connection: close" ) )
   ? "  a third closed at once:", cGot == "", ElapsedMs() - nStart < 3000
   AEval( aSocks, {| o | o:Close() } )
   WaitFor( {|| oFew:Connections() == 0 } )
   Show( Talk( oFew:Port(), Get( "/a", "Connection: close" ) ) )
   ? "stop", oFew:Stop( 2000 )
RETURN

// UseHttps()'s stream (here: the socket itself once the client said "hello") within HandshakeTimeout, counted while
// it is made; one that never comes is closed at the time limit, or when the server stops.
STATIC PROCEDURE Handshakes()
   LOCAL oTls := WebApplication():New(), oSock := Socket():New(), nStart, cGot
   ? "-- UseHttps() handshakes"
   oTls:Options():HandshakeTimeout := 300
   oTls:UseHttps( {| oSocket | Hello( oSocket ) } )
   oTls:Get( "/a", {| oCtx | "A " + oCtx:Request():Scheme() } )
   ? "start", oTls:Start( "https://127.0.0.1:0" )
   Show( Talk( oTls:Port(), "hello" + Get( "/a", "Connection: close" ) ) )
   oSock:Connect( "127.0.0.1", oTls:Port(), 5000 )
   WaitFor( {|| oTls:Connections() == 1 } )
   ? "  counted while it is made:", oTls:Connections()
   nStart := ElapsedMs()
   cGot := ReadAll( oSock )
   ? "  closed at the time limit:", cGot == "", ElapsedMs() - nStart < 3000
   oSock:Close()
   WaitFor( {|| oTls:Connections() == 0 } )
   oSock := Socket():New()
   oSock:Connect( "127.0.0.1", oTls:Port(), 5000 )
   WaitFor( {|| oTls:Connections() == 1 } )
   nStart := ElapsedMs()
   oTls:Options():HandshakeTimeout := 30000
   ? "  stopped while one is made:", oTls:Stop( 2000 ), ReadAll( oSock ) == "", ElapsedMs() - nStart < 3000, ;
     oTls:Connections()
   oSock:Close()
RETURN

// Start() while a stop waits for a request under way is refused; after it, the application starts again.
STATIC PROCEDURE Stopping()
   LOCAL oApp := WebApplication():New(), oClient := HttpClient():New(), oHeld, oStop
   ? "-- Start() while stopping"
   oApp:Get( "/hold", @Hold() )
   oApp:Get( "/a", {|| "again" } )
   ? "start", oApp:Start( "http://127.0.0.1:0" )
   oHeld := oClient:GetAsync( "http://127.0.0.1:" + LTrim( Str( oApp:Port() ) ) + "/hold" )
   TaskDelay( 150 ):Wait()
   oStop := oApp:StopAsync( 3000 )
   ? "  start while stopping:", oApp:Start( "http://127.0.0.1:0" ), oApp:ErrorText()
   ? "  stopped in time:", oStop:Result, "held:", oHeld:Result:Body()
   ? "  start again:", oApp:Start( "http://127.0.0.1:0" ), ;
     oClient:Get( "http://127.0.0.1:" + LTrim( Str( oApp:Port() ) ) + "/a" ):Body()
   oClient:Close()
   ? "stop", oApp:Stop( 2000 )
RETURN

// An OnError() block that fails itself: the request still gets its 500, the connection goes on and ends as any.
STATIC PROCEDURE Failing()
   LOCAL oApp := WebApplication():New()
   ? "-- an OnError() block that fails"
   oApp:OnError( {| oError | oError:description + 1 } )
   oApp:Get( "/boom", {|| 1 + "x" } )
   oApp:Get( "/a", {|| "fine" } )
   ? "start", oApp:Start( "http://127.0.0.1:0" )
   Show( Talk( oApp:Port(), Get( "/boom" ) + Get( "/a", "Connection: close" ) ) )
   WaitFor( {|| oApp:Connections() == 0 } )
   ? "  connections:", oApp:Connections()
   ? "stop", oApp:Stop( 2000 )
RETURN

// The cases of /cookie: name, value, options.
STATIC FUNCTION CookieCases()
RETURN { { "id", "abc", NIL }, ;
         { "id", '"q"', { "SameSite" => "lax", "Domain" => ".example.com", "MaxAge" => 60, "Secure" => .T., ;
                          "HttpOnly" => .T. } }, ;
         { "id", "v", { "Expires" => 0, "Path" => "/a b" } }, ;
         { "a b", "v", NIL }, ;
         { "", "v", NIL }, ;
         { "id", "x;y", NIL }, ;
         { "id", "x y", NIL }, ;
         { "id", 'x"y', NIL }, ;
         { "id", "x,y", NIL }, ;
         { "id", "x\y", NIL }, ;
         { "id", "x" + CR_LF + "Set-Cookie: evil=1", NIL }, ;
         { "id", "caf" + Chr( 195 ) + Chr( 169 ), NIL }, ;
         { "id", "v", { "Path" => "/a;Secure" } }, ;
         { "id", "v", { "Path" => "/a" + Chr( 1 ) } }, ;
         { "id", "v", { "Domain" => "evil.com; x" } }, ;
         { "id", "v", { "Domain" => "." } }, ;
         { "id", "v", { "Domain" => "a..b" } }, ;
         { "id", "v", { "SameSite" => "Weird" } }, ;
         { "id", "v", { "MaxAge" => "10" } }, ;
         { "id", "v", { "Expires" => "x" } }, ;
         { "id", 5, NIL } }

// Case n of CookieCases(); one past them: DeleteCookie().
STATIC FUNCTION Cookie( oCtx )
   LOCAL n := Val( oCtx:Request():Query( "case", "0" ) ), a
   IF n > Len( s_aCookies )
      oCtx:Response():DeleteCookie( "id" )
      RETURN "deleted"
   ENDIF
   a := s_aCookies[ n ]
   oCtx:Response():SetCookie( a[ 1 ], a[ 2 ], a[ 3 ] )
RETURN "set"

// 103 Early Hints, then the response.
STATIC ASYNC FUNCTION Early( oCtx )
   ? "  103 written:", AWAIT oCtx:Exchange():WriteHeadAsync( 103, { { "Link", "</s.css>; rel=preload" } } ), ;
     oCtx:Exchange():IsHeadWritten()
RETURN "final"

// 100 Continue without Expect: nothing is sent.
STATIC ASYNC FUNCTION Hundred( oCtx )
   AWAIT oCtx:Exchange():WriteHeadAsync( 100 )
RETURN "after"

STATIC ASYNC FUNCTION UpOnly( oCtx )
   AWAIT oCtx:Exchange():WriteHeadAsync( 101, { { "Upgrade", "echo" }, { "Connection", "Upgrade" } } )
RETURN NIL

// 64 MB in blocks, until a write fails.
STATIC ASYNC FUNCTION Big( oCtx )
   LOCAL oResp := oCtx:Response(), cBlock := Replicate( "b", 65536 ), i
   FOR i := 1 TO 1024
      IF ( AWAIT oResp:WriteAsync( cBlock ) ) < 0
         s_oCut:Value := 1
         RETURN NIL
      ENDIF
   NEXT
   s_oCut:Value := 2
RETURN NIL

STATIC ASYNC FUNCTION Hello( oSocket )
   LOCAL c := AWAIT oSocket:ReceiveAsync( 5 )
RETURN IIF( c == "hello", oSocket, NIL )

STATIC ASYNC FUNCTION Hold()
   AWAIT TaskDelay( 400 )
RETURN "held"

// GET /big on a connection that reads nothing: whether the response's write failed (within 10 s).
STATIC FUNCTION Unread( nPort )
   LOCAL oSock := Socket():New(), lCut
   s_oCut:Value := 0
   oSock:Connect( "127.0.0.1", nPort, 5000 )
   oSock:Send( Get( "/big", "Connection: close" ) )
   WaitFor( {|| s_oCut:Value != 0 }, 10000 )
   lCut := s_oCut:Value == 1
   oSock:Close()
RETURN lCut

STATIC PROCEDURE WriteFile( cName, cText )
   LOCAL nHandle := FCreate( cName )
   FWrite( nHandle, cText )
   FClose( nHandle )
RETURN

STATIC PROCEDURE WaitFor( bDone, nMost )
   LOCAL nEnd := ElapsedMs() + IIF( nMost == NIL, 3000, nMost )
   DO WHILE ! Eval( bDone ) .AND. ElapsedMs() < nEnd
      TaskDelay( 10 ):Wait()
   ENDDO
RETURN

STATIC FUNCTION Chunked( cBody, cCoding )
RETURN "POST /len HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Transfer-Encoding: " + ;
       IIF( cCoding == NIL, "chunked", cCoding ) + CR_LF + "Connection: close" + CR_LF + CR_LF + cBody

STATIC FUNCTION Get( cPath, cField )
RETURN "GET " + cPath + " HTTP/1.1" + CR_LF + "Host: test" + CR_LF + IIF( cField == NIL, "", cField + CR_LF ) + CR_LF

STATIC FUNCTION Post( cPath, cBody )
RETURN "POST " + cPath + " HTTP/1.1" + CR_LF + "Host: test" + CR_LF + ;
       "Content-Length: " + LTrim( Str( Len( cBody ) ) ) + CR_LF + CR_LF + cBody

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

// The first response's status and body ("closed" when nothing came).
STATIC FUNCTION Status( cGot )
   LOCAL nAt := At( CR_LF + CR_LF, cGot )
   IF cGot == ""
      RETURN "closed"
   ENDIF
RETURN SubStr( cGot, 10, 3 ) + " " + Printable( SubStr( cGot, nAt + 4, 40 ) )

// The first response's status and the value of a field ("-" when it has none).
STATIC FUNCTION FieldOf( cGot, cName )
   LOCAL cLine
   FOR EACH cLine IN Left( cGot, At( CR_LF + CR_LF, cGot ) ):Split( CR_LF )
      IF Lower( Left( cLine, Len( cName ) + 2 ) ) == Lower( cName ) + ": "
         RETURN SubStr( cGot, 10, 3 ) + " " + Printable( SubStr( cLine, Len( cName ) + 3 ) )
      ENDIF
   NEXT
RETURN SubStr( cGot, 10, 3 ) + " -"

// Control bytes and those past 126 as \xNN.
STATIC FUNCTION Printable( c )
   LOCAL cOut := "", i, n
   FOR i := 1 TO Len( c )
      n := Asc( SubStr( c, i, 1 ) )
      cOut += IIF( n < 32 .OR. n > 126, "\x" + Right( "0" + HttpUtility():Hex( n ), 2 ), Chr( n ) )
   NEXT
RETURN cOut

STATIC PROCEDURE Show( cGot )
   ? "  ->", IIF( cGot == "", "(closed, nothing sent)", "" )
   ? "    " + Lines( cGot )
RETURN

// The responses' lines; a body longer than 60 bytes as its length and ends; the Date field's value masked.
STATIC FUNCTION Lines( cGot )
   LOCAL cOut := "", cLine
   FOR EACH cLine IN cGot:Split( CR_LF )
      IF Left( cLine, 6 ) == "Date: "
         cLine := "Date: (a date)"
      ELSEIF Len( cLine ) > 60
         cLine := "(" + LTrim( Str( Len( cLine ) ) ) + " bytes: " + Left( cLine, 6 ) + "..." + Right( cLine, 6 ) + ")"
      ENDIF
      cOut += Printable( cLine ) + " / "
   NEXT
RETURN cOut

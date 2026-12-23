// The server's defenses (docs/libraries.md#xbws), requests written by hand on a raw Socket: a body of many tiny
// chunks read in linear time, empty lines before a head bounded, the chunk grammar (sizes, extensions, trailers) and
// Transfer-Encoding checked strictly (a coding before chunked: 501), a chunk's CRLF split across reads, trailers
// within MaxHeaderSize, UrlDecode in one pass, IPv6 addresses by their grammar, HTTP dates in range, files served
// beneath a root only (traversal, NUL, a folder, dot files, Windows device names, links inside the root, junctions on
// Windows, a pipe, hard links unless allowed, hidden and system entries, a download name), a file's handle closed when
// its response fails, the heads a handler gets wrong (Content-Length, statuses, interim responses and their fields, a
// 101 nobody takes, no head at all: 500), cookies RFC 6265 allows, Host and the absolute form's authority, a refused
// request's response read whole (its connection drained, at most 64 KB or 1 s, told apart by the bytes sent), Expect
// of HTTP/1.0 ignored and a handler's own 100, the minimum data rate both ways (the default rate too, its grace
// shortened), WriteTimeout, MaxConnections, UseHttps()'s handshake time limit and stop, Start() refused while a stop
// runs, two stops at once (the second's shorter time taken, a longer one not), an OnError() block that fails, the
// report of a Break() value that is no Error, a stream another protocol took without a 101 (no 500 written on it),
// FileIn()'s options checked (no hash, a key unknown or in another letter case, a value not logical: a 500).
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
   oApp:Get( "/fh", {| oCtx | Results():FileIn( "files", oCtx:Request():Query( "p", "" ), NIL, NIL, ;
                                                { "Hidden" => .T. } ) } )
   oApp:Get( "/fl", {| oCtx | Results():FileIn( "files", oCtx:Request():Query( "p", "" ), NIL, NIL, ;
                                                { "HardLinks" => .T. } ) } )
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
   oApp:Get( "/early-fields", @EarlyFields() )
   oApp:Post( "/own100", @Own100() )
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
                   "chunked" + CR_LF + "Transfer-Encoding: chunked", "gzip", "identity, chunked", "x" }
      ? "  [" + Printable( c ) + "]", ;
        Status( Talk( nPort, Chunked( "5" + CR_LF + "hello" + CR_LF + "0" + CR_LF + CR_LF, c ) ) )
   NEXT
   ? "-- a chunk's CRLF split across reads"
   ? "  size line", Status( Talk( nPort, { Chunked( "5" + Chr( 13 ) ), Chr( 10 ) + "hello" + CR_LF + "0" + CR_LF + ;
                                           CR_LF } ) )
   ? "  after the data", Status( Talk( nPort, { Chunked( "5" + CR_LF + "hello" + Chr( 13 ) ), ;
                                                Chr( 10 ) + "0" + CR_LF + CR_LF } ) )
   ? "  the last line", Status( Talk( nPort, { Chunked( "5" + CR_LF + "hello" + CR_LF + "0" + CR_LF + Chr( 13 ) ), ;
                                               Chr( 10 ) } ) )
   ? "-- trailers within MaxHeaderSize (32768), not a chunk line's limit"
   ? "  a 2000-byte trailer", Status( Talk( nPort, Chunked( "5" + CR_LF + "hello" + CR_LF + "0" + CR_LF + "T: " + ;
                                                            Replicate( "t", 1997 ) + CR_LF + CR_LF ) ) )
   ? "  a 40000-byte trailer", Status( Talk( nPort, Chunked( "5" + CR_LF + "hello" + CR_LF + "0" + CR_LF + "T: " + ;
                                                             Replicate( "t", 39997 ) + CR_LF + CR_LF ) ) )
   ? "  20 trailers of 1700 bytes", Status( Talk( nPort, Chunked( "5" + CR_LF + "hello" + CR_LF + "0" + CR_LF + ;
                                                                  Replicate( "T: " + Replicate( "t", 1697 ) + CR_LF, ;
                                                                             20 ) + CR_LF ) ) )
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
                   "%zz", "h/x", "h:1:2", ":80", "[::ffff:1.2.3.4]:8", "[1::2::3]", "[::1%25eth0]", "[v1.x]", ;
                   "[1:2:3:4:5:6:7:8:9]", "[]", "[::1]x" }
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
   FOR EACH c IN { 99, 100, 101, 103, 199, 200 }
      ? "  IsInterim", c, oUtil:IsInterim( c )
   NEXT
   FOR EACH c IN { "::", "::1", "1::", "1:2:3:4:5:6:7:8", "1:2:3:4:5:6:7::", "::2:3:4:5:6:7:8", "fe80::1:2", ;
                   "::ffff:1.2.3.4", "1:2:3:4:5:6:1.2.3.4", "::1.2.3.4", "ABCD:ef01::", ;
                   "1:2:3:4:5:6:7:8:9", "1:2:3:4:5:6:7", "1::2::3", ":1::", "1:::2", ":::", "1:", ":1", "12345::", ;
                   "::g", "1.2.3.4", "1.2.3.4::", "1:2:3:4:5:6:7:1.2.3.4", "::256.1.1.1", "::01.1.1.1", ;
                   "::1.2.3", "::1%25eth0", "fe80::1%eth0", "v1.x", "", ":" }
      ? "  IsIPv6 [" + c + "]", oUtil:IsIPv6( c )
   NEXT
   FOR EACH c IN { 0, 784111777, 253402300799, 253402300800, -1, 1.5, "0", NIL }
      x := IIF( c == NIL, "(now)", oUtil:HttpDate( c ) )
      ? "  HttpDate", c, IIF( x == NIL, "NIL", x )
   NEXT
   FOR EACH c IN { "  a b  ", Chr( 9 ) + "a" + Chr( 9 ), "", "   ", "a" }
      ? "  TrimBlanks [" + Printable( c ) + "]", "[" + Printable( oUtil:TrimBlanks( c ) ) + "]"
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
   WriteFile( "files/.env", "env" )
   MakeDir( "files/.git" )
   WriteFile( "files/.git/config", "git" )
   WriteFile( "files/sub/.hidden", "hidden" )
   FOR EACH c IN { "a.txt", "sub/b.txt", "sub%5Cb.txt", "./a.txt", "sub//b.txt", "sub/./b.txt", "../secret.txt", ;
                   "..%2Fsecret.txt", "sub/../../secret.txt", "sub/..", "sub/%2E%2E/a.txt", "..", "%2Fetc%2Fhosts", ;
                   "%5Csecret.txt", "C:secret.txt", "a.txt%00.png", "a.txt%0A", "sub", "", ".", "nothing.txt", ;
                   ".env", ".git/config", "sub/.hidden", "sub/.", "CON", "con.txt", "NUL.tar.gz", "aux", "PRN.x", ;
                   "COM1", "com9.log", "LPT0", "COM%C2%B9", "lpt%C2%B3.txt", "CONIN$", "conout$.txt", "NUL%20.txt", ;
                   "COM10", "CONSOLE", "a.txt.", "a.txt%20", "sub./b.txt", "a*b", "a%3Fb", "a%22b", "a<b", "a>b", ;
                   "a%7Cb" }
      ? "  FileIn [" + c + "]", Status( Talk( nPort, Get( "/fq?p=" + c, "Connection: close" ) ) )
   NEXT
   FOR EACH c IN { ".env", ".git/config", "sub/.hidden", "a.txt", "CON", ".." }
      ? "  FileIn, hidden allowed [" + c + "]", Status( Talk( nPort, Get( "/fh?p=" + c, "Connection: close" ) ) )
   NEXT
   Linked( nPort )
   FOR EACH c IN { "files/a.txt", "files/a.txt%00.png", "files/sub", "files", "nothing" }
      ? "  File [" + c + "]", Status( Talk( nPort, Get( "/plain?p=" + c, "Connection: close" ) ) )
   NEXT
   FOR EACH c IN { "report.txt", 'r"e\p' + Chr( 1 ) + "o" + Chr( 195 ) + Chr( 169 ) + "rt.txt", ;
                   "x" + CR_LF + "Set-Cookie: a=b" }
      ? "  download [" + Printable( c ) + "]", ;
        FieldOf( Talk( nPort, Get( "/dl?n=" + oUtil:UrlEncode( c ), "Connection: close" ) ), "Content-Disposition" )
   NEXT
   FErase( "files/sub/b.txt" )
   FErase( "files/sub/.hidden" )
   FErase( "files/.git/config" )
   FErase( "files/.env" )
   FErase( "files/a.txt" )
   FErase( "secret.txt" )
   DirRemove( "files/.git" )
   DirRemove( "files/sub" )
   DirRemove( "files" )
RETURN

// Symbolic links inside the root, made at run time: never followed, whether they lead out or stay inside; a pipe
// there is no file. Windows makes links only where the account may (and has no pipes among files): without them the
// lines expected are shown, with nothing to refuse.
STATIC PROCEDURE Linked( nPort )
   LOCAL c, lFiles := .T.
#ifdef __PLATFORM__WINDOWS
   LOCAL cHere := DiskName() + ":\" + CurDir()
   RUN mklink files\out.txt ..\secret.txt > NUL 2>&1
   RUN ( "mklink /J files\up " + cHere + " > NUL 2>&1" )
   RUN ( "mklink /J files\inner " + cHere + "\files\sub > NUL 2>&1" )
   RUN mklink files\same.txt a.txt > NUL 2>&1
   RUN mklink /H files\hard.txt secret.txt > NUL 2>&1
   lFiles := Len( Directory( "files\out.txt", "HSD" ) ) > 0 // symbolic links to files need a privilege
#else
   RUN ln -s ../secret.txt files/out.txt
   RUN ln -s .. files/up
   RUN ln -s sub files/inner
   RUN ln -s a.txt files/same.txt
   RUN ln secret.txt files/hard.txt
   RUN mkfifo files/pipe
#endif
   FOR EACH c IN { "out.txt", "up/secret.txt", "inner/b.txt", "same.txt", "pipe", "hard.txt" }
      ? "  FileIn [" + c + "]", Status( Talk( nPort, Get( "/fq?p=" + c, "Connection: close" ) ) )
   NEXT
   ? "  FileIn [hard.txt], HardLinks", Status( Talk( nPort, Get( "/fl?p=hard.txt", "Connection: close" ) ) )
   IF lFiles
      ? "  File [files/out.txt]", Status( Talk( nPort, Get( "/plain?p=files/out.txt", "Connection: close" ) ) )
   ELSE
      ? "  File [files/out.txt]", "200 secret"
   ENDIF
#ifdef __PLATFORM__WINDOWS
   RUN rmdir files\up files\inner > NUL 2>&1
   RUN del files\out.txt files\same.txt > NUL 2>&1
#else
   RUN rm files/out.txt files/up files/inner files/same.txt files/pipe
#endif
   FErase( "files/hard.txt" )
   Attributes( nPort )
   Closed()
RETURN

// A file's response that fails after the file opened (a content type that cannot be written: a 500): its handle is
// closed all the same, so that such requests do not use up the descriptors (counted on Linux only: elsewhere both
// counts are 0). Its own server, whose reports of the 500s are kept but for the first route's. FileIn()'s options too.
STATIC PROCEDURE Closed()
   LOCAL oApp := WebApplication():New(), nBefore, i, cStatus, aReports := {}, xOptions
   oApp:OnError( {| oError | IIF( oError:operation == "RESULTS:FILEIN", AAdd( aReports, oError:description ), NIL ) } )
   oApp:Get( "/fbad", {|| Results():File( "files/a.txt", "text/plain" + CR_LF + "X-Evil: 1" ) } )
   oApp:Get( "/fo", {|| Results():FileIn( "files", "a.txt", NIL, NIL, xOptions ) } )
   oApp:Start( "http://127.0.0.1:0" )
   nBefore := Len( Directory( "/proc/self/fd/*", "HSD" ) )
   FOR i := 1 TO 30
      cStatus := Status( Talk( oApp:Port(), Get( "/fbad", "Connection: close" ) ) )
   NEXT
   ? "  a file's response that fails:", cStatus, "descriptors grew past 10:", ;
     Len( Directory( "/proc/self/fd/*", "HSD" ) ) > nBefore + 10
   FOR EACH xOptions IN { NIL, { => }, { "Hidden" => .T., "HardLinks" => .F. }, "Hidden", { "hidden" => .T. }, ;
                          { "Hidden" => 1 }, { "Other" => .T. }, { 1 => .T. } }
      ? "  FileIn() options", JsonEncode( xOptions ), Status( Talk( oApp:Port(), Get( "/fo", "Connection: close" ) ) )
   NEXT
   AEval( aReports, {| c | QOut( "    reported:", c ) } )
   ? "  stop:", oApp:Stop( 2000 )
RETURN

// Windows' hidden and system attributes (attrib +h, +s) refuse a file as a dot does, but with Hidden. POSIX systems
// have no such attributes (a dot is their hidden mark): the lines expected are shown.
STATIC PROCEDURE Attributes( nPort )
   LOCAL c
#ifdef __PLATFORM__WINDOWS
   WriteFile( "files/hid.txt", "hidden" )
   WriteFile( "files/sys.txt", "system" )
   RUN attrib +h files\hid.txt > NUL 2>&1
   RUN attrib +s files\sys.txt > NUL 2>&1
   FOR EACH c IN { "hid.txt", "sys.txt" }
      ? "  FileIn [" + c + "]", Status( Talk( nPort, Get( "/fq?p=" + c, "Connection: close" ) ) )
      ? "  FileIn [" + c + "], Hidden", Status( Talk( nPort, Get( "/fh?p=" + c, "Connection: close" ) ) )
   NEXT
   RUN attrib -h -s files\hid.txt > NUL 2>&1
   RUN attrib -h -s files\sys.txt > NUL 2>&1
   FErase( "files/hid.txt" )
   FErase( "files/sys.txt" )
#else
   FOR EACH c IN { { "hid.txt", "hidden" }, { "sys.txt", "system" } }
      ? "  FileIn [" + c[ 1 ] + "]", "404 Not Found"
      ? "  FileIn [" + c[ 1 ] + "], Hidden", "200 " + c[ 2 ]
   NEXT
#endif
RETURN

STATIC PROCEDURE Heads( nPort )
   ? "-- heads a handler gets wrong"
   Show( Talk( nPort, Get( "/cl-bad" ) + Get( "/cl-two" ) + Get( "/cl-ok" ) + Get( "/st-999" ) + Get( "/st-frac" ) + ;
                      Get( "/st-103", "Connection: close" ) ) )
   ? "-- interim responses"
   Show( Talk( nPort, Get( "/early" ) + Get( "/hundred", "Connection: close" ) ) )
   Show( Talk( nPort, Get( "/early-fields", "Connection: close" ) ) )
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
                   "ex@mple", "[zz]", "[::1", "a:b", "h:+80", "%4", "h/x", ":80", ":", "[fe80::1%25eth0]", "[v1.x]", ;
                   "[1::2::3]", "[::ffff:1.2.3.4]" }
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
   ? "-- a drain's limits: 64 KB, 1 s"
   ? "  a client that floods:", Flood( nSmall, 16384, 0 )
   ? "  a client that trickles:", Flood( nSmall, 1024, 50 )
   ? "-- Expect of HTTP/1.0"
   Show( Talk( nPort, "POST /len HTTP/1.0" + CR_LF + "Content-Length: 3" + CR_LF + "Expect: 100-continue" + CR_LF + ;
                      CR_LF + "old" ) )
   Show( Talk( nPort, "POST /len HTTP/1.0" + CR_LF + "Content-Length: 3" + CR_LF + "Expect: weird" + CR_LF + CR_LF + ;
                      "old" ) )
   ? "-- Expect with the handler's own 100: one 100 goes out"
   Show( Talk( nPort, "POST /own100 HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Content-Length: 3" + CR_LF + ;
                      "Expect: 100-continue" + CR_LF + "Connection: close" + CR_LF + CR_LF + "abc" ) )
   ? "stop small", oSmall:Stop( 2000 )
RETURN

// The minimum data rate: a body that trickles is refused (408) once the grace passed, where the default rate takes
// it; a client that reads nothing ends a response, by the rate or by WriteTimeout.
STATIC PROCEDURE Rates( nPort )
   LOCAL oRate := WebApplication():New(), oWrite := WebApplication():New(), oGrace := WebApplication():New()
   LOCAL aSlow := {}, i
   ? "-- the minimum data rate, WriteTimeout"
   oGrace:Options():MinDataRateGrace := 500 // the default rate, its grace shortened
   oGrace:Post( "/len", {| oCtx | LTrim( Str( Len( oCtx:Request():Body() ) ) ) } )
   oRate:Options():MinDataRate := 50000000
   oRate:Options():MinDataRateGrace := 200
   oRate:Post( "/len", {| oCtx | LTrim( Str( Len( oCtx:Request():Body() ) ) ) } )
   oRate:Get( "/big", @Big() )
   oWrite:Options():MinDataRate := 0
   oWrite:Options():WriteTimeout := 300
   oWrite:Get( "/big", @Big() )
   ? "start", oRate:Start( "http://127.0.0.1:0" ), oWrite:Start( "http://127.0.0.1:0" ), ;
     oGrace:Start( "http://127.0.0.1:0" )
   AAdd( aSlow, "POST /len HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Content-Length: 20" + CR_LF + ;
                "Connection: close" + CR_LF + CR_LF )
   FOR i := 1 TO 20
      AAdd( aSlow, Chr( 96 + i ) )
   NEXT
   Show( Talk( oRate:Port(), aSlow ) )
   Show( Talk( nPort, aSlow ) )
   aSlow := { "POST /len HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Content-Length: 300" + CR_LF + ;
              "Connection: close" + CR_LF + CR_LF }
   FOR i := 1 TO 60 // 33 bytes a second at most, under the default 240: cut once the grace passed, a 408 whenever
      AAdd( aSlow, "s" ) // (the 300 bytes never all come)
   NEXT
   ? "  the default rate:", Status( Talk( oGrace:Port(), aSlow ) )
   ? "  rate: cut", Unread( oRate:Port() )
   ? "  WriteTimeout: cut", Unread( oWrite:Port() )
   ? "stop", oRate:Stop( 2000 ), oWrite:Stop( 2000 ), oGrace:Stop( 2000 )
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

// An OnError() block that fails itself: the request still gets its 500, the connection goes on and ends as any. The
// report of a Break() value that is no Error (Development's 500 shows it): BREAK and its class or type.
STATIC PROCEDURE Failing()
   LOCAL oApp := WebApplication():New(), oDev := WebApplication():New(), oBare := NoHeadApp():New()
   LOCAL oTake := TakeApp():New(), oTwice := WebApplication():New(), aStops, oTalk, nStart
   ? "-- an OnError() block that fails"
   oApp:OnError( {| oError | oError:description + 1 } )
   oApp:Get( "/boom", {|| 1 + "x" } )
   oApp:Get( "/a", {|| "fine" } )
   ? "start", oApp:Start( "http://127.0.0.1:0" )
   Show( Talk( oApp:Port(), Get( "/boom" ) + Get( "/a", "Connection: close" ) ) )
   WaitFor( {|| oApp:Connections() == 0 } )
   ? "  connections:", oApp:Connections()
   ? "stop", oApp:Stop( 2000 )
   ? "-- Break() of a value that is no Error"
   oDev:Options():Development := .T.
   oDev:OnError( {|| NIL } )
   oDev:Get( "/object", {|| Break( HttpUtility() ) } )
   oDev:Get( "/number", {|| Break( 42 ) } )
   oDev:Get( "/error", {|| 1 + "x" } )
   ? "start", oDev:Start( "http://127.0.0.1:0" )
   ? "  an object:", Status( Talk( oDev:Port(), Get( "/object", "Connection: close" ) ) )
   ? "  a number:", Status( Talk( oDev:Port(), Get( "/number", "Connection: close" ) ) )
   ? "  an Error:", Status( Talk( oDev:Port(), Get( "/error", "Connection: close" ) ) )
   ? "stop", oDev:Stop( 2000 )
   ? "-- a serve that writes no head: 500, the connection goes on"
   ? "start", oBare:Start( "http://127.0.0.1:0" )
   Show( Talk( oBare:Port(), Get( "/x" ) + Get( "/y", "Connection: close" ) ) )
   Show( Talk( oBare:Port(), "HEAD /x HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Connection: close" + CR_LF + CR_LF ) )
   Show( Talk( oBare:Port(), Post( "/x", "unread" ) ) )
   ? "stop", oBare:Stop( 2000 ), "running:", oBare:IsRunning(), "stop again:", oBare:Stop( 2000 )
   ? "-- a stream another protocol took without a 101: no 500 on it"
   ? "start", oTake:Start( "http://127.0.0.1:0" )
   ? "  got:", Printable( Talk( oTake:Port(), Get( "/x" ) ) )
   ? "stop", oTake:Stop( 2000 )
   ? "-- two stops at once: the second waits for the first, and has its result"
   oTwice:Get( "/slow", @Later() )
   ? "start", oTwice:Start( "http://127.0.0.1:0" )
   oTalk := TalkLater( oTwice:Port(), Get( "/slow", "Connection: close" ) )
   WaitFor( {|| oTwice:Connections() > 0 } )
   TaskDelay( 50 ):Wait()
   aStops := { oTwice:StopAsync( 10 ), oTwice:StopAsync( 2000 ) } // the first gives 10 ms: the request is aborted
   TaskWhenAll( aStops ):Wait()
   ? "  results:", aStops[ 1 ]:Result, aStops[ 2 ]:Result, "running:", oTwice:IsRunning(), ;
     "the request:", Status( oTalk:Result )
   ? "-- two stops at once: the second's shorter time ends the wait of the first"
   ? "start", oTwice:Start( "http://127.0.0.1:0" )
   oTalk := TalkLater( oTwice:Port(), Get( "/slow", "Connection: close" ) )
   WaitFor( {|| oTwice:Connections() > 0 } )
   TaskDelay( 50 ):Wait()
   nStart := ElapsedMs()
   aStops := { oTwice:StopAsync( 10000 ) }
   TaskDelay( 50 ):Wait()
   AAdd( aStops, oTwice:StopAsync( 10 ) )
   TaskWhenAll( aStops ):Wait()
   ? "  results:", aStops[ 1 ]:Result, aStops[ 2 ]:Result, "running:", oTwice:IsRunning(), ;
     "within 1.5 s:", ElapsedMs() - nStart < 1500, "the request:", Status( oTalk:Result )
RETURN

// A transport's user that takes the connection's stream (a protocol without an Upgrade) and answers on it in its own
// bytes, later: the exchange writes nothing more on that stream.
CLASS TakeApp INHERIT WebApplication
   EXPORTED:
   ASYNC METHOD HandleAsync( oExchange )
ENDCLASS

ASYNC METHOD HandleAsync( oExchange ) CLASS TakeApp
   LOCAL aTaken := AWAIT oExchange:TakeStreamAsync(), oStream := aTaken[ 1 ]
   TaskRun( {|| TaskDelay( 300 ):Wait(), oStream:Send( "RAW" ), oStream:Close() } )
RETURN NIL

// A request sent on a flow of its own: a task of what came back.
STATIC FUNCTION TalkLater( nPort, cSend )
RETURN TaskRun( {|| Talk( nPort, cSend ) } )

// A handler that answers in 2 s without holding a worker.
STATIC ASYNC FUNCTION Later()
   AWAIT TaskDelay( 2000 )
RETURN "late"

// A transport's user that answers nothing: the exchange writes the 500 itself.
CLASS NoHeadApp INHERIT WebApplication
   EXPORTED:
   ASYNC METHOD HandleAsync( oExchange )
ENDCLASS

ASYNC METHOD HandleAsync( oExchange ) CLASS NoHeadApp
RETURN oExchange:IsHeadWritten() // .F.: nothing written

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
         { "id", 5, NIL }, ;
         { "id", "v", { "MaxAge" => -1 } }, ;
         { "id", "v", { "MaxAge" => 1.5 } }, ;
         { "id", "v", { "MaxAge" => 253402300799 } }, ;
         { "id", "v", { "MaxAge" => 253402300800 } }, ;
         { "id", "v", { "Expires" => 253402300799 } }, ;
         { "id", "v", { "Expires" => 253402300800 } }, ;
         { "id", "v", { "Expires" => -1 } }, ;
         { "id", "v", { "Expires" => 0.5 } } }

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

// 103 with the fields an interim response never carries: only Link goes out.
STATIC ASYNC FUNCTION EarlyFields( oCtx )
   AWAIT oCtx:Exchange():WriteHeadAsync( 103, { { "Link", "</s.css>; rel=preload" }, { "Content-Length", "5" }, ;
                                              { "Connection", "close" }, { "Transfer-Encoding", "chunked" }, ;
                                              { "Keep-Alive", "timeout=5" }, { "Upgrade", "h2c" } } )
RETURN "final"

// Its own 100 after the server's (the body was read first, Expect answered): nothing more is sent.
STATIC ASYNC FUNCTION Own100( oCtx )
   ? "  own 100 written:", AWAIT oCtx:Exchange():WriteHeadAsync( 100 )
RETURN oCtx:Request():Body()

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

// A request refused at once (413, its Content-Length past MaxBodySize) whose client keeps sending, nPiece bytes each
// nPause ms, reading what comes (the response, then the end of the server's sending side), until the server's drain
// ends the connection, which then fails a send or resets. Which limit ended it is told by the bytes sent, whatever
// the machine's load: at least the 64 KB the drain reads at most (it read them), or fewer (its 1 s ended it first: a
// client that sends 20 KB a second at most cannot send 64 KB in it); within the 5 s the client tries at most.
STATIC FUNCTION Flood( nPort, nPiece, nPause )
   LOCAL oSock := Socket():New(), cPiece := Replicate( "f", nPiece ), cGot := "", c, nStart, nEnd, nSent
   LOCAL nTotal := 0
   oSock:Connect( "127.0.0.1", nPort, 5000 )
   oSock:Send( "POST /len HTTP/1.1" + CR_LF + "Host: t" + CR_LF + "Content-Length: 100000000" + CR_LF + CR_LF )
   nStart := ElapsedMs()
   nEnd := nStart + 5000
   DO WHILE ElapsedMs() < nEnd
      IF ( c := oSock:Receive( 65536, 1 ) ) != NIL
         cGot += c // "" once the server shut its sending side down: it still drains
      ELSEIF oSock:Error() != SOCKET_ETIMEOUT
         EXIT // reset
      ENDIF
      IF ( nSent := oSock:Send( cPiece, 1000 ) ) == NIL .OR. nSent != Len( cPiece )
         EXIT
      ENDIF
      nTotal += nSent
      IF nPause > 0
         TaskDelay( nPause ):Wait()
      ENDIF
   ENDDO
   nEnd := ElapsedMs() - nStart
   oSock:Close()
RETURN Status( cGot ) + " / ended " + IIF( nEnd >= 5000, "too late", IIF( nTotal >= 65536, "with 64 KB or more sent", ;
                                                                             "before 64 KB were sent: 1 s" ) )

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

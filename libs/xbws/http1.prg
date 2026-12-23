// HTTP/1.0 and HTTP/1.1 on the server (docs/libraries.md#xbws): HttpConnection serves one connection (a stream that
// follows the stream contract: a Socket, a TLS stream) as one task that reads request after request; each request is
// an Http1Exchange, which WebApplication:HandleAsync() answers through the exchange's methods alone, as it answers
// another transport's exchange. Requests are answered one after the other, in their order (pipelined ones too, read
// from the buffer): each response is sent before the next request's handler runs.
#include "socket.ch"
#include "xbws.ch"

#define STATE_IDLE     0 // waiting for a request: a stop closes the connection
#define STATE_BUSY     1 // a request under way: a stop lets it end, then closes
#define STATE_STOPPED  2

STATIC s_oUtil

INIT PROCEDURE Http1Init()
   s_oUtil := HttpUtility()
RETURN

CLASS HttpConnection
   EXPORTED:
   // A connection accepted by oApp's listener of scheme cScheme ("http" or "https"), its bytes on oStream.
   METHOD New( oApp, oStream, cScheme )
   // Serves the connection to its end: the requests, or the protocol another handler serves (AddProtocol()).
   ASYNC METHOD RunAsync()
   // Asks the connection to end: at once when it waits for a request, else after the response under way.
   METHOD Stop()
   // Ends the connection at once (the server's stop past its time limit): it leaves the application's connections,
   // while a handler that ignores its token may still run.
   METHOD Abort()
   METHOD IsStopping() INLINE ::lStopping
   METHOD App() INLINE ::oApp
   // Its number among the application's connections.
   METHOD Id() INLINE ::nId
   METHOD Reader() INLINE ::oReader
   METHOD Scheme() INLINE ::cScheme
   METHOD Stream() INLINE ::oStream
   METHOD Options() INLINE ::oApp:Options()
   // The token of the connection's next read or write, which the time limit nLimit (ms, DISARMED: none) cancels. A
   // source a passed limit canceled is replaced, so that a response (408) can still be written after it; the server's
   // abort cancels the new one too.
   METHOD IoToken( nLimit )
   // The connection's lifetime token: canceled once it ends or the server aborts it.
   METHOD LifeToken() INLINE ::oLife:Token
   // Bytes to send, kept until FlushAsync().
   METHOD Queue( cData ) INLINE ::cOut += cData, NIL
   METHOD Pending() INLINE Len( ::cOut )
   // Sends what is queued: .T., or .F. when the stream failed or the write's time limit passed (the connection ends).
   ASYNC METHOD FlushAsync( oToken )
   // After the response: the connection ends (Connection: close, a body not read to its end, a failed write).
   METHOD CloseAfter() INLINE ::lClose := .T., NIL
   // After the response the connection ends, and the request's bytes still coming are read and dropped first (at
   // most DRAIN_BYTES for DRAIN_TIME ms, the sending side shut down), so the client reads the response instead of
   // losing it to a reset.
   METHOD DrainAfter() INLINE ::lClose := .T., ::lDrain := .T., NIL
   // The time limit nLimit (ms) of a wait for data, shortened so that the bytes moved, nBytes in nSpent ms of such
   // waits, keep MinDataRate on average once MinDataRateGrace passed: at least 1.
   METHOD RateLimit( nLimit, nBytes, nSpent )
   METHOD Closing() INLINE ::lClose
   // The connection is handed over (an Upgrade): it ends without closing its stream.
   METHOD Detach() INLINE ::lDetached := .T., NIL
   METHOD IsDetached() INLINE ::lDetached
   HIDDEN:
   VAR oApp
   VAR nId
   VAR oStream
   VAR cScheme
   VAR oReader
   VAR oIo         // the time limits of its reads and writes (CancelAfter), linked to the server's abort
   VAR oLife       // canceled when the connection ends
   VAR oState      // AtomicInt: STATE_*
   VAR cOut INIT ""
   VAR lClose INIT .F.
   VAR lStopping INIT .F.
   VAR lDetached INIT .F.
   VAR lDrain INIT .F.
   VAR nSent INIT 0      // the bytes sent, and the ms the sends took: MinDataRate
   VAR nSendTime INIT 0
   ASYNC METHOD ServeAsync()
   ASYNC METHOD DrainAsync()
   ASYNC METHOD HandOffAsync( bServe, cRead )
   ASYNC METHOD FailAsync( nStatus )
ENDCLASS

METHOD New( oApp, oStream, cScheme ) CLASS HttpConnection
   ::oApp := oApp
   ::oStream := oStream
   ::cScheme := cScheme
   ::oReader := HttpReader():New( oStream )
   ::oIo := CancellationTokenSource( oApp:AbortToken() )
   ::oLife := CancellationTokenSource( oApp:AbortToken() )
   ::oState := AtomicInt( STATE_IDLE )
   ::nId := oApp:Register( Self )
RETURN Self

METHOD IoToken( nLimit ) CLASS HttpConnection
   IF ::oIo:IsCancellationRequested .AND. ! ::lStopping
      ::oIo:Dispose()
      ::oIo := CancellationTokenSource( ::oApp:AbortToken() )
   ENDIF
   ::oIo:CancelAfter( nLimit )
RETURN ::oIo:Token

ASYNC METHOD RunAsync() CLASS HttpConnection
   LOCAL cProtocol, bServe, oErr
   TRY
      // A TLS stream's protocol chosen by ALPN ("h2") goes to its handler; HTTP/1.x (or none chosen) stays here;
      // another the application does not serve (its context offers it without AddProtocol()) ends the connection,
      // reported the first time (the context's list is the mistake, not the client).
      cProtocol := IIF( ObjHasMethod( ::oStream, "NEGOTIATEDPROTOCOL" ), ::oStream:NegotiatedProtocol(), "" )
      IF ( bServe := ::oApp:Protocol( cProtocol ) ) != NIL
         AWAIT ::HandOffAsync( bServe, "" )
      ELSEIF ! ( Empty( cProtocol ) .OR. cProtocol == HTTP11_PROTOCOL .OR. cProtocol == HTTP10_PROTOCOL )
         IF ::oApp:FirstRefusal( cProtocol )
            s_oUtil:Fail( HTTP_EPROTOCOL, "ALPN chose " + cProtocol + ", which no AddProtocol() serves: " + ;
                          "the TLS context's ALPN list must match AddProtocol()", "HTTPCONNECTION:RUN" )
         ENDIF
      ELSE
         AWAIT ::ServeAsync()
         IF ::lDrain .AND. ! ::lDetached
            AWAIT ::DrainAsync()
         ENDIF
      ENDIF
   CATCH oErr
      ::oApp:ReportError( oErr, NIL ) // a failure of the library's own: the connection ends
   FINALLY
      ::oLife:Cancel()
      IF ! ::lDetached
         ::oStream:Close()
      ENDIF
      ::oIo:Dispose()
      ::oLife:Dispose()
      ::oApp:Unregister( Self )
   END
RETURN NIL

ASYNC METHOD DrainAsync() CLASS HttpConnection
   LOCAL oLimit := CancellationTokenSource( ::oApp:AbortToken() ), nLeft := DRAIN_BYTES, cData, oErr
   oLimit:CancelAfter( DRAIN_TIME )
   TRY
      ::oStream:Shutdown( SOCKET_SHUT_WRITE )
      DO WHILE nLeft > 0
         cData := AWAIT ::oStream:ReceiveAsync( Min( RECEIVE_CHUNK, nLeft ), oLimit:Token )
         IF cData == NIL .OR. cData == ""
            EXIT
         ENDIF
         nLeft -= Len( cData )
      ENDDO
   CATCH oErr // the time passed: the connection closes as it is
   END
   oLimit:Dispose()
RETURN NIL

METHOD RateLimit( nLimit, nBytes, nSpent ) CLASS HttpConnection
   LOCAL oOpt := ::oApp:Options()
   IF oOpt:MinDataRate > 0
      nLimit := Min( nLimit, Max( 1, Int( oOpt:MinDataRateGrace + nBytes * 1000 / oOpt:MinDataRate - nSpent ) ) )
   ENDIF
RETURN nLimit

ASYNC METHOD ServeAsync() CLASS HttpConnection
   LOCAL oOpt := ::oApp:Options(), lFirst := .T., lGot, xHead, oEx, bServe
   DO WHILE .T.
      IF ::oReader:Pending() == 0
         IF ( lGot := AWAIT ::oReader:FillAsync( ::IoToken( IIF( lFirst, oOpt:HeaderTimeout, ;
                                                                   oOpt:KeepAliveTimeout ) ) ) ) != .T.
            EXIT // the client closed an idle connection, its time passed, or the server stops
         ENDIF
      ENDIF
      IF ! ::oState:CompareExchange( STATE_IDLE, STATE_BUSY )
         EXIT // stopped while the request came: the client sees the connection end, as at an idle time limit
      ENDIF
      xHead := AWAIT ::oReader:ReadHeadAsync( oOpt:MaxRequestLineSize, oOpt:MaxHeaderSize, ;
                                              ::IoToken( oOpt:HeaderTimeout ) )
      IF ValType( xHead ) == "N"
         ::DrainAfter()
         AWAIT ::FailAsync( xHead )
         EXIT
      ELSEIF xHead == NIL
         IF ::oReader:TimedOut() .AND. ! ::lStopping
            AWAIT ::FailAsync( 408 )
         ENDIF
         EXIT
      ENDIF
      IF lFirst .AND. xHead == H2_PREFACE_HEAD .AND. ( bServe := ::oApp:Protocol( H2_PROTOCOL ) ) != NIL
         AWAIT ::HandOffAsync( bServe, xHead + CRLF2 )
         EXIT
      ENDIF
      lFirst := .F.
      ::IoToken( DISARMED ) // the handler's time is its own; reads and writes arm their own limits
      oEx := Http1Exchange():New( Self, xHead )
      IF oEx:Failure() != 0
         ::DrainAfter()
         AWAIT ::FailAsync( oEx:Failure() )
         EXIT
      ENDIF
      AWAIT ::oApp:HandleAsync( oEx )
      AWAIT oEx:FinishAsync()
      IF ::lDetached
         EXIT
      ENDIF
      IF ! ( AWAIT ::FlushAsync() ) .OR. ::lClose
         EXIT
      ENDIF
      IF ! ::oState:CompareExchange( STATE_BUSY, STATE_IDLE ) .OR. ::lStopping
         EXIT
      ENDIF
   ENDDO
RETURN NIL

// The connection's bytes, those read already first (cRead, then the reader's), go to another protocol's handler, whose
// task is the connection's life.
ASYNC METHOD HandOffAsync( bServe, cRead ) CLASS HttpConnection
   ::IoToken( DISARMED )
   ::oState:Value := STATE_STOPPED // a stop is the protocol's own (the application's StoppingToken())
   AWAIT Eval( bServe, ::oStream, cRead + ::oReader:TakeAll(), ::oApp )
RETURN NIL

// A request the connection cannot pass on (a head past the limits, a malformed one, its time passed): its status,
// with Connection: close.
ASYNC METHOD FailAsync( nStatus ) CLASS HttpConnection
   LOCAL cText := s_oUtil:Reason( nStatus ), cFields
   cFields := s_oUtil:FieldsText( ::oApp:StandardHeaders() )
   ::Queue( s_oUtil:StatusLine( nStatus ) + IIF( cFields == NIL, "", cFields ) + "Content-Type: " + TEXT_TYPE + CRLF + ;
            "Content-Length: " + LTrim( Str( Len( cText ) ) ) + CRLF + "Connection: close" + CRLF2 + cText )
   ::lClose := .T.
RETURN AWAIT ::FlushAsync()

ASYNC METHOD FlushAsync( oToken ) CLASS HttpConnection
   LOCAL cOut := ::cOut, nSent, oLinked, oErr, oIo, nStart := ElapsedMs()
   IF cOut == ""
      RETURN .T.
   ENDIF
   ::cOut := ""
   oIo := ::IoToken( ::RateLimit( ::oApp:Options():WriteTimeout, ::nSent + Len( cOut ), ::nSendTime ) )
   TRY
      IF oToken == NIL
         nSent := AWAIT ::oStream:SendAsync( cOut, oIo )
      ELSE
         oLinked := CancellationTokenSource( oToken, oIo )
         nSent := AWAIT ::oStream:SendAsync( cOut, oLinked:Token )
      ENDIF
   CATCH oErr
      nSent := -1
   END
   IF oLinked != NIL
      oLinked:Dispose()
   ENDIF
   ::IoToken( DISARMED )
   ::nSendTime += ElapsedMs() - nStart
   IF nSent != Len( cOut )
      ::lClose := .T.
      RETURN .F.
   ENDIF
   ::nSent += nSent
RETURN .T.

METHOD Stop() CLASS HttpConnection
   ::lStopping := .T.
   IF ::oState:CompareExchange( STATE_IDLE, STATE_STOPPED )
      ::oIo:Cancel() // its wait for a request ends
   ENDIF
RETURN NIL

METHOD Abort() CLASS HttpConnection
   ::lStopping := .T.
   ::oIo:Cancel()
   ::oLife:Cancel()
   ::oStream:Close()
   ::oApp:Unregister( Self )
RETURN NIL

// One request of an HTTP/1.x connection and its response: the exchange WebApplication:HandleAsync() answers
// (docs/libraries.md#exchanges). Its body is read as its head frames it; its response is framed by Content-Length when
// the head written has one, else chunked to an HTTP/1.1 client and delimited by the connection's end to an HTTP/1.0
// one. A 1.0 client keeps its connection only with Connection: keep-alive.
CLASS Http1Exchange
   EXPORTED:
   METHOD New( oConn, cHead )
   METHOD Version() INLINE ::cVersion
   METHOD Method() INLINE ::cMethod
   METHOD Scheme() INLINE ::oConn:Scheme()
   METHOD Authority() INLINE ::cAuthority
   METHOD Path() INLINE ::cTarget
   METHOD Headers() INLINE ::aHeaders
   METHOD Header( cName ) INLINE HGetDef( ::hFirst, cName, NIL )
   ASYNC METHOD ReadAsync( nMax, oToken )
   // Why ReadAsync() gave NIL: the status to answer (400 a body that breaks its framing, 408 its time passed).
   METHOD ReadFailure() INLINE ::oBody:Failure()
   ASYNC METHOD WriteHeadAsync( nStatus, aHeaders, oToken )
   ASYNC METHOD WriteAsync( cData, oToken )
   ASYNC METHOD EndAsync( aTrailers, oToken )
   METHOD Token()
   METHOD IsHeadWritten() INLINE ::lHead
   // The client's address: { cAddress, nPort } as the stream gives it.
   METHOD RemoteAddress() INLINE ::oConn:Stream():RemoteAddress()
   // The status the request is refused with before any handler sees it (a malformed head; 0: none).
   METHOD Failure() INLINE ::nFailure
   // A task of the connection's stream and the bytes read past this request, taken from the connection (what is queued
   // sent first), which ends without closing the stream: an Upgrade's protocol (a WebSocket) goes on on it, after a
   // 101 response's head. NIL when the stream failed.
   ASYNC METHOD TakeStreamAsync()
   // Once the handler ended: the response ended and the request's body read, or the connection ends.
   ASYNC METHOD FinishAsync()
   HIDDEN:
   VAR oConn
   VAR cVersion
   VAR cMethod
   VAR cTarget
   VAR cAuthority INIT ""
   VAR aHeaders INIT {}
   VAR hFirst
   VAR oBody
   VAR nFailure INIT 0
   VAR lHead INIT .F.
   VAR lEnded INIT .F.
   VAR lExpect INIT .F.  // Expect: 100-continue: the interim response goes before the body's first read
   VAR lNoBody INIT .F.  // a HEAD request's response, or a status without a body
   VAR nFraming INIT 0   // the response's: 0 none, 1 Content-Length, 2 chunked, 3 the connection's end
   VAR nLength INIT 0    // the response's Content-Length
   VAR nWritten INIT 0   // the bytes of the body written
   VAR nStatus INIT 0    // the response's, once its head is written
   VAR nRead INIT 0      // the body's bytes read, and the ms the reads took: MinDataRate
   VAR nReadTime INIT 0
   VAR oSource           // Token()'s
   VAR oWatch            // Token()'s receive, which tells a client that went away
   VAR oWatchStop
   METHOD Parse( cHead )
   METHOD Refuse( nStatus ) INLINE ::nFailure := nStatus, Self
   ASYNC METHOD InterimAsync( nStatus, aHeaders, oToken )
   ASYNC METHOD SendAsync( cData, oToken, lNow )
   ASYNC METHOD SettleWatchAsync()
ENDCLASS

METHOD New( oConn, cHead ) CLASS Http1Exchange
   ::oConn := oConn
RETURN ::Parse( cHead )

// The request line (method, target, version), the fields, then what they decide: the body's framing, Host (one, and
// required of 1.1), Expect, whether the connection stays.
METHOD Parse( cHead ) CLASS Http1Exchange
   LOCAL oOpt := ::oConn:Options(), aLines := cHead:Split( CRLF ), aLine, xFields, nHosts := 0, a, cValue, nAt
   LOCAL lKeep, aTokens, lClosed := .F., nQuery, nRefused
   aLine := aLines[ 1 ]:Split( " " )
   IF Len( aLine ) != 3 .OR. aLine[ 1 ] == "" .OR. aLine[ 2 ] == ""
      RETURN ::Refuse( 400 )
   ENDIF
   ::cMethod := aLine[ 1 ]
   ::cTarget := aLine[ 2 ]
   ::cVersion := aLine[ 3 ]
   IF ! ( ::cVersion == "HTTP/1.1" .OR. ::cVersion == "HTTP/1.0" )
      IF Len( ::cVersion ) == 8 .AND. Left( ::cVersion, 5 ) == "HTTP/" .AND. IsDigit( SubStr( ::cVersion, 6, 1 ) ) ;
         .AND. SubStr( ::cVersion, 7, 1 ) == "." .AND. IsDigit( SubStr( ::cVersion, 8, 1 ) )
         RETURN ::Refuse( 505 )
      ENDIF
      RETURN ::Refuse( 400 )
   ENDIF
   IF ! s_oUtil:IsToken( ::cMethod ) .OR. ! s_oUtil:IsVisible( ::cTarget )
      RETURN ::Refuse( 400 )
   ENDIF
   IF ValType( xFields := ::oConn:Reader():ParseFields( aLines, 2, oOpt:MaxHeaderCount ) ) == "N"
      RETURN ::Refuse( xFields )
   ENDIF
   ::aHeaders := xFields[ 1 ]
   ::hFirst := xFields[ 2 ]
   lKeep := ::cVersion == "HTTP/1.1"
   FOR EACH a IN ::aHeaders
      cValue := Lower( a[ 1 ] )
      IF cValue == "host"
         nHosts++
      ELSEIF cValue == "connection"
         aTokens := s_oUtil:Tokens( a[ 2 ] )
         IF AScan( aTokens, "close" ) > 0
            lKeep := .F.
            lClosed := .T.
         ELSEIF ! lClosed .AND. AScan( aTokens, "keep-alive" ) > 0 .AND. ::cVersion == "HTTP/1.0"
            lKeep := .T.
         ENDIF
      ELSEIF cValue == "transfer-encoding" .AND. ::cVersion == "HTTP/1.0"
         RETURN ::Refuse( 400 ) // a 1.0 message's framing is faulty with it, whatever else it says
      ELSEIF cValue == "expect" .AND. ::cVersion == "HTTP/1.1" // a 1.0 request's Expect is ignored
         IF ! Lower( a[ 2 ] ) == "100-continue"
            RETURN ::Refuse( 417 )
         ENDIF
         ::lExpect := .T.
      ENDIF
   NEXT
   IF nHosts > 1 .OR. nHosts == 0 .AND. ::cVersion == "HTTP/1.1"
      RETURN ::Refuse( 400 )
   ENDIF
   IF nHosts == 1 // an empty Host is allowed (a target without an authority), an empty host with a port is not
      ::cAuthority := ::hFirst[ "host" ]
      IF ( a := s_oUtil:ParseAuthority( ::cAuthority ) ) == NIL .OR. a[ 1 ] == "" .AND. ! ::cAuthority == ""
         RETURN ::Refuse( 400 )
      ENDIF
   ENDIF
   // The target: a path (origin form), a whole URL (absolute form: its authority wins over Host), or "*" (OPTIONS).
   IF Left( ::cTarget, 1 ) == "/"
   ELSEIF ::cTarget == "*" .AND. ::cMethod == "OPTIONS"
   ELSEIF Lower( Left( ::cTarget, 7 ) ) == "http://" .OR. Lower( Left( ::cTarget, 8 ) ) == "https://"
      cValue := SubStr( ::cTarget, At( "//", ::cTarget ) + 2 )
      nAt := At( "/", cValue )
      IF ( nQuery := At( "?", cValue ) ) > 0 .AND. ( nAt == 0 .OR. nQuery < nAt ) // http://host?query
         ::cAuthority := Left( cValue, nQuery - 1 )
         ::cTarget := "/" + SubStr( cValue, nQuery )
      ELSE
         ::cAuthority := IIF( nAt == 0, cValue, Left( cValue, nAt - 1 ) )
         ::cTarget := IIF( nAt == 0, "/", SubStr( cValue, nAt ) )
      ENDIF
      IF ::cAuthority == "" .OR. ( a := s_oUtil:ParseAuthority( ::cAuthority ) ) == NIL .OR. a[ 1 ] == ""
         RETURN ::Refuse( 400 )
      ENDIF
   ELSE
      RETURN ::Refuse( 400 )
   ENDIF
   IF ValType( ::oBody := HttpBody():FromFields( ::oConn:Reader(), ::aHeaders, .F. ) ) != "O"
      nRefused := IIF( ::oBody == NIL, 400, ::oBody )
      ::oBody := HttpBody():New( ::oConn:Reader(), 0 )
      RETURN ::Refuse( nRefused )
   ENDIF
   ::oBody:LimitTrailers( oOpt:MaxHeaderSize, oOpt:MaxHeaderCount )
   IF ::oBody:IsEmpty()
      ::lExpect := .F.
   ENDIF
   IF ! lKeep
      ::oConn:CloseAfter()
   ENDIF
RETURN Self

ASYNC METHOD ReadAsync( nMax, oToken ) CLASS Http1Exchange
   LOCAL cData, oLinked, oIo, nStart
   IF ::lExpect
      ::lExpect := .F.
      IF ! ::lHead // the interim response, with what earlier responses left queued
         ::oConn:Queue( s_oUtil:StatusLine( 100 ) + CRLF )
         IF ! ( AWAIT ::oConn:FlushAsync( oToken ) )
            RETURN NIL
         ENDIF
      ENDIF
   ENDIF
   IF ::oBody:IsDone()
      RETURN ""
   ENDIF
   nStart := ElapsedMs()
   oIo := ::oConn:IoToken( ::oConn:RateLimit( ::oConn:Options():BodyTimeout, ::nRead, ::nReadTime ) )
   IF oToken == NIL
      cData := AWAIT ::oBody:ReadAsync( nMax, oIo )
   ELSE
      oLinked := CancellationTokenSource( oToken, oIo )
      cData := AWAIT ::oBody:ReadAsync( nMax, oLinked:Token )
      oLinked:Dispose()
   ENDIF
   ::oConn:IoToken( DISARMED )
   ::nReadTime += ElapsedMs() - nStart
   IF cData == NIL
      ::oConn:CloseAfter()
   ELSE
      ::nRead += Len( cData )
   ENDIF
RETURN cData

// The status line, the handler's fields but those of the connection, then the framing the fields decide and the
// connection's own fields; queued, sent with the body or the response's end. .F. for a head that cannot be written:
// a status that is no integer of 100 to 599, a field name that is no token, a value with CR, LF or NUL, a
// Content-Length that is no length or given twice. A 1xx status but 101 is an interim response (InterimAsync()).
ASYNC METHOD WriteHeadAsync( nStatus, aHeaders, oToken ) CLASS Http1Exchange
   LOCAL cHead, a, cName, lLength := .F., aOut := {}, lClose := .F., nLength
   IF ::lHead .OR. ! s_oUtil:IsStatus( nStatus )
      RETURN .F.
   ELSEIF s_oUtil:IsInterim( nStatus )
      RETURN AWAIT ::InterimAsync( nStatus, aHeaders, oToken )
   ENDIF
   FOR EACH a IN IIF( aHeaders == NIL, {}, aHeaders )
      cName := Lower( a[ 1 ] )
      IF cName == "connection"
         lClose := lClose .OR. AScan( s_oUtil:Tokens( a[ 2 ] ), "close" ) > 0
         IF nStatus != 101 // a 101's Connection: Upgrade goes out as written; the others the exchange writes itself
            LOOP
         ENDIF
      ELSEIF IsConnectionField( cName )
         LOOP
      ELSEIF cName == "content-length"
         IF lLength .OR. ( nLength := s_oUtil:LengthValue( a[ 2 ] ) ) == NIL
            RETURN .F.
         ENDIF
         lLength := .T.
         IF nStatus == 101 .OR. nStatus == 204 // a response of these statuses never has one
            lLength := .F.
            LOOP
         ENDIF
         ::nLength := nLength
      ENDIF
      AAdd( aOut, a )
   NEXT
   IF ( cHead := s_oUtil:FieldsText( aOut ) ) == NIL
      RETURN .F.
   ENDIF
   ::lHead := .T.
   ::nStatus := nStatus
   IF lClose
      ::oConn:CloseAfter()
   ENDIF
   cHead := s_oUtil:StatusLine( nStatus ) + cHead
   ::lNoBody := ::cMethod == "HEAD" .OR. s_oUtil:HasNoBody( nStatus )
   IF nStatus == 101
      ::nFraming := 0
   ELSEIF lLength
      ::nFraming := 1
   ELSEIF ::lNoBody
      ::nFraming := 0
   ELSEIF ::cVersion == "HTTP/1.1"
      ::nFraming := 2
      cHead += "Transfer-Encoding: chunked" + CRLF
   ELSE
      ::nFraming := 3
      ::oConn:CloseAfter()
   ENDIF
   IF nStatus != 101
      IF ! ::oBody:IsDone() .AND. ! ::oBody:IsEmpty()
         ::oConn:DrainAfter() // a body left unread: the connection cannot find the next request
      ENDIF
      IF ::oConn:Closing() .OR. ::oConn:IsStopping()
         ::oConn:CloseAfter()
         cHead += "Connection: close" + CRLF
      ELSEIF ::cVersion == "HTTP/1.0"
         cHead += "Connection: keep-alive" + CRLF
      ENDIF
   ENDIF
   ::oConn:Queue( cHead + CRLF )
RETURN .T.

// An interim response to an HTTP/1.1 client (none goes to a 1.0 one, which knows none): 100 only while the client
// waits for it (Expect: 100-continue, before the body's first read), 102, 103 (Early Hints) and the others as
// asked, sent now with the fields given but those that frame a message or speak of the connection (Connection,
// Keep-Alive, Transfer-Encoding, as for a final response, and Content-Length, Upgrade: an interim response has no
// body and changes nothing), which are dropped. .T., or .F. for a field that cannot be written or a failed send.
ASYNC METHOD InterimAsync( nStatus, aHeaders, oToken ) CLASS Http1Exchange
   LOCAL cFields, aOut := {}, a, cName
   FOR EACH a IN IIF( aHeaders == NIL, {}, aHeaders )
      cName := IIF( ValType( a[ 1 ] ) == "C", Lower( a[ 1 ] ), "" )
      IF ! ( cName == "connection" .OR. IsConnectionField( cName ) .OR. cName == "content-length" .OR. ;
             cName == "upgrade" )
         AAdd( aOut, a )
      ENDIF
   NEXT
   IF ( cFields := s_oUtil:FieldsText( aOut ) ) == NIL
      RETURN .F.
   ELSEIF ! ::cVersion == "HTTP/1.1" .OR. nStatus == 100 .AND. ! ::lExpect
      RETURN .T.
   ENDIF
   IF nStatus == 100
      ::lExpect := .F.
   ENDIF
   ::oConn:Queue( s_oUtil:StatusLine( nStatus ) + cFields + CRLF )
RETURN AWAIT ::oConn:FlushAsync( oToken )

ASYNC METHOD WriteAsync( cData, oToken ) CLASS Http1Exchange
   IF ! ::lHead .OR. ::lEnded .OR. ValType( cData ) != "C"
      RETURN -1
   ELSEIF cData == "" .OR. ::lNoBody .OR. ::nFraming == 0
      RETURN Len( cData )
   ENDIF
   IF ::nFraming == 1 .AND. ::nWritten + Len( cData ) > ::nLength
      // more than the head's length: the bytes past it are dropped, and the connection ends after the response
      ::oConn:CloseAfter()
      cData := Left( cData, Max( ::nLength - ::nWritten, 0 ) )
      ::nWritten := ::nLength + 1 // the response's end sees the mismatch
      RETURN IIF( cData == "" .OR. ( AWAIT ::SendAsync( cData, oToken, .F. ) ), Len( cData ), -1 )
   ENDIF
   ::nWritten += Len( cData )
   IF ::nFraming == 2
      IF ! ( AWAIT ::SendAsync( s_oUtil:Hex( Len( cData ) ) + CRLF + cData + CRLF, oToken, .T. ) )
         RETURN -1
      ENDIF
   ELSEIF ! ( AWAIT ::SendAsync( cData, oToken, ::nFraming == 3 ) )
      RETURN -1
   ENDIF
RETURN Len( cData )

ASYNC METHOD EndAsync( aTrailers, oToken ) CLASS Http1Exchange
   LOCAL cEnd
   IF ! ::lHead .OR. ::lEnded
      RETURN .F.
   ENDIF
   ::lEnded := .T.
   IF ::nFraming == 2 .AND. ! ::lNoBody
      IF ( cEnd := s_oUtil:FieldsText( IIF( aTrailers == NIL, {}, aTrailers ) ) ) == NIL
         ::oConn:CloseAfter() // trailers that cannot be written: the body is left unended, the client sees it cut
         RETURN .F.
      ENDIF
      ::oConn:Queue( "0" + CRLF + cEnd + CRLF )
   ELSEIF ::nFraming == 1 .AND. ! ::lNoBody .AND. ::nWritten != ::nLength
      ::oConn:CloseAfter() // fewer or more bytes than the head said: the client sees the connection end
   ENDIF
RETURN .T.

// Queues the bytes; sends what is queued when lNow (a streamed body), or once FLUSH_AT bytes wait.
ASYNC METHOD SendAsync( cData, oToken, lNow ) CLASS Http1Exchange
   ::oConn:Queue( cData )
   IF lNow .OR. ::oConn:Pending() >= FLUSH_AT
      RETURN AWAIT ::oConn:FlushAsync( oToken )
   ENDIF
RETURN .T.

// Canceled when the connection ends; while the handler runs with the request read whole and nothing more received,
// a receive watches for the client going away (its bytes, a pipelined request's, are kept for the reader). The watch
// ends by itself with the stream's end, an error, or bytes; stopped, its task is canceled (a Socket's) or failed (an
// ASYNC stream's that awaited the canceled receive: a TlsStream's).
METHOD Token() CLASS Http1Exchange
   LOCAL oSource, oStop
   IF ::oSource == NIL
      ::oSource := oSource := CancellationTokenSource( ::oConn:LifeToken() )
      IF ::oBody:IsDone() .AND. ::oConn:Reader():Pending() == 0 .AND. ! ::oConn:Closing()
         ::oWatchStop := oStop := CancellationTokenSource()
         ::oWatch := ::oConn:Stream():ReceiveAsync( RECEIVE_CHUNK, oStop:Token )
         ::oWatch:ContinueWith( {| t | IIF( ! oStop:IsCancellationRequested .AND. ( t:IsFailed .OR. ;
                                           ! t:IsCanceled .AND. ( t:Result == NIL .OR. t:Result == "" ) ), ;
                                           oSource:Cancel(), NIL ) } )
      ENDIF
   ENDIF
RETURN ::oSource:Token

// A serve that wrote no head gets 500 now (nothing went out but interim responses), as every transport answers it;
// the connection then goes on as the request's framing allows. A response not ended (its handler failed after the
// head went out) is left cut short: the connection ends, so the client cannot take it for a whole one.
ASYNC METHOD FinishAsync() CLASS Http1Exchange
   LOCAL cText := s_oUtil:Reason( 500 ), aFields
   IF ! ::lHead .AND. ! ::oConn:IsDetached() // a stream another protocol took (TakeStreamAsync()) carries no 500
      aFields := ::oConn:App():StandardHeaders() // a new array
      AAdd( aFields, { "Content-Type", TEXT_TYPE } )
      AAdd( aFields, { "Content-Length", LTrim( Str( Len( cText ) ) ) } )
      IF AWAIT ::WriteHeadAsync( 500, aFields )
         AWAIT ::WriteAsync( cText )
         AWAIT ::EndAsync()
      ENDIF
   ENDIF
   // Not ended, or a 101 whose stream nobody took: no HTTP/1.x after it.
   IF ( ! ::lHead .OR. ! ::lEnded .OR. ::nStatus == 101 ) .AND. ! ::oConn:IsDetached()
      ::oConn:CloseAfter()
   ENDIF
   AWAIT ::SettleWatchAsync()
   IF ::oSource != NIL
      ::oSource:Dispose()
   ENDIF
RETURN NIL

// The receive that watches for the client going away ends: the bytes it got go back to the reader (a pipelined
// request's, or a new protocol's); the stream's end closes the connection.
ASYNC METHOD SettleWatchAsync() CLASS Http1Exchange
   LOCAL cData, lEnded
   IF ::oWatch == NIL
      RETURN NIL
   ENDIF
   lEnded := ::oWatch:IsCompleted // by itself, before the stop
   ::oWatchStop:Cancel()
   AWAIT TaskWhenAny( { ::oWatch } )
   IF ::oWatch:IsFailed
      IF lEnded
         ::oConn:CloseAfter()
      ENDIF
   ELSEIF ! ::oWatch:IsCanceled
      cData := ::oWatch:Result
      IF cData == NIL .OR. cData == ""
         ::oConn:CloseAfter()
      ELSE
         ::oConn:Reader():Push( cData )
      ENDIF
   ENDIF
   ::oWatchStop:Dispose()
   ::oWatch := NIL
RETURN NIL

ASYNC METHOD TakeStreamAsync() CLASS Http1Exchange
   AWAIT ::SettleWatchAsync()
   IF ! ( AWAIT ::oConn:FlushAsync() )
      RETURN NIL
   ENDIF
   ::oConn:Detach()
RETURN { ::oConn:Stream(), ::oConn:Reader():TakeAll() }

// The fields of a final response the exchange writes itself, whatever the handler gave (Connection, but a 101's, is
// the exchange's too): the message's framing and the connection's persistence.
STATIC FUNCTION IsConnectionField( cName )
RETURN cName == "transfer-encoding" .OR. cName == "keep-alive"

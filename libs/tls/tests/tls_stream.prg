// TlsStream over loopback sockets (docs/libraries.md#tls), a server and a client in one program, with the test
// certificates of certs/ (the tests' folder is the program's argument): the handshake in its asynchronous and its
// blocking forms; data both ways, one large send, many small sends started at once (their order kept), a large send
// and a large receive of each side at once; a receive canceled by its token, then the stream used again; a blocking
// receive's time limit; the other side's close_notify (""), a peer that closes its socket without one (truncation);
// Shutdown() of the sending side, then receives that go on; Close() while a receive waits; operations before the
// handshake, a second handshake, wrong arguments; a TlsStream over another TlsStream.
#include "socket.ch"
#include "tls.ch"

#define BIG ( 1024 * 1024 )
#define SMALL_SENDS 300

STATIC s_cDir

PROCEDURE Main( cDir )
   LOCAL oSrv, oCli, aPair, oS, oC, c, oTask, aTasks := {}, i, cts, oErr, cBig, cOther, oTask2, x

   s_cDir := IIF( cDir == NIL, "", cDir + "/" ) + "certs/"
   oSrv := TlsServerContext():New( s_cDir + "server.pem", s_cDir + "server.key" )
   oCli := TlsClientContext():New( { "CAFILE" => s_cDir + "ca.pem" } )
   ? "contexts", oSrv:IsValid(), oCli:IsValid(), oSrv:Error(), oCli:Error()

   // The handshake: the server asynchronous, the client blocking.
   aPair := Pair( oSrv, "localhost", oCli )
   oS := aPair[ 1 ]
   oC := aPair[ 2 ]
   ? "handshake", aPair[ 3 ], aPair[ 4 ], oS:IsAuthenticated(), oC:IsAuthenticated(), oS:IsOpen(), oC:IsOpen()
   ? "version", oS:Version(), oC:Version(), "alpn [" + oS:NegotiatedProtocol() + "][" + oC:NegotiatedProtocol() + "]"
   ? "host [" + oS:HostName() + "] [" + oC:HostName() + "]", oC:Error(), oS:Error()
   ? "addresses", oC:RemoteAddress()[ 2 ] == oS:LocalAddress()[ 2 ], oC:LocalAddress()[ 2 ] == oS:RemoteAddress()[ 2 ]

   ? "client to server", oC:Send( "hello" ), oS:Receive()
   ? "server to client", oS:SendAsync( "world" ):Result, oC:ReceiveAsync():Result
   ? "empty send", oC:Send( "" ), oC:Error()
   oC:Send( "abcdefghij" )
   ? "nMax", oS:Receive( 4 ), oS:Receive( 4 ), oS:Receive( 4 )

   // One large send, read as it comes.
   cBig := BigText( "C" )
   oTask := oC:SendAsync( cBig )
   oTask2 := ReadAll( oS, BIG )
   ? "large", oTask:Result, oTask2:Result == cBig

   // Many small sends, started together: they go in the order they came.
   FOR i := 1 TO SMALL_SENDS
      AAdd( aTasks, oS:SendAsync( "<" + StrZero( i, 4 ) + ">" ) )
   NEXT
   c := ReadAll( oC, SMALL_SENDS * 6 ):Result
   ? "small sends", TaskWhenAll( aTasks ):Result[ SMALL_SENDS ], Len( c ), InOrder( c )

   // Each side sends and receives a large block at once (a reader and a writer of one stream together).
   cOther := BigText( "S" )
   aTasks := { oC:SendAsync( cBig ), ReadAll( oC, BIG ), oS:SendAsync( cOther ), ReadAll( oS, BIG ) }
   x := TaskTimeout( TaskWhenAll( aTasks ), 60000 ):Result
   ? "both ways", x[ 1 ], x[ 3 ], x[ 2 ] == cOther, x[ 4 ] == cBig

   // A receive canceled by its token; the stream goes on.
   cts := CancellationTokenSource()
   cts:CancelAfter( 100 )
   oTask := oC:ReceiveAsync( NIL, cts:Token )
   oTask:Wait()
   ? "canceled", oTask:IsFailed .OR. oTask:IsCanceled, Described( oTask:Error )
   oS:Send( "after cancel" )
   ? "after cancel", oC:Receive()

   // A blocking receive's time limit.
   ? "time limit", oC:Receive( NIL, 100 ), oC:Error() == SOCKET_ETIMEOUT, oC:ErrorText()
   oS:Send( "after time limit" )
   ? "after time limit", oC:Receive( NIL, 5000 ), oC:Error()

   // Wrong arguments.
   ? "wrong", oC:Send( 12 ), oC:Error() == SOCKET_EINVALID, oC:Receive( 0 ), oC:Error() == SOCKET_EINVALID, ;
     oC:ReceiveAsync( "x" ):Result, oC:Error() == SOCKET_EINVALID
   TRY
      x := oC:ReceiveAsync( NIL, "no token" ):Result
      ? "  no error", x
   CATCH oErr
      ? "token", oErr:subCode
   END
   ? "again", oC:AuthenticateAsClient( "localhost", oCli ), oC:Error() == TLS_ESTATE, oC:ErrorText()

   // Shutdown of the client's sending side: the server reads the end, and still sends.
   ? "shutdown", oC:Shutdown( SOCKET_SHUT_WRITE ), "[" + oS:Receive() + "]", oS:Error()
   oS:Send( "after shutdown" )
   ? "after shutdown", oC:Receive(), oC:Send( "no" ), oC:Error() == SOCKET_ECLOSED
   // The server's close: its close_notify ends the client's stream.
   oS:Close()
   ? "close_notify [" + oC:Receive() + "]", oC:Error(), oC:Receive() == "", oS:IsOpen(), oS:Send( "x" ), ;
     oS:Error() == SOCKET_EINVALID
   oC:Close()
   ? "closed", oC:IsOpen(), oC:Receive(), oC:Error() == SOCKET_EINVALID, oC:Close()

   // A peer that closes its socket without a close_notify: the data may be cut.
   aPair := Pair( oSrv, "localhost", oCli )
   aPair[ 2 ]:Send( "last" )
   ? "before truncation", aPair[ 1 ]:Receive()
   aPair[ 2 ]:InnerStream():Close()
   ? "truncated", aPair[ 1 ]:Receive(), aPair[ 1 ]:Error() == TLS_ETRUNCATED, aPair[ 1 ]:ErrorText()
   aPair[ 1 ]:Close()

   // Close() while a receive waits.
   aPair := Pair( oSrv, "localhost", oCli )
   oTask := aPair[ 2 ]:ReceiveAsync()
   TaskDelay( 50 ):Wait()
   ? "waiting", ! oTask:IsCompleted
   aPair[ 2 ]:Close()
   ? "closed while waiting", oTask:Result, aPair[ 2 ]:Error() == SOCKET_EINVALID
   aPair[ 1 ]:Close()

   // TLS inside TLS: a TlsStream over another, as over any stream.
   aPair := Pair( oSrv, "localhost", oCli )
   x := Nested( aPair, oSrv, oCli ):Result
   ? "nested", x[ 1 ], x[ 2 ], x[ 3 ], aPair[ 1 ]:IsOpen(), aPair[ 2 ]:IsOpen()

   // The asynchronous handshake of both sides; TLS 1.3 alone.
   x := AsyncBoth( oSrv, TlsClientContext():New( { "CAFILE" => s_cDir + "ca.pem", ;
                                                    "MINVERSION" => TLS_VERSION_13 } ) ):Result
   ? "async", x[ 1 ], x[ 2 ], x[ 3 ], x[ 4 ]

   // Before the handshake.
   oC := TlsStream():New( Socket():New() )
   ? "before", oC:Send( "x" ), oC:Error() == TLS_ESTATE, oC:ErrorText(), oC:Receive(), oC:IsOpen(), ;
     oC:IsAuthenticated(), oC:Version() == ""
   ? "unconnected", oC:AuthenticateAsClient( "localhost", oCli ), oC:Error() == SOCKET_EINVALID
   ? "server context for a client", TlsStream():New( Socket():New() ):AuthenticateAsClient( "localhost", oSrv )
   ? "no host", TlsStream():New( Socket():New() ):AuthenticateAsClient( "", oCli )
RETURN

// A connection over loopback, the server's handshake asynchronous, the client's blocking: { server, client, the
// server's handshake, the client's }.
STATIC FUNCTION Pair( oSrv, cHost, oCli )
   LOCAL oListener := Socket():New(), oTask, oSock := Socket():New(), oC, lClient
   oListener:Listen( "127.0.0.1", 0 )
   oTask := Accepted( oListener, oSrv )
   oSock:Connect( "127.0.0.1", oListener:LocalAddress()[ 2 ] )
   oC := TlsStream():New( oSock )
   lClient := oC:AuthenticateAsClient( cHost, oCli, 10000 )
   oListener:Close()
RETURN { oTask:Result[ 1 ], oC, oTask:Result[ 2 ], lClient }

// The next connection of oListener, authenticated as a server: { its TlsStream, whether the handshake succeeded }.
ASYNC FUNCTION Accepted( oListener, oSrv )
   LOCAL oTls := TlsStream():New( AWAIT oListener:AcceptAsync() )
RETURN { oTls, AWAIT oTls:AuthenticateAsServerAsync( oSrv ) }

// Both handshakes asynchronous, a message each way.
ASYNC FUNCTION AsyncBoth( oSrv, oCli )
   LOCAL oListener := Socket():New(), oTask, oSock := Socket():New(), oC, lClient, aS, cGot
   oListener:Listen( "127.0.0.1", 0 )
   oTask := Accepted( oListener, oSrv )
   AWAIT oSock:ConnectAsync( "127.0.0.1", oListener:LocalAddress()[ 2 ] )
   oC := TlsStream():New( oSock )
   lClient := AWAIT oC:AuthenticateAsClientAsync( "localhost", oCli )
   aS := AWAIT oTask
   oListener:Close()
   AWAIT oC:SendAsync( "ping" )
   cGot := AWAIT aS[ 1 ]:ReceiveAsync()
   AWAIT aS[ 1 ]:SendAsync( "pong" )
   cGot += " " + AWAIT oC:ReceiveAsync()
   oC:Close()
   aS[ 1 ]:Close()
RETURN { lClient, aS[ 2 ], oC:Version(), cGot }

// A TLS connection inside the pair's: both handshakes, a message, then closed (the outer ones with it).
ASYNC FUNCTION Nested( aPair, oSrv, oCli )
   LOCAL oInS := TlsStream():New( aPair[ 1 ] ), oInC := TlsStream():New( aPair[ 2 ] ), oTask, lClient, lServer, cGot
   oTask := oInS:AuthenticateAsServerAsync( oSrv )
   lClient := AWAIT oInC:AuthenticateAsClientAsync( "localhost", oCli )
   lServer := AWAIT oTask
   AWAIT oInC:SendAsync( "inner" )
   cGot := AWAIT oInS:ReceiveAsync()
   oInC:Close()
   oInS:Close()
RETURN { lClient, lServer, cGot }

// nLen bytes read from oTls (fewer when it ends or fails).
ASYNC FUNCTION ReadAll( oTls, nLen )
   LOCAL c := "", cPart
   DO WHILE Len( c ) < nLen .AND. ( cPart := AWAIT oTls:ReceiveAsync( 65536 ) ) != NIL .AND. ! cPart == ""
      c += cPart
   ENDDO
RETURN c

// BIG bytes that differ from place to place.
STATIC FUNCTION BigText( cTag )
   LOCAL c := "", i
   FOR i := 1 TO BIG / 16
      c += cTag + StrZero( i, 15 )
   NEXT
RETURN c

// Whether c is the small sends' texts in order.
STATIC FUNCTION InOrder( c )
   LOCAL i
   FOR i := 1 TO SMALL_SENDS
      IF ! SubStr( c, ( i - 1 ) * 6 + 1, 6 ) == "<" + StrZero( i, 4 ) + ">"
         RETURN .F.
      ENDIF
   NEXT
RETURN .T.

STATIC FUNCTION Described( oErr )
RETURN IIF( ValType( oErr ) == "O", oErr:description, ValType( oErr ) )

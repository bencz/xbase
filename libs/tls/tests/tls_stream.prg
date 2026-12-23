// TlsStream over loopback sockets (docs/libraries.md#tls), a server and a client in one program, with the test
// certificates of certs/ (the tests' folder is the program's argument): the handshake in its asynchronous and its
// blocking forms; data both ways (every byte value), one large send, many small sends started at once (their order
// kept), a large send and a large receive of each side at once; a receive canceled by its token, then the stream used
// again; a blocking receive's time limit; nMax as a Socket takes it; the other side's close_notify (""), a peer that
// closes its socket without one (truncation); Shutdown() of the sending side, then receives that go on; Close() while
// a receive waits; operations before the handshake, a second handshake, wrong arguments; a TlsStream over another
// TlsStream; a key update the peer asks for answered while a large send waits (a read never waits for a write); a
// record that does not decrypt (TLS_EPROTOCOL); a send canceled while its records went, then Shutdown(), then a
// record that does not decrypt, whose alert is not sent behind the record cut short; TLS 1.2.
#include "socket.ch"
#include "tls.ch"
#include "tlstest.ch"

#define BIG ( 1024 * 1024 )
#define SMALL_SENDS 300
#define HUGE ( 16 * BIG ) // more than loopback's buffers hold: a send of it waits for the other side to read

STATIC s_cDir

PROCEDURE Main( cDir )
   LOCAL oSrv, oCli, aPair, oS, oC, c, oTask, aTasks := {}, i, cts, oErr, cBig, cOther, oTask2, x

   s_cDir := IIF( cDir == NIL, "", cDir + "/" ) + "certs/"
   oSrv := TlsServerContext():New( s_cDir + "server.pem", s_cDir + "server.key" )
   oCli := TlsClientContext():New( { "CAFILE" => s_cDir + "ca.pem" } )
   SKIP_WITHOUT_OPENSSL( oSrv )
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
   Binary( oS, oC )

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

   // Wrong arguments; nMax as a Socket takes it (no number: 4096 bytes; more than SOCKET_RECEIVE_MOST: that).
   ? "wrong", oC:Send( 12 ), oC:Error() == SOCKET_EINVALID, oC:Receive( 0 ), oC:Error() == SOCKET_EINVALID, ;
     oC:Receive( -5 ), oC:Error() == SOCKET_EINVALID
   oS:Send( Replicate( "n", 5000 ) )
   c := oC:ReceiveAsync( "x" ):Result
   ? "nMax no number", Len( c ), Len( c + oC:Receive( 2 ^ 40 ) ), oC:Error()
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

   KeyUpdate( oSrv, oCli )
   BadRecord( oSrv, oCli )
   CanceledSend( oSrv, oCli )
   NothingAfterBroken( oSrv, oCli )
   Tls12()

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

// Every byte value, NULs too, both ways.
STATIC PROCEDURE Binary( oS, oC )
   LOCAL cBin, i, oTask, c
   cBin := ""
   FOR i := 0 TO 255
      cBin += Chr( i )
   NEXT
   cBin := Replicate( cBin, 300 ) + Replicate( Chr( 0 ), 1000 ) + cBin
   oTask := oC:SendAsync( cBin )
   c := ReadAll( oS, Len( cBin ) ):Result
   ? "binary", oTask:Result == Len( cBin ), c == cBin
   oTask := oS:SendAsync( cBin )
   c := ReadAll( oC, Len( cBin ) ):Result
   ? "binary back", oTask:Result == Len( cBin ), c == cBin
RETURN

// A key update the client asks the server to answer too, while the server's writer waits for the client to read a
// large send: the server's read gives the data after it at once; its own update goes with its next record.
STATIC PROCEDURE KeyUpdate( oSrv, oCli )
   LOCAL aPair, oTask, oTask2, c
   aPair := Pair( oSrv, "localhost", oCli )
   oTask := aPair[ 1 ]:SendAsync( Replicate( "k", HUGE ) )
   TaskDelay( 100 ):Wait()
   ? "key update", aPair[ 2 ]:UpdateKeys( .T. ), aPair[ 2 ]:Send( "after update" ), oTask:IsCompleted
   oTask2 := aPair[ 1 ]:ReceiveAsync()
   ? "read beside a waiting send", oTask2:Wait( 5000 ), IIF( oTask2:IsCompleted, oTask2:Result, NIL ), ;
     oTask:IsCompleted
   c := ReadAll( aPair[ 2 ], HUGE ):Result
   ? "then the send", oTask:Result, Len( c ), c == Replicate( "k", HUGE )
   aPair[ 1 ]:Send( "new keys" )
   ? "new keys both ways", aPair[ 2 ]:Receive(), aPair[ 2 ]:UpdateKeys(), aPair[ 2 ]:Send( "again" ), ;
     aPair[ 1 ]:Receive(), aPair[ 1 ]:Error(), aPair[ 2 ]:Error()
   aPair[ 2 ]:Close()
   aPair[ 1 ]:Close()
RETURN

// A record that does not decrypt, read while the server's writer waits for the client to read a large send: the read
// gives TLS_EPROTOCOL at once (the alert OpenSSL made queued behind the send, not waited for), which every operation
// after it gives again; the send stops, and the client gets its first part, then the alert.
STATIC PROCEDURE BadRecord( oSrv, oCli )
   LOCAL aPair, oTask, oTask2, c
   aPair := Pair( oSrv, "localhost", oCli )
   oTask := aPair[ 1 ]:SendAsync( Replicate( "b", HUGE ) )
   TaskDelay( 100 ):Wait()
   aPair[ 2 ]:InnerStream():Send( Chr( 23 ) + Chr( 3 ) + Chr( 3 ) + Chr( 0 ) + Chr( 32 ) + Replicate( Chr( 7 ), 32 ) )
   oTask2 := aPair[ 1 ]:ReceiveAsync()
   ? "bad record beside a waiting send", oTask2:Wait( 5000 ), IIF( oTask2:IsCompleted, oTask2:Result, "waiting" ), ;
     aPair[ 1 ]:Error() == TLS_EPROTOCOL, aPair[ 1 ]:ErrorText(), oTask:IsCompleted
   c := ReadAll( aPair[ 2 ], HUGE ):Result
   ? "then", oTask:Result > 0 .AND. oTask:Result < HUGE, Len( c ) == oTask:Result, c == Replicate( "b", Len( c ) ), ;
     aPair[ 2 ]:Error() == TLS_EPROTOCOL, aPair[ 2 ]:ErrorText()
   ? "after it", aPair[ 1 ]:Send( "x" ), aPair[ 1 ]:Error() == TLS_EPROTOCOL, aPair[ 1 ]:Receive(), ;
     aPair[ 1 ]:Error() == TLS_EPROTOCOL
   aPair[ 2 ]:Close()
   aPair[ 1 ]:Close()
RETURN

// A send canceled while its records went (the server reads nothing): no more sends, not even Shutdown()'s
// close_notify.
STATIC PROCEDURE CanceledSend( oSrv, oCli )
   LOCAL aPair, cts, oTask
   aPair := Pair( oSrv, "localhost", oCli )
   cts := CancellationTokenSource()
   cts:CancelAfter( 300 )
   oTask := aPair[ 2 ]:SendAsync( Replicate( "c", HUGE ), cts:Token )
   oTask:Wait()
   ? "send canceled", oTask:IsFailed .OR. oTask:IsCanceled, aPair[ 2 ]:Send( "x" ), ;
     aPair[ 2 ]:Error() == TLS_ESTATE, aPair[ 2 ]:ErrorText()
   ? "shutdown after it", aPair[ 2 ]:Shutdown( SOCKET_SHUT_WRITE ), aPair[ 2 ]:Send( "y" ), ;
     aPair[ 2 ]:Error() == TLS_ESTATE, aPair[ 2 ]:ErrorText()
   aPair[ 2 ]:Close()
   aPair[ 1 ]:Close()
RETURN

// After a send canceled while its records went, what OpenSSL makes for the other side (the alert of a record that does
// not decrypt) is dropped, not sent behind the record cut short: the client's stream (counted) sends nothing more; the
// data before the bad record is read, the error after it kept.
STATIC PROCEDURE NothingAfterBroken( oSrv, oCli )
   LOCAL aPair, cts, oTask, oCount, nSends, c
   aPair := Pair( oSrv, "localhost", oCli, {| oSock | oCount := CountedStream():New( oSock ) } )
   cts := CancellationTokenSource()
   cts:CancelAfter( 300 )
   oTask := aPair[ 2 ]:SendAsync( Replicate( "c", HUGE ), cts:Token )
   oTask:Wait()
   nSends := oCount:nSends
   aPair[ 1 ]:Send( "data" )
   c := ReadAll( aPair[ 2 ], 4 ):Result
   aPair[ 1 ]:InnerStream():Send( Chr( 23 ) + Chr( 3 ) + Chr( 3 ) + Chr( 0 ) + Chr( 32 ) + Replicate( Chr( 7 ), 32 ) )
   ? "after a broken send", oTask:IsFailed .OR. oTask:IsCanceled, c, aPair[ 2 ]:Receive(), ;
     aPair[ 2 ]:Error() == TLS_EPROTOCOL, oCount:nSends - nSends
   aPair[ 2 ]:Close()
   aPair[ 1 ]:Close()
RETURN

// A stream of the contract over a Socket, which counts the sends asked of it.
CLASS CountedStream
   EXPORTED:
   VAR nSends INIT 0
   METHOD New( oSocket ) INLINE ::oSocket := oSocket, Self
   METHOD SendAsync( cData, oToken ) INLINE ::nSends++, ::oSocket:SendAsync( cData, oToken )
   METHOD ReceiveAsync( nMax, oToken ) INLINE ::oSocket:ReceiveAsync( nMax, oToken )
   METHOD Shutdown( nHow ) INLINE ::oSocket:Shutdown( nHow )
   METHOD Close() INLINE ::oSocket:Close()
   METHOD IsOpen() INLINE ::oSocket:IsOpen()
   METHOD Error() INLINE ::oSocket:Error()
   METHOD SystemError() INLINE ::oSocket:SystemError()
   METHOD ErrorText() INLINE ::oSocket:ErrorText()
   METHOD LocalAddress() INLINE ::oSocket:LocalAddress()
   METHOD RemoteAddress() INLINE ::oSocket:RemoteAddress()
   HIDDEN:
   VAR oSocket
ENDCLASS

// A server of TLS 1.2 at most: TLS 1.2, ALPN with it, no key update; a client of TLS 1.3 alone finds no version.
STATIC PROCEDURE Tls12()
   LOCAL oSrv12, aPair
   oSrv12 := TlsServerContext():New( s_cDir + "server.pem", s_cDir + "server.key", ;
                                     { "MAXVERSION" => TLS_VERSION_12, "ALPN" => { "h2" } } )
   aPair := Pair( oSrv12, "localhost", TlsClientContext():New( { "CAFILE" => s_cDir + "ca.pem", "ALPN" => { "h2" } } ) )
   ? "TLS 1.2", aPair[ 3 ], aPair[ 4 ], aPair[ 1 ]:Version(), aPair[ 2 ]:Version(), ;
     "[" + aPair[ 1 ]:NegotiatedProtocol() + "][" + aPair[ 2 ]:NegotiatedProtocol() + "]"
   ? "TLS 1.2 data", aPair[ 2 ]:Send( "twelve" ), aPair[ 1 ]:Receive(), aPair[ 1 ]:Send( "back" ), aPair[ 2 ]:Receive()
   ? "TLS 1.2 key update", aPair[ 2 ]:UpdateKeys( .T. ), aPair[ 2 ]:Error() == TLS_ESTATE, aPair[ 2 ]:ErrorText(), ;
     aPair[ 2 ]:Send( "still" ), aPair[ 1 ]:Receive()
   aPair[ 2 ]:Close()
   aPair[ 1 ]:Close()
   aPair := Pair( oSrv12, "localhost", TlsClientContext():New( { "CAFILE" => s_cDir + "ca.pem", ;
                                                                  "MINVERSION" => TLS_VERSION_13 } ) )
   ? "TLS 1.3 against 1.2", aPair[ 3 ], aPair[ 4 ], aPair[ 1 ]:Error(), aPair[ 2 ]:Error()
   aPair[ 2 ]:Close()
   aPair[ 1 ]:Close()
RETURN

// A connection over loopback, the server's handshake asynchronous, the client's blocking, its socket in the stream
// bWrap makes of it when given: { server, client, the server's handshake, the client's }.
STATIC FUNCTION Pair( oSrv, cHost, oCli, bWrap )
   LOCAL oListener := Socket():New(), oTask, oSock := Socket():New(), oC, lClient, aServer
   oListener:Listen( "127.0.0.1", 0 )
   oTask := Accepted( oListener, oSrv )
   oSock:Connect( "127.0.0.1", oListener:LocalAddress()[ 2 ] )
   oC := TlsStream():New( IIF( bWrap == NIL, oSock, Eval( bWrap, oSock ) ) )
   lClient := oC:AuthenticateAsClient( cHost, oCli, 10000 )
   IF ! lClient
      oSock:Close() // a client that refused before its first message: the server's handshake ends too
   ENDIF
   aServer := oTask:Result // the connection accepted before the listener closes
   oListener:Close()
RETURN { aServer[ 1 ], oC, aServer[ 2 ], lClient }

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

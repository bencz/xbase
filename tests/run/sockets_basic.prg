// The runtime's sockets, blocking (docs/concurrency.md#sockets): a TCP echo on the loopback between the program's
// thread and another; 2 MB sent by one Send() and received whole; a receive that times out; a connection refused; a
// name resolved (each address tried in turn); UDP datagrams and their sender, an empty one, one cut to the buffer;
// IPv6; a socket closed by one thread while another waits on it (a listener's Accept() with no limit too); options;
// operations on a socket that is not connected or was closed.
#include "socket.ch"

#define BIG ( 2 * 1024 * 1024 )

PROCEDURE Main()
   LOCAL oServer, nPort, t, t2, oConn, c, oClient, oU1, oU2, cHost, nFrom, n, oWait

   oServer := Socket():New( SOCKET_IPV4 )
   ? "listen", oServer:Listen( "127.0.0.1", 0 ), oServer:Error(), oServer:Family() == SOCKET_IPV4
   nPort := oServer:LocalAddress()[ 2 ]
   ? "port", nPort > 0, oServer:LocalAddress()[ 1 ]
   t := ThreadStart( {|| Client( "127.0.0.1", nPort ) } )
   oConn := oServer:Accept( 5000 )
   ? "accepted", oConn != NIL, oConn:RemoteAddress()[ 1 ], oConn:LocalAddress()[ 2 ] == nPort
   c := oConn:Receive( 100, 5000 )
   ? "server got", c
   ? "server sent", oConn:Send( Upper( c ) )
   ? "server end", oConn:Receive( 100, 5000 ) == "", oConn:Error()
   oConn:Close()
   ? "client", t:Join()

   t := ThreadStart( {|| Sender( nPort ) } )
   oConn := oServer:Accept( 5000 )
   c := ""
   DO WHILE ( n := oConn:Receive( 65536, 5000 ) ) != NIL .AND. ! n == ""
      c += n
   ENDDO
   ? "big", Len( c ), c == Replicate( "0123456789abcdef", BIG / 16 ), t:Join()
   oConn:Close()

   t := ThreadStart( {|| Silent( nPort ) } )
   oConn := oServer:Accept( 5000 )
   ? "timeout", oConn:Receive( 10, 50 ), oConn:Error() == SOCKET_ETIMEOUT, oConn:ErrorText()
   oConn:Close()
   t:Join()

   t := ThreadStart( {|| Client( "localhost", nPort ) } )
   oConn := oServer:Accept( 5000 )
   ? "by name", oConn != NIL, oConn:Receive( 100, 5000 )
   oConn:Send( "NAMED" )
   oConn:Close()
   ? "by name", t:Join()

   t := ThreadStart( {|| Waiting( nPort ) } )
   oWait := oServer:Accept( 5000 )
   t2 := ThreadStart( {|| { oWait:Receive( 10 ), oWait:Error() == SOCKET_EINVALID } } )
   TaskDelay( 100 ):Wait()
   oWait:Close() // closed here while another thread waits on it: its wait ends; the other end sees the end
   ? "closed while waiting", t2:Join()[ 1 ], t2:Join()[ 2 ], t:Join()
   t2 := ThreadStart( {|| { oServer:Accept(), oServer:Error() == SOCKET_EINVALID } } )
   TaskDelay( 100 ):Wait()
   oServer:Close() // closed while another thread waits in Accept() with no limit: its wait ends
   ? "closed accepting", t2:Join()[ 1 ], t2:Join()[ 2 ]
   ? "closed", oServer:IsOpen(), oServer:Accept( 10 ), oServer:Error() == SOCKET_EINVALID
   ? "closed", oServer:Listen( "127.0.0.1", 0 ), oServer:Error() == SOCKET_EINVALID, oServer:ErrorText()

   oClient := Socket():New()
   ? "refused", oClient:Connect( "127.0.0.1", nPort, 10000 ), oClient:Error() == SOCKET_EREFUSED, oClient:ErrorText()

   oU1 := Socket():New( SOCKET_IPV4, SOCKET_DATAGRAM )
   oU2 := Socket():New( SOCKET_IPV4, SOCKET_DATAGRAM )
   ? "udp bind", oU1:Bind( "127.0.0.1", 0 ), oU2:Bind( "127.0.0.1", 0 )
   ? "udp sent", oU2:SendTo( "ping", "127.0.0.1", oU1:LocalAddress()[ 2 ] )
   ? "udp got", oU1:ReceiveFrom( 100, 5000, @cHost, @nFrom ), cHost, nFrom == oU2:LocalAddress()[ 2 ]
   ? "udp reply", oU1:SendTo( "pong", cHost, nFrom ), oU2:ReceiveFrom( 100, 5000 )
   ? "udp timeout", oU1:ReceiveFrom( 100, 50 ), oU1:Error() == SOCKET_ETIMEOUT
   ? "udp empty", oU2:SendTo( "", "127.0.0.1", oU1:LocalAddress()[ 2 ] ), ;
     "[" + oU1:ReceiveFrom( 100, 5000 ) + "]", oU1:Error()
   oU2:SendTo( Replicate( "x", 100 ), "127.0.0.1", oU1:LocalAddress()[ 2 ] )
   ? "udp cut", Len( oU1:ReceiveFrom( 10, 5000 ) ), oU1:Error() == SOCKET_ETRUNCATED, oU1:ErrorText()
   ? "options", oU1:SetOption( SOCKET_LINGER, .F. ), oU1:SetOption( SOCKET_LINGER, .T. ), ;
     oU1:Error() == SOCKET_EINVALID, oU1:SetOption( SOCKET_RECVBUFFER, 65536 ), oU1:SetOption( 99, 1 )
   oU1:Close()
   oU2:Close()

   oServer := Socket():New( SOCKET_IPV6 )
   ? "ipv6", oServer:Listen( "::1", 0 ), oServer:LocalAddress()[ 1 ]
   t := ThreadStart( {|| Client( "::1", oServer:LocalAddress()[ 2 ] ) } )
   oConn := oServer:Accept( 5000 )
   oConn:Send( Upper( oConn:Receive( 100, 5000 ) ) )
   oConn:Close()
   ? "ipv6", t:Join()
   oServer:Close()

   oClient := Socket():New()
   ? "unconnected", oClient:Receive(), oClient:Error() == SOCKET_ENOTCONN, oClient:Send( "x" ), oClient:IsOpen()
   ? "bad", oClient:Connect( "", 80 ), oClient:Error() == SOCKET_EINVALID
   oClient := Socket():New( SOCKET_IPV4 )
   ? "bad", oClient:Bind( "::1", 0 ), oClient:Error() == SOCKET_ENAME // an IPv6 address for an IPv4 socket
RETURN

// Connects, sends "hello", gives what came back.
STATIC FUNCTION Client( cHost, nPort )
   LOCAL o := Socket():New(), c
   IF ! o:Connect( cHost, nPort, 5000 )
      RETURN "connect: " + o:ErrorText()
   ENDIF
   o:Send( "hello" )
   c := o:Receive( 100, 5000 )
   o:Close()
RETURN c

// Sends BIG bytes in one Send(): whether all went.
STATIC FUNCTION Sender( nPort )
   LOCAL o := Socket():New(), n
   o:Connect( "127.0.0.1", nPort, 5000 )
   n := o:Send( Replicate( "0123456789abcdef", BIG / 16 ) )
   o:Close()
RETURN n == BIG

// Connects and waits for the other side to end.
STATIC FUNCTION Silent( nPort )
   LOCAL o := Socket():New()
   o:Connect( "127.0.0.1", nPort, 5000 )
   o:Receive( 10, 5000 )
   o:Close()
RETURN NIL

// Waits with no limit for data that never comes: the other side's close ends it.
STATIC FUNCTION Waiting( nPort )
   LOCAL o := Socket():New(), c
   o:Connect( "127.0.0.1", nPort, 5000 )
   c := o:Receive( 10 )
   o:Close()
RETURN c

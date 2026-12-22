// The runtime's sockets, asynchronous (docs/concurrency.md#sockets): an echo server of ASYNC functions serving many
// clients at once, each connection a task, all waiting in the I/O reactor; 2 MB sent by one SendAsync() to a reader
// that starts late (the send waits for room); a receive canceled by its token, then the bytes it did not take received
// by the next one; operations of one socket that wait in line keep their order (two sends, two receives); collections
// while operations wait; CancelAfter() as an accept's time limit, the connection then taken by the next accept; a
// socket closed while a receive and an accept wait on it; a canceled receive on a quiet socket the program dropped
// (the reactor lets it go: collected, it closes); a connection refused; UDP datagrams; wrong arguments and a token that
// is no token; operations on a socket that is not connected; the blocking and the asynchronous forms on one socket.
#include "socket.ch"

#define CLIENTS 64
#define BIG ( 2 * 1024 * 1024 )

PROCEDURE Main()
   LOCAL oServer, nPort, aClients := {}, i, aGot, lAll, oTask, oConn, oClient, cts, c, t, oU1, oU2, a, oTask2, oQuiet
   LOCAL oFar, oErr

   oServer := Socket():New( SOCKET_IPV4 )
   ? "listen", oServer:Listen( "127.0.0.1", 0, 128 )
   nPort := oServer:LocalAddress()[ 2 ]
   oTask := Serve( oServer, CLIENTS )
   FOR i := 1 TO CLIENTS
      AAdd( aClients, Client( nPort, i ) )
   NEXT
   aGot := TaskWhenAll( aClients ):Result
   lAll := .T.
   FOR i := 1 TO CLIENTS
      lAll := lAll .AND. aGot[ i ] == "ECHO " + Replicate( "msg" + LTrim( Str( i ) ) + ";", 3 )
   NEXT
   ? "echo clients", Len( aGot ), lAll, oTask:Result

   oTask := oServer:AcceptAsync()
   oClient := Socket():New()
   ? "connect", oClient:ConnectAsync( "127.0.0.1", nPort ):Result, oClient:Error()
   oConn := oTask:Result
   ? "accepted", oConn != NIL, oConn:RemoteAddress()[ 2 ] == oClient:LocalAddress()[ 2 ]
   oClient:SetOption( SOCKET_SENDBUFFER, 16384 ) // a small buffer: the send cannot be taken whole at once
   oTask := oClient:SendAsync( Replicate( "0123456789abcdef", BIG / 16 ) )
   oTask2 := oClient:SendAsync( "TAIL" ) // in line behind the big one: sent after all of it
   TaskDelay( 100 ):Wait()
   ? "big waiting", ! oTask:IsCompleted, ! oTask2:IsCompleted
   FOR i := 1 TO 3 // collections while the sends wait
      a := Array( 10000 )
      AFill( a, "x" )
      __GcCollect()
   NEXT
   c := ""
   DO WHILE Len( c ) < BIG + 4 .AND. ( t := oConn:ReceiveAsync( 65536 ):Result ) != NIL .AND. ! t == ""
      c += t
   ENDDO
   ? "big", oTask:Result, oTask2:Result, Len( c ), c == Replicate( "0123456789abcdef", BIG / 16 ) + "TAIL"
   oTask := oConn:ReceiveAsync( 5 )
   oTask2 := oConn:ReceiveAsync( 5 )
   oClient:Send( "AAAAABBBBB" )
   ? "receives in order", oTask:Result, oTask2:Result

   cts := CancellationTokenSource()
   oTask := oConn:ReceiveAsync( 100, cts:Token )
   TaskDelay( 50 ):Wait()
   cts:Cancel()
   ? "canceled", oTask:Wait( 5000 ), oTask:IsCanceled
   oClient:Send( "after" )
   ? "next receive", oConn:ReceiveAsync( 100 ):Result
   cts := CancellationTokenSource()
   cts:Cancel()
   ? "canceled before", oConn:ReceiveAsync( 100, cts:Token ):IsCanceled
   oClient:Send( "kept" )
   ? "kept", oConn:Receive( 100, 5000 )

   cts := CancellationTokenSource()
   cts:CancelAfter( 50 )
   oTask := oServer:AcceptAsync( cts:Token )
   // an ASYNC method: the AWAIT of its canceled operation raises the cancellation, which fails its task
   ? "accept time limit", oTask:Wait( 5000 ), oTask:IsFailed, oTask:Error:Description
   oFar := Socket():New()
   oFar:Connect( "127.0.0.1", nPort, 5000 )
   oQuiet := oServer:AcceptAsync():Result // the connection the canceled accept did not take
   ? "next accept", oQuiet != NIL
   cts := CancellationTokenSource()
   oTask := oQuiet:ReceiveAsync( 100, cts:Token )
   cts:Cancel()
   oTask:Wait( 5000 )
   oTask := NIL
   oQuiet := NIL // dropped: once the reactor lets its canceled receive go, the collector closes it
   TaskDelay( 1500 ):Wait()
   __GcCollect()
   ? "dropped socket closed", oFar:Receive( 100, 5000 ) == "", oFar:Error()
   oFar:Close()

   oFar := Socket():New()
   oU1 := Socket():New( SOCKET_IPV4, SOCKET_DATAGRAM )
   ? "wrong arguments", oConn:ReceiveAsync( 0 ):Result, oConn:Error() == SOCKET_EINVALID, ;
     oFar:ConnectAsync( "127.0.0.1", 70000 ):Result, oFar:Error() == SOCKET_EINVALID, ;
     oU1:SendToAsync( "x", "127.0.0.1", 70000 ):Result, oU1:Error() == SOCKET_EINVALID
   oU1:Close()
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      oConn:ReceiveAsync( 10, "no token" )
   RECOVER USING oErr
      ? "no token", oErr:SubCode, oErr:Operation
   END SEQUENCE

   oTask := oConn:ReceiveAsync( 100 )
   TaskDelay( 50 ):Wait()
   oConn:Close() // closed while its receive waits: the receive ends
   ? "closed while receiving", oTask:Wait( 5000 ), oTask:Result, oConn:Error() == SOCKET_EINVALID
   ? "client sees the end", oClient:ReceiveAsync( 100 ):Result == ""
   oClient:Close()
   oTask := oServer:AcceptAsync()
   TaskDelay( 50 ):Wait()
   oServer:Close()
   ? "closed while accepting", oTask:Wait( 5000 ), oTask:Result, oServer:Error() == SOCKET_EINVALID
   ? "after close", oServer:AcceptAsync():Result, oServer:Error() == SOCKET_EINVALID

   oClient := Socket():New()
   ? "refused", oClient:ConnectAsync( "127.0.0.1", nPort ):Result, oClient:Error() == SOCKET_EREFUSED
   oClient := Socket():New()
   ? "not connected", oClient:ReceiveAsync():Result, oClient:Error() == SOCKET_ENOTCONN, ;
     oClient:SendAsync( "x" ):Result, oClient:Error() == SOCKET_ENOTCONN

   oU1 := Socket():New( SOCKET_IPV4, SOCKET_DATAGRAM )
   oU2 := Socket():New( SOCKET_IPV4, SOCKET_DATAGRAM )
   ? "udp bind", oU1:Bind( "127.0.0.1", 0 ), oU2:Bind( "127.0.0.1", 0 )
   oTask := oU1:ReceiveFromAsync( 100 )
   TaskDelay( 50 ):Wait()
   ? "udp sent", oU2:SendToAsync( "ping", "127.0.0.1", oU1:LocalAddress()[ 2 ] ):Result
   a := oTask:Result
   ? "udp got", a[ 1 ], a[ 2 ], a[ 3 ] == oU2:LocalAddress()[ 2 ]
   oU2:SendTo( Replicate( "x", 100 ), "127.0.0.1", oU1:LocalAddress()[ 2 ] )
   a := oU1:ReceiveFromAsync( 10 ):Result
   ? "udp cut", Len( a[ 1 ] ), oU1:Error() == SOCKET_ETRUNCATED
   oU1:Close()
   oU2:Close()
RETURN

// Accepts nClients connections, each echoed by a task of its own: the connections served.
STATIC ASYNC FUNCTION Serve( oServer, nClients )
   LOCAL aTasks := {}, oConn
   DO WHILE Len( aTasks ) < nClients .AND. ( oConn := AWAIT oServer:AcceptAsync() ) != NIL
      AAdd( aTasks, Echo( oConn ) )
   ENDDO
   AWAIT TaskWhenAll( aTasks )
RETURN Len( aTasks )

// Echoes a connection's lines ("...;") until its end, each prefixed once with "ECHO ".
STATIC ASYNC FUNCTION Echo( oConn )
   LOCAL c, lFirst := .T.
   DO WHILE ( c := AWAIT oConn:ReceiveAsync( 4096 ) ) != NIL .AND. ! c == ""
      AWAIT oConn:SendAsync( IIF( lFirst, "ECHO ", "" ) + c )
      lFirst := .F.
   ENDDO
   oConn:Close()
RETURN NIL

// Connects, sends three messages, ends its side, and gives back all it received.
STATIC ASYNC FUNCTION Client( nPort, n )
   LOCAL o := Socket():New(), c := "", cPart, i
   IF ! AWAIT o:ConnectAsync( "127.0.0.1", nPort )
      RETURN "no connection " + o:ErrorText()
   ENDIF
   FOR i := 1 TO 3
      AWAIT o:SendAsync( "msg" + LTrim( Str( n ) ) + ";" )
   NEXT
   o:Shutdown( SOCKET_SHUT_WRITE )
   DO WHILE ( cPart := AWAIT o:ReceiveAsync( 4096 ) ) != NIL .AND. ! cPart == ""
      c += cPart
   ENDDO
   o:Close()
RETURN c

// Canceled socket operations lose nothing (docs/concurrency.md#io-reactor): receives canceled at once, over and over,
// while a writer's bytes arrive, the receives between them (asynchronous and blocking) getting every byte once and in
// order; a receive canceled while it waits, then a blocking receive given what was sent after the cancel; an accept
// canceled, then a blocking accept given the connection that came after; a datagram receive canceled, then the next
// one, asynchronous or blocking, given the datagram; a send canceled while it waits for room.
#include "socket.ch"

#define PIECES 400

PROCEDURE Main()
   LOCAL oServer, nPort, oTask, oClient, oConn, cts, c, cWant, i, nRounds, x, oU1, oU2, a, cHost, nFrom, oLate

   oServer := Socket():New( SOCKET_IPV4 )
   ? "listen", oServer:Listen( "127.0.0.1", 0 )
   nPort := oServer:LocalAddress()[ 2 ]
   oTask := oServer:AcceptAsync()
   oClient := Socket():New()
   ? "connect", oClient:ConnectAsync( "127.0.0.1", nPort ):Result
   oConn := oTask:Result
   ? "accepted", oConn != NIL

   cWant := ""
   FOR i := 1 TO PIECES
      cWant += "<" + LTrim( Str( i ) ) + ">"
   NEXT
   oTask := Writer( oClient, PIECES )
   c := ""
   nRounds := 0
   DO WHILE Len( c ) < Len( cWant ) .AND. nRounds < 100000
      nRounds++
      IF nRounds % 3 == 0 // a blocking receive between the asynchronous ones
         x := oConn:Receive( 7, 5000 )
      ELSE
         cts := CancellationTokenSource()
         x := oConn:ReceiveAsync( 7, cts:Token )
         IF nRounds % 3 == 1 // canceled at once: what it did not take goes to the next receive
            cts:Cancel()
         ELSE
            cts:CancelAfter( 5000 )
         ENDIF
         x:Wait( 6000 )
         x := IIF( x:IsCanceled .OR. ! x:IsCompleted, "", x:Result )
      ENDIF
      IF x == NIL
         EXIT
      ENDIF
      c += x
   ENDDO
   ? "writer", oTask:Result
   ? "every byte once, in order", Len( c ) == Len( cWant ), c == cWant

   cts := CancellationTokenSource()
   oTask := oConn:ReceiveAsync( 100, cts:Token )
   TaskDelay( 50 ):Wait()
   cts:Cancel()
   ? "receive canceled", oTask:Wait( 5000 ), oTask:IsCanceled
   oClient:Send( "after the cancel" )
   ? "blocking receive", oConn:Receive( 100, 5000 )
   cts := CancellationTokenSource()
   oTask := oConn:ReceiveAsync( 100, cts:Token )
   cts:Cancel()
   oClient:Send( "and again" )
   ? "asynchronous receive", oConn:ReceiveAsync( 100 ):Result

   cts := CancellationTokenSource()
   oTask := oConn:SendAsync( Replicate( "s", 4 * 1024 * 1024 ), cts:Token )
   cts:Cancel()
   ? "send canceled", oTask:Wait( 5000 ), oTask:IsCanceled .OR. oTask:Result == 4 * 1024 * 1024
   oClient:Close()
   oConn:Close()

   cts := CancellationTokenSource()
   oTask := oServer:AcceptAsync( cts:Token )
   TaskDelay( 50 ):Wait()
   cts:Cancel()
   ? "accept canceled", oTask:Wait( 5000 ), oTask:IsFailed
   oLate := Socket():New()
   ? "late connect", oLate:Connect( "127.0.0.1", nPort, 5000 )
   oConn := oServer:Accept( 5000 )
   ? "blocking accept", oConn != NIL, oConn != NIL .AND. oConn:RemoteAddress()[ 2 ] == oLate:LocalAddress()[ 2 ]
   oLate:Send( "late" )
   ? "late data", oConn:Receive( 100, 5000 )
   oLate:Close()
   oConn:Close()
   oServer:Close()

   oU1 := Socket():New( SOCKET_IPV4, SOCKET_DATAGRAM )
   oU2 := Socket():New( SOCKET_IPV4, SOCKET_DATAGRAM )
   ? "udp bind", oU1:Bind( "127.0.0.1", 0 ), oU2:Bind( "127.0.0.1", 0 )
   cts := CancellationTokenSource()
   oTask := oU1:ReceiveFromAsync( 100, cts:Token )
   TaskDelay( 50 ):Wait()
   cts:Cancel()
   ? "udp receive canceled", oTask:Wait( 5000 ), oTask:IsCanceled
   oU2:SendTo( "first", "127.0.0.1", oU1:LocalAddress()[ 2 ] )
   a := oU1:ReceiveFromAsync( 100 ):Result
   ? "udp next receive", a[ 1 ], a[ 3 ] == oU2:LocalAddress()[ 2 ]
   cts := CancellationTokenSource()
   oTask := oU1:ReceiveFromAsync( 100, cts:Token )
   TaskDelay( 50 ):Wait()
   cts:Cancel()
   oU2:SendTo( "second", "127.0.0.1", oU1:LocalAddress()[ 2 ] )
   ? "udp blocking receive", oU1:ReceiveFrom( 100, 5000, @cHost, @nFrom ), cHost, nFrom == oU2:LocalAddress()[ 2 ]
   oU1:Close()
   oU2:Close()
RETURN

// Sends the pieces "<1><2>..." one by one, now and then pausing, so that they arrive while receives wait.
STATIC ASYNC FUNCTION Writer( oSock, nPieces )
   LOCAL i, nSent := 0
   FOR i := 1 TO nPieces
      nSent += AWAIT oSock:SendAsync( "<" + LTrim( Str( i ) ) + ">" )
      IF i % 20 == 0
         AWAIT TaskDelay( 1 )
      ENDIF
   NEXT
RETURN nSent

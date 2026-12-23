// Collections while asynchronous sockets keep the workers busy (docs/concurrency.md#sockets): connections that each
// send a request as soon as the answer to the one before came, for a while, every exchange making garbage. A worker
// that finds no task it can take, between tasks, serves the collection another thread asks for: the program ends.
#include "socket.ch"

#define CONNECTIONS 16
#define EXCHANGES 2000

PROCEDURE Main()
   LOCAL oServer := Socket():New( SOCKET_IPV4 ), nPort, aClients := {}, i, nDone := 0, oAccept
   oServer:Listen( "127.0.0.1", 0, 128 )
   nPort := oServer:LocalAddress()[ 2 ]
   oAccept := Accept( oServer )
   FOR i := 1 TO CONNECTIONS
      AAdd( aClients, Client( nPort, i ) )
   NEXT
   TaskWhenAll( aClients ):Wait()
   AEval( aClients, {| t | nDone += t:Result } )
   ? "exchanges", nDone, nDone == CONNECTIONS * EXCHANGES
   oServer:Close()
   oAccept:Wait()
RETURN

STATIC ASYNC FUNCTION Accept( oServer )
   LOCAL oConn
   DO WHILE .T.
      TRY
         oConn := AWAIT oServer:AcceptAsync()
      CATCH
         EXIT
      END
      IF oConn == NIL
         EXIT
      ENDIF
      Echo( oConn )
   ENDDO
RETURN NIL

// Answers each line with its text upper-cased, through garbage: an array and a hash of pieces of it.
STATIC ASYNC FUNCTION Echo( oConn )
   LOCAL c, a, h
   DO WHILE ( c := AWAIT oConn:ReceiveAsync( 4096 ) ) != NIL .AND. ! c == ""
      a := Array( 50 )
      AFill( a, Replicate( c, 4 ) )
      h := { "text" => a[ 1 ], "size" => Len( a[ 50 ] ) }
      AWAIT oConn:SendAsync( Upper( Left( h[ "text" ], Len( c ) ) ) )
   ENDDO
   oConn:Close()
RETURN NIL

STATIC ASYNC FUNCTION Client( nPort, nId )
   LOCAL oSock := Socket():New( SOCKET_IPV4 ), n := 0, i, cWant, cGot, c
   IF ! ( AWAIT oSock:ConnectAsync( "127.0.0.1", nPort ) )
      RETURN 0
   ENDIF
   FOR i := 1 TO EXCHANGES
      cWant := "msg " + LTrim( Str( nId ) ) + " " + LTrim( Str( i ) )
      AWAIT oSock:SendAsync( Lower( cWant ) )
      cGot := ""
      DO WHILE Len( cGot ) < Len( cWant )
         IF ( c := AWAIT oSock:ReceiveAsync( 4096 ) ) == NIL .OR. c == ""
            RETURN n
         ENDIF
         cGot += c
      ENDDO
      IF cGot == Upper( cWant )
         n++
      ENDIF
   NEXT
   oSock:Close()
RETURN n

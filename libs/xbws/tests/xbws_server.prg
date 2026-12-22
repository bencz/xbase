// The web server's life (docs/libraries.md#xbws): many clients at once (a few hundred tasks), a graceful stop that
// lets the requests under way end, a stop past its time limit that aborts them, the token a handler gets firing when
// its client goes away, Run() waiting until another task stops the server, listening twice on one port.
#include "socket.ch"

#define CR_LF ( Chr( 13 ) + Chr( 10 ) )
#define CLIENTS 300

STATIC s_oGone

PROCEDURE Main()
   LOCAL oApp := WebApplication():New(), oClient := HttpClient():New(), cBase, aTasks := {}, i, nOk, lSame, oTask
   LOCAL nStart, oSock, oRun, oTwice

   s_oGone := AtomicInt( 0 )
   oApp:Get( "/n/{n:int}", @Double() )
   oApp:Get( "/slow", @Slow() )
   oApp:Get( "/forever", @Forever() )
   oApp:Get( "/watch", @Watch() )
   ? "start", oApp:Start( "http://127.0.0.1:0" )
   cBase := "http://127.0.0.1:" + LTrim( Str( oApp:Port() ) )

   ? "-- many clients at once"
   oClient:PoolSize := CLIENTS
   FOR i := 1 TO CLIENTS
      AAdd( aTasks, oClient:GetAsync( cBase + "/n/" + LTrim( Str( i ) ) ) )
   NEXT
   TaskWhenAll( aTasks ):Wait()
   nOk := 0
   lSame := .T.
   FOR i := 1 TO CLIENTS
      IF aTasks[ i ]:Result:StatusCode() == 200
         nOk++
      ENDIF
      lSame := lSame .AND. aTasks[ i ]:Result:Body() == LTrim( Str( i * 2 ) )
   NEXT
   ? "  answered", nOk, "each its own:", lSame, "kept:", oClient:IdleConnections() > 1
   aTasks := {}
   FOR i := 1 TO CLIENTS
      AAdd( aTasks, Raw( oApp:Port(), i ) )
   NEXT
   TaskWhenAll( aTasks ):Wait()
   nOk := 0
   AEval( aTasks, {| t | nOk += IIF( t:Result, 1, 0 ) } )
   ? "  raw connections, three pipelined requests each:", nOk
   oClient:Close()

   ? "-- the token of a request whose client went away"
   oSock := Socket():New()
   oSock:Connect( "127.0.0.1", oApp:Port(), 5000 )
   oSock:Send( "GET /watch HTTP/1.1" + CR_LF + "Host: t" + CR_LF + CR_LF )
   TaskDelay( 100 ):Wait()
   oSock:Close()
   nStart := ElapsedMs()
   DO WHILE s_oGone:Value == 0 .AND. ElapsedMs() - nStart < 5000
      TaskDelay( 10 ):Wait()
   ENDDO
   ? "  the handler saw it:", s_oGone:Value

   ? "-- a graceful stop"
   aTasks := { oClient:GetAsync( cBase + "/slow" ), oClient:GetAsync( cBase + "/slow" ), ;
               oClient:GetAsync( cBase + "/slow" ) }
   TaskDelay( 100 ):Wait()
   oTask := oApp:StopAsync( 3000 )
   ? "  stopped in time:", oTask:Result, "running:", oApp:IsRunning(), "connections:", oApp:Connections()
   AEval( aTasks, {| t | QOut( "  a request under way:", t:Result:StatusCode(), t:Result:Body(), ;
                               t:Result:Header( "Connection" ) ) } )
   oSock := Socket():New()
   ? "  a new connection:", oSock:Connect( "127.0.0.1", oApp:Port(), 1000 )
   oSock:Close()
   ? "  stopped again:", oApp:Stop( 100 )

   ? "-- a stop past its time limit"
   ? "start again", oApp:Start( "http://127.0.0.1:0" )
   cBase := "http://127.0.0.1:" + LTrim( Str( oApp:Port() ) )
   oTask := oClient:GetAsync( cBase + "/forever" )
   TaskDelay( 100 ):Wait()
   nStart := ElapsedMs()
   ? "  stopped in time:", oApp:Stop( 300 ), "within a second:", ElapsedMs() - nStart < 1000, ;
     "connections:", oApp:Connections()
   TRY
      ? "  the request:", oTask:Result:StatusCode()
   CATCH oSock
      ? "  the request failed:", oSock:subSystem, oSock:subCode
   END

   ? "-- Run() until another task stops it"
   oRun := WebApplication():New()
   oRun:Get( "/", {|| "run" } )
   StopLater( oRun )
   ? "  Run() ended:", oRun:Run( "http://127.0.0.1:0" ), oRun:IsRunning()

   ? "-- one port twice"
   oApp:Start( "http://127.0.0.1:0" )
   oTwice := WebApplication():New()
   ? "  listens:", oTwice:Start( "http://127.0.0.1:" + LTrim( Str( oApp:Port() ) ) ), ;
     ! Empty( oTwice:ErrorText() ), oTwice:IsRunning()
   ? "  bad URLs:", oTwice:Start( "ftp://127.0.0.1:1" ), oTwice:Start( "http://127.0.0.1:x" ), ;
     oTwice:Start( "127.0.0.1" )
   ? "stop", oApp:Stop( 1000 )
RETURN

STATIC ASYNC FUNCTION Double( oCtx )
   AWAIT TaskDelay( 10 )
RETURN LTrim( Str( oCtx:Route( "n" ) * 2 ) )

STATIC ASYNC FUNCTION Slow()
   AWAIT TaskDelay( 300 )
RETURN "slow done"

STATIC ASYNC FUNCTION Forever()
   AWAIT TaskDelay( 20000 )
RETURN "never"

STATIC ASYNC FUNCTION Watch( oCtx )
   TRY
      AWAIT TaskDelay( 20000, oCtx:Token() )
   CATCH
      s_oGone:Add( 1 )
   END
RETURN "watched"

// A connection that sends three requests at once and reads the three responses in order.
STATIC ASYNC FUNCTION Raw( nPort, n )
   LOCAL oSock := Socket():New(), cGot := "", c, cWant, i
   IF ! ( AWAIT oSock:ConnectAsync( "127.0.0.1", nPort ) )
      RETURN .F.
   ENDIF
   cWant := ""
   c := ""
   FOR i := n TO n + 2
      c += "GET /n/" + LTrim( Str( i ) ) + " HTTP/1.1" + CR_LF + "Host: t" + CR_LF + ;
           IIF( i == n + 2, "Connection: close" + CR_LF, "" ) + CR_LF
      cWant += CR_LF + LTrim( Str( i * 2 ) ) + "|"
   NEXT
   AWAIT oSock:SendAsync( c )
   DO WHILE ( c := AWAIT oSock:ReceiveAsync( 65536 ) ) != NIL .AND. ! c == ""
      cGot += c
   ENDDO
   oSock:Close()
RETURN Bodies( cGot ) == cWant

// The bodies of the responses read, each after the blank line that ends its head.
STATIC FUNCTION Bodies( cGot )
   LOCAL cOut := "", cPart
   FOR EACH cPart IN cGot:Split( "HTTP/1.1 200 OK" )
      IF ! cPart == ""
         cOut += CR_LF + SubStr( cPart, At( CR_LF + CR_LF, cPart ) + 4 ) + "|"
      ENDIF
   NEXT
RETURN cOut

STATIC ASYNC FUNCTION StopLater( oApp )
   LOCAL oClient := HttpClient():New(), nStart := ElapsedMs()
   DO WHILE ! oApp:IsRunning() .AND. ElapsedMs() - nStart < 5000
      AWAIT TaskDelay( 10 )
   ENDDO
   QOut( "  it answers:", ( AWAIT oClient:GetAsync( "http://127.0.0.1:" + LTrim( Str( oApp:Port() ) ) + "/" ) ):Body() )
   oClient:Close()
   AWAIT oApp:StopAsync( 1000 )
RETURN NIL

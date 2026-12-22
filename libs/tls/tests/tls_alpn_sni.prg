// ALPN and SNI of TlsStream (docs/libraries.md#tls), with the test certificates of certs/ (the tests' folder is the
// program's argument): the server's preference among what the client offers, on both sides' NegotiatedProtocol();
// none offered, none spoken, none in common (the no_application_protocol alert, TLS_EALPN on both sides); the server's
// context chosen by the name the client asks for (a name, a wildcard's, one not added: the default's certificate,
// which is not for it), HostName() on both sides; an address asked for, which SNI does not send.
#include "socket.ch"
#include "tls.ch"

STATIC s_cDir

PROCEDURE Main( cDir )
   LOCAL oSrv, oPlain, oOther, oCa

   s_cDir := IIF( cDir == NIL, "", cDir + "/" ) + "certs/"
   oCa := { "CAFILE" => s_cDir + "ca.pem" }
   oSrv := TlsServerContext():New( s_cDir + "server.pem", s_cDir + "server.key", { "ALPN" => { "h2", "http/1.1" } } )
   oPlain := TlsServerContext():New( s_cDir + "server.pem", s_cDir + "server.key" )
   ? "contexts", oSrv:IsValid(), oPlain:IsValid()

   ? "alpn:"
   Show( "h2 preferred by the server", Pair( oSrv, "localhost", Client( oCa, { "http/1.1", "h2" } ) ) )
   Show( "http/1.1 alone", Pair( oSrv, "localhost", Client( oCa, { "http/1.1" } ) ) )
   Show( "h2 alone", Pair( oSrv, "localhost", Client( oCa, { "h2" } ) ) )
   Show( "one of three", Pair( oSrv, "localhost", Client( oCa, { "spdy/3", "http/1.1", "x" } ) ) )
   Show( "none offered", Pair( oSrv, "localhost", Client( oCa, NIL ) ) )
   Show( "none spoken", Pair( oPlain, "localhost", Client( oCa, { "h2", "http/1.1" } ) ) )
   Show( "none in common", Pair( oSrv, "localhost", Client( oCa, { "spdy/3" } ) ) )

   ? "sni:"
   oOther := TlsServerContext():New( s_cDir + "other.pem", s_cDir + "other.key", { "ALPN" => { "http/1.1" } } )
   ? "added", oSrv:AddHost( "Other.Test", oOther ), oSrv:AddHost( "*.wild.test", oOther ), ;
     oSrv:ForHost( "OTHER.TEST" ) == oOther, oSrv:ForHost( "a.wild.test" ) == oOther, ;
     oSrv:ForHost( "a.b.wild.test" ) == oSrv, oSrv:ForHost( "wild.test" ) == oSrv, oSrv:ForHost( NIL ) == oSrv
   Show( "other.test", Pair( oSrv, "other.test", Client( oCa, { "h2", "http/1.1" } ) ) )
   Show( "a.wild.test", Pair( oSrv, "a.wild.test", Client( oCa, NIL ) ) )
   Show( "localhost", Pair( oSrv, "localhost", Client( oCa, { "h2", "http/1.1" } ) ) )
   Show( "unknown.test", Pair( oSrv, "unknown.test", Client( oCa, NIL ) ) )
   Show( "127.0.0.1", Pair( oSrv, "127.0.0.1", Client( oCa, NIL ) ) )
RETURN

STATIC FUNCTION Client( hOptions, aAlpn )
   LOCAL h := HClone( hOptions )
   IF aAlpn != NIL
      h[ "ALPN" ] := aAlpn
   ENDIF
RETURN TlsClientContext():New( h )

// Both sides' handshakes, protocols and host names; a message through it when it is open.
STATIC PROCEDURE Show( cCase, aPair )
   LOCAL oS := aPair[ 1 ], oC := aPair[ 2 ]
   ? " ", cCase + ":", aPair[ 4 ], aPair[ 3 ], "[" + oC:NegotiatedProtocol() + "]", ;
     "[" + oS:NegotiatedProtocol() + "]", "[" + oS:HostName() + "]", oC:Error(), oS:Error()
   IF aPair[ 4 ]
      oC:Send( "via " + oC:HostName() )
      ?? "", oS:Receive()
   ENDIF
   oS:Close()
   oC:Close()
RETURN

STATIC FUNCTION Pair( oSrv, cHost, oCli )
   LOCAL oListener := Socket():New(), oTask, oSock := Socket():New(), oC, lClient
   oListener:Listen( "127.0.0.1", 0 )
   oTask := Accepted( oListener, oSrv )
   oSock:Connect( "127.0.0.1", oListener:LocalAddress()[ 2 ] )
   oC := TlsStream():New( oSock )
   lClient := oC:AuthenticateAsClient( cHost, oCli, 10000 )
   oListener:Close()
RETURN { oTask:Result[ 1 ], oC, oTask:Result[ 2 ], lClient }

ASYNC FUNCTION Accepted( oListener, oSrv )
   LOCAL oTls := TlsStream():New( AWAIT oListener:AcceptAsync() )
RETURN { oTls, AWAIT oTls:AuthenticateAsServerAsync( oSrv ) }

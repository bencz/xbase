// TlsStream's checks of the peer (docs/libraries.md#tls), with the test certificates of certs/ (the tests' folder is
// the program's argument): a certificate for another name, for the address asked for and for another one, of an
// authority not trusted (the system's alone), expired; the check turned off (UNSAFE_NO_VERIFICATION); what the server
// sees of a client that refused it (the alert); the contexts' errors: files missing, a key that is not the
// certificate's, an encrypted key with its password, a wrong one and none, options unknown or wrong.
#include "socket.ch"
#include "tls.ch"

STATIC s_cDir

PROCEDURE Main( cDir )
   LOCAL oSrv, oCli, oExpired, aPair, o

   s_cDir := IIF( cDir == NIL, "", cDir + "/" ) + "certs/"
   oSrv := TlsServerContext():New( s_cDir + "server.pem", s_cDir + "server.key" )
   oCli := TlsClientContext():New( { "CAFILE" => s_cDir + "ca.pem" } )
   oExpired := TlsServerContext():New( s_cDir + "expired.pem", s_cDir + "expired.key" )

   Show( "trusted", Pair( oSrv, "localhost", oCli ) )
   Show( "LOCALHOST", Pair( oSrv, "LOCALHOST", oCli ) )
   Show( "address", Pair( oSrv, "127.0.0.1", oCli ) )
   Show( "other address", Pair( oSrv, "127.0.0.2", oCli ) )
   Show( "other name", Pair( oSrv, "example.com", oCli ) )
   Show( "partial name", Pair( oSrv, "host.localhost", oCli ) )
   Show( "system's authorities", Pair( oSrv, "localhost", TlsClientContext():New() ) )
   Show( "default context", Pair( oSrv, "localhost", NIL ) )
   Show( "both", Pair( oSrv, "localhost", TlsClientContext():New( { "CAFILE" => s_cDir + "ca.pem", ;
                                                                     "SYSTEMCA" => .T. } ) ) )
   Show( "expired", Pair( oExpired, "localhost", oCli ) )
   o := TlsClientContext():New( { "UNSAFE_NO_VERIFICATION" => .T. } )
   Show( "unsafe, expired", Pair( oExpired, "localhost", o ) )
   Show( "unsafe, other name", Pair( oSrv, "example.com", o ) )

   ? "contexts:"
   Context( TlsServerContext():New( s_cDir + "missing.pem", s_cDir + "server.key" ) )
   Context( TlsServerContext():New( s_cDir + "server.pem", s_cDir + "missing.key" ) )
   Context( TlsServerContext():New( s_cDir + "server.pem", s_cDir + "other.key" ) )
   Context( TlsServerContext():New( s_cDir + "server.pem", s_cDir + "server-pass.key", ;
                                    { "PASSWORD" => "xbase-test" } ) )
   Context( TlsServerContext():New( s_cDir + "server.pem", s_cDir + "server-pass.key", { "PASSWORD" => "wrong" } ) )
   Context( TlsServerContext():New( s_cDir + "server.pem", s_cDir + "server-pass.key" ) )
   Context( TlsServerContext():New( s_cDir + "server.pem" ) )
   Context( TlsServerContext():New( s_cDir + "server.pem", s_cDir + "server.key", { "PASSWORD" => 1 } ) )
   Context( TlsServerContext():New( s_cDir + "server.pem", s_cDir + "server.key", { "COLOUR" => 1 } ) )
   Context( TlsServerContext():New( s_cDir + "server.pem", s_cDir + "server.key", "x" ) )
   Context( TlsClientContext():New( { "CAFILE" => s_cDir + "missing.pem" } ) )
   Context( TlsClientContext():New( { "CAFILE" => 1 } ) )
   Context( TlsClientContext():New( { "MINVERSION" => 0x0301 } ) )
   Context( TlsClientContext():New( { "ALPN" => {} } ) )
   Context( TlsClientContext():New( { "ALPN" => { "" } } ) )
   Context( TlsClientContext():New( { "ALPN" => { Replicate( "x", 256 ) } } ) )
   Context( TlsServerContext():New( s_cDir + "server.pem", s_cDir + "server.key", ;
                                    { "ALPN" => AFill( Array( 3 ), Replicate( "x", 255 ) ) } ) )
   Context( TlsClientContext():New( { "ALPN" => { Replicate( "x", 255 ) }, "MINVERSION" => TLS_VERSION_13 } ) )
   ? "AddHost", oSrv:AddHost( "", oSrv ), oSrv:AddHost( "x.test", oCli ), oSrv:AddHost( "x.test", "no" ), ;
     oSrv:AddHost( "x.test", TlsServerContext():New( "missing.pem", "missing.key" ) )
RETURN

// The client's verdict and the server's: its handshake, its error, the text's start.
STATIC PROCEDURE Show( cCase, aPair )
   ? cCase + ":", aPair[ 4 ], aPair[ 2 ]:Error(), Lower( Left( aPair[ 2 ]:ErrorText(), 40 ) ), ;
     "| server", aPair[ 3 ], aPair[ 1 ]:Error()
   aPair[ 1 ]:Close()
   aPair[ 2 ]:Close()
RETURN

STATIC PROCEDURE Context( o )
   ? " ", o:IsValid(), o:Error(), StrTran( Left( o:ErrorText(), At( ":", o:ErrorText() + ":" ) - 1 ), s_cDir, "" )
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

ASYNC FUNCTION Accepted( oListener, oSrv )
   LOCAL oTls := TlsStream():New( AWAIT oListener:AcceptAsync() )
RETURN { oTls, AWAIT oTls:AuthenticateAsServerAsync( oSrv ) }

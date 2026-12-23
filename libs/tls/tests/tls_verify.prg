// TlsStream's checks of the peer (docs/libraries.md#tls), with the test certificates of certs/ (the tests' folder is
// the program's argument): a certificate for another name, for the address asked for and for another one (IPv4 and
// IPv6), of an authority not trusted (the system's alone), expired; hosts that are neither a name nor an address,
// refused before the handshake (a port, a zone, a NUL, a wildcard, a space, a last label of digits); an absolute name
// (one dot after it); a client's ALPN list at its limit and past it; the check turned off
// (UNSAFE_NO_VERIFICATION), and a failure then that is no certificate's (ALPN); what the server sees of a client that
// refused it (the alert); the contexts' errors: files missing, a key that is not the certificate's, an encrypted key
// with its password, a wrong one and none, options unknown (a known one's start too) or of a wrong type. The
// contexts' WrapAsync(): a handshake that fails gives NIL, its error kept (HandshakeError()), the socket closed; one
// that succeeds a TlsStream; a number as the stream is refused (NIL); an error raised meanwhile (an object without
// the contract's methods) is raised again.
#include "socket.ch"
#include "tls.ch"
#include "tlstest.ch"

STATIC s_cDir

PROCEDURE Main( cDir )
   LOCAL oSrv, oCli, oExpired, aPair, o

   s_cDir := IIF( cDir == NIL, "", cDir + "/" ) + "certs/"
   oSrv := TlsServerContext():New( s_cDir + "server.pem", s_cDir + "server.key" )
   oCli := TlsClientContext():New( { "CAFILE" => s_cDir + "ca.pem" } )
   oExpired := TlsServerContext():New( s_cDir + "expired.pem", s_cDir + "expired.key" )
   SKIP_WITHOUT_OPENSSL( oSrv )

   Show( "trusted", Pair( oSrv, "localhost", oCli ) )
   Show( "LOCALHOST", Pair( oSrv, "LOCALHOST", oCli ) )
   Show( "address", Pair( oSrv, "127.0.0.1", oCli ) )
   Show( "other address", Pair( oSrv, "127.0.0.2", oCli ) )
   Show( "other name", Pair( oSrv, "example.com", oCli ) )
   Show( "partial name", Pair( oSrv, "host.localhost", oCli ) )
   Show( "IPv6 address", Pair( oSrv, "::1", oCli ) )
   Show( "IPv6 in brackets", Pair( oSrv, "[::1]", oCli ) )
   Show( "other IPv6 address", Pair( oSrv, "::2", oCli ) )
   Show( "three numbers", Pair( oSrv, "1.2.3", oCli ) )
   Show( "with a port", Pair( oSrv, "localhost:443", oCli ) )
   Show( "address with a port", Pair( oSrv, "127.0.0.1:443", oCli ) )
   Show( "with a zone", Pair( oSrv, "fe80::1%eth0", oCli ) )
   Show( "with a NUL", Pair( oSrv, "localhost" + Chr( 0 ) + "x", oCli ) )
   Show( "address with a NUL", Pair( oSrv, "127.0.0.1" + Chr( 0 ) + "x", oCli ) )
   Show( "wildcard", Pair( oSrv, "*.localhost", oCli ) )
   Show( "with a space", Pair( oSrv, "local host", oCli ) )
   Show( "empty label", Pair( oSrv, "localhost..x", oCli ) )
   Show( "long label", Pair( oSrv, Replicate( "a", 64 ) + ".test", oCli ) )
   Show( "absolute name", Pair( oSrv, "localhost.", oCli ) )
   Show( "two dots after", Pair( oSrv, "localhost..", oCli ) )
   Show( "a dot alone", Pair( oSrv, ".", oCli ) )
   Show( "address and a dot", Pair( oSrv, "127.0.0.1.", oCli ) )
   Show( "numeric last label", Pair( oSrv, "localhost.123", oCli ) )
   Show( "system's authorities", Pair( oSrv, "localhost", TlsClientContext():New() ) )
   Show( "default context", Pair( oSrv, "localhost", NIL ) )
   Show( "both", Pair( oSrv, "localhost", TlsClientContext():New( { "CAFILE" => s_cDir + "ca.pem", ;
                                                                     "SYSTEMCA" => .T. } ) ) )
   Show( "expired", Pair( oExpired, "localhost", oCli ) )
   o := TlsClientContext():New( { "UNSAFE_NO_VERIFICATION" => .T. } )
   Show( "unsafe, expired", Pair( oExpired, "localhost", o ) )
   Show( "unsafe, other name", Pair( oSrv, "example.com", o ) )
   Show( "unsafe, no ALPN in common", ;
         Pair( TlsServerContext():New( s_cDir + "server.pem", s_cDir + "server.key", { "ALPN" => { "h2" } } ), ;
               "localhost", TlsClientContext():New( { "UNSAFE_NO_VERIFICATION" => .T., "ALPN" => { "http/1.1" } } ) ) )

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
   Context( TlsServerContext():New( s_cDir + "server.pem", s_cDir + "server.key", { "PASS" => "x" } ) )
   Context( TlsClientContext():New( { "CA" => s_cDir + "ca.pem" } ) )
   Context( TlsClientContext():New( { "UNSAFE" => .T. } ) )
   Context( TlsClientContext():New( { "SYSTEM" => .F. } ) )
   Context( TlsClientContext():New( { "MIN" => TLS_VERSION_13 } ) )
   Context( TlsClientContext():New( { "" => 1 } ) )
   Context( TlsClientContext():New( { "cafile" => s_cDir + "ca.pem" } ) )
   Context( TlsClientContext():New( { "UNSAFE_NO_VERIFICATION" => "yes" } ) )
   Context( TlsClientContext():New( { "UNSAFE_NO_VERIFICATION" => NIL } ) )
   Context( TlsClientContext():New( { "SYSTEMCA" => 1 } ) )
   Context( TlsClientContext():New( { "MAXVERSION" => 5 } ) )
   Context( TlsClientContext():New( { "MINVERSION" => TLS_VERSION_13, "MAXVERSION" => TLS_VERSION_12 } ) )
   Context( TlsClientContext():New( { "MINVERSION" => TLS_VERSION_13, "MAXVERSION" => TLS_VERSION_13 } ) )
   Context( TlsServerContext():New( s_cDir + "server.pem", s_cDir + "server.key", "x" ) )
   Context( TlsClientContext():New( { "CAFILE" => s_cDir + "missing.pem" } ) )
   Context( TlsClientContext():New( { "CAFILE" => 1 } ) )
   Context( TlsClientContext():New( { "MINVERSION" => 0x0301 } ) )
   Context( TlsClientContext():New( { "ALPN" => {} } ) )
   Context( TlsClientContext():New( { "ALPN" => { "" } } ) )
   Context( TlsClientContext():New( { "ALPN" => { Replicate( "x", 256 ) } } ) )
   Context( TlsServerContext():New( s_cDir + "server.pem", s_cDir + "server.key", ;
                                    { "ALPN" => AFill( Array( 3 ), Replicate( "x", 255 ) ) } ) )
   Context( TlsServerContext():New( s_cDir + "server.pem", s_cDir + "server.key", ;
                                    { "ALPN" => AFill( Array( 256 ), Replicate( "x", 255 ) ) } ) )
   Context( TlsServerContext():New( s_cDir + "server.pem", s_cDir + "server.key", ;
                                    { "ALPN" => AFill( Array( 257 ), Replicate( "x", 255 ) ) } ) )
   Context( TlsClientContext():New( { "ALPN" => AFill( Array( 257 ), Replicate( "x", 255 ) ) } ) )
   // A client's list: 49152 bytes at most (192 names of 255 bytes), then 2 bytes more (one name of 1 byte).
   Context( TlsClientContext():New( { "ALPN" => AFill( Array( 192 ), Replicate( "x", 255 ) ) } ) )
   Context( TlsClientContext():New( { "ALPN" => AFill( AFill( Array( 193 ), Replicate( "x", 255 ) ), "a", 193 ) } ) )
   Context( TlsClientContext():New( { "ALPN" => AFill( Array( 200 ), Replicate( "x", 255 ) ) } ) )
   Context( TlsClientContext():New( { "ALPN" => { Replicate( "x", 255 ) }, "MINVERSION" => TLS_VERSION_13 } ) )
   ? "AddHost", oSrv:AddHost( "", oSrv ), oSrv:AddHost( "x.test", oCli ), oSrv:AddHost( "x.test", "no" ), ;
     oSrv:AddHost( "x.test", TlsServerContext():New( "missing.pem", "missing.key" ) )
   Wraps( oSrv, oCli )
RETURN

// WrapAsync() of both sides over loopback: for another name (the client refuses), then for the right one.
STATIC PROCEDURE Wraps( oSrv, oCli )
   LOCAL cHost, oListener, oTask, oSock, oTls, e
   ? "WrapAsync:", oCli:HandshakeError()[ 1 ], oCli:HandshakeError()[ 3 ] == ""
   FOR EACH cHost IN { "example.com", "localhost" }
      oListener := Socket():New()
      oListener:Listen( "127.0.0.1", 0 )
      oTask := Wrapping( oListener, oSrv )
      oSock := Socket():New()
      oSock:Connect( "127.0.0.1", oListener:LocalAddress()[ 2 ] )
      oTls := oCli:WrapAsync( oSock, cHost ):Result
      ? " ", cHost + ":", ValType( oTls ), "socket open:", oSock:IsOpen(), "kept:", oCli:HandshakeError()[ 1 ], ;
        Lower( Left( oCli:HandshakeError()[ 3 ], 30 ) )
      IF oTls != NIL
         oTls:Close()
      ENDIF
      oTask:Wait()
      oListener:Close()
   NEXT
   TRY
      oTls := oCli:WrapAsync( 42, "localhost" ):Result
      ? "  a number as the stream:", ValType( oTls ), "kept:", oCli:HandshakeError()[ 1 ]
   CATCH e
      ? "  a number as the stream: raised", e:description
   END
   TRY
      oTls := oCli:WrapAsync( ErrorNew(), "localhost" ):Result
      ? "  an object without the contract's methods:", ValType( oTls )
   CATCH e
      ? "  an object without the contract's methods: raised", e:subSystem, e:genCode, e:description, ;
        "kept:", oCli:HandshakeError()[ 1 ]
   END
RETURN

ASYNC FUNCTION Wrapping( oListener, oSrv )
   LOCAL oTls := AWAIT oSrv:WrapAsync( AWAIT oListener:AcceptAsync() )
   IF oTls != NIL
      oTls:Close()
   ENDIF
RETURN NIL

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
   LOCAL oListener := Socket():New(), oTask, oSock := Socket():New(), oC, lClient, aServer
   oListener:Listen( "127.0.0.1", 0 )
   oTask := Accepted( oListener, oSrv )
   oSock:Connect( "127.0.0.1", oListener:LocalAddress()[ 2 ] )
   oC := TlsStream():New( oSock )
   lClient := oC:AuthenticateAsClient( cHost, oCli, 10000 )
   IF ! lClient
      oSock:Close() // a client that refused before its first message: the server's handshake ends too
   ENDIF
   aServer := oTask:Result // the connection accepted before the listener closes
   oListener:Close()
RETURN { aServer[ 1 ], oC, aServer[ 2 ], lClient }

ASYNC FUNCTION Accepted( oListener, oSrv )
   LOCAL oTls := TlsStream():New( AWAIT oListener:AcceptAsync() )
RETURN { oTls, AWAIT oTls:AuthenticateAsServerAsync( oSrv ) }

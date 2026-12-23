// TLS over any byte stream (docs/libraries.md#tls), through OpenSSL 3 and the FFI (openssl.ch). A TlsStream wraps a
// stream that follows the stream contract (a Socket, another TlsStream) and follows it itself: OpenSSL never touches
// the stream; it reads and writes two memory BIOs, whose bytes the TlsStream moves to and from the stream with the
// stream's asynchronous methods, so that TLS waits in the I/O reactor as the sockets do. A context (TlsClientContext,
// TlsServerContext) holds what many connections share: OpenSSL's SSL_CTX, its trust, certificate and key, its ALPN
// protocols.
//
// Concurrency: the SSL object is touched only holding the stream's lock (oLock), never across an AWAIT; what an
// operation of OpenSSL's left for the other side is handed to the stream's SendAsync before the lock is released, so
// the records go out in the order OpenSSL made them, whichever flow made them (the stream serves its sends in the
// order they came, as a Socket does). Receives wait in one line (oReaders) and sends in another (oWriters), held
// across their AWAITs: one reader and one writer run at once, each line served in its order.
#include "error.ch"
#include "socket.ch"
#include "tls.ch"
#include "openssl.ch"

#define ST_NEW          0   // a TlsStream's states
#define ST_HANDSHAKE    1
#define ST_OPEN         2
#define ST_FAILED       3   // a fatal error: OpenSSL's state is gone, every operation gives that error
#define ST_CLOSED       4

#define RECORD_MOST     16384     // a record's plaintext: what an SSL_read gives at most, what is asked of the stream
#define WRITE_CHUNK     65536     // the plaintext encrypted and sent at a time: a large send holds no more
#define CLOSE_WAIT      1000      // milliseconds Close() and Shutdown() give the close_notify to go out
#define ALPN_NAME_MOST  255       // an ALPN protocol's name: 1 to 255 bytes
#define ALPN_LIST_MOST  65535     // and a server's list's bytes, a length byte before each (a 16-bit length)
// A client's list, which its ClientHello carries: every extension of it shares 65535 bytes (their 16-bit length), so
// the list leaves 16 KB to the others, the ALPN extension's 6 bytes of type and lengths, the key shares (OpenSSL's,
// with a post-quantum one, take about 1.4 KB), the host name, a retry's cookie, the extensions OpenSSL may add.
#define ALPN_OFFER_MOST 49152
#define ALPN_RULE       "ALPN is an array of protocols' names of 1 to 255 bytes, at most "
#define HOST_NAME_MOST  253       // a host name's bytes, as DNS writes it
#define HOST_LABEL_MOST 63        // and a label's
#define NAMING_MOST     4294967295 // a server handshake's number, then 1 again: a 32-bit target's UINTPTR

STATIC s_oAlpnSelect   // the servers' ALPN choice (TlsAlpnSelect): one for every context, each passing its list
STATIC s_oServerName   // the servers' choice by host name (TlsServerName): one for every context, set at New()
STATIC s_hNaming       // { a server handshake's number => its TlsStream's aNamed } while SSL_do_handshake runs
STATIC s_nNaming       // the last handshake's number
STATIC s_oServersLock  // the Mutex of s_hNaming, s_nNaming and the server contexts' hosts
STATIC s_oDefault      // the client context of a handshake given none (DefaultClient()), and its Mutex
STATIC s_oDefaultLock

INIT PROCEDURE TlsLibrary()
   s_oDefaultLock := Mutex()
   s_oServersLock := Mutex()
   s_hNaming := { => }
   s_nNaming := 0
   // The server's preference among what the client offers (SSL_select_next_proto goes through the server's list
   // first); none in common is the no_application_protocol alert.
   s_oAlpnSelect := TlsAlpnSelect():New( {| pSsl, pOut, pOutLen, pIn, nIn, oList | ;
      IIF( SSL_select_next_proto( pOut, pOutLen, oList:pBytes, oList:nLen, pIn, nIn ) == OPENSSL_NPN_NEGOTIATED, ;
           SSL_TLSEXT_ERR_OK, SSL_TLSEXT_ERR_ALERT_FATAL ) } )
   s_oServerName := TlsServerName():New( {| pSsl | ServerNameChosen( pSsl ) } )
RETURN

// What TlsClientContext and TlsServerContext share: OpenSSL's SSL_CTX, made at New() (NIL when it could not be: its
// error kept, Error(), SystemError(), ErrorText(), and every handshake with it fails with that error).
CLASS TlsContext
   EXPORTED:
   METHOD Handle() INLINE ::pCtx
   METHOD IsValid() INLINE ::pCtx != NIL
   METHOD Error() INLINE ::aError[ 1 ]
   METHOD SystemError() INLINE ::aError[ 2 ]
   METHOD ErrorText() INLINE ::aError[ 3 ]
   METHOD IsServer() INLINE .F.
   // Whether the peer's certificate is checked (a client's, unless UNSAFE_NO_VERIFICATION).
   METHOD Verifies() INLINE ::lVerifies
   // The last handshake of WrapAsync() that failed: { nError, nSystemError, cText } as its TlsStream had them
   // ({ TLS_OK, 0, "" } before any), for a report; the streams of other connections may fail meanwhile.
   METHOD HandshakeError() INLINE ::aHandshake
   PROTECTED:
   VAR pCtx
   VAR aError INIT { TLS_OK, 0, "" }
   VAR aHandshake INIT { TLS_OK, 0, "" }
   VAR lVerifies INIT .F.
   METHOD Made( lServer, hOptions, aKnown )
   METHOD Failed( cText )
   METHOD Wrapped( oTls, lDone )
ENDCLASS

// The SSL_CTX of a client's or a server's, with the options both take (MINVERSION, MAXVERSION; renegotiation refused,
// so that a read or a write never waits for the other direction): .F. after an error (kept), its options among aKnown.
METHOD Made( lServer, hOptions, aKnown ) CLASS TlsContext
   LOCAL e, cKey, xValue, nMin, nMost
   IF hOptions != NIL .AND. ValType( hOptions ) != "H"
      RETURN ::Failed( "the options are no hash" )
   ENDIF
   FOR EACH cKey => xValue IN IIF( hOptions == NIL, { => }, hOptions )
      IF ValType( cKey ) != "C" .OR. AScan( aKnown, {| c | c == cKey } ) == 0
         RETURN ::Failed( "unknown option " + IIF( ValType( cKey ) == "C", cKey, "of type " + ValType( cKey ) ) )
      ENDIF
   NEXT
   TRY
      ::pCtx := SSL_CTX_new( IIF( lServer, TLS_server_method(), TLS_client_method() ) )
   CATCH e
      // The library that does not load, or is no OpenSSL 3 (a function it has not): told, never raised.
      IF ValType( e ) == "O" .AND. ( e:genCode == EG_OPEN .OR. e:genCode == EG_NOFUNC )
         ::aError := { TLS_ELIBRARY, 0, e:description }
         RETURN .F.
      ENDIF
      Break( e )
   END
   IF ::pCtx == NIL
      RETURN ::Failed( "OpenSSL made no context" )
   ENDIF
   SSL_CTX_set_options( ::pCtx, SSL_OP_NO_RENEGOTIATION )
   nMin := Option( hOptions, "MINVERSION", TLS_VERSION_12 )
   nMost := Option( hOptions, "MAXVERSION", NIL ) // without it, the newest OpenSSL speaks
   IF ! IsVersion( nMin ) .OR. ( nMost != NIL .AND. ! IsVersion( nMost ) )
      RETURN ::Failed( "MINVERSION and MAXVERSION are TLS_VERSION_12 or TLS_VERSION_13" )
   ENDIF
   IF nMost != NIL .AND. nMost < nMin
      RETURN ::Failed( "MAXVERSION is below MINVERSION" )
   ENDIF
   SSL_CTX_ctrl( ::pCtx, SSL_CTRL_SET_MIN_PROTO_VERSION, nMin, NIL )
   IF nMost != NIL
      SSL_CTX_ctrl( ::pCtx, SSL_CTRL_SET_MAX_PROTO_VERSION, nMost, NIL )
   ENDIF
RETURN .T.

// The context unusable, for the reason cText and what OpenSSL's error queue holds: .F.
METHOD Failed( cText ) CLASS TlsContext
   LOCAL nError := 0
   IF ::pCtx != NIL
      nError := ERR_get_error()
      ERR_clear_error()
      ::pCtx:Release()
      ::pCtx := NIL
   ENDIF
   ::aError := { TLS_ECONTEXT, nError, cText + Reason( nError ) }
RETURN .F.

// A client's context, hOptions (keys in upper case): "CAFILE", a PEM file of the authorities to trust, and "CADIR", a
// folder of them as OpenSSL reads one (named by their hashes); "SYSTEMCA", whether the system's authorities are
// trusted too (by default when neither is given); "ALPN", the protocols offered, in order ({ "h2", "http/1.1" });
// "MINVERSION", "MAXVERSION"; "UNSAFE_NO_VERIFICATION" .T.: no check of the peer's certificate, nor of its name, for
// tests only.
CLASS TlsClientContext INHERIT TlsContext
   EXPORTED:
   METHOD New( hOptions )
   // A TlsStream over oStream once its handshake as the client of cHost with this context succeeded: a task of it, or
   // of NIL when the handshake failed or oToken ended it (the TlsStream closed, oStream with it; HandshakeError()). An
   // error raised meanwhile (a stream without the contract's methods) closes them and is raised again. The hook of a
   // client's https URLs: oClient:UseHttps( {| oSocket, cHost, oToken | oContext:WrapAsync( oSocket, cHost, ;
   // oToken ) } ).
   ASYNC METHOD WrapAsync( oStream, cHost, oToken )
   HIDDEN:
   METHOD SystemTrust()
ENDCLASS

ASYNC METHOD WrapAsync( oStream, cHost, oToken ) CLASS TlsClientContext
   LOCAL oTls := TlsStream():New( oStream ), lDone := .F.
   TRY
      lDone := AWAIT oTls:AuthenticateAsClientAsync( cHost, Self, oToken )
   FINALLY
      IF ! lDone
         oTls:Close()
      ENDIF
   END
RETURN ::Wrapped( oTls, lDone )

METHOD New( hOptions ) CLASS TlsClientContext
   LOCAL cFile, cDir, aAlpn, cWire, lUnsafe, lSystem
   IF ! ::Made( .F., hOptions, { "CAFILE", "CADIR", "SYSTEMCA", "ALPN", "MINVERSION", "MAXVERSION", ;
                                 "UNSAFE_NO_VERIFICATION" } )
      RETURN Self
   ENDIF
   lUnsafe := Option( hOptions, "UNSAFE_NO_VERIFICATION", .F. )
   lSystem := Option( hOptions, "SYSTEMCA", NIL )
   IF ! ValType( lUnsafe ) == "L" .OR. ! ValType( lSystem ) $ "LU"
      RETURN ( ::Failed( "UNSAFE_NO_VERIFICATION and SYSTEMCA are logical" ), Self )
   ENDIF
   ::lVerifies := ! lUnsafe
   IF ::lVerifies
      SSL_CTX_set_verify( ::pCtx, SSL_VERIFY_PEER, NIL )
   ENDIF
   cFile := Option( hOptions, "CAFILE", NIL )
   cDir := Option( hOptions, "CADIR", NIL )
   IF ( cFile != NIL .AND. ! ValType( cFile ) == "C" ) .OR. ( cDir != NIL .AND. ! ValType( cDir ) == "C" )
      RETURN ( ::Failed( "CAFILE and CADIR are names of a file and a folder" ), Self )
   ENDIF
   cFile := IIF( Empty( cFile ), NIL, cFile )
   cDir := IIF( Empty( cDir ), NIL, cDir )
   IF ( cFile != NIL .OR. cDir != NIL ) .AND. SSL_CTX_load_verify_locations( ::pCtx, cFile, cDir ) != 1
      RETURN ( ::Failed( "cannot load the authorities of " + IIF( cFile != NIL, cFile, cDir ) ), Self )
   ENDIF
   IF IIF( lSystem == NIL, cFile == NIL .AND. cDir == NIL, lSystem )
      ::SystemTrust()
   ENDIF
   aAlpn := Option( hOptions, "ALPN", NIL )
   IF aAlpn != NIL
      // SSL_CTX_set_alpn_protos gives 0 when it took them.
      IF ( cWire := AlpnWire( aAlpn, ALPN_OFFER_MOST ) ) == NIL .OR. ;
         SSL_CTX_set_alpn_protos( ::pCtx, cWire, Len( cWire ) ) != 0
         RETURN ( ::Failed( ALPN_RULE + LTrim( Str( ALPN_OFFER_MOST ) ) + " bytes with a byte each" ), Self )
      ENDIF
   ENDIF
RETURN Self

// The system's trusted authorities: OpenSSL's default places (its installation's cert.pem and certs/: a Linux
// distribution's bundle, Homebrew's and MacPorts' copies); on Windows the certificates of the system store ROOT
// instead (OpenSSL does not read the store, and its default places there are the folder its build named, which the
// system does not keep).
METHOD SystemTrust() CLASS TlsClientContext
#ifdef __PLATFORM__WINDOWS
   LOCAL pStore, pTrust, oCert, pIn, pX509
   pTrust := SSL_CTX_get_cert_store( ::pCtx )
   IF ( pStore := CertOpenSystemStoreW( 0, "ROOT" ) ) != NIL
      DO WHILE ( oCert := CertEnumCertificatesInStore( pStore, oCert ) ) != NIL
         pIn := oCert:pEncoded
         IF ( pX509 := d2i_X509( NIL, @pIn, oCert:nEncoded ) ) != NIL
            X509_STORE_add_cert( pTrust, pX509 )
            pX509:Release()
         ENDIF
      ENDDO
      CertCloseStore( pStore, 0 )
   ENDIF
#else
   SSL_CTX_set_default_verify_paths( ::pCtx )
#endif
   ERR_clear_error() // the files a default place lacks, a certificate the store has twice
RETURN NIL

// A server's context: its certificate chain (cCertFile, PEM: the server's certificate first, then the intermediate
// authorities') and its private key (cKeyFile, PEM), loaded once for every connection, hOptions (keys in upper
// case): "PASSWORD", the key's when it is encrypted; "ALPN", the protocols it speaks in its order of preference;
// "MINVERSION", "MAXVERSION". AddHost() adds the contexts of other names, chosen by the name the client asks for (SNI).
CLASS TlsServerContext INHERIT TlsContext
   EXPORTED:
   METHOD New( cCertFile, cKeyFile, hOptions )
   METHOD IsServer() INLINE .T.
   // oContext serves the clients that ask for cName (a host name, any letter case, or "*.domain": the names one label
   // longer), in place of the one it served before: .F. when cName or oContext is wrong. The contexts refer to each
   // other as any objects do: one that no other object refers to goes, whatever the hosts of each.
   METHOD AddHost( cName, oContext )
   // The context of host name cName: an AddHost()'s, else this one.
   METHOD ForHost( cName )
   // A TlsStream over oStream once its handshake as a server with this context succeeded: a task of it, or of NIL when
   // the handshake failed or oToken ended it (the TlsStream closed, oStream with it; HandshakeError()). An error raised
   // meanwhile closes them and is raised again. The hook of a server's https URLs:
   // oApp:UseHttps( {| oSocket, oApp, oToken | oContext:WrapAsync( oSocket, oToken ) } ).
   ASYNC METHOD WrapAsync( oStream, oToken )
   HIDDEN:
   VAR oAlpn           // TlsAlpnList: its protocols, which the ALPN callback reads (C memory: never moved)
   VAR hHosts          // SNI: { cName => oContext }
ENDCLASS

ASYNC METHOD WrapAsync( oStream, oToken ) CLASS TlsServerContext
   LOCAL oTls := TlsStream():New( oStream ), lDone := .F.
   TRY
      lDone := AWAIT oTls:AuthenticateAsServerAsync( Self, oToken )
   FINALLY
      IF ! lDone
         oTls:Close()
      ENDIF
   END
RETURN ::Wrapped( oTls, lDone )

// What WrapAsync() gives once the handshake ended without an error: oTls when it succeeded, else NIL, its error kept
// (HandshakeError()); oTls is closed then (which closes its stream).
METHOD Wrapped( oTls, lDone ) CLASS TlsContext
   IF lDone == .T.
      RETURN oTls
   ENDIF
   ::aHandshake := { oTls:Error(), oTls:SystemError(), oTls:ErrorText() }
RETURN NIL

METHOD New( cCertFile, cKeyFile, hOptions ) CLASS TlsServerContext
   LOCAL oBio, pKey, cPassword, aAlpn, cWire, pBytes, i
   IF ! ::Made( .T., hOptions, { "PASSWORD", "ALPN", "MINVERSION", "MAXVERSION" } )
      RETURN Self
   ENDIF
   IF ! ValType( cCertFile ) == "C" .OR. ! ValType( cKeyFile ) == "C" .OR. Empty( cCertFile ) .OR. Empty( cKeyFile )
      RETURN ( ::Failed( "a certificate's and a key's files are needed" ), Self )
   ENDIF
   IF SSL_CTX_use_certificate_chain_file( ::pCtx, cCertFile ) != 1
      RETURN ( ::Failed( "cannot load the certificate chain " + cCertFile ), Self )
   ENDIF
   // The password given to the PEM reader (no callback): never the terminal's prompt, "" when there is none.
   cPassword := Option( hOptions, "PASSWORD", "" )
   IF ! ValType( cPassword ) == "C"
      RETURN ( ::Failed( "PASSWORD is a string" ), Self )
   ENDIF
   IF ( oBio := BIO_new_file( cKeyFile, "r" ) ) != NIL
      pKey := PEM_read_bio_PrivateKey( oBio, NIL, NIL, cPassword )
      oBio:Release()
   ENDIF
   IF pKey == NIL
      RETURN ( ::Failed( "cannot load the private key " + cKeyFile ), Self )
   ENDIF
   i := SSL_CTX_use_PrivateKey( ::pCtx, pKey )
   pKey:Release()
   IF i != 1 .OR. SSL_CTX_check_private_key( ::pCtx ) != 1
      RETURN ( ::Failed( "the private key " + cKeyFile + " is not the certificate's" ), Self )
   ENDIF
   aAlpn := Option( hOptions, "ALPN", NIL )
   IF aAlpn != NIL
      IF ( cWire := AlpnWire( aAlpn, ALPN_LIST_MOST ) ) == NIL
         RETURN ( ::Failed( ALPN_RULE + LTrim( Str( ALPN_LIST_MOST ) ) + " bytes with a byte each" ), Self )
      ENDIF
      IF ( pBytes := TlsAlloc( Len( cWire ) ) ) == NIL
         RETURN ( ::Failed( "no memory for the ALPN protocols" ), Self )
      ENDIF
      TlsCopyIn( pBytes, cWire, Len( cWire ) )
      ::oAlpn := TlsAlpnList():New()
      ::oAlpn:nLen := Len( cWire )
      ::oAlpn:pBytes := pBytes
      SSL_CTX_set_alpn_select_cb( ::pCtx, s_oAlpnSelect, ::oAlpn )
   ENDIF
   ::hHosts := { => }
   // Set before the context can serve a handshake, and never changed: the hosts AddHost() adds later are xBase's.
   SSL_CTX_callback_ctrl( ::pCtx, SSL_CTRL_SET_TLSEXT_SERVERNAME_CB, s_oServerName )
RETURN Self

METHOD AddHost( cName, oContext ) CLASS TlsServerContext
   IF ::pCtx == NIL .OR. ! ValType( cName ) == "C" .OR. Empty( cName ) .OR. ! ValType( oContext ) == "O" .OR. ;
      ! ObjIsKindOf( oContext, "TlsServerContext" ) .OR. ! oContext:IsValid()
      RETURN .F.
   ENDIF
   SYNCHRONIZED s_oServersLock
      ::hHosts[ Lower( cName ) ] := oContext
   END
RETURN .T.

METHOD ForHost( cName ) CLASS TlsServerContext
   LOCAL oContext
   IF ::hHosts != NIL
      SYNCHRONIZED s_oServersLock
         oContext := HostIn( ::hHosts, cName )
      END
   ENDIF
RETURN IIF( oContext == NIL, Self, oContext )

// TLS over oStream, a stream of the stream contract (a connected Socket): AuthenticateAsClient...() or
// AuthenticateAsServer...() first, then the contract's methods, over the protected connection.
CLASS TlsStream
   EXPORTED:
   METHOD New( oStream )
   // The handshake as a client of host cHost (its name, or its address, IPv6's in brackets or not: what the
   // certificate must be for; SNI sends a name): .T. once done, .F. after an error (kept).
   ASYNC METHOD AuthenticateAsClientAsync( cHost, oContext, oToken )
   METHOD AuthenticateAsClient( cHost, oContext, nTimeout )
   ASYNC METHOD AuthenticateAsServerAsync( oContext, oToken )
   METHOD AuthenticateAsServer( oContext, nTimeout )
   ASYNC METHOD ReceiveAsync( nMax, oToken )
   ASYNC METHOD SendAsync( cData, oToken )
   METHOD Receive( nMax, nTimeout )
   METHOD Send( cData, nTimeout )
   METHOD Shutdown( nHow )
   // A key update sent (TLS 1.3): new keys for what this side sends, and with lPeerToo for what the other side sends
   // too: .T. once it went to the stream, .F. after an error (kept).
   METHOD UpdateKeys( lPeerToo )
   METHOD Close()
   METHOD Dispose() INLINE ::Close()
   METHOD IsOpen() INLINE ::nState == ST_OPEN .AND. ::oStream:IsOpen()
   METHOD IsAuthenticated() INLINE ::nState == ST_OPEN
   METHOD Error() INLINE ::aError[ 1 ]
   METHOD SystemError() INLINE ::aError[ 2 ]
   METHOD ErrorText() INLINE ::aError[ 3 ]
   METHOD LocalAddress() INLINE IIF( ValType( ::oStream ) == "O", ::oStream:LocalAddress(), NIL )
   METHOD RemoteAddress() INLINE IIF( ValType( ::oStream ) == "O", ::oStream:RemoteAddress(), NIL )
   // The ALPN protocol the handshake chose ("h2", "http/1.1"), "" when none.
   METHOD NegotiatedProtocol() INLINE ::cProtocol
   // The protocol's version ("TLSv1.3") once authenticated, else "".
   METHOD Version() INLINE ::cVersion
   // The host name: a client's, given; a server's, the one the client asked for (SNI), "" when none.
   METHOD HostName() INLINE ::cHost
   METHOD InnerStream() INLINE ::oStream
   HIDDEN:
   VAR oStream
   VAR oContext            // kept while the SSL object lives (its callbacks are the context's)
   VAR pSsl
   VAR pIn                 // the memory BIOs: what came from the stream, what goes to it (the SSL object's)
   VAR pOut
   VAR oLock               // the SSL object's: held for one operation of OpenSSL's, never across an AWAIT
   VAR oReaders            // the line of the receives, and of the sends
   VAR oWriters
   VAR nState INIT ST_NEW
   VAR lSendBroken INIT .F. // a canceled send left a record incomplete: no more sends
   VAR aError INIT { TLS_OK, 0, "" }
   VAR aFatal              // ST_FAILED's error, given again
   VAR cProtocol INIT ""
   VAR cVersion INIT ""
   VAR cHost INIT ""
   VAR nNaming             // a server's: its handshake's number, which the SSL object's ex_data holds
   VAR aNamed              // and { its context, the context the client's host name chose (NIL: that one) }, which
                           // stays while the SSL object lives (the ALPN callback reads the chosen one's list)
   ASYNC METHOD Handshake( lServer, cHost, oContext, oToken )
   METHOD Begin( lServer, cHost, oContext )
   METHOD Flush( oToken )
   ASYNC METHOD Delivered( aSend )
   METHOD Queued( aSend )
   METHOD Undelivered( oTask, nLen )
   METHOD Fatal( nCode )
   METHOD Fail( nCode, nSystem, cText )
   METHOD FailOnStream( oFrom )
   METHOD Refused()
   METHOD Waited( bStart, nTimeout, xFailed )
ENDCLASS

METHOD New( oStream ) CLASS TlsStream
   ::oStream := oStream
   ::oLock := Mutex()
   ::oReaders := Mutex()
   ::oWriters := Mutex()
RETURN Self

ASYNC METHOD AuthenticateAsClientAsync( cHost, oContext, oToken ) CLASS TlsStream
   IF ! ValType( cHost ) == "C" .OR. Empty( cHost )
      RETURN ( ::Fail( SOCKET_EINVALID ), .F. )
   ENDIF
   IF oContext == NIL
      oContext := DefaultClient()
   ENDIF
RETURN AWAIT ::Handshake( .F., cHost, oContext, oToken )

METHOD AuthenticateAsClient( cHost, oContext, nTimeout ) CLASS TlsStream
RETURN ::Waited( {| oToken | ::AuthenticateAsClientAsync( cHost, oContext, oToken ) }, nTimeout, .F. )

ASYNC METHOD AuthenticateAsServerAsync( oContext, oToken ) CLASS TlsStream
RETURN AWAIT ::Handshake( .T., NIL, oContext, oToken )

METHOD AuthenticateAsServer( oContext, nTimeout ) CLASS TlsStream
RETURN ::Waited( {| oToken | ::AuthenticateAsServerAsync( oContext, oToken ) }, nTimeout, .F. )

// The handshake: OpenSSL's steps, each holding the lock, the bytes each leaves sent, the stream read for the next.
ASYNC METHOD Handshake( lServer, cHost, oContext, oToken ) CLASS TlsStream
   LOCAL nRc, nErr, aSend, cIn, e, pData, nLen := 0, cProtocol
   IF ! ::Begin( lServer, cHost, oContext )
      RETURN .F.
   ENDIF
   TRY
      DO WHILE .T.
         SYNCHRONIZED ::oLock
            IF ::nState != ST_HANDSHAKE // closed meanwhile
               RETURN ( ::Refused(), .F. )
            ENDIF
            ERR_clear_error()
            Naming( ::nNaming, ::aNamed )
            nRc := SSL_do_handshake( ::pSsl )
            Naming( ::nNaming, NIL )
            nErr := IIF( nRc == 1, SSL_ERROR_NONE, SSL_get_error( ::pSsl, nRc ) )
            IF nErr != SSL_ERROR_NONE .AND. nErr != SSL_ERROR_WANT_READ
               ::Fatal( TLS_EHANDSHAKE )
            ENDIF
            aSend := ::Flush( oToken )  // the alert of a failure too
         END
         IF ! AWAIT ::Delivered( aSend ) .OR. ::nState == ST_FAILED
            RETURN .F.
         ENDIF
         IF nErr == SSL_ERROR_NONE
            EXIT
         ENDIF
         cIn := AWAIT ::oStream:ReceiveAsync( RECORD_MOST, oToken )
         IF cIn == NIL .OR. cIn == ""
            SYNCHRONIZED ::oLock
               IF ::nState != ST_HANDSHAKE
                  RETURN ( ::Refused(), .F. )
               ENDIF
               IF cIn == NIL
                  ::FailOnStream( ::oStream )
               ELSE
                  ::Fail( TLS_EHANDSHAKE, 0, "the other side ended the stream during the handshake" )
               ENDIF
               ::aFatal := ::aError
               ::nState := ST_FAILED
            END
            RETURN .F.
         ENDIF
         SYNCHRONIZED ::oLock
            IF ::nState != ST_HANDSHAKE
               RETURN ( ::Refused(), .F. )
            ENDIF
            BIO_write( ::pIn, cIn, Len( cIn ) )
         END
      ENDDO
   CATCH e
      // A cancellation (or an error) in the middle: the handshake cannot go on.
      SYNCHRONIZED ::oLock
         IF ::nState == ST_HANDSHAKE
            ::Fail( SOCKET_ECANCELED )
            ::aFatal := ::aError
            ::nState := ST_FAILED
         ENDIF
      END
      Break( e )
   END
   SYNCHRONIZED ::oLock
      IF ::nState != ST_HANDSHAKE // closed meanwhile
         RETURN ( ::Refused(), .F. )
      ENDIF
      SSL_get0_alpn_selected( ::pSsl, @pData, @nLen )
      IF nLen > 0
         cProtocol := Space( nLen )
         TlsCopy( @cProtocol, pData, nLen )
         ::cProtocol := cProtocol
      ENDIF
      ::cVersion := SSL_get_version( ::pSsl )
      IF lServer
         ::cHost := SSL_get_servername( ::pSsl, TLSEXT_NAMETYPE_host_name )
         ::cHost := IIF( ::cHost == NIL, "", ::cHost )
      ENDIF
      ::nState := ST_OPEN
      ::Fail( TLS_OK )
   END
RETURN .T.

// The SSL object of a handshake's start, from oContext's SSL_CTX, over two memory BIOs; a client's asking for cHost
// (SNI, unless it is an address) and checking that the certificate is for it: .F. after an error (kept).
METHOD Begin( lServer, cHost, oContext ) CLASS TlsStream
   SYNCHRONIZED ::oLock
      DO CASE
      CASE ::nState == ST_HANDSHAKE .OR. ::nState == ST_OPEN
         RETURN ( ::Fail( TLS_ESTATE, 0, "authenticated already" ), .F. )
      CASE ::nState != ST_NEW
         RETURN ( ::Refused(), .F. )
      ENDCASE
      IF ! ValType( oContext ) == "O" .OR. ! ObjIsKindOf( oContext, "TlsContext" ) .OR. ;
         oContext:IsServer() != lServer
         RETURN ( ::Fail( SOCKET_EINVALID ), .F. )
      ENDIF
      IF ! oContext:IsValid()
         RETURN ( ::Fail( oContext:Error(), oContext:SystemError(), oContext:ErrorText() ), .F. )
      ENDIF
      IF ! ValType( ::oStream ) == "O" .OR. ! ::oStream:IsOpen()
         RETURN ( ::Fail( SOCKET_EINVALID ), .F. )
      ENDIF
      ::oContext := oContext
      ::pSsl := SSL_new( oContext:Handle() )
      ::pIn := BIO_new( BIO_s_mem() )
      ::pOut := BIO_new( BIO_s_mem() )
      IF ::pSsl == NIL .OR. ::pIn == NIL .OR. ::pOut == NIL
         RETURN ( ::Fail( TLS_EHANDSHAKE, ERR_get_error(), "OpenSSL made no connection" ), .F. )
      ENDIF
      SSL_set_bio( ::pSsl, ::pIn, ::pOut )
      IF lServer
         SSL_set_accept_state( ::pSsl )
         ::aNamed := { oContext, NIL }
         SYNCHRONIZED s_oServersLock
            s_nNaming := IIF( s_nNaming >= NAMING_MOST, 1, s_nNaming + 1 )
            ::nNaming := s_nNaming
         END
         SSL_set_ex_data( ::pSsl, SSL_APP_DATA, ::nNaming )
      ELSE
         SSL_set_connect_state( ::pSsl )
         IF ! Identity( ::pSsl, cHost )
            // No identity to check the certificate against: no handshake (any trusted certificate would pass).
            ::pSsl:Release() // with its BIOs
            ::pSsl := NIL
            ::pIn := NIL
            ::pOut := NIL
            RETURN ( ::Fail( TLS_ENAME, 0, "neither a host name nor an address" ), .F. )
         ENDIF
         ::cHost := cHost
      ENDIF
      ::nState := ST_HANDSHAKE
   END
RETURN .T.

// Up to nMax bytes once some came (as a Socket's: SOCKET_RECEIVE_DEFAULT when nMax is no number, at most
// SOCKET_RECEIVE_MOST): the plaintext of the next records, "" once the other side sent its close_notify, NIL after an
// error (a peer that ended the stream without close_notify: TLS_ETRUNCATED). What OpenSSL answers to the records read
// (a key update's) goes to the stream without being waited for: a read never waits behind a write.
ASYNC METHOD ReceiveAsync( nMax, oToken ) CLASS TlsStream
   LOCAL nRc, nErr, nRead := 0, cBuffer, aSend, cIn
   nMax := IIF( ValType( nMax ) == "N", Int( nMax ), SOCKET_RECEIVE_DEFAULT )
   IF nMax < 1
      RETURN ( ::Fail( SOCKET_EINVALID ), NIL )
   ENDIF
   nMax := Min( nMax, SOCKET_RECEIVE_MOST )
   USING AWAIT ::oReaders:HoldAsync( NIL, oToken )
      DO WHILE .T.
         SYNCHRONIZED ::oLock
            IF ::nState != ST_OPEN
               RETURN ( ::Refused(), NIL )
            ENDIF
            ERR_clear_error()
            nRead := SSL_pending( ::pSsl )
            cBuffer := Space( Min( nMax, IIF( nRead > 0, nRead, RECORD_MOST ) ) )
            nRc := SSL_read_ex( ::pSsl, @cBuffer, Len( cBuffer ), @nRead )
            nErr := IIF( nRc == 1, SSL_ERROR_NONE, SSL_get_error( ::pSsl, nRc ) )
            IF nErr != SSL_ERROR_NONE .AND. nErr != SSL_ERROR_WANT_READ .AND. nErr != SSL_ERROR_ZERO_RETURN
               ::Fatal( TLS_EPROTOCOL )
            ELSE
               ::Fail( TLS_OK )
            ENDIF
            aSend := ::Flush() // what the records read made OpenSSL answer (a key update's), an alert
         END
         ::Queued( aSend )
         DO CASE
         CASE nErr == SSL_ERROR_NONE
            RETURN Left( cBuffer, nRead )
         CASE nErr == SSL_ERROR_ZERO_RETURN
            RETURN ""
         CASE nErr != SSL_ERROR_WANT_READ
            RETURN NIL // the error kept (Fatal())
         ENDCASE
         cIn := AWAIT ::oStream:ReceiveAsync( RECORD_MOST, oToken )
         SYNCHRONIZED ::oLock
            DO CASE
            CASE ::nState != ST_OPEN
               RETURN ( ::Refused(), NIL )
            CASE cIn == NIL
               RETURN ( ::FailOnStream( ::oStream ), NIL )
            CASE cIn == ""
               ::Fail( TLS_ETRUNCATED, 0, "the other side ended the stream without a close_notify" )
               RETURN NIL
            ENDCASE
            BIO_write( ::pIn, cIn, Len( cIn ) )
         END
      ENDDO
   END
RETURN NIL

// cData, encrypted and sent: the bytes of it sent (all of them unless an error), -1 after an error before any.
ASYNC METHOD SendAsync( cData, oToken ) CLASS TlsStream
   LOCAL nDone := 0, nWritten := 0, nRc, cChunk, aSend, e
   IF ! ValType( cData ) $ "CM"
      RETURN ( ::Fail( SOCKET_EINVALID ), -1 )
   ENDIF
   USING AWAIT ::oWriters:HoldAsync( NIL, oToken )
      DO WHILE nDone < Len( cData ) .OR. nDone == 0
         cChunk := SubStr( cData, nDone + 1, WRITE_CHUNK )
         SYNCHRONIZED ::oLock
            IF ::nState != ST_OPEN .OR. ::lSendBroken
               RETURN ( ::Refused(), IIF( nDone == 0, -1, nDone ) )
            ENDIF
            IF cChunk == ""
               RETURN ( ::Fail( TLS_OK ), 0 )
            ENDIF
            ERR_clear_error()
            nRc := SSL_write_ex( ::pSsl, cChunk, Len( cChunk ), @nWritten )
            IF nRc != 1
               // A memory BIO takes every byte, and renegotiation is refused: only a fatal error stops a write.
               ::Fatal( TLS_EPROTOCOL )
            ENDIF
            aSend := ::Flush( oToken )
         END
         TRY
            IF ! AWAIT ::Delivered( aSend ) .OR. nRc != 1
               RETURN IIF( nDone == 0, -1, nDone )
            ENDIF
         CATCH e
            // Canceled while the records went: the other side may have part of one, and OpenSSL counted them sent.
            SYNCHRONIZED ::oLock
               ::lSendBroken := .T.
            END
            Break( e )
         END
         nDone += Len( cChunk )
      ENDDO
   END
   ::Fail( TLS_OK )
RETURN nDone

METHOD Receive( nMax, nTimeout ) CLASS TlsStream
RETURN ::Waited( {| oToken | ::ReceiveAsync( nMax, oToken ) }, nTimeout, NIL )

METHOD Send( cData, nTimeout ) CLASS TlsStream
RETURN ::Waited( {| oToken | ::SendAsync( cData, oToken ) }, nTimeout, -1 )

// The asynchronous form's task waited for, the token it gets canceled after nTimeout milliseconds (NIL: no limit):
// its result, or xFailed with SOCKET_ETIMEOUT once the time ran out.
METHOD Waited( bStart, nTimeout, xFailed ) CLASS TlsStream
   LOCAL oSource, oTask
   IF ValType( nTimeout ) == "N"
      oSource := CancellationTokenSource()
      oSource:CancelAfter( Max( nTimeout, 0 ) )
   ENDIF
   oTask := Eval( bStart, IIF( oSource == NIL, NIL, oSource:Token ) )
   oTask:Wait()
   IF oSource != NIL
      oSource:Dispose()
      IF ( oTask:IsFailed .OR. oTask:IsCanceled ) .AND. oSource:IsCancellationRequested
         ::Fail( SOCKET_ETIMEOUT )
         RETURN xFailed
      ENDIF
   ENDIF
RETURN oTask:Result

// Sends a close_notify (nHow SOCKET_SHUT_WRITE or SOCKET_SHUT_BOTH, the default: no more sends; receives go on until
// the other side's), then shuts the stream down as nHow says.
METHOD Shutdown( nHow ) CLASS TlsStream
   LOCAL aSend
   nHow := IIF( nHow == NIL, SOCKET_SHUT_BOTH, nHow )
   SYNCHRONIZED ::oLock
      // Not after a broken send: the close_notify would follow a record cut short.
      IF ::nState == ST_OPEN .AND. nHow != SOCKET_SHUT_READ .AND. ! ::lSendBroken
         ERR_clear_error()
         SSL_shutdown( ::pSsl )
         ERR_clear_error()
         aSend := ::Flush()
         ::lSendBroken := .T. // SSL_write writes no more
      ENDIF
   END
   IF aSend != NIL
      aSend[ 1 ]:Wait( CLOSE_WAIT )
   ENDIF
   IF ! ValType( ::oStream ) == "O"
      RETURN ( ::Fail( SOCKET_EINVALID ), .F. )
   ENDIF
   IF ! ::oStream:Shutdown( nHow )
      RETURN ( ::FailOnStream( ::oStream ), .F. )
   ENDIF
   ::Fail( TLS_OK )
RETURN .T.

METHOD UpdateKeys( lPeerToo ) CLASS TlsStream
   LOCAL aSend
   SYNCHRONIZED ::oLock
      IF ::nState != ST_OPEN .OR. ::lSendBroken
         RETURN ( ::Refused(), .F. )
      ENDIF
      ERR_clear_error()
      IF SSL_key_update( ::pSsl, IIF( lPeerToo == .T., SSL_KEY_UPDATE_REQUESTED, SSL_KEY_UPDATE_NOT_REQUESTED ) ) != 1
         ERR_clear_error()
         RETURN ( ::Fail( TLS_ESTATE, 0, "a key update needs TLS 1.3" ), .F. )
      ENDIF
      SSL_do_handshake( ::pSsl ) // the update goes now, not with the next write
      ERR_clear_error()
      aSend := ::Flush()
   END
   ::Queued( aSend )
   ::Fail( TLS_OK )
RETURN .T.

// Sends a close_notify when the connection is open, then closes the stream: an operation that waits ends (with the
// stream's error, a closed one's); the SSL object goes. A second Close() is nothing.
METHOD Close() CLASS TlsStream
   LOCAL aSend
   SYNCHRONIZED ::oLock
      IF ::nState == ST_OPEN .AND. ! ::lSendBroken
         ERR_clear_error()
         SSL_shutdown( ::pSsl )
         ERR_clear_error()
         aSend := ::Flush()
      ENDIF
      IF ::pSsl != NIL
         ::pSsl:Release() // with its BIOs
         ::pSsl := NIL
         ::pIn := NIL
         ::pOut := NIL
         ::aNamed := NIL
      ENDIF
      ::nState := ST_CLOSED
   END
   IF aSend != NIL
      aSend[ 1 ]:Wait( CLOSE_WAIT )
   ENDIF
   IF ValType( ::oStream ) == "O"
      ::oStream:Close()
   ENDIF
RETURN NIL

// What OpenSSL left for the other side, handed to the stream (holding the lock, so that the records keep their order):
// { the send's task, the bytes }, NIL when there are none. Once nothing may be sent (a record cut short, this side's
// close_notify), what OpenSSL leaves (a key update's answer, an alert) is dropped: it would follow a broken record.
METHOD Flush( oToken ) CLASS TlsStream
   LOCAL nPending := BIO_ctrl_pending( ::pOut ), cOut
   IF nPending == 0
      RETURN NIL
   ENDIF
   cOut := Space( nPending )
   BIO_read( ::pOut, @cOut, Len( cOut ) )
   IF ::lSendBroken
      RETURN NIL
   ENDIF
RETURN { ::oStream:SendAsync( cOut, oToken ), Len( cOut ) }

// Whether the bytes of a Flush() all went (NIL: none to send); else the stream's error kept, the connection failed.
ASYNC METHOD Delivered( aSend ) CLASS TlsStream
   IF aSend == NIL .OR. AWAIT aSend[ 1 ] == aSend[ 2 ]
      RETURN .T.
   ENDIF
   SYNCHRONIZED ::oLock
      IF ::nState == ST_HANDSHAKE .OR. ::nState == ST_OPEN
         ::FailOnStream( ::oStream )
         ::aFatal := ::aError
         ::nState := ST_FAILED
      ENDIF
   END
RETURN .F.

// The bytes of a Flush() left to go, not waited for (OpenSSL's answer to what a read read): their failure fails the
// connection, which the next operation gives.
METHOD Queued( aSend ) CLASS TlsStream
   IF aSend != NIL
      aSend[ 1 ]:ContinueWith( {| oTask | ::Undelivered( oTask, aSend[ 2 ] ) } )
   ENDIF
RETURN NIL

METHOD Undelivered( oTask, nLen ) CLASS TlsStream
   IF oTask:IsFailed .OR. oTask:IsCanceled .OR. ! oTask:Result == nLen
      SYNCHRONIZED ::oLock
         IF ::nState == ST_OPEN
            ::FailOnStream( ::oStream )
            ::aFatal := ::aError
            ::nState := ST_FAILED
         ENDIF
      END
   ENDIF
RETURN NIL

// A fatal error of OpenSSL's (holding the lock): its error kept, from OpenSSL's queue (the certificate's check that
// failed, in a handshake), the connection failed.
METHOD Fatal( nCode ) CLASS TlsStream
   LOCAL nError := ERR_get_error(), nVerify := X509_V_OK, nReason, cText
   IF ::nState == ST_HANDSHAKE .AND. ::oContext:Verifies() // else OpenSSL's result is no failure's cause
      nVerify := SSL_get_verify_result( ::pSsl )
   ENDIF
   nReason := IIF( BitAnd( nError, ERR_SYSTEM_FLAG ) != 0, BitAnd( nError, ERR_SYSTEM_MASK ), ;
                   BitAnd( nError, ERR_REASON_MASK ) )
   cText := IIF( nError == 0, "the connection failed", ERR_reason_error_string( nError ) )
   cText := IIF( cText == NIL, "OpenSSL's error " + LTrim( Str( nError ) ), cText )
   DO CASE
   CASE nVerify != X509_V_OK
      nCode := IIF( nVerify == X509_V_ERR_HOSTNAME_MISMATCH .OR. nVerify == X509_V_ERR_IP_ADDRESS_MISMATCH, ;
                    TLS_ENAME, IIF( nVerify == X509_V_ERR_CERT_HAS_EXPIRED .OR. ;
                                    nVerify == X509_V_ERR_CERT_NOT_YET_VALID, TLS_EEXPIRED, TLS_EUNTRUSTED ) )
      cText += ": " + X509_verify_cert_error_string( nVerify )
      nError := nVerify
   CASE nReason == SSL_R_NO_APPLICATION_PROTOCOL .OR. nReason == SSL_R_TLSV1_ALERT_NO_APPLICATION_PROTOCOL
      nCode := TLS_EALPN
   ENDCASE
   ERR_clear_error()
   ::Fail( nCode, nError, cText )
   ::aFatal := ::aError
   ::nState := ST_FAILED
RETURN NIL

// The error nCode kept (the code's text when cText is not given: socket.ch's or tls.ch's): NIL.
METHOD Fail( nCode, nSystem, cText ) CLASS TlsStream
   IF cText == NIL
      cText := IIF( nCode > TLS_OK .AND. nCode < TLS_ELIBRARY, SocketErrorText( nCode ), "" )
   ENDIF
   ::aError := { nCode, IIF( ValType( nSystem ) == "N", nSystem, 0 ), cText }
RETURN NIL

// The error of the stream underneath, oFrom's, kept as the stream's.
METHOD FailOnStream( oFrom ) CLASS TlsStream
RETURN ::Fail( oFrom:Error(), oFrom:SystemError(), oFrom:ErrorText() )

// An operation the state does not allow (holding the lock): the failure's error again, SOCKET_EINVALID once closed,
// SOCKET_ECLOSED after this side's close_notify, TLS_ESTATE before the handshake's end or after a broken send.
METHOD Refused() CLASS TlsStream
   DO CASE
   CASE ::nState == ST_FAILED
      ::aError := ::aFatal
   CASE ::nState == ST_CLOSED
      ::Fail( SOCKET_EINVALID )
   CASE ::nState == ST_OPEN .AND. ::lSendBroken .AND. BitAnd( SSL_get_shutdown( ::pSsl ), SSL_SENT_SHUTDOWN ) != 0
      ::Fail( SOCKET_ECLOSED )
   CASE ::nState == ST_OPEN
      ::Fail( TLS_ESTATE, 0, "a canceled send left a record incomplete" )
   OTHERWISE
      ::Fail( TLS_ESTATE, 0, "not authenticated" )
   ENDCASE
RETURN NIL

// The client context of a handshake given none: the system's trust, made once for the program (again while it
// could not be: OpenSSL missing).
STATIC FUNCTION DefaultClient()
   SYNCHRONIZED s_oDefaultLock
      IF s_oDefault == NIL .OR. ! s_oDefault:IsValid()
         s_oDefault := TlsClientContext():New()
      ENDIF
   END
RETURN s_oDefault

// The context a host name chooses among hHosts (holding s_oServersLock): its own, else its domain's "*." one, else NIL.
STATIC FUNCTION HostIn( hHosts, cName )
   LOCAL nDot
   IF ValType( cName ) == "C"
      cName := Lower( cName )
      IF cName $ hHosts
         RETURN hHosts[ cName ]
      ENDIF
      IF ( nDot := At( ".", cName ) ) > 1 .AND. "*" + SubStr( cName, nDot ) $ hHosts
         RETURN hHosts[ "*" + SubStr( cName, nDot ) ]
      ENDIF
   ENDIF
RETURN NIL

// The server name callback, during a server's SSL_do_handshake (its stream's aNamed in s_hNaming, by the number of the
// SSL object's ex_data): the context of the host name the client asked for (an AddHost()'s) made the SSL object's and
// kept in aNamed; none, or an SSL object of no stream's, keeps the handshake's.
STATIC FUNCTION ServerNameChosen( pSsl )
   LOCAL nId := SSL_get_ex_data( pSsl, SSL_APP_DATA ), aNamed, oContext
   SYNCHRONIZED s_oServersLock
      IF nId $ s_hNaming
         aNamed := s_hNaming[ nId ]
      ENDIF
   END
   IF aNamed != NIL
      oContext := aNamed[ 1 ]:ForHost( SSL_get_servername( pSsl, TLSEXT_NAMETYPE_host_name ) )
      IF ! oContext == aNamed[ 1 ]
         aNamed[ 2 ] := oContext
         SSL_set_SSL_CTX( pSsl, oContext:Handle() )
      ENDIF
   ENDIF
RETURN SSL_TLSEXT_ERR_OK

// A server handshake's aNamed where the server name callback finds it by nId, the handshake's number (NIL: no more);
// nothing for a client's (nId NIL).
STATIC PROCEDURE Naming( nId, aNamed )
   IF nId != NIL
      SYNCHRONIZED s_oServersLock
         IF aNamed == NIL
            HDel( s_hNaming, nId )
         ELSE
            s_hNaming[ nId ] := aNamed
         ENDIF
      END
   ENDIF
RETURN

// Whether nVersion is a TLS version a context takes.
STATIC FUNCTION IsVersion( nVersion )
RETURN ValType( nVersion ) == "N" .AND. ( nVersion == TLS_VERSION_12 .OR. nVersion == TLS_VERSION_13 )

// hOptions[ cKey ], xDefault when it is not there.
STATIC FUNCTION Option( hOptions, cKey, xDefault )
RETURN IIF( ValType( hOptions ) == "H" .AND. cKey $ hOptions, hOptions[ cKey ], xDefault )

// The protocols' names in ALPN's wire format (each after its length's byte), NIL when one is no name of 1 to 255 bytes,
// the array is empty, or the list is longer than nMost bytes.
STATIC FUNCTION AlpnWire( aNames, nMost )
   LOCAL cWire := "", cName
   IF ! ValType( aNames ) == "A" .OR. Empty( aNames )
      RETURN NIL
   ENDIF
   FOR EACH cName IN aNames
      IF ! ValType( cName ) == "C" .OR. Len( cName ) < 1 .OR. Len( cName ) > ALPN_NAME_MOST .OR. Chr( 0 ) $ cName
         RETURN NIL
      ENDIF
      cWire += Chr( Len( cName ) ) + cName
   NEXT
RETURN IIF( Len( cWire ) > nMost, NIL, cWire )

// ": " and OpenSSL's reason of error nError, "" for none.
STATIC FUNCTION Reason( nError )
   LOCAL cText := IIF( nError == 0, NIL, ERR_reason_error_string( nError ) )
RETURN IIF( cText == NIL, "", ": " + cText )

// The identity a client's SSL object checks the certificate against, cHost: an address OpenSSL reads as one (IPv6's in
// brackets or not; SNI names none), else a host name (sent by SNI): .F. when it is neither, or OpenSSL took it not.
STATIC FUNCTION Identity( pSsl, cHost )
   LOCAL pParam := SSL_get0_param( pSsl ), lDone
   IF Chr( 0 ) $ cHost // C would read the bytes before it only
      RETURN .F.
   ENDIF
   X509_VERIFY_PARAM_set_hostflags( pParam, X509_CHECK_FLAG_NO_PARTIAL_WILDCARDS )
   IF X509_VERIFY_PARAM_set1_ip_asc( pParam, Unbracketed( cHost ) ) == 1
      RETURN .T.
   ENDIF
   IF Right( cHost, 1 ) == "." // an absolute name ("example.com."): SNI and the certificate name it without the dot
      cHost := Left( cHost, Len( cHost ) - 1 )
   ENDIF
   lDone := IsHostName( cHost ) .AND. ;
            SslSetHostName( pSsl, SSL_CTRL_SET_TLSEXT_HOSTNAME, TLSEXT_NAMETYPE_host_name, cHost ) == 1 .AND. ;
            X509_VERIFY_PARAM_set1_host( pParam, cHost, Len( cHost ) ) == 1
   ERR_clear_error()
RETURN lDone

// Whether cHost is a host name as DNS writes it: labels of 1 to 63 ASCII letters, digits, "-" or "_", between dots,
// 253 bytes at most (no port, no wildcard, no space), the last label not of digits alone (no top-level domain is: an
// address OpenSSL does not read, "1.2.3", is none).
STATIC FUNCTION IsHostName( cHost )
   LOCAL c, n, nLabel := 0, lDigits := .T.
   IF Len( cHost ) > HOST_NAME_MOST
      RETURN .F.
   ENDIF
   FOR EACH c IN cHost
      n := Asc( c )
      IF c == "."
         IF nLabel == 0
            RETURN .F.
         ENDIF
         nLabel := 0
         lDigits := .T.
      ELSEIF ( n >= Asc( "a" ) .AND. n <= Asc( "z" ) ) .OR. ( n >= Asc( "A" ) .AND. n <= Asc( "Z" ) ) .OR. ;
             ( n >= Asc( "0" ) .AND. n <= Asc( "9" ) ) .OR. c == "-" .OR. c == "_"
         IF ++nLabel > HOST_LABEL_MOST
            RETURN .F.
         ENDIF
         lDigits := lDigits .AND. n >= Asc( "0" ) .AND. n <= Asc( "9" )
      ELSE
         RETURN .F.
      ENDIF
   NEXT
RETURN nLabel > 0 .AND. ! lDigits

// An IPv6 address without the brackets a URL puts around it.
STATIC FUNCTION Unbracketed( cHost )
RETURN IIF( Left( cHost, 1 ) == "[" .AND. Right( cHost, 1 ) == "]", SubStr( cHost, 2, Len( cHost ) - 2 ), cHost )

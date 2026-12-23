// ALPN and SNI of TlsStream (docs/libraries.md#tls), with the test certificates of certs/ (the tests' folder is the
// program's argument): the server's preference among what the client offers, on both sides' NegotiatedProtocol();
// none offered, none spoken, none in common (the no_application_protocol alert, TLS_EALPN on both sides); lists of
// thousands of bytes, a long name chosen; the server's context chosen by the name the client asks for (a name, a
// wildcard's, one not added: the default's certificate, which is not for it), HostName() on both sides; an address
// asked for, which SNI does not send; hosts added to 200 contexts that went, then to another (no limit); the longest
// list a client offers; the contexts' lifetimes: the one a handshake chose stays while its connection lives, though
// AddHost() replaced it, and contexts that refer to themselves or to each other go once nothing else refers to them.
#include "socket.ch"
#include "tls.ch"
#include "tlstest.ch"

STATIC s_cDir
STATIC s_nGone := 0 // CountedServer's destructors run

PROCEDURE Main( cDir )
   LOCAL oSrv, oPlain, oOther, oCa, aLong, oLong, aPair, i, o

   s_cDir := IIF( cDir == NIL, "", cDir + "/" ) + "certs/"
   oCa := { "CAFILE" => s_cDir + "ca.pem" }
   oSrv := TlsServerContext():New( s_cDir + "server.pem", s_cDir + "server.key", { "ALPN" => { "h2", "http/1.1" } } )
   oPlain := TlsServerContext():New( s_cDir + "server.pem", s_cDir + "server.key" )
   SKIP_WITHOUT_OPENSSL( oSrv )
   ? "contexts", oSrv:IsValid(), oPlain:IsValid()

   ? "alpn:"
   Show( "h2 preferred by the server", Pair( oSrv, "localhost", Client( oCa, { "http/1.1", "h2" } ) ) )
   Show( "http/1.1 alone", Pair( oSrv, "localhost", Client( oCa, { "http/1.1" } ) ) )
   Show( "h2 alone", Pair( oSrv, "localhost", Client( oCa, { "h2" } ) ) )
   Show( "one of three", Pair( oSrv, "localhost", Client( oCa, { "spdy/3", "http/1.1", "x" } ) ) )
   Show( "none offered", Pair( oSrv, "localhost", Client( oCa, NIL ) ) )
   Show( "none spoken", Pair( oPlain, "localhost", Client( oCa, { "h2", "http/1.1" } ) ) )
   Show( "none in common", Pair( oSrv, "localhost", Client( oCa, { "spdy/3" } ) ) )
   // 20 names of 208 bytes (4180 bytes of list): the server's last one, which the client offers among others.
   aLong := {}
   FOR i := 1 TO 20
      AAdd( aLong, "name-" + StrZero( i, 3 ) + Replicate( "x", 200 ) )
   NEXT
   oLong := TlsServerContext():New( s_cDir + "server.pem", s_cDir + "server.key", { "ALPN" => aLong } )
   aPair := Pair( oLong, "localhost", Client( oCa, { "h2", ATail( aLong ), Replicate( "y", 255 ) } ) )
   ? "  long lists:", oLong:IsValid(), aPair[ 4 ], aPair[ 3 ], aPair[ 1 ]:NegotiatedProtocol() == ATail( aLong ), ;
     aPair[ 2 ]:NegotiatedProtocol() == ATail( aLong ), Len( aPair[ 2 ]:NegotiatedProtocol() )
   aPair[ 1 ]:Close()
   aPair[ 2 ]:Close()
   // The client offers the 20 and h2 last (4389 bytes); the server takes h2, its first.
   oLong := TlsServerContext():New( s_cDir + "server.pem", s_cDir + "server.key", ;
                                    { "ALPN" => { "h2", ATail( aLong ) } } )
   AAdd( aLong, "h2" )
   Show( "long offer, h2 first", Pair( oLong, "localhost", Client( oCa, aLong ) ) )
   // The longest list a client offers, 49152 bytes: 191 names of 255 bytes, one of 252, then h2.
   aLong := AFill( Array( 191 ), Replicate( "z", 255 ) )
   AAdd( aLong, Replicate( "w", 252 ) )
   AAdd( aLong, "h2" )
   Show( "longest offer", Pair( oSrv, "localhost", Client( oCa, aLong ) ) )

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

   // Contexts with hosts made and let go, more than any fixed number of callbacks: one more still chooses.
   FOR i := 1 TO 200
      o := TlsServerContext():New( s_cDir + "server.pem", s_cDir + "server.key" )
      IF ! o:AddHost( "other.test", oOther )
         ? "AddHost failed at", i
      ENDIF
   NEXT
   o := TlsServerContext():New( s_cDir + "server.pem", s_cDir + "server.key" )
   ? "after 200", o:AddHost( "other.test", oOther )
   Show( "other.test", Pair( o, "other.test", Client( oCa, NIL ) ) )
   Show( "localhost", Pair( o, "localhost", Client( oCa, NIL ) ) )
   Lifetimes( oCa )
RETURN

// A context with a destructor that counts: when the program no longer refers to it.
CLASS CountedServer INHERIT TlsServerContext
   DESTRUCTOR Gone()
ENDCLASS

METHOD Gone() CLASS CountedServer
   s_nGone++
RETURN NIL

STATIC PROCEDURE Lifetimes( oCa )
   LOCAL oMain, aPair, nBefore
   ? "lifetimes:"
   Cycles()
   Collect()
   ? "  hosts of their own and of each other, let go:", s_nGone
   oMain := TlsServerContext():New( s_cDir + "server.pem", s_cDir + "server.key", { "ALPN" => { "h2" } } )
   aPair := Chosen( oMain, oCa )
   nBefore := s_nGone
   Collect()
   aPair[ 2 ]:Send( "still" )
   ? "  replaced while its connection is open:", s_nGone - nBefore, aPair[ 1 ]:Receive(), ;
     "[" + aPair[ 1 ]:NegotiatedProtocol() + "]"
   aPair[ 1 ]:Close()
   aPair[ 2 ]:Close()
   aPair := NIL
   Collect()
   ? "  then closed:", s_nGone - nBefore
RETURN

// Contexts made and let go: one that serves a name itself, two that serve one another's, one with a host of its own.
STATIC PROCEDURE Cycles()
   LOCAL oA, oB, oC, oD
   oA := CountedServer():New( s_cDir + "server.pem", s_cDir + "server.key" )
   oA:AddHost( "self.test", oA )
   oB := CountedServer():New( s_cDir + "server.pem", s_cDir + "server.key" )
   oC := CountedServer():New( s_cDir + "other.pem", s_cDir + "other.key" )
   oB:AddHost( "other.test", oC )
   oC:AddHost( "localhost", oB )
   oD := CountedServer():New( s_cDir + "server.pem", s_cDir + "server.key" )
   oD:AddHost( "other.test", CountedServer():New( s_cDir + "other.pem", s_cDir + "other.key" ) )
   ? "  made:", oA:IsValid(), oB:IsValid(), oC:IsValid(), oD:IsValid(), oA:ForHost( "self.test" ) == oA, ;
     oC:ForHost( "localhost" ) == oB
RETURN

// A connection to other.test, whose context (ALPN http/1.1) oMain's AddHost() replaces with another once the handshake
// chose it: { server, client }.
STATIC FUNCTION Chosen( oMain, oCa )
   LOCAL aPair
   oMain:AddHost( "other.test", CountedServer():New( s_cDir + "other.pem", s_cDir + "other.key", ;
                                                     { "ALPN" => { "http/1.1" } } ) )
   aPair := Pair( oMain, "other.test", Client( oCa, { "h2", "http/1.1" } ) )
   ? "  chosen:", aPair[ 3 ], aPair[ 4 ], "[" + aPair[ 1 ]:NegotiatedProtocol() + "]", aPair[ 1 ]:HostName()
   oMain:AddHost( "other.test", TlsServerContext():New( s_cDir + "other.pem", s_cDir + "other.key" ) )
RETURN { aPair[ 1 ], aPair[ 2 ] }

// Full collections: their destructors run.
STATIC PROCEDURE Collect()
   __GcCollect()
   __GcCollect()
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

// The runtime's sockets (docs/concurrency.md#sockets): TCP streams and UDP datagrams over IPv4 and IPv6, over the
// primitives of rtl/sockets.c. A Socket is made of a family (socket.ch's SOCKET_IPV4, SOCKET_IPV6, or SOCKET_ANY: the
// family of the address it first binds, listens or connects to) and a kind (SOCKET_STREAM, SOCKET_DATAGRAM); the
// system's socket is made when the family is known. An operation that fails gives NIL, .F. or -1 and keeps why
// (Error(), SystemError(), ErrorText()), as the file functions keep FError(); a time limit is in milliseconds (NIL:
// none). Each operation that may wait has an asynchronous form, ...Async, a task of what the blocking one gives, which
// a CancellationToken (oToken) may cancel; its socket waits in the runtime's I/O reactor, no thread blocked meanwhile.
#include "socket.ch"

STATIC s_aTexts := { "it would wait", "connection refused", "connection reset", "connection closed", ;
                     "timed out", "unreachable", "address in use", "address not available", "not connected", ;
                     "connection aborted", "not allowed", "out of memory or buffers", "invalid argument or socket", ;
                     "not supported", "name not found", "canceled", "system error", "datagram truncated" }

CLASS Socket
   EXPORTED:
   METHOD New( nFamily, nKind )
   // Bound to cHost (a name or a numeric address; "" or NIL: any address) and nPort (0: one the system picks).
   METHOD Bind( cHost, nPort )
   // Bound and listening for connections: the address taken back at once after a restart (SOCKET_REUSEADDR) where
   // that is all the option does; on Windows, where it would let another program bind the port too, the address the
   // socket's alone (SOCKET_EXCLUSIVEADDR).
   METHOD Listen( cHost, nPort, nBacklog )
   // The next connection, a Socket of its own; NIL after an error or the limit.
   METHOD Accept( nTimeout )
   // Connected to cHost's first address that takes the connection (a name's in the system's order), nPort.
   METHOD Connect( cHost, nPort, nTimeout )
   // Up to nMax bytes (4096 by default) once some are there: "" when the other side ended the stream; NIL after an
   // error or the limit.
   METHOD Receive( nMax, nTimeout )
   // Sends all of cData (a stream; a datagram whole): the bytes sent, -1 after an error before any.
   METHOD Send( cData, nTimeout )
   // A datagram and its sender's address and port (cHost and nPort, by reference); NIL after an error or the limit.
   METHOD ReceiveFrom( nMax, nTimeout, cHost, nPort )
   // A datagram to cHost and nPort: the bytes sent, -1 after an error.
   METHOD SendTo( cData, cHost, nPort )
   ASYNC METHOD AcceptAsync( oToken )
   ASYNC METHOD ConnectAsync( cHost, nPort, oToken )
   METHOD ReceiveAsync( nMax, oToken )
   METHOD SendAsync( cData, oToken )
   // A task of a datagram's { cData, cAddress, nPort }, NIL after an error.
   METHOD ReceiveFromAsync( nMax, oToken )
   METHOD SendToAsync( cData, cHost, nPort, oToken )
   METHOD Shutdown( nHow )
   // Closed (an operation waiting on it in another flow ends, SOCKET_EINVALID); a second Close() is nothing.
   METHOD Close()
   METHOD Dispose() INLINE ::Close()
   METHOD IsOpen() INLINE ::hSocket != NIL .AND. __SocketIsOpen( ::hSocket )
   METHOD SetOption( nOption, xValue )
   // { cAddress, nPort } of this end, and of the other end; NIL when there is none.
   METHOD LocalAddress() INLINE IIF( ::hSocket == NIL, NIL, __SocketAddress( ::Handle(), .F. ) )
   METHOD RemoteAddress() INLINE IIF( ::hSocket == NIL, NIL, __SocketAddress( ::Handle(), .T. ) )
   METHOD Family() INLINE ::nFamily
   METHOD Kind() INLINE ::nKind
   METHOD Error() INLINE ::Errors()[ 1 ]
   METHOD SystemError() INLINE ::Errors()[ 2 ]
   METHOD ErrorText() INLINE SocketErrorText( ::Error() )
   HIDDEN:
   VAR hSocket
   VAR nFamily INIT SOCKET_ANY
   VAR nKind INIT SOCKET_STREAM
   VAR aError INIT { SOCKET_OK, 0 } // an error found before any handle (a name that resolves to none)
   METHOD Opened( nFamily )
   METHOD Addresses( cHost )
   METHOD Errors()
   METHOD Failed( nError, nSystem )
   METHOD Handle() INLINE ::aError := NIL, ::hSocket
   METHOD Accepted( hNew )
   METHOD Targets( cHost )
   METHOD Ready( nFamily )
   METHOD Destination( cHost )
   METHOD Missing( nError, xValue )
ENDCLASS

METHOD New( nFamily, nKind ) CLASS Socket
   ::nFamily := IIF( ValType( nFamily ) == "N", nFamily, SOCKET_ANY )
   ::nKind := IIF( ValType( nKind ) == "N", nKind, SOCKET_STREAM )
RETURN Self

// The handle, the system's socket made of family nFamily when there is none yet: NIL after an error (the opening's,
// or SOCKET_EINVALID for a socket closed already).
METHOD Opened( nFamily ) CLASS Socket
   IF ::hSocket == NIL
      ::hSocket := __SocketOpen( nFamily, ::nKind )
      ::nFamily := nFamily
      ::aError := NIL
   ELSEIF ! __SocketIsOpen( ::hSocket )
      ::Failed( SOCKET_EINVALID )
      RETURN NIL
   ENDIF
RETURN IIF( __SocketIsOpen( ::hSocket ), ::hSocket, NIL )

// The addresses cHost names in the socket's family ({ { cAddress, nFamily }, ... }; "" or NIL: any address), NIL
// after an error (kept).
METHOD Addresses( cHost ) CLASS Socket
   LOCAL aFound, aError := { SOCKET_OK, 0 }
   IF Empty( cHost )
      RETURN { { "", IIF( ::nFamily == SOCKET_ANY, SOCKET_IPV4, ::nFamily ) } }
   ENDIF
   aFound := __SocketResolve( cHost, ::nFamily, ::nKind, @aError )
   IF aFound == NIL
      ::Failed( aError[ 1 ], aError[ 2 ] )
   ENDIF
RETURN aFound

METHOD Bind( cHost, nPort ) CLASS Socket
   LOCAL aFound := ::Addresses( cHost ), h
   IF aFound == NIL .OR. ( h := ::Opened( aFound[ 1 ][ 2 ] ) ) == NIL
      RETURN .F.
   ENDIF
RETURN __SocketBind( ::Handle(), aFound[ 1 ][ 1 ], IIF( ValType( nPort ) == "N", nPort, 0 ) )

METHOD Listen( cHost, nPort, nBacklog ) CLASS Socket
   LOCAL aFound := ::Addresses( cHost ), h
   IF aFound == NIL .OR. ( h := ::Opened( aFound[ 1 ][ 2 ] ) ) == NIL
      RETURN .F.
   ENDIF
#ifdef __PLATFORM__WINDOWS
   __SocketOption( ::Handle(), SOCKET_EXCLUSIVEADDR, .T. )
#else
   __SocketOption( ::Handle(), SOCKET_REUSEADDR, .T. )
#endif
RETURN __SocketBind( h, aFound[ 1 ][ 1 ], IIF( ValType( nPort ) == "N", nPort, 0 ) ) .AND. __SocketListen( h, nBacklog )

METHOD Accept( nTimeout ) CLASS Socket
   IF ::hSocket == NIL
      ::Failed( SOCKET_EINVALID )
      RETURN NIL
   ENDIF
RETURN ::Accepted( __SocketAccept( ::Handle(), nTimeout ) )

ASYNC METHOD AcceptAsync( oToken ) CLASS Socket
   IF ::hSocket == NIL
      ::Failed( SOCKET_EINVALID )
      RETURN NIL
   ENDIF
RETURN ::Accepted( AWAIT __SocketAcceptAsync( ::Handle(), oToken ) )

// The Socket of an accepted connection's handle (NIL: none).
METHOD Accepted( hNew ) CLASS Socket
   LOCAL oNew
   IF hNew == NIL
      RETURN NIL
   ENDIF
   oNew := Socket():New( ::nFamily, ::nKind )
   oNew:hSocket := hNew
   oNew:aError := NIL
RETURN oNew

// Each address in turn until one connects: the first with the socket as it is (its options set), the next ones with a
// new socket of their family (a socket whose connection failed is not used again); the last one's error stays.
METHOD Connect( cHost, nPort, nTimeout ) CLASS Socket
   LOCAL a, h
   FOR EACH a IN ::Targets( cHost )
      IF ( h := ::Ready( a[ 2 ] ) ) != NIL .AND. __SocketConnect( ::Handle(), a[ 1 ], nPort, nTimeout )
         RETURN .T.
      ENDIF
      IF h != NIL
         __SocketClose( h )
      ENDIF
   NEXT
RETURN .F.

ASYNC METHOD ConnectAsync( cHost, nPort, oToken ) CLASS Socket
   LOCAL a, h
   FOR EACH a IN ::Targets( cHost )
      IF ( h := ::Ready( a[ 2 ] ) ) != NIL .AND. AWAIT __SocketConnectAsync( ::Handle(), a[ 1 ], nPort, oToken )
         RETURN .T.
      ENDIF
      IF h != NIL
         __SocketClose( h )
      ENDIF
   NEXT
RETURN .F.

// The addresses to connect to ({} after an error, kept).
METHOD Targets( cHost ) CLASS Socket
   LOCAL aFound
   IF Empty( cHost )
      ::Failed( SOCKET_EINVALID )
      RETURN {}
   ENDIF
   aFound := ::Addresses( cHost )
RETURN IIF( aFound == NIL, {}, aFound )

// The handle to connect with to an address of family nFamily: the socket as it is when it is open and of that family,
// else a new one.
METHOD Ready( nFamily ) CLASS Socket
   IF ::hSocket != NIL .AND. ( ! __SocketIsOpen( ::hSocket ) .OR. ! nFamily == ::nFamily )
      __SocketClose( ::hSocket )
      ::hSocket := NIL
   ENDIF
RETURN ::Opened( nFamily )

METHOD Receive( nMax, nTimeout ) CLASS Socket
   IF ::hSocket == NIL
      RETURN ::Missing( SOCKET_ENOTCONN, NIL )
   ENDIF
RETURN __SocketReceive( ::Handle(), IIF( ValType( nMax ) == "N", nMax, SOCKET_RECEIVE_DEFAULT ), nTimeout )

METHOD ReceiveAsync( nMax, oToken ) CLASS Socket
   IF ::hSocket == NIL
      RETURN TaskFromResult( ::Missing( SOCKET_ENOTCONN, NIL ) )
   ENDIF
RETURN __SocketReceiveAsync( ::Handle(), IIF( ValType( nMax ) == "N", nMax, SOCKET_RECEIVE_DEFAULT ), oToken )

METHOD Send( cData, nTimeout ) CLASS Socket
   IF ::hSocket == NIL
      RETURN ::Missing( SOCKET_ENOTCONN, -1 )
   ENDIF
RETURN __SocketSend( ::Handle(), cData, nTimeout )

METHOD SendAsync( cData, oToken ) CLASS Socket
   IF ::hSocket == NIL
      RETURN TaskFromResult( ::Missing( SOCKET_ENOTCONN, -1 ) )
   ENDIF
RETURN __SocketSendAsync( ::Handle(), cData, oToken )

METHOD ReceiveFrom( nMax, nTimeout, cHost, nPort ) CLASS Socket
   IF ::hSocket == NIL
      RETURN ::Missing( SOCKET_EINVALID, NIL )
   ENDIF
RETURN __SocketReceive( ::Handle(), IIF( ValType( nMax ) == "N", nMax, 65536 ), nTimeout, @cHost, @nPort )

METHOD ReceiveFromAsync( nMax, oToken ) CLASS Socket
   IF ::hSocket == NIL
      RETURN TaskFromResult( ::Missing( SOCKET_EINVALID, NIL ) )
   ENDIF
RETURN __SocketReceiveAsync( ::Handle(), IIF( ValType( nMax ) == "N", nMax, 65536 ), oToken, .T. )

METHOD SendTo( cData, cHost, nPort ) CLASS Socket
   LOCAL cTo := ::Destination( cHost )
RETURN IIF( cTo == NIL, -1, __SocketSend( ::Handle(), cData, NIL, cTo, nPort ) )

METHOD SendToAsync( cData, cHost, nPort, oToken ) CLASS Socket
   LOCAL cTo := ::Destination( cHost )
RETURN IIF( cTo == NIL, TaskFromResult( -1 ), __SocketSendAsync( ::Handle(), cData, oToken, cTo, nPort ) )

// The numeric address a datagram goes to, the socket opened in its family: NIL after an error (kept).
METHOD Destination( cHost ) CLASS Socket
   LOCAL aFound
   IF Empty( cHost )
      ::Failed( SOCKET_EINVALID )
      RETURN NIL
   ENDIF
   aFound := ::Addresses( cHost )
   IF aFound == NIL .OR. ::Opened( aFound[ 1 ][ 2 ] ) == NIL
      RETURN NIL
   ENDIF
RETURN aFound[ 1 ][ 1 ]

// xValue, what an operation gives that found no socket (its error nError kept).
METHOD Missing( nError, xValue ) CLASS Socket
   ::Failed( nError )
RETURN xValue

METHOD Shutdown( nHow ) CLASS Socket
   IF ::hSocket == NIL
      ::Failed( SOCKET_ENOTCONN )
      RETURN .F.
   ENDIF
RETURN __SocketShutdown( ::Handle(), nHow )

METHOD Close() CLASS Socket
   IF ::hSocket != NIL
      __SocketClose( ::hSocket )
   ENDIF
RETURN NIL

METHOD SetOption( nOption, xValue ) CLASS Socket
   LOCAL h := ::hSocket
   IF h == NIL .AND. ::nFamily != SOCKET_ANY
      h := ::Opened( ::nFamily )
   ENDIF
   IF h == NIL
      ::Failed( SOCKET_EINVALID )
      RETURN .F.
   ENDIF
RETURN __SocketOption( ::Handle(), nOption, xValue )

// { nError, nSystemError } of the last operation.
METHOD Errors() CLASS Socket
RETURN IIF( ::aError != NIL .OR. ::hSocket == NIL, IIF( ::aError == NIL, { SOCKET_OK, 0 }, ::aError ), ;
            __SocketError( ::hSocket ) )

// The text of an error code of socket.ch's ("" for one it has not): a Socket's ErrorText(), the streams' over sockets.
FUNCTION SocketErrorText( nError )
RETURN IIF( ValType( nError ) == "N" .AND. nError >= 1 .AND. nError <= Len( s_aTexts ), s_aTexts[ nError ], "" )

// An error found here (no operation of the handle's): kept until the next operation of the handle's.
METHOD Failed( nError, nSystem ) CLASS Socket
   ::aError := { nError, IIF( ValType( nSystem ) == "N", nSystem, 0 ) }
RETURN NIL

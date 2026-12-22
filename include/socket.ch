/* socket.ch - the codes of the runtime's sockets (the Socket class, rtl/socket.prg; the platform's sockets,
 * platform/platform.h; docs/concurrency.md#sockets): their errors, their options, the address families.
 *
 * Only #define lines and C comments: the runtime (C) includes this same file, so the values are defined once. */

#ifndef XB_SOCKET_CH
#define XB_SOCKET_CH

/* An error of a socket's operation (Socket:Error(); 0: none). The system's own code is Socket:SystemError(). */
#define SOCKET_OK            0
#define SOCKET_EAGAIN        1  /* it would wait: the runtime waits for the socket (never seen by a program) */
#define SOCKET_EREFUSED      2  /* the connection was refused: nothing listens there */
#define SOCKET_ERESET        3  /* the other side reset the connection */
#define SOCKET_ECLOSED       4  /* written after the other side or this one closed it */
#define SOCKET_ETIMEOUT      5  /* the operation's time ran out */
#define SOCKET_EUNREACHABLE  6  /* no route to the host or its network */
#define SOCKET_EINUSE        7  /* the address is in use */
#define SOCKET_ENOTAVAIL     8  /* the address is not this host's */
#define SOCKET_ENOTCONN      9  /* the socket is not connected */
#define SOCKET_EABORTED      10 /* the connection was aborted before it was accepted */
#define SOCKET_EACCESS       11 /* not allowed (a port below 1024, a broadcast not asked for) */
#define SOCKET_ENOMEM        12 /* the system has no memory or buffers for it */
#define SOCKET_EINVALID      13 /* an argument the operation does not take, or a socket closed */
#define SOCKET_EUNSUPPORTED  14 /* the family or the operation is not supported here */
#define SOCKET_ENAME         15 /* a name that resolves to no address */
#define SOCKET_ECANCELED     16 /* the operation was canceled (its token) */
#define SOCKET_EOTHER        17 /* another error of the system's (Socket:SystemError() tells it) */
#define SOCKET_ETRUNCATED    18 /* a datagram longer than asked for: its first bytes given, the rest gone */

/* The address families (Socket():New( nFamily, ... ); 0: the first one a name resolves to) */
#define SOCKET_ANY           0
#define SOCKET_IPV4          4
#define SOCKET_IPV6          6

/* The kinds of sockets */
#define SOCKET_STREAM        1 /* TCP */
#define SOCKET_DATAGRAM      2 /* UDP */

/* The options (Socket:SetOption( nOption, xValue )) */
#define SOCKET_NODELAY       1 /* TCP_NODELAY: small writes sent at once (logical) */
#define SOCKET_REUSEADDR     2 /* SO_REUSEADDR: a listener binds an address a closed connection still holds */
#define SOCKET_REUSEPORT     3 /* SO_REUSEPORT where the system has it: several listeners share a port */
#define SOCKET_KEEPALIVE     4 /* SO_KEEPALIVE */
#define SOCKET_SENDBUFFER    5 /* SO_SNDBUF, in bytes */
#define SOCKET_RECVBUFFER    6 /* SO_RCVBUF, in bytes */
#define SOCKET_BROADCAST     7 /* SO_BROADCAST (datagrams) */
#define SOCKET_V6ONLY        8 /* IPV6_V6ONLY: an IPv6 listener takes no IPv4 connections */
#define SOCKET_LINGER        9 /* SO_LINGER: seconds a close waits for unsent data (-1 or .F.: off) */
#define SOCKET_EXCLUSIVEADDR 10 /* Windows' SO_EXCLUSIVEADDRUSE: no other socket binds the address (elsewhere the
                                   systems' rule, nothing to set) */

/* A stream's receive (Socket:Receive(), the streams over sockets, libs/tls): its bytes when nMax is no number, and
 * its most (a larger nMax is this) */
#define SOCKET_RECEIVE_DEFAULT 4096
#define SOCKET_RECEIVE_MOST    16777216

/* The directions of Socket:Shutdown() */
#define SOCKET_SHUT_READ     1
#define SOCKET_SHUT_WRITE    2
#define SOCKET_SHUT_BOTH     3

#endif

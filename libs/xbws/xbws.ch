/* xbws.ch - what the modules of the web server library share (docs/libraries.md#xbws): the bytes of the protocol
 * and the limits' defaults; the codes of its errors are the public http.ch's. */

#ifndef XBWS_CH
#define XBWS_CH

#define CRLF          ( Chr( 13 ) + Chr( 10 ) )
#define CRLF2         ( Chr( 13 ) + Chr( 10 ) + Chr( 13 ) + Chr( 10 ) )

#include "http.ch"

/* HTTP/2's (RFC 9113): its name in ALPN and in AddProtocol(), the first line of its connection preface, which an
 * HTTP/1.x reader sees as a request's head, and the whole preface. */
#define H2_PROTOCOL      "h2"
#define H2_PREFACE_HEAD  "PRI * HTTP/2.0"
#define H2_PREFACE       ( H2_PREFACE_HEAD + CRLF2 + "SM" + CRLF2 )

/* HTTP/1.x's names in ALPN (the IANA registry's): a TLS stream that chose one, or none, is served here. */
#define HTTP11_PROTOCOL  "http/1.1"
#define HTTP10_PROTOCOL  "http/1.0"

#define NUMBER_DIGITS_MOST 15        /* a length's decimal or hexadecimal digits at most: an integer holds the value */
#define UNIX_TIME_MOST   253402300799 /* 9999-12-31 23:59:59 UTC: the last second an HTTP date can write */
#define HTTP_BLANKS      ( " " + Chr( 9 ) ) /* the blanks around a field's value and in a chunk's line */

#define TEXT_TYPE        "text/plain; charset=utf-8"
#define JSON_TYPE        "application/json; charset=utf-8"

/* The limits' defaults (WebServerOptions; HttpClient's), in bytes and milliseconds. */
#define DEFAULT_MAX_REQUEST_LINE  8192
#define DEFAULT_MAX_HEADER_SIZE   32768
#define DEFAULT_MAX_HEADER_COUNT  100
#define DEFAULT_MAX_BODY_SIZE     30000000
#define DEFAULT_KEEPALIVE_TIMEOUT 120000
#define DEFAULT_HEADER_TIMEOUT    30000
#define DEFAULT_BODY_TIMEOUT      30000
#define DEFAULT_WRITE_TIMEOUT     30000
#define DEFAULT_SHUTDOWN_TIMEOUT  30000
#define DEFAULT_HANDSHAKE_TIMEOUT 10000
#define DEFAULT_MIN_DATA_RATE     240     /* bytes a second */
#define DEFAULT_MIN_RATE_GRACE    5000
#define DEFAULT_MAX_CONNECTIONS   10000
#define DEFAULT_CLIENT_TIMEOUT    100000
#define DEFAULT_MAX_REDIRECTS     10
#define DEFAULT_MAX_RESPONSE_SIZE 100000000
#define DEFAULT_POOL_SIZE         16
#define DEFAULT_BACKLOG           511
#define DEFAULT_SERVER_NAME       "xbws"
#define DEFAULT_USER_AGENT        "xbws"

#define RECEIVE_CHUNK    16384   /* the bytes one receive asks for */
#define BODY_READ        65536   /* the bytes one read of a body asks for when the whole body is read */
#define FLUSH_AT         65536   /* a response's bytes kept before they are sent */
#define FILE_BLOCK       65536   /* a file's bytes read and sent at a time */
#define DRAIN_BYTES      65536   /* a refused request's bytes read and dropped, at most, before its connection closes */
#define DRAIN_TIME       1000    /* and the milliseconds that reading takes at most */
#define DISARMED         31536000000 /* a CancelAfter() that never fires in practice: a year, the timer kept off */

#endif

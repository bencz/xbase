/* xbws.ch - what the modules of the web server library share (docs/libraries.md#xbws): the bytes of the protocol
 * and the limits' defaults; the codes of its errors are the public http.ch's. */

#ifndef XBWS_CH
#define XBWS_CH

#define CRLF          ( Chr( 13 ) + Chr( 10 ) )
#define CRLF2         ( Chr( 13 ) + Chr( 10 ) + Chr( 13 ) + Chr( 10 ) )

#include "http.ch"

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

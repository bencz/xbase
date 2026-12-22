/* xbws.ch - what the modules of the web server library share (docs/libraries.md#xbws): the bytes of the protocol,
 * the limits' defaults and the codes of its errors. */

#ifndef XBWS_CH
#define XBWS_CH

#define CRLF          ( Chr( 13 ) + Chr( 10 ) )
#define CRLF2         ( Chr( 13 ) + Chr( 10 ) + Chr( 13 ) + Chr( 10 ) )

/* The error of a failed request is the subsystem HTTP's: on the server its subCode is the response's status (400 to
 * 599); HttpClient's own failures have the codes below 100. */
#define HTTP_SUBSYSTEM   "HTTP"
#define HTTP_ECONNECT    1  /* no connection to the host (the socket's error in the description) */
#define HTTP_ETIMEOUT    2  /* the client's Timeout passed */
#define HTTP_EPROTOCOL   3  /* the response is no HTTP/1.x the client reads */
#define HTTP_EREDIRECTS  4  /* more redirects than MaxRedirects */
#define HTTP_ECLOSED     5  /* the connection ended or failed before the response was whole */
#define HTTP_ESCHEME     6  /* a URL of a scheme without a stream for it (https before UseHttps) */
#define HTTP_ETOOLARGE   7  /* a response body past MaxResponseSize */
#define HTTP_EURL        8  /* a URL that is not one */
#define HTTP_EREQUEST    9  /* a request that cannot be sent: a method, field name or value HTTP does not allow */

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
#define DISARMED         31536000000 /* a CancelAfter() that never fires in practice: a year, the timer kept off */

#endif

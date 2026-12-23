/* http.ch - the codes of the xbws library's errors (libs/xbws, docs/libraries.md#httpclient).
 *
 * The error of a failed request is the subsystem HTTP's: on the server its subCode is the response's status (400 to
 * 599; 0 for a response the handler cannot write, answered 500); HttpClient's own failures have the codes below. */

#ifndef XB_HTTP_CH
#define XB_HTTP_CH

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

#endif

/* tls.ch - the codes of the tls library's TlsStream and contexts (libs/tls, docs/libraries.md#tls): their errors and
 * the protocol versions.
 *
 * A TlsStream's Error() is one of these, or, when its underlying stream failed, that stream's own code (socket.ch's
 * SOCKET_*, which a time limit, a closed stream and a cancellation give too): the TLS codes start at 101, apart. */

#ifndef XB_TLS_CH
#define XB_TLS_CH

#define TLS_OK               0
#define TLS_ELIBRARY         101 /* OpenSSL 3 cannot be loaded (ErrorText() says why) */
#define TLS_ECONTEXT         102 /* a context's certificate, key, CA file or folder, or option is wrong */
#define TLS_EHANDSHAKE       103 /* the handshake failed: no version or cipher in common, an alert of the peer's */
#define TLS_EUNTRUSTED       104 /* the peer's certificate chain leads to no trusted authority */
#define TLS_ENAME            105 /* the peer's certificate is not for the host name (or the address) asked for */
#define TLS_EEXPIRED         106 /* the peer's certificate has expired, or is not valid yet */
#define TLS_EALPN            107 /* no application protocol (ALPN) both sides have */
#define TLS_ETRUNCATED       108 /* the other side ended the stream without a close_notify: the data may be cut */
#define TLS_EPROTOCOL        109 /* an error of the protocol after the handshake (a record that does not decrypt) */
#define TLS_ESTATE           110 /* not allowed now: before the handshake, a second handshake, a send after a
                                    canceled one left a record incomplete */

/* The protocol versions (a context's "MINVERSION"; TLS 1.2 by default) */
#define TLS_VERSION_12       0x0303
#define TLS_VERSION_13       0x0304

#endif

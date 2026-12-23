// The OpenSSL functions libs/tls calls (docs/libraries.md#tls), through the FFI (docs/ffi.md): libssl of OpenSSL 3,
// else of OpenSSL 4 (the same functions), loaded at the first call from the files each system and its package managers
// keep it in. The values are the C headers' (ssl.h, tls1.h, x509_vfy.h, err.h, sslerr.h, prov_ssl.h); the functions are
// the exported ones the headers' macros call (SSL_set_tlsext_host_name is SSL_ctrl, SSL_CTX_set_min_proto_version
// SSL_CTX_ctrl, ...).
#ifndef OPENSSL_CH
#define OPENSSL_CH

// The files: OpenSSL's own names (Windows: libssl-<major>-x64.dll of its x64 builds, libssl-<major>-arm64.dll of its
// ARM64 build by Visual C++, libssl-<major>.dll of the others: 32-bit x86, MinGW's for ARM64; macOS:
// libssl.<major>.dylib), by full path on macOS (a leaf name is looked for in the current folder too); FreeBSD's own
// OpenSSL 3 is libssl.so.30 (FreeBSD 14) and libssl.so.35 (FreeBSD 15). libcrypto's functions: on Windows from its own
// DLL, its list in the same order as libssl's; elsewhere through libssl's handle (dlsym looks in the libraries a
// library needs too), so that both come from one installation.
#ifdef __PLATFORM__WINDOWS
   #ifdef __ARCH64BIT__
      #define TLS_SSL     LIBRARY "libssl-3-x64.dll", "libssl-3-arm64.dll", "libssl-3.dll", ;
                                  "libssl-4-x64.dll", "libssl-4-arm64.dll", "libssl-4.dll"
      #define TLS_CRYPTO  LIBRARY "libcrypto-3-x64.dll", "libcrypto-3-arm64.dll", "libcrypto-3.dll", ;
                                  "libcrypto-4-x64.dll", "libcrypto-4-arm64.dll", "libcrypto-4.dll"
   #else
      #define TLS_SSL     LIBRARY "libssl-3.dll", "libssl-4.dll"
      #define TLS_CRYPTO  LIBRARY "libcrypto-3.dll", "libcrypto-4.dll"
   #endif
   #define TLS_CRYPT32    LIBRARY "crypt32.dll"
#else
   #ifdef __PLATFORM__DARWIN
      #define TLS_SSL     LIBRARY "@executable_path/libssl.3.dylib", ;
                                  "/opt/homebrew/opt/openssl@3/lib/libssl.3.dylib", ;
                                  "/usr/local/opt/openssl@3/lib/libssl.3.dylib", ;
                                  "/opt/local/libexec/openssl3/lib/libssl.3.dylib", "/opt/local/lib/libssl.3.dylib", ;
                                  "@executable_path/libssl.4.dylib", ;
                                  "/opt/homebrew/opt/openssl@4/lib/libssl.4.dylib", ;
                                  "/usr/local/opt/openssl@4/lib/libssl.4.dylib"
   #else
      #define TLS_SSL     LIBRARY "libssl.so.3", "libssl.so.35", "libssl.so.30", "libssl.so.4"
   #endif
   #define TLS_CRYPTO     TLS_SSL
#endif

#define SSL_ERROR_NONE                     0
#define SSL_ERROR_WANT_READ                2
#define SSL_ERROR_ZERO_RETURN              6

#define SSL_VERIFY_PEER                    1

#define SSL_CTRL_SET_TLSEXT_SERVERNAME_CB  53
#define SSL_CTRL_SET_TLSEXT_HOSTNAME       55
#define SSL_CTRL_SET_MIN_PROTO_VERSION     123
#define SSL_CTRL_SET_MAX_PROTO_VERSION     124
#define TLSEXT_NAMETYPE_host_name          0
#define SSL_APP_DATA                       0   // the ex_data index SSL_set_app_data uses

#define SSL_KEY_UPDATE_NOT_REQUESTED       0
#define SSL_KEY_UPDATE_REQUESTED           1

#define SSL_OP_NO_RENEGOTIATION            0x40000000   // SSL_OP_BIT( 30 )
#define SSL_SENT_SHUTDOWN                  1

#define SSL_TLSEXT_ERR_OK                  0
#define SSL_TLSEXT_ERR_ALERT_FATAL         2
#define OPENSSL_NPN_NEGOTIATED             1

#define X509_V_OK                          0
#define X509_V_ERR_CERT_NOT_YET_VALID      9
#define X509_V_ERR_CERT_HAS_EXPIRED        10
#define X509_V_ERR_HOSTNAME_MISMATCH       62
#define X509_V_ERR_IP_ADDRESS_MISMATCH     64
#define X509_CHECK_FLAG_NO_PARTIAL_WILDCARDS 4

// An error's reason (err.h's ERR_GET_REASON, an inline function): a system error's code below the flag, else the low
// bits.
#define ERR_SYSTEM_FLAG                    0x80000000
#define ERR_SYSTEM_MASK                    0x7FFFFFFF
#define ERR_REASON_MASK                    0x7FFFFF
#define SSL_R_NO_APPLICATION_PROTOCOL      235
#define SSL_R_TLSV1_ALERT_NO_APPLICATION_PROTOCOL 1120

// The server's ALPN protocols as the select callback reads them (TlsServerContext: what the callback's last argument
// points at): their bytes in the wire format, a length byte before each name, in C memory of their size (TlsAlloc),
// which the structure keeps alive.
STRUCTURE TlsAlpnList
   nLen   AS UINT32
   pBytes AS POINTER
ENDSTRUCTURE

// SSL_CTX_alpn_select_cb_func, and the server name callback SSL_CTX_set_tlsext_servername_callback sets (tls1.h).
EXTERN C CALLBACK TlsAlpnSelect( pSsl AS POINTER, pOut AS POINTER, pOutLen AS POINTER, pIn AS POINTER, ;
                                 nIn AS UINT, oList AS POINTER TO TlsAlpnList ) AS INT
EXTERN C CALLBACK TlsServerName( pSsl AS POINTER, pAlert AS POINTER, pArg AS POINTER ) AS INT

EXTERN C FUNCTION TLS_client_method() AS POINTER TLS_SSL
EXTERN C FUNCTION TLS_server_method() AS POINTER TLS_SSL
EXTERN C FUNCTION SSL_CTX_new( pMethod AS POINTER ) AS POINTER OWNED BY SSL_CTX_free TLS_SSL
EXTERN C FUNCTION SSL_CTX_free( pCtx AS POINTER ) TLS_SSL
EXTERN C FUNCTION SSL_CTX_set_options( pCtx AS POINTER, nOptions AS UINT64 ) AS UINT64 TLS_SSL
EXTERN C FUNCTION SSL_CTX_ctrl( pCtx AS POINTER, nCmd AS INT, nArg AS LONG, pArg AS POINTER ) AS LONG TLS_SSL
EXTERN C FUNCTION SSL_CTX_callback_ctrl( pCtx AS POINTER, nCmd AS INT, bCallback AS TlsServerName ) AS LONG TLS_SSL
EXTERN C FUNCTION SSL_CTX_set_verify( pCtx AS POINTER, nMode AS INT, pCallback AS POINTER ) TLS_SSL
EXTERN C FUNCTION SSL_CTX_set_default_verify_paths( pCtx AS POINTER ) AS INT TLS_SSL
EXTERN C FUNCTION SSL_CTX_load_verify_locations( pCtx AS POINTER, cFile AS CSTRING, cDir AS CSTRING ) AS INT ;
   BLOCKING TLS_SSL
EXTERN C FUNCTION SSL_CTX_use_certificate_chain_file( pCtx AS POINTER, cFile AS CSTRING ) AS INT BLOCKING TLS_SSL
EXTERN C FUNCTION SSL_CTX_use_PrivateKey( pCtx AS POINTER, pKey AS POINTER ) AS INT TLS_SSL
EXTERN C FUNCTION SSL_CTX_check_private_key( pCtx AS POINTER ) AS INT TLS_SSL
EXTERN C FUNCTION SSL_CTX_set_alpn_protos( pCtx AS POINTER, cProtos AS CSTRING, nLen AS UINT ) AS INT TLS_SSL
EXTERN C FUNCTION SSL_CTX_set_alpn_select_cb( pCtx AS POINTER, bCallback AS TlsAlpnSelect, ;
                                              oList AS POINTER ) TLS_SSL
EXTERN C FUNCTION SSL_select_next_proto( pOut AS POINTER, pOutLen AS POINTER, pServer AS POINTER, nServer AS UINT, ;
                                         pClient AS POINTER, nClient AS UINT ) AS INT TLS_SSL
EXTERN C FUNCTION SSL_new( pCtx AS POINTER ) AS POINTER OWNED BY SSL_free TLS_SSL
EXTERN C FUNCTION SSL_free( pSsl AS POINTER ) TLS_SSL
EXTERN C FUNCTION SSL_set_bio( pSsl AS POINTER, pRead AS POINTER, pWrite AS POINTER ) TLS_SSL
EXTERN C FUNCTION SSL_set_connect_state( pSsl AS POINTER ) TLS_SSL
EXTERN C FUNCTION SSL_set_accept_state( pSsl AS POINTER ) TLS_SSL
EXTERN C FUNCTION SSL_do_handshake( pSsl AS POINTER ) AS INT TLS_SSL
EXTERN C FUNCTION SSL_read_ex( pSsl AS POINTER, @cBuffer AS BUFFER, nMax AS SIZE_T, @nRead AS SIZE_T ) AS INT TLS_SSL
EXTERN C FUNCTION SSL_write_ex( pSsl AS POINTER, cData AS CSTRING, nLen AS SIZE_T, @nWritten AS SIZE_T ) AS INT ;
   TLS_SSL
EXTERN C FUNCTION SSL_get_error( pSsl AS POINTER, nRc AS INT ) AS INT TLS_SSL
EXTERN C FUNCTION SSL_shutdown( pSsl AS POINTER ) AS INT TLS_SSL
EXTERN C FUNCTION SSL_get_shutdown( pSsl AS POINTER ) AS INT TLS_SSL
EXTERN C FUNCTION SSL_pending( pSsl AS POINTER ) AS INT TLS_SSL
EXTERN C FUNCTION SslSetHostName( pSsl AS POINTER, nCmd AS INT, nType AS LONG, cName AS CSTRING ) AS LONG ;
   TLS_SSL NAME "SSL_ctrl"
EXTERN C FUNCTION SSL_get0_param( pSsl AS POINTER ) AS POINTER TLS_SSL
EXTERN C FUNCTION SSL_get0_alpn_selected( pSsl AS POINTER, @pData AS POINTER, @nLen AS UINT ) TLS_SSL
EXTERN C FUNCTION SSL_get_verify_result( pSsl AS POINTER ) AS LONG TLS_SSL
EXTERN C FUNCTION SSL_get_servername( pSsl AS POINTER, nType AS INT ) AS CSTRING TLS_SSL
EXTERN C FUNCTION SSL_set_SSL_CTX( pSsl AS POINTER, pCtx AS POINTER ) AS POINTER TLS_SSL
EXTERN C FUNCTION SSL_get_version( pSsl AS POINTER ) AS CSTRING TLS_SSL
EXTERN C FUNCTION SSL_key_update( pSsl AS POINTER, nType AS INT ) AS INT TLS_SSL
// A number in the SSL object's ex_data slot (a void *, pointer-sized as UINTPTR), and back.
EXTERN C FUNCTION SSL_set_ex_data( pSsl AS POINTER, nIndex AS INT, nData AS UINTPTR ) AS INT TLS_SSL
EXTERN C FUNCTION SSL_get_ex_data( pSsl AS POINTER, nIndex AS INT ) AS UINTPTR TLS_SSL

EXTERN C FUNCTION BIO_s_mem() AS POINTER TLS_CRYPTO
EXTERN C FUNCTION BIO_new( pMethod AS POINTER ) AS POINTER TLS_CRYPTO
EXTERN C FUNCTION BIO_new_file( cFile AS CSTRING, cMode AS CSTRING ) AS POINTER OWNED BY BIO_free BLOCKING TLS_CRYPTO
EXTERN C FUNCTION BIO_free( pBio AS POINTER ) AS INT TLS_CRYPTO
EXTERN C FUNCTION BIO_write( pBio AS POINTER, cData AS CSTRING, nLen AS INT ) AS INT TLS_CRYPTO
EXTERN C FUNCTION BIO_read( pBio AS POINTER, @cBuffer AS BUFFER, nLen AS INT ) AS INT TLS_CRYPTO
EXTERN C FUNCTION BIO_ctrl_pending( pBio AS POINTER ) AS SIZE_T TLS_CRYPTO
EXTERN C FUNCTION PEM_read_bio_PrivateKey( pBio AS POINTER, pKey AS POINTER, pCallback AS POINTER, ;
                                           cPassword AS CSTRING ) AS POINTER OWNED BY EVP_PKEY_free TLS_CRYPTO
EXTERN C FUNCTION EVP_PKEY_free( pKey AS POINTER ) TLS_CRYPTO
EXTERN C FUNCTION ERR_get_error() AS ULONG TLS_CRYPTO
EXTERN C FUNCTION ERR_clear_error() TLS_CRYPTO
EXTERN C FUNCTION ERR_reason_error_string( nError AS ULONG ) AS CSTRING TLS_CRYPTO
EXTERN C FUNCTION X509_verify_cert_error_string( nError AS LONG ) AS CSTRING TLS_CRYPTO
EXTERN C FUNCTION X509_VERIFY_PARAM_set1_host( pParam AS POINTER, cName AS CSTRING, nLen AS SIZE_T ) AS INT TLS_CRYPTO
EXTERN C FUNCTION X509_VERIFY_PARAM_set1_ip_asc( pParam AS POINTER, cAddress AS CSTRING ) AS INT TLS_CRYPTO
EXTERN C FUNCTION X509_VERIFY_PARAM_set_hostflags( pParam AS POINTER, nFlags AS UINT ) TLS_CRYPTO

// The bytes C keeps at an address, copied into a string of their length, and a string's into C memory (the C
// library's memcpy); C memory of a size, freed with its owned pointer (malloc, free).
EXTERN C FUNCTION TlsCopy( @cTo AS BUFFER, pFrom AS POINTER, nLen AS SIZE_T ) AS POINTER NAME "memcpy"
EXTERN C FUNCTION TlsCopyIn( pTo AS POINTER, cFrom AS CSTRING, nLen AS SIZE_T ) AS POINTER NAME "memcpy"
EXTERN C FUNCTION TlsAlloc( nBytes AS SIZE_T ) AS POINTER OWNED BY TlsFree NAME "malloc"
EXTERN C FUNCTION TlsFree( pMemory AS POINTER ) NAME "free"

#ifdef __PLATFORM__WINDOWS
// The Windows certificate store's roots, the system's trust (wincrypt.h's CERT_CONTEXT, its first fields).
STRUCTURE TlsCertContext
   nEncoding AS UINT32
   pEncoded  AS POINTER
   nEncoded  AS UINT32
   pInfo     AS POINTER
   pStore    AS POINTER
ENDSTRUCTURE
EXTERN C FUNCTION CertOpenSystemStoreW( nProvider AS UINTPTR, cName AS WSTRING ) AS POINTER STDCALL TLS_CRYPT32
EXTERN C FUNCTION CertEnumCertificatesInStore( pStore AS POINTER, pPrevious AS POINTER ) ;
   AS POINTER TO TlsCertContext STDCALL TLS_CRYPT32
EXTERN C FUNCTION CertCloseStore( pStore AS POINTER, nFlags AS UINT32 ) AS BOOL STDCALL TLS_CRYPT32
EXTERN C FUNCTION SSL_CTX_get_cert_store( pCtx AS POINTER ) AS POINTER TLS_SSL
EXTERN C FUNCTION d2i_X509( pCert AS POINTER, @pIn AS POINTER, nLen AS LONG ) AS POINTER OWNED BY X509_free TLS_CRYPTO
EXTERN C FUNCTION X509_free( pCert AS POINTER ) TLS_CRYPTO
EXTERN C FUNCTION X509_STORE_add_cert( pStore AS POINTER, pCert AS POINTER ) AS INT TLS_CRYPTO
#endif

#endif

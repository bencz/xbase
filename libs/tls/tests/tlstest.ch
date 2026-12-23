// What the tls tests share. They need OpenSSL's library as the FFI finds it (docs/libraries.md#tls): without it, a
// test says so and ends at once, and the build's test runner counts it skipped (its output "TLS tests skipped").
#xcommand SKIP_WITHOUT_OPENSSL( <oContext> ) => ;
   IF <oContext>:Error() == TLS_ELIBRARY ; ? "TLS tests skipped:", <oContext>:ErrorText() ; QUIT ; ENDIF

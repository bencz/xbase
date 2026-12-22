/* A second library for the FFI tests (tests/ffi/calls.prg): one LIBRARY list's first file, which loads but has not
 * the function asked for, while the next file has it. */
#ifdef _WIN32
#define FO_API __declspec(dllexport)
#else
#define FO_API __attribute__((visibility("default")))
#endif

FO_API int fo_seven(void) { return 7; }

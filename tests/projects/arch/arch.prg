// What arch.xbprj gave for the target: a word for each qualified define that applied.
#ifdef ON_X86_64
#define W1 "x86_64 "
#else
#define W1 ""
#endif
#ifdef ON_X86
#define W2 "x86 "
#else
#define W2 ""
#endif
#ifdef ON_AARCH64
#define W3 "aarch64 "
#else
#define W3 ""
#endif
#ifdef ON_LINUX_AARCH64
#define W4 "linux.aarch64 "
#else
#define W4 ""
#endif
#ifdef ON_WINDOWS_AARCH64
#define W5 "windows.arm64 "
#else
#define W5 ""
#endif
#ifdef ON_PPC64
#define W6 "powerpc64 "
#else
#define W6 ""
#endif

PROCEDURE Main()
   ? "applied: " + W1 + W2 + W3 + W4 + W5 + W6 + "."
RETURN

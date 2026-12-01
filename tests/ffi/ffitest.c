/* The C functions the FFI tests call (tests/ffi, docs/ffi.md): a shared library the programs load at run time
 * (LIBRARY) and link (the linker resolves the symbol), each function checking one rule of the target's C convention
 * or one conversion. */
#ifndef _WIN32
#define _POSIX_C_SOURCE 200809L /* nanosleep */
#endif

#include <limits.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#include <windows.h>
#define FT_API __declspec(dllexport)
#else
#include <time.h>
#define FT_API __attribute__((visibility("default")))
#endif

#if defined(_WIN32) && defined(__i386__) || defined(_WIN32) && defined(_M_IX86)
#define FT_STDCALL __stdcall
#else
#define FT_STDCALL
#endif

/* Each integer comes back wider, as C extends it: the caller extended it as the convention asks (or the value is
 * wrong where the callee relies on that). */
FT_API int32_t ft_widen8(int8_t v) { return v; }
FT_API int32_t ft_widenu8(uint8_t v) { return v; }
FT_API int32_t ft_widen16(int16_t v) { return v; }
FT_API int32_t ft_widenu16(uint16_t v) { return v; }
FT_API int64_t ft_widen32(int32_t v) { return v; }
FT_API int64_t ft_widenu32(uint32_t v) { return v; }

/* Narrow results, which the caller extends itself. */
FT_API int8_t ft_neg8(void) { return -1; }
FT_API uint8_t ft_max8u(void) { return 255; }
FT_API int16_t ft_neg16(void) { return -2; }
FT_API uint16_t ft_max16u(void) { return 65535; }
FT_API int32_t ft_min32(void) { return INT32_MIN; }
FT_API uint32_t ft_max32u(void) { return UINT32_MAX; }
FT_API int64_t ft_min64(void) { return INT64_MIN; }
FT_API uint64_t ft_max64u(void) { return UINT64_MAX; }
FT_API uint64_t ft_echo64u(uint64_t v) { return v; }
FT_API long ft_long(long v) { return v - 1; }

/* C's unsigned types of 64 bits, or of the target's width (unsigned long: 32 bits on Windows and 32-bit targets;
 * size_t and uintptr_t: a pointer's), whose values are unsigned integers in xBase; their widths, to tell which. */
FT_API unsigned long long ft_ull_max(void) { return ULLONG_MAX; }
FT_API unsigned long ft_ul_max(void) { return ULONG_MAX; }
FT_API size_t ft_size_max(void) { return SIZE_MAX; }
FT_API uintptr_t ft_uptr_max(void) { return UINTPTR_MAX; }
FT_API int32_t ft_sizeof_long(void) { return (int32_t)sizeof(long); }
FT_API int32_t ft_sizeof_ptr(void) { return (int32_t)sizeof(void *); }
FT_API unsigned long long ft_ull_echo(unsigned long long v) { return v; }
FT_API unsigned long ft_ul_echo(unsigned long v) { return v; }
FT_API unsigned long long ft_ull_mul(unsigned long long a, unsigned long long b) { return a * b; }
FT_API void ft_ull_less(unsigned long long *p) { *p -= 1; }
FT_API size_t ft_size(size_t v) { return v * 2; }
FT_API int32_t ft_wraps(uint8_t a, int16_t b) { return a + b; }

FT_API float ft_halff(float v) { return v / 2; }
FT_API double ft_square(double v) { return v * v; }

/* More arguments than the registers of every convention hold: the rest go on the stack, mixed. */
FT_API double ft_mix(int32_t a, double b, float c, int64_t d, double e, int8_t f, double g, int32_t h, double i,
                     double j, double k, int16_t l, double m, double n, uint8_t o) {
  return a + b + c + (double)d + e + f + g + h + i + j + k + l + m + n + o;
}

FT_API int ft_not(int b) { return !b; }

/* Strings: their length (NULL: -1), a constant one, none, and one through a pointer. */
FT_API int64_t ft_len(const char *s) { return s ? (int64_t)strlen(s) : -1; }
FT_API const char *ft_greet(void) { return "hello"; }
FT_API const char *ft_none(void) { return NULL; }
FT_API void ft_word(const char **out) { *out = *out ? "replaced" : "word"; }

/* A buffer C writes into: each lower-case ASCII letter made upper-case. */
FT_API void ft_upper(char *buf) {
  for (; buf && *buf; ++buf)
    if (*buf >= 'a' && *buf <= 'z') *buf = (char)(*buf - 'a' + 'A');
}

/* UTF-16: the units of a string, and one with characters of two bytes, three bytes and four (a surrogate pair). */
FT_API int32_t ft_wlen(const uint16_t *w) {
  int32_t n = 0;
  while (w && w[n]) ++n;
  return n;
}
static const uint16_t wide[] = {'a', 0x00E7, 0x00E3, 'o', ' ', 0x20AC, ' ', 0xD834, 0xDD1E, 0};
FT_API const uint16_t *ft_wgreet(void) { return wide; }
FT_API const uint16_t *ft_wecho(const uint16_t *w) { return w; }
static const uint16_t lone[] = {0xD800, 'x', 0};
FT_API const uint16_t *ft_wlone(void) { return lone; }
static const uint16_t word[] = {'w', 0x00F6, 'r', 'd', 0};
FT_API void ft_wword(const uint16_t **w) { *w = *w ? *w : word; }

/* Memory C owns: text to read, a buffer to write. */
static char writable[] = "abc";
FT_API const char *ft_text(void) { return "text"; }
FT_API char *ft_writable(void) { return writable; }
FT_API const char *ft_echo(const char *s) { return s; }

/* Pointers: a block holding an int, freed by ft_release, which counts the blocks it freed. */
static int frees;
FT_API void *ft_alloc(int32_t value) {
  int32_t *p = malloc(sizeof *p);
  if (p) *p = value;
  return p;
}
FT_API void ft_release(void *p) {
  free(p);
  ++frees;
}
FT_API int32_t ft_frees(void) { return frees; }
FT_API int32_t ft_value(const void *p) { return p ? *(const int32_t *)p : -1; }
FT_API int32_t ft_open(int32_t value, void **out) {
  *out = ft_alloc(value);
  return *out ? 0 : 1;
}
FT_API int ft_is_null(const void *p) { return p == NULL; }
/* An `@` pointer C leaves as it was given (`keep`), or replaces with a new block. */
FT_API int32_t ft_reopen(int32_t keep, void **p) {
  if (!keep) *p = ft_alloc(keep);
  return 0;
}
/* Addresses of no memory, to show and compare. */
FT_API void *ft_address(int32_t n) { return (void *)(uintptr_t)(0x1230u + (uint32_t)n); }

/* Out parameters of each kind. */
FT_API void ft_divmod(int32_t a, int32_t b, int32_t *q, int32_t *r) {
  *q = a / b;
  *r = a % b;
}
FT_API void ft_twice(double *x) { *x *= 2; }
FT_API void ft_flip(int *b) { *b = !*b; }
FT_API void ft_count(uint8_t *n) { ++*n; }

/* 32-bit Windows' convention of its API (the callee takes its arguments off the stack); the C one elsewhere. */
FT_API int32_t FT_STDCALL ft_std(int32_t a, int32_t b) { return a - b; }

/* A call that waits (BLOCKING): the length of the string after `ms` milliseconds. */
FT_API int32_t ft_slow_len(const char *s, int32_t ms) {
#ifdef _WIN32
  Sleep((DWORD)ms);
#else
  struct timespec t = {ms / 1000, (long)(ms % 1000) * 1000000L};
  nanosleep(&t, NULL);
#endif
  return (int32_t)strlen(s);
}

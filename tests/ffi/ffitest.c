/* The C functions the FFI tests call (tests/ffi, docs/ffi.md): a shared library the programs load at run time
 * (LIBRARY) and link (the linker resolves the symbol), each function checking one rule of the target's C convention
 * or one conversion. */
#ifndef _WIN32
#define _POSIX_C_SOURCE 200809L /* nanosleep */
#endif

#include <limits.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#include <windows.h>
#define FT_API __declspec(dllexport)
#else
#include <pthread.h>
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

/* Structures (STRUCTURE, UNION, POINTER TO): a point, changed through its pointer; one made for the program, freed by
 * ft_release; three of them in a row; flags of C's bool and how many there are; a list's length. */
typedef struct ft_point {
  int32_t x, y;
} ft_point;
FT_API void ft_point_scale(ft_point *p, int32_t k) {
  p->x *= k;
  p->y *= k;
}
FT_API ft_point *ft_point_new(int32_t x, int32_t y) {
  ft_point *p = malloc(sizeof *p);
  if (p) {
    p->x = x;
    p->y = y;
  }
  return p;
}
static ft_point row[3] = {{1, 2}, {3, 4}, {5, 6}};
FT_API ft_point *ft_points(void) { return row; }
static const bool flags[5] = {false, true, false, true, true};
FT_API const bool *ft_flags(int32_t *n) {
  *n = 5;
  return flags;
}
FT_API bool ft_is_even(int32_t n) { return n % 2 == 0; }
FT_API int32_t ft_count_true(const bool *b, int32_t n) {
  int32_t c = 0;
  for (int32_t k = 0; k < n; ++k) c += b[k];
  return c;
}
typedef struct ft_node {
  int32_t value;
  struct ft_node *next;
} ft_node;
FT_API int32_t ft_list_sum(const ft_node *n) {
  int32_t sum = 0;
  for (; n; n = n->next) sum += n->value;
  return sum;
}

/* `@` pointers C leaves as they were, or moves: to the next structure or the one before, to the next node of a list,
 * two bytes on; a node made for the program (freed by ft_release), and nodes of C's own; bytes made for the program. */
FT_API void ft_point_keep(ft_point **pp) { (void)pp; }
FT_API void ft_point_next(ft_point **pp) { *pp += 1; }
FT_API void ft_point_prev(ft_point **pp) { *pp -= 1; }
FT_API void ft_node_advance(ft_node **pp) { *pp = (*pp)->next; }
FT_API void ft_bytes_skip(uint8_t **pp) { *pp += 2; }
FT_API ft_node *ft_node_new(int32_t value) {
  ft_node *n = calloc(1, sizeof *n);
  if (n) n->value = value;
  return n;
}
static ft_node nodes[2] = {{1, NULL}, {2, NULL}};
FT_API ft_node *ft_nodes(void) { return nodes; }
FT_API uint8_t *ft_bytes_new(void) {
  uint8_t *b = malloc(6);
  if (b) memcpy(b, "hello", 6);
  return b;
}

/* A copy of Linux's siginfo_t (pid_t, uid_t and clock_t as on Linux: int, unsigned int and long, so that it lays out
 * on every target the same way C does there): its size and its fields' offsets, which the program's STRUCTURE must
 * give too; it filled, and the sum of fields the program set. */
typedef union {
  int sival_int;
  void *sival_ptr;
} ft_sigval_t;
typedef struct {
  int si_signo;
  int si_errno;
  int si_code;
  int __pad0;
  union {
    int _pad[28];
    struct {
      int si_pid;
      unsigned int si_uid;
    } _kill;
    struct {
      int si_tid;
      int si_overrun;
      ft_sigval_t si_sigval;
    } _timer;
    struct {
      int si_pid;
      unsigned int si_uid;
      ft_sigval_t si_sigval;
    } _rt;
    struct {
      int si_pid;
      unsigned int si_uid;
      int si_status;
      long si_utime;
      long si_stime;
    } _sigchld;
    struct {
      void *si_addr;
      short int si_addr_lsb;
      union {
        struct {
          void *_lower;
          void *_upper;
        } _addr_bnd;
        uint32_t _pkey;
      } _bounds;
    } _sigfault;
    struct {
      long int si_band;
      int si_fd;
    } _sigpoll;
    struct {
      void *_call_addr;
      int _syscall;
      unsigned int _arch;
    } _sigsys;
  } _sifields;
} ft_siginfo;

FT_API int64_t ft_siginfo_size(void) { return (int64_t)sizeof(ft_siginfo); }

#define FT_OFFSET(path, member) {path, offsetof(ft_siginfo, member)}
static const struct {
  const char *path;
  size_t offset;
} offsets[] = {
  FT_OFFSET("SI_SIGNO", si_signo), FT_OFFSET("__PAD0", __pad0), FT_OFFSET("_SIFIELDS", _sifields),
  FT_OFFSET("_SIFIELDS._KILL.SI_UID", _sifields._kill.si_uid),
  FT_OFFSET("_SIFIELDS._TIMER.SI_SIGVAL", _sifields._timer.si_sigval),
  FT_OFFSET("_SIFIELDS._RT.SI_SIGVAL", _sifields._rt.si_sigval),
  FT_OFFSET("_SIFIELDS._SIGCHLD.SI_STATUS", _sifields._sigchld.si_status),
  FT_OFFSET("_SIFIELDS._SIGCHLD.SI_UTIME", _sifields._sigchld.si_utime),
  FT_OFFSET("_SIFIELDS._SIGCHLD.SI_STIME", _sifields._sigchld.si_stime),
  FT_OFFSET("_SIFIELDS._SIGFAULT.SI_ADDR_LSB", _sifields._sigfault.si_addr_lsb),
  FT_OFFSET("_SIFIELDS._SIGFAULT._BOUNDS", _sifields._sigfault._bounds),
  FT_OFFSET("_SIFIELDS._SIGFAULT._BOUNDS._ADDR_BND._UPPER", _sifields._sigfault._bounds._addr_bnd._upper),
  FT_OFFSET("_SIFIELDS._SIGFAULT._BOUNDS._PKEY", _sifields._sigfault._bounds._pkey),
  FT_OFFSET("_SIFIELDS._SIGPOLL.SI_FD", _sifields._sigpoll.si_fd),
  FT_OFFSET("_SIFIELDS._SIGSYS._ARCH", _sifields._sigsys._arch)};
FT_API int32_t ft_siginfo_fields(void) { return (int32_t)(sizeof offsets / sizeof offsets[0]); }
FT_API const char *ft_siginfo_path(int32_t k) { return offsets[k].path; }
FT_API int64_t ft_siginfo_offset(int32_t k) { return (int64_t)offsets[k].offset; }

FT_API void ft_siginfo_fill(ft_siginfo *s) {
  memset(s, 0, sizeof *s);
  s->si_signo = 11;
  s->si_code = 2;
  s->_sifields._sigfault.si_addr = (void *)(uintptr_t)0x1234;
  s->_sifields._sigfault.si_addr_lsb = 3;
  s->_sifields._sigfault._bounds._addr_bnd._upper = (void *)(uintptr_t)0x5678;
}
FT_API int64_t ft_siginfo_sum(const ft_siginfo *s) {
  return s->si_signo + s->si_code + s->_sifields._sigchld.si_status + s->_sifields._sigchld.si_stime;
}

/* Structures by value, of every kind a convention tells apart (bytes, floats alone, doubles, mixed, 12, 24 and 3
 * bytes): each comes back changed, so that both ways are checked; after the registers ran out; among other
 * arguments; STDCALL. */
typedef struct { uint8_t r, g, b, a; } ft_c4;
typedef struct { float x, y; } ft_f2;
typedef struct { float x, y, w, h; } ft_f4;
typedef struct { double x, y; } ft_d2;
typedef struct { int32_t a; float b; } ft_if;
typedef struct { int64_t a; double b; } ft_ld;
typedef struct { int32_t a, b, c; } ft_i3;
typedef struct { int64_t a, b, c; } ft_l3;
typedef struct { uint8_t a, b, c; } ft_b3;
FT_API ft_c4 ft_c4_next(ft_c4 v) { v.r += 1; v.a += 2; return v; }
FT_API ft_f2 ft_f2_next(ft_f2 v) { v.x *= 2; v.y += 0.5f; return v; }
FT_API ft_f4 ft_f4_next(ft_f4 v) { v.w += v.x; v.h += v.y; return v; }
FT_API ft_d2 ft_d2_next(ft_d2 v) { v.x += v.y; return v; }
FT_API ft_if ft_if_next(ft_if v) { v.a += 1; v.b *= 3; return v; }
FT_API ft_ld ft_ld_next(ft_ld v) { v.a -= 1; v.b /= 2; return v; }
FT_API ft_i3 ft_i3_next(ft_i3 v) { v.c = v.a + v.b; return v; }
FT_API ft_l3 ft_l3_next(ft_l3 v) { v.c = v.a * v.b; return v; }
FT_API ft_b3 ft_b3_next(ft_b3 v) { v.b = (uint8_t)(v.a + v.c); return v; }
FT_API ft_ld ft_ld_late(int64_t a, int64_t b, int64_t c, int64_t d, int64_t e, int64_t f, ft_ld v) {
  v.a += a + b + c + d + e + f;
  return v;
}
FT_API ft_d2 ft_d2_late(double a, double b, double c, double d, double e, double f, double g, double h, ft_d2 v) {
  v.x += a + b + c + d + e + f + g + h;
  return v;
}
FT_API double ft_mixed(int32_t k, ft_c4 c, float f, ft_f2 p, ft_l3 l, ft_i3 i) {
  return (double)(k + c.r + c.g + c.b + c.a) + f + p.x + p.y + (double)(l.a + l.b + l.c) + i.a + i.b + i.c;
}
/* A FLOAT or a DOUBLE alone (some conventions pass and return it as the scalar: x87's ST0, PowerPC's floating-point
 * registers), and a record of 72 bytes (larger than PowerPC 64 passes in registers). */
typedef struct { float x; } ft_f1;
typedef struct { double x; } ft_d1;
typedef struct { int64_t a[9]; } ft_big;
FT_API ft_f1 ft_f1_next(ft_f1 v) { v.x *= 4; return v; }
FT_API ft_d1 ft_d1_next(ft_d1 v) { v.x -= 0.25; return v; }
FT_API ft_big ft_big_next(ft_big v) {
  for (int k = 1; k < 9; ++k) v.a[k] += v.a[k - 1];
  return v;
}
FT_API ft_i3 FT_STDCALL ft_i3_std(ft_i3 v, int32_t y) {
  v.a += y;
  return v;
}

/* Callbacks (EXTERN C CALLBACK): one called at once (the sum of its results), the C library's qsort with one, one kept
 * and called later (on this thread, on one C starts, by an owner releasing a resource), one of many C types, of narrow
 * integers, of STDCALL, one returning a pointer, one in a structure and in a structure's C array. */
typedef int32_t (*ft_int_fn)(int32_t);
FT_API int32_t ft_apply(ft_int_fn f, int32_t x) { return f ? f(x) : -1; }
FT_API int32_t ft_apply_sum(ft_int_fn f, int32_t n) {
  int32_t sum = 0;
  for (int32_t k = 1; k <= n; ++k) sum += f(k);
  return sum;
}
FT_API void ft_sort(int32_t *a, int32_t n, int (*cmp)(const void *, const void *)) {
  qsort(a, (size_t)n, sizeof *a, cmp);
}
static ft_int_fn kept;
FT_API void ft_keep(ft_int_fn f) { kept = f; }
FT_API int32_t ft_fire(int32_t x) { return kept ? kept(x) : -1; }

/* The kept callback called on a thread of its own, once, or twice (with x and x + 1: the first result * 1000 + the
 * second's). */
typedef struct ft_fire_job {
  int32_t x, result, twice;
} ft_fire_job;
static void ft_fire_job_run(ft_fire_job *job) {
  job->result = ft_fire(job->x);
  if (job->twice) job->result = job->result * 1000 + ft_fire(job->x + 1);
}
#ifdef _WIN32
static DWORD WINAPI ft_fire_run(LPVOID p) {
  ft_fire_job_run(p);
  return 0;
}
static int32_t ft_fire_on_thread(int32_t x, int32_t twice) {
  ft_fire_job job = {x, 0, twice};
  HANDLE h = CreateThread(NULL, 0, ft_fire_run, &job, 0, NULL);
  if (!h) return -2;
  WaitForSingleObject(h, INFINITE);
  CloseHandle(h);
  return job.result;
}
#else
static void *ft_fire_run(void *p) {
  ft_fire_job_run(p);
  return NULL;
}
static int32_t ft_fire_on_thread(int32_t x, int32_t twice) {
  ft_fire_job job = {x, 0, twice};
  pthread_t t;
  if (pthread_create(&t, NULL, ft_fire_run, &job) != 0) return -2;
  pthread_join(t, NULL);
  return job.result;
}
#endif
FT_API int32_t ft_fire_thread(int32_t x) { return ft_fire_on_thread(x, 0); }
FT_API int32_t ft_fire_thread_twice(int32_t x) { return ft_fire_on_thread(x, 1); }

FT_API double ft_mix_call(double (*f)(double, float, bool, const char *, const ft_point *)) {
  ft_point p = {3, 4};
  return f(1.5, 0.25f, true, "hello", &p);
}
FT_API int32_t ft_narrow_call(int16_t (*f)(int8_t, uint16_t)) { return f(-5, 60000); }
FT_API int32_t ft_apply_std(int32_t(FT_STDCALL *f)(int32_t, int32_t)) { return f(10, 3); }
typedef struct ft_ops {
  ft_int_fn apply;
  int32_t bias;
} ft_ops;
FT_API int32_t ft_ops_run(const ft_ops *o, int32_t x) { return o->apply(x) + o->bias; }
typedef struct ft_fns {
  ft_int_fn f[2];
  int32_t bias;
} ft_fns;
FT_API int32_t ft_fns_size(void) { return (int32_t)sizeof(ft_fns); }
FT_API int32_t ft_fns_run(const ft_fns *o, int32_t k, int32_t x) { return o->f[k](x) + o->bias; }
FT_API int32_t ft_nth(ft_int_fn *fns, int32_t k, int32_t x) { return fns[k](x); }
static int32_t freed;
FT_API void *ft_res_new(void) { return malloc(1); }
FT_API void ft_res_free(void *p) {
  freed = kept ? kept(-7) : -1;
  free(p);
}
FT_API int32_t ft_res_freed(void) { return freed; }
FT_API int32_t ft_pick(const ft_point *(*f)(const ft_point *, const ft_point *)) {
  ft_point a = {1, 2}, b = {3, 4};
  const ft_point *p = f(&a, &b);
  return p ? p->x * 10 + p->y : -1;
}

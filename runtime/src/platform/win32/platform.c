#define _CRT_RAND_S /* rand_s, from the system's source of randomness */
/* The oldest Windows whose functions the runtime calls: 8 (GetCurrentThreadStackLimits, GetActiveProcessorCount), not
   the version a toolchain assumes (llvm-mingw's headers: 7). */
#undef _WIN32_WINNT
#define _WIN32_WINNT 0x0602
#include "platform/os.h"

#include "platform/atomic.h"
#include "platform/utf16.h"

#include <fcntl.h>
#include <io.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <windows.h>

#include <psapi.h>
#include <shellapi.h>
#include <winspool.h> /* the spooler's types; its functions are loaded (load_spooler) */

/* Program output is byte-exact on every platform: no CRLF translation. A library loaded by name alone (the FFI's
 * LIBRARY, xb_platform_library_open) is never taken from the current folder, which anyone may fill: an empty DLL
 * directory removes it from the search, leaving the program's folder, the system's and PATH. */
void xb_platform_init(void) {
  _setmode(_fileno(stdout), _O_BINARY);
  _setmode(_fileno(stderr), _O_BINARY);
  SetDllDirectoryW(L"");
}

size_t xb_platform_entropy(void *buf, size_t n) {
  unsigned char *out = buf;
  for (size_t i = 0; i < n; ++i) {
    unsigned int r;
    if (rand_s(&r) != 0) return i;
    out[i] = (unsigned char)r;
  }
  return n;
}

/* The counter's frequency is fixed at boot (asked each time, which costs a read of memory the system shares); whole
 * seconds and the remainder are scaled apart, so the product cannot overflow. */
int64_t xb_platform_monotonic_ns(void) {
  LARGE_INTEGER now, frequency;
  QueryPerformanceFrequency(&frequency);
  QueryPerformanceCounter(&now);
  int64_t ticks = now.QuadPart, hz = frequency.QuadPart;
  return ticks / hz * XB_NS_PER_SEC + ticks % hz * XB_NS_PER_SEC / hz;
}

/* The low limit is the reservation's start, its guard pages included: the stack error's reserve lies above them. */
int xb_platform_stack_bounds(const char **low, const char **high) {
  ULONG_PTR from = 0, to = 0;
  GetCurrentThreadStackLimits(&from, &to);
  *low = from ? (const char *)from : NULL;
  *high = to ? (const char *)to : NULL;
  return from && to;
}

unsigned xb_platform_cpu_count(void) {
  DWORD n = GetActiveProcessorCount(ALL_PROCESSOR_GROUPS);
  return n ? (unsigned)n : 1u;
}

size_t xb_platform_page_size(void) {
  SYSTEM_INFO info;
  GetSystemInfo(&info);
  return info.dwPageSize;
}

/* A reservation of `size` + `align` bytes finds an aligned address; it is given back and the aligned range reserved
 * and committed there (another thread may take that range meanwhile: then the search starts again). */
void *xb_platform_pages_map(size_t size, size_t align) {
  if (size > SIZE_MAX - align) return NULL;
  for (int tries = 0; tries < 64; ++tries) {
    char *raw = VirtualAlloc(NULL, size + align, MEM_RESERVE, PAGE_NOACCESS);
    if (!raw) return NULL;
    char *p = (char *)(((uintptr_t)raw + align - 1) & ~(uintptr_t)(align - 1));
    VirtualFree(raw, 0, MEM_RELEASE);
    void *got = VirtualAlloc(p, size, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE);
    if (got) return got;
  }
  return NULL;
}

void xb_platform_pages_unmap(void *p, size_t size) {
  (void)size;
  VirtualFree(p, 0, MEM_RELEASE);
}

void xb_platform_pages_decommit(void *p, size_t size) { VirtualFree(p, size, MEM_DECOMMIT); }

/* A thread's stack grows through its guard page: touched, the system commits the page below it as the next guard and
 * moves the thread's stack limit (NT_TIB.StackLimit) down. The pages given back leave the stack as one that never grew
 * below `to`: the page just below it (committed: the stack went deeper) becomes the guard page, the pages under it are
 * decommitted, and the limit is `to`. A guard page that cannot be made leaves the stack as it was. */
void xb_platform_stack_give_back(const char *from, const char *to) {
  size_t page = xb_platform_page_size();
  if ((size_t)(to - from) <= page) return;
  char *guard = (char *)(uintptr_t)to - page;
  DWORD before;
  if (!VirtualProtect(guard, page, PAGE_READWRITE | PAGE_GUARD, &before)) return;
  VirtualFree((void *)(uintptr_t)from, (size_t)(guard - from), MEM_DECOMMIT);
  ((NT_TIB *)NtCurrentTeb())->StackLimit = (void *)(uintptr_t)to;
}

/* Whole pages: the range rounded out to the pages it touches. */
int xb_platform_pages_recommit(void *p, size_t size) {
  uintptr_t page = xb_platform_page_size(), from = (uintptr_t)p & ~(page - 1);
  uintptr_t to = ((uintptr_t)p + size + page - 1) & ~(page - 1);
  return VirtualAlloc((void *)from, to - from, MEM_COMMIT, PAGE_READWRITE) != NULL;
}

size_t xb_platform_resident_bytes(void) {
  PROCESS_MEMORY_COUNTERS counters;
  if (!K32GetProcessMemoryInfo(GetCurrentProcess(), &counters, sizeof counters)) return 0;
  return counters.WorkingSetSize;
}

uint64_t xb_platform_memory_free(void) {
  MEMORYSTATUSEX status;
  status.dwLength = sizeof status;
  return GlobalMemoryStatusEx(&status) ? status.ullAvailPhys : 0;
}

/* The version Windows is (RtlGetVersion: GetVersionEx tells the version the program was marked for). */
typedef LONG(WINAPI *rtl_get_version)(OSVERSIONINFOW *);

void xb_platform_os_name(char *buf, size_t n) {
  OSVERSIONINFOW v;
  memset(&v, 0, sizeof v);
  v.dwOSVersionInfoSize = sizeof v;
  HMODULE ntdll = GetModuleHandleW(L"ntdll.dll");
  rtl_get_version get = ntdll ? (rtl_get_version)(void (*)(void))GetProcAddress(ntdll, "RtlGetVersion") : NULL;
  if (get && get(&v) == 0)
    snprintf(buf, n, "Windows %lu.%lu.%lu", (unsigned long)v.dwMajorVersion, (unsigned long)v.dwMinorVersion,
             (unsigned long)v.dwBuildNumber);
  else
    snprintf(buf, n, "Windows");
}

size_t xb_platform_address_space(void) {
  MEMORYSTATUSEX status;
  status.dwLength = sizeof status;
  if (!GlobalMemoryStatusEx(&status) || status.ullTotalVirtual > SIZE_MAX) return SIZE_MAX;
  return (size_t)status.ullTotalVirtual;
}

struct xb_thread_impl {
  HANDLE thread;
  void (*fn)(void *);
  void *arg;
  LONG holders; /* the thread and its starter; when it was detached, the last of them to let go frees it */
};

static DWORD WINAPI run_thread(LPVOID p) {
  xb_thread t = p;
  t->fn(t->arg);
  if (InterlockedDecrement(&t->holders) == 0) free(t); /* detached already */
  return 0;
}

int xb_thread_start(xb_thread *t, size_t stack_size, void (*fn)(void *), void *arg) {
  *t = malloc(sizeof **t);
  if (!*t) return 0;
  (*t)->fn = fn;
  (*t)->arg = arg;
  (*t)->holders = 2;
  (*t)->thread = CreateThread(NULL, stack_size, run_thread, *t, stack_size ? STACK_SIZE_PARAM_IS_A_RESERVATION : 0,
                              NULL);
  if ((*t)->thread) return 1;
  free(*t);
  *t = NULL;
  return 0;
}

void xb_thread_join(xb_thread t) {
  WaitForSingleObject(t->thread, INFINITE);
  CloseHandle(t->thread);
  free(t);
}

/* The handles of the threads detached (xb_platform_threads_wait), under their lock: those that ended are closed when
 * the list is full, so a program that starts threads again and again keeps few. */
static SRWLOCK detachedLock = SRWLOCK_INIT;
static HANDLE *detached;
static size_t detachedLen, detachedCap;
/* How long the program's end waits for the threads still finishing (they have run their last code of the runtime's,
 * so they end at once: the limit keeps a system that stalls one from holding the process). */
#define THREADS_END_WAIT_MS 5000u

void xb_thread_detach(xb_thread t) {
  HANDLE h = t->thread;
  AcquireSRWLockExclusive(&detachedLock);
  if (detachedLen == detachedCap) { /* the ended ones closed, then room made if still full */
    size_t kept = 0;
    for (size_t i = 0; i < detachedLen; ++i) {
      if (WaitForSingleObject(detached[i], 0) == WAIT_OBJECT_0) CloseHandle(detached[i]);
      else detached[kept++] = detached[i];
    }
    detachedLen = kept;
  }
  if (detachedLen == detachedCap) {
    size_t cap = detachedCap ? detachedCap * 2 : 64;
    HANDLE *grown = realloc(detached, cap * sizeof *grown);
    if (grown) {
      detached = grown;
      detachedCap = cap;
    }
  }
  if (detachedLen < detachedCap) {
    detached[detachedLen++] = h;
    h = NULL;
  }
  ReleaseSRWLockExclusive(&detachedLock);
  if (h) CloseHandle(h); /* no memory to keep it: not waited for */
  if (InterlockedDecrement(&t->holders) == 0) free(t); /* it has ended */
}

void xb_platform_threads_wait(void) {
  AcquireSRWLockExclusive(&detachedLock);
  for (size_t i = 0; i < detachedLen; i += MAXIMUM_WAIT_OBJECTS) {
    size_t n = detachedLen - i < MAXIMUM_WAIT_OBJECTS ? detachedLen - i : MAXIMUM_WAIT_OBJECTS;
    WaitForMultipleObjects((DWORD)n, detached + i, TRUE, THREADS_END_WAIT_MS);
  }
  for (size_t i = 0; i < detachedLen; ++i) CloseHandle(detached[i]);
  detachedLen = 0;
  ReleaseSRWLockExclusive(&detachedLock);
}

void xb_thread_yield(void) { SwitchToThread(); }

/* A fiber-local slot, which holds the thread's value with its `done` (a pair: the slot's callback, of the system's
 * convention, gets only what the slot holds), and calls it when the thread ends. */
struct xb_thread_value_impl {
  DWORD index;
  void (*done)(void *value);
};
typedef struct thread_value_pair {
  void (*done)(void *value);
  void *value;
} thread_value_pair;

static VOID NTAPI thread_value_done(PVOID p) {
  thread_value_pair *pair = p;
  if (!pair) return;
  pair->done(pair->value);
  free(pair);
}

int xb_thread_value_new(xb_thread_value *v, void (*done)(void *value)) {
  *v = malloc(sizeof **v);
  if (*v) {
    (*v)->done = done;
    (*v)->index = FlsAlloc(thread_value_done);
    if ((*v)->index != FLS_OUT_OF_INDEXES) return 1;
  }
  free(*v);
  *v = NULL;
  return 0;
}

void xb_thread_value_set(xb_thread_value v, void *value) {
  thread_value_pair *pair = FlsGetValue(v->index);
  if (!value) {
    free(pair);
    FlsSetValue(v->index, NULL);
    return;
  }
  if (!pair) {
    pair = malloc(sizeof *pair);
    if (!pair) return;
    FlsSetValue(v->index, pair);
  }
  pair->done = v->done;
  pair->value = value;
}

struct xb_mutex_impl {
  SRWLOCK lock;
};

int xb_mutex_init(xb_mutex *m) {
  *m = malloc(sizeof **m);
  if (!*m) return 0;
  InitializeSRWLock(&(*m)->lock);
  return 1;
}

void xb_mutex_destroy(xb_mutex *m) { free(*m); }
void xb_mutex_lock(xb_mutex *m) { AcquireSRWLockExclusive(&(*m)->lock); }
int xb_mutex_trylock(xb_mutex *m) { return TryAcquireSRWLockExclusive(&(*m)->lock) != 0; }
void xb_mutex_unlock(xb_mutex *m) { ReleaseSRWLockExclusive(&(*m)->lock); }

struct xb_cond_impl {
  CONDITION_VARIABLE c;
};

int xb_cond_init(xb_cond *c) {
  *c = malloc(sizeof **c);
  if (!*c) return 0;
  InitializeConditionVariable(&(*c)->c);
  return 1;
}

void xb_cond_destroy(xb_cond *c) { free(*c); }
void xb_cond_wait(xb_cond *c, xb_mutex *m) { SleepConditionVariableSRW(&(*c)->c, &(*m)->lock, INFINITE, 0); }

/* The system waits in whole milliseconds, rounded up so that the wait is never shorter than asked, and for less than
 * INFINITE: a longer wait, cut to INFINITE - 1, that ends is no timeout (the waiter tests its condition, and waits
 * again). */
static DWORD wait_ms(int64_t ns) {
  if (ns > XB_WAIT_NS_MAX) ns = XB_WAIT_NS_MAX;
  int64_t ms = ns <= 0 ? 0 : (ns + XB_NS_PER_MS - 1) / XB_NS_PER_MS;
  return ms >= INFINITE ? INFINITE - 1 : (DWORD)ms;
}

int xb_cond_wait_ns(xb_cond *c, xb_mutex *m, int64_t ns) {
  DWORD ms = wait_ms(ns);
  return SleepConditionVariableSRW(&(*c)->c, &(*m)->lock, ms, 0) || ms == INFINITE - 1 ||
         GetLastError() != ERROR_TIMEOUT;
}

void xb_cond_signal(xb_cond *c) { WakeConditionVariable(&(*c)->c); }
void xb_cond_broadcast(xb_cond *c) { WakeAllConditionVariable(&(*c)->c); }

struct xb_rwlock_impl {
  SRWLOCK lock;
};

int xb_rwlock_init(xb_rwlock *l) {
  *l = malloc(sizeof **l);
  if (!*l) return 0;
  InitializeSRWLock(&(*l)->lock);
  return 1;
}

void xb_rwlock_destroy(xb_rwlock *l) { free(*l); }
void xb_rwlock_read_lock(xb_rwlock *l) { AcquireSRWLockShared(&(*l)->lock); }
void xb_rwlock_read_unlock(xb_rwlock *l) { ReleaseSRWLockShared(&(*l)->lock); }
void xb_rwlock_write_lock(xb_rwlock *l) { AcquireSRWLockExclusive(&(*l)->lock); }
void xb_rwlock_write_unlock(xb_rwlock *l) { ReleaseSRWLockExclusive(&(*l)->lock); }

void xb_platform_local_time(int *hour, int *minute, int *second, int *msec) {
  SYSTEMTIME st;
  GetLocalTime(&st);
  *hour = st.wHour;
  *minute = st.wMinute;
  *second = st.wSecond;
  *msec = st.wMilliseconds;
}

void xb_platform_local_date(int *year, int *month, int *day) {
  time_t now = time(NULL);
  struct tm tm;
  localtime_s(&tm, &now);
  *year = tm.tm_year + 1900;
  *month = tm.tm_mon + 1;
  *day = tm.tm_mday;
}

/* main() receives the arguments in the ANSI code page; the wide command line
 * converted to UTF-8 keeps every character. On failure, main()'s array. */
char **xb_platform_args(int argc, char **argv, int *count) {
  int n = 0;
  LPWSTR *wide = CommandLineToArgvW(GetCommandLineW(), &n);
  char **out = wide ? calloc((size_t)n + 1, sizeof *out) : NULL;
  for (int i = 0; out && i < n; ++i) {
    int len = WideCharToMultiByte(CP_UTF8, 0, wide[i], -1, NULL, 0, NULL, NULL);
    out[i] = len > 0 ? malloc((size_t)len) : NULL;
    if (!out[i] || WideCharToMultiByte(CP_UTF8, 0, wide[i], -1, out[i], len, NULL, NULL) != len) out = NULL;
  }
  if (wide) LocalFree(wide);
  if (!out) {
    *count = argc;
    return argv;
  }
  *count = n;
  return out;
}

int xb_platform_path_separator(char c) { return c == '/' || c == '\\' || c == ':'; }

char xb_platform_dir_separator(void) { return '\\'; }

const char *xb_platform_eol(void) { return "\r\n"; }

void xb_platform_with_registers(void (*fn)(void *), void *arg) {
  CONTEXT registers; /* in this frame, which the scan from inside fn covers */
  volatile int returned = 0;
  RtlCaptureContext(&registers);
  fn(arg);
  returned = 1; /* a store after the call: fn(arg) is no tail call, which would free the frame first */
  (void)returned;
}

/* The UTF-8 path as UTF-16 (malloc'ed), or NULL with the error code. */
static wchar_t *wide_path(const char *path, int32_t *err) {
  int n = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path, -1, NULL, 0);
  if (n <= 0) { /* not UTF-8 */
    *err = ERROR_INVALID_NAME;
    return NULL;
  }
  wchar_t *w = malloc((size_t)n * sizeof *w);
  if (!w) {
    *err = ERROR_NOT_ENOUGH_MEMORY;
    return NULL;
  }
  MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path, -1, w, n);
  return w;
}

/* UTF-16 as UTF-8 (malloc'ed), or NULL. */
static char *utf8_of(const wchar_t *w) {
  int n = WideCharToMultiByte(CP_UTF8, 0, w, -1, NULL, 0, NULL, NULL);
  char *out = n > 0 ? malloc((size_t)n) : NULL;
  if (out && WideCharToMultiByte(CP_UTF8, 0, w, -1, out, n, NULL, NULL) != n) {
    free(out);
    out = NULL;
  }
  return out;
}

/* The codes the platform layer gives the same on every system (platform.h). */
static int32_t common_code(DWORD code) {
  if (code == ERROR_NEGATIVE_SEEK) return 25;
  if (code == ERROR_ALREADY_EXISTS) return 5;
  return (int32_t)code;
}

static int open_as(const char *path, DWORD access, DWORD share, DWORD disposition, DWORD attrs, xb_file *f,
                   int32_t *err) {
  wchar_t *w = wide_path(path, err);
  if (!w) return 0;
  HANDLE h = CreateFileW(w, access, share, NULL, disposition, attrs, NULL);
  DWORD code = GetLastError();
  free(w);
  if (h == INVALID_HANDLE_VALUE) {
    *err = common_code(code);
    return 0;
  }
  *f = (xb_file)h;
  return 1;
}

/* The share mode of an FOpen() mode's sharing. */
static DWORD share_of(int32_t mode) {
  switch (mode & (FO_EXCLUSIVE | FO_DENYWRITE | FO_DENYREAD | FO_DENYNONE)) {
  case FO_EXCLUSIVE: return 0;
  case FO_DENYWRITE: return FILE_SHARE_READ;
  case FO_DENYREAD: return FILE_SHARE_WRITE;
  default: return FILE_SHARE_READ | FILE_SHARE_WRITE; /* compatibility mode and deny none */
  }
}

int xb_os_file_open(const char *path, int32_t mode, xb_file *f, int32_t *err) {
  static const DWORD access[] = {GENERIC_READ, GENERIC_WRITE, GENERIC_READ | GENERIC_WRITE};
  return open_as(path, access[mode & (FO_WRITE | FO_READWRITE)], share_of(mode), OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL,
                 f, err);
}

/* CreateFileW's flags for a file that is only read: a named pipe's server may not act as the program (it learns who
 * it is, no more). */
#define READ_ONLY_FLAGS (FILE_ATTRIBUTE_NORMAL | SECURITY_SQOS_PRESENT | SECURITY_IDENTIFICATION)

/* The handle kept when it is a file on a disk, not a directory, with one name unless `linked`; closed otherwise. */
static int regular_handle(HANDLE h, int linked, xb_file *f, int32_t *err) {
  BY_HANDLE_FILE_INFORMATION info;
  int ok = GetFileType(h) == FILE_TYPE_DISK && GetFileInformationByHandle(h, &info) &&
           !(info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) && (linked || info.nNumberOfLinks == 1);
  if (!ok) {
    CloseHandle(h);
    *err = XB_FERR_ACCESS;
    return 0;
  }
  *f = (xb_file)h;
  return 1;
}

/* The path the system reached for a handle, its links, junctions and short names resolved (malloc'ed), or NULL with
 * the error in `*err`. */
static wchar_t *final_path(HANDLE h, int32_t *err) {
  DWORD n = GetFinalPathNameByHandleW(h, NULL, 0, FILE_NAME_NORMALIZED | VOLUME_NAME_DOS);
  wchar_t *w = n ? malloc((size_t)n * sizeof *w) : NULL;
  if (!n) *err = common_code(GetLastError());
  else if (!w) *err = XB_FERR_MEMORY;
  else if (GetFinalPathNameByHandleW(h, w, n, FILE_NAME_NORMALIZED | VOLUME_NAME_DOS) >= n) {
    *err = XB_FERR_FAILURE;
    free(w);
    w = NULL;
  }
  return w;
}

/* The file at `whole` opened for reading, its last name not followed when it is a name surrogate (a reparse point
 * that stands for another name: a symbolic link, a junction, dangling or not), which is refused (5) as POSIX refuses
 * a link; another reparse point (OneDrive's placeholders, deduplicated or WIM files: the file's own data) is opened
 * again through it. INVALID_HANDLE_VALUE with the error in `*err` otherwise. */
static HANDLE open_last_name(const wchar_t *whole, int32_t *err) {
  const DWORD share = FILE_SHARE_READ | FILE_SHARE_WRITE;
  const DWORD lastNameKept = READ_ONLY_FLAGS | FILE_FLAG_OPEN_REPARSE_POINT;
  HANDLE h = CreateFileW(whole, GENERIC_READ, share, NULL, OPEN_EXISTING, lastNameKept, NULL);
  *err = common_code(GetLastError());
  FILE_ATTRIBUTE_TAG_INFO tag;
  if (h == INVALID_HANDLE_VALUE || !GetFileInformationByHandleEx(h, FileAttributeTagInfo, &tag, sizeof tag) ||
      !(tag.FileAttributes & FILE_ATTRIBUTE_REPARSE_POINT))
    return h;
  CloseHandle(h);
  if (IsReparseTagNameSurrogate(tag.ReparseTag)) {
    *err = XB_FERR_ACCESS;
    return INVALID_HANDLE_VALUE;
  }
  h = CreateFileW(whole, GENERIC_READ, share, NULL, OPEN_EXISTING, READ_ONLY_FLAGS, NULL);
  *err = common_code(GetLastError());
  return h;
}

/* Beneath a root, the file opened must be the one its names spell from the root's own path: a link or a junction on
 * the way, or a short name, reaches another; its last name is no name surrogate (open_last_name). Its names hold no
 * '\\' or ':' (a separator, a drive, a stream); the rest of their rule is the caller's. */
static int open_regular(const char *root, const char *rel, int linked, xb_file *f, int32_t *err) {
  if (!root)
    return open_as(rel, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, OPEN_EXISTING, READ_ONLY_FLAGS, f, err) &&
           regular_handle((HANDLE)*f, 1, f, err);
  if (strpbrk(rel, "\\:")) {
    *err = XB_FERR_ACCESS;
    return 0;
  }
  wchar_t *wroot = wide_path(root, err), *wrel = wroot ? wide_path(rel, err) : NULL;
  wchar_t *rootFinal = NULL, *fileFinal = NULL, *whole = NULL;
  HANDLE h = INVALID_HANDLE_VALUE;
  int ok = 0;
  if (wrel) {
    HANDLE d = CreateFileW(wroot, FILE_READ_ATTRIBUTES, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL,
                           OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, NULL);
    DWORD code = GetLastError();
    *err = code == ERROR_FILE_NOT_FOUND ? ERROR_PATH_NOT_FOUND : common_code(code); /* the root is a folder */
    if (d != INVALID_HANDLE_VALUE) {
      rootFinal = final_path(d, err);
      CloseHandle(d);
    }
  }
  size_t nroot = rootFinal ? wcslen(rootFinal) : 0, nrel = wrel ? wcslen(wrel) : 0;
  if (nroot) {
    whole = malloc((nroot + nrel + 2) * sizeof *whole);
    if (!whole) *err = XB_FERR_MEMORY;
  } else if (rootFinal) {
    *err = XB_FERR_FAILURE;
  }
  if (whole) {
    size_t sep = rootFinal[nroot - 1] == L'\\' ? 0 : 1; /* a drive's root ends with one already */
    memcpy(whole, rootFinal, nroot * sizeof *whole);
    whole[nroot] = L'\\';
    for (size_t i = 0; i <= nrel; ++i) whole[nroot + sep + i] = wrel[i] == L'/' ? L'\\' : wrel[i];
    h = open_last_name(whole, err);
  }
  if (h != INVALID_HANDLE_VALUE) {
    fileFinal = final_path(h, err);
    ok = fileFinal && CompareStringOrdinal(fileFinal, -1, whole, -1, TRUE) == CSTR_EQUAL;
    if (ok) {
      ok = regular_handle(h, linked, f, err);
    } else {
      CloseHandle(h);
      *err = XB_FERR_ACCESS;
    }
  }
  free(wroot);
  free(wrel);
  free(rootFinal);
  free(fileFinal);
  free(whole);
  return ok;
}

/* The identity of a file is taken from its handle: the registry asks for it only where locks belong to the process,
 * not on Windows (xb_platform_locks_per_handle). */
int xb_os_file_regular(const char *root, const char *rel, int linked, xb_file *f, xb_file_id *id, int32_t *err) {
  xb_file h;
  if (f) return open_regular(root, rel, linked, f, err);
  if (!open_regular(root, rel, linked, &h, err)) return 0;
  int ok = xb_os_file_id(h, id, err);
  CloseHandle((HANDLE)h);
  return ok;
}

int xb_os_file_open_always(const char *path, int32_t mode, xb_file *f, int32_t *err) {
  return open_as(path, GENERIC_READ | GENERIC_WRITE, share_of(mode), OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, f, err);
}

int xb_os_file_create(const char *path, int32_t attr, xb_file *f, int32_t *err) {
  DWORD attrs = (DWORD)attr & (FILE_ATTRIBUTE_READONLY | FILE_ATTRIBUTE_HIDDEN | FILE_ATTRIBUTE_SYSTEM);
  wchar_t *w = wide_path(path, err);
  if (!w) return 0;
  DWORD existing = GetFileAttributesW(w); /* CREATE_ALWAYS refuses a hidden or system file unless asked to keep it */
  free(w);
  if (existing != INVALID_FILE_ATTRIBUTES) attrs |= existing & (FILE_ATTRIBUTE_HIDDEN | FILE_ATTRIBUTE_SYSTEM);
  return open_as(path, GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, CREATE_ALWAYS,
                 attrs ? attrs : FILE_ATTRIBUTE_NORMAL, f, err);
}

/* ReadFile and WriteFile move at most this much at a time (a DWORD count). */
#define FILE_CHUNK ((DWORD)1 << 30)

int64_t xb_os_file_read(xb_file f, void *buf, size_t n, int32_t *err) {
  DWORD got = 0;
  if (!ReadFile((HANDLE)f, buf, n < FILE_CHUNK ? (DWORD)n : FILE_CHUNK, &got, NULL)) {
    *err = (int32_t)GetLastError();
    return -1;
  }
  return got;
}


/* An OVERLAPPED that gives a synchronous handle's read or write its offset. */
static OVERLAPPED at_offset(int64_t pos) {
  OVERLAPPED o;
  memset(&o, 0, sizeof o);
  o.Offset = (DWORD)((uint64_t)pos & 0xFFFFFFFFu);
  o.OffsetHigh = (DWORD)((uint64_t)pos >> 32);
  return o;
}

int64_t xb_os_file_read_at(xb_file f, int64_t pos, void *buf, size_t n, int32_t *err) {
  OVERLAPPED o = at_offset(pos);
  DWORD got = 0;
  if (!ReadFile((HANDLE)f, buf, n < FILE_CHUNK ? (DWORD)n : FILE_CHUNK, &got, &o)) {
    DWORD e = GetLastError();
    if (e == ERROR_HANDLE_EOF) return 0;
    *err = (int32_t)e;
    return -1;
  }
  return got;
}

/* Writes all `n` bytes at `pos` (-1: at the file's position). */
static int write_all(xb_file f, int64_t pos, const void *buf, size_t n, int32_t *err) {
  const char *p = buf;
  while (n > 0) {
    OVERLAPPED o = at_offset(pos);
    DWORD put = 0;
    if (!WriteFile((HANDLE)f, p, n < FILE_CHUNK ? (DWORD)n : FILE_CHUNK, &put, pos < 0 ? NULL : &o)) {
      *err = (int32_t)GetLastError();
      return 0;
    }
    if (put == 0) {
      *err = ERROR_DISK_FULL;
      return 0;
    }
    p += put;
    if (pos >= 0) pos += put;
    n -= put;
  }
  return 1;
}

int xb_os_file_write_at(xb_file f, int64_t pos, const void *buf, size_t n, int32_t *err) {
  return write_all(f, pos, buf, n, err);
}

int xb_os_file_write(xb_file f, const void *buf, size_t n, int32_t *err) {
  return write_all(f, -1, buf, n, err);
}

int64_t xb_os_file_seek(xb_file f, int64_t offset, int origin, int32_t *err) {
  static const DWORD method[] = {FILE_BEGIN, FILE_CURRENT, FILE_END};
  LARGE_INTEGER to, pos;
  to.QuadPart = offset;
  if (!SetFilePointerEx((HANDLE)f, to, &pos, method[origin])) {
    *err = common_code(GetLastError());
    return -1;
  }
  return pos.QuadPart;
}

int xb_os_file_share(xb_file f, int kind, int32_t *err) {
  (void)f;
  (void)kind;
  (void)err;
  return 1;
}

int xb_os_file_lock(xb_file f, uint64_t pos, uint64_t len, int kind, int32_t *err) {
  OVERLAPPED o;
  memset(&o, 0, sizeof o);
  o.Offset = (DWORD)(pos & 0xFFFFFFFFu);
  o.OffsetHigh = (DWORD)(pos >> 32);
  DWORD low = (DWORD)(len & 0xFFFFFFFFu), high = (DWORD)(len >> 32);
  BOOL ok;
  if (kind == XB_LOCK_NONE) {
    ok = UnlockFileEx((HANDLE)f, 0, low, high, &o);
  } else {
    DWORD flags = (kind == XB_LOCK_WRITE ? LOCKFILE_EXCLUSIVE_LOCK : 0) | LOCKFILE_FAIL_IMMEDIATELY;
    ok = LockFileEx((HANDLE)f, flags, 0, low, high, &o);
  }
  if (ok) return 1;
  DWORD code = GetLastError();
  *err = code == ERROR_LOCK_VIOLATION || code == ERROR_IO_PENDING ? XB_FERR_LOCKED : common_code(code);
  return 0;
}

int xb_platform_locks_per_handle(void) { return 1; }

int xb_os_file_id(xb_file f, xb_file_id *id, int32_t *err) {
  BY_HANDLE_FILE_INFORMATION info;
  if (!GetFileInformationByHandle((HANDLE)f, &info)) {
    *err = common_code(GetLastError());
    return 0;
  }
  id->volume = info.dwVolumeSerialNumber;
  id->index = (uint64_t)info.nFileIndexHigh << 32 | info.nFileIndexLow;
  return 1;
}

int xb_os_path_id(const char *path, xb_file_id *id, int32_t *err) {
  wchar_t *w = wide_path(path, err);
  if (!w) return 0;
  HANDLE h = CreateFileW(w, 0, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL, OPEN_EXISTING,
                         FILE_FLAG_BACKUP_SEMANTICS, NULL);
  DWORD code = GetLastError();
  free(w);
  if (h == INVALID_HANDLE_VALUE) {
    *err = common_code(code);
    return 0;
  }
  int ok = xb_os_file_id((xb_file)h, id, err);
  CloseHandle(h); /* a handle with no access: it holds no lock */
  return ok;
}

void xb_platform_sleep_ms(uint32_t ms) { Sleep(ms); }

void xb_platform_addr_wait(const uint32_t *addr, uint32_t expected, int64_t ns) {
  DWORD ms = ns < 0 ? INFINITE : wait_ms(ns);
  WaitOnAddress((volatile VOID *)addr, &expected, sizeof expected, ms); /* any return: tested again */
}

void xb_platform_addr_wake(const uint32_t *addr) { WakeByAddressSingle((PVOID)addr); }

int xb_os_file_truncate(xb_file f, int64_t size, int32_t *err) {
  LARGE_INTEGER zero, here, to;
  zero.QuadPart = 0;
  to.QuadPart = size;
  if (!SetFilePointerEx((HANDLE)f, zero, &here, FILE_CURRENT) || !SetFilePointerEx((HANDLE)f, to, NULL, FILE_BEGIN) ||
      !SetEndOfFile((HANDLE)f)) {
    *err = common_code(GetLastError());
    return 0;
  }
  SetFilePointerEx((HANDLE)f, here, NULL, FILE_BEGIN);
  return 1;
}

int xb_os_file_close(xb_file f, int32_t *err) {
  if (CloseHandle((HANDLE)f)) return 1;
  *err = (int32_t)GetLastError();
  return 0;
}

int xb_os_file_sync(xb_file f, int32_t *err) {
  if (FlushFileBuffers((HANDLE)f)) return 1;
  *err = common_code(GetLastError());
  return 0;
}

int xb_os_file_erase(const char *path, int32_t *err) {
  wchar_t *w = wide_path(path, err);
  if (!w) return 0;
  BOOL ok = DeleteFileW(w); /* a directory is ERROR_ACCESS_DENIED */
  DWORD code = GetLastError();
  free(w);
  if (!ok) *err = common_code(code);
  return ok != 0;
}

int xb_os_file_rename(const char *from, const char *to, int32_t *err) {
  wchar_t *wf = wide_path(from, err);
  if (!wf) return 0;
  wchar_t *wt = wide_path(to, err);
  if (!wt) {
    free(wf);
    return 0;
  }
  BOOL ok;
  DWORD code;
  if (_wcsicmp(wf, wt) == 0 && wcscmp(wf, wt) != 0) {
    /* Its own name otherwise spelled: the case changes through another name (a move to the same file may keep it). */
    size_t len = wcslen(wt);
    wchar_t *step = malloc((len + 6) * sizeof *step);
    ok = step != NULL;
    if (ok) {
      memcpy(step, wt, len * sizeof *step);
      memcpy(step + len, L".~xb~", 6 * sizeof *step);
      ok = MoveFileW(wf, step) && (MoveFileW(step, wt) || (MoveFileW(step, wf), FALSE));
    }
    code = ok ? 0 : step ? GetLastError() : ERROR_NOT_ENOUGH_MEMORY;
    free(step);
  } else {
    ok = MoveFileW(wf, wt); /* never replaces: an existing name is ERROR_ALREADY_EXISTS */
    code = GetLastError();
  }
  free(wf);
  free(wt);
  if (!ok) *err = common_code(code);
  return ok != 0;
}

/* The fields of an entry from its attributes, size and time of last change. */
static void fill_entry(xb_dir_entry *e, DWORD attrs, DWORD sizeHigh, DWORD sizeLow, const FILETIME *written) {
  e->attrs = attrs & (XB_FA_READONLY | XB_FA_HIDDEN | XB_FA_SYSTEM | XB_FA_DIRECTORY | XB_FA_ARCHIVE);
  e->size = attrs & FILE_ATTRIBUTE_DIRECTORY ? 0 : (int64_t)(((uint64_t)sizeHigh << 32) | sizeLow);
  SYSTEMTIME utc, local;
  if (!FileTimeToSystemTime(written, &utc) || !SystemTimeToTzSpecificLocalTime(NULL, &utc, &local))
    memset(&local, 0, sizeof local);
  e->year = local.wYear;
  e->month = local.wMonth;
  e->day = local.wDay;
  e->hour = local.wHour;
  e->minute = local.wMinute;
  e->second = local.wSecond;
}

int xb_os_file_info(const char *path, char *name, xb_dir_entry *e, int32_t *err) {
  wchar_t *w = wide_path(path, err);
  if (!w) return 0;
  WIN32_FILE_ATTRIBUTE_DATA data;
  BOOL ok = GetFileAttributesExW(w, GetFileExInfoStandard, &data);
  DWORD code = GetLastError();
  WIN32_FIND_DATAW entry; /* the name as it is spelled: the file systems find it in any letter case */
  HANDLE find = ok ? FindFirstFileW(w, &entry) : INVALID_HANDLE_VALUE;
  free(w);
  if (!ok) {
    *err = common_code(code);
    return 0;
  }
  if (find != INVALID_HANDLE_VALUE) {
    FindClose(find);
    char *spelled = utf8_of(entry.cFileName);
    if (spelled && strlen(spelled) == strlen(name)) memcpy(name, spelled, strlen(name));
    free(spelled);
  }
  e->name = name;
  fill_entry(e, data.dwFileAttributes, data.nFileSizeHigh, data.nFileSizeLow, &data.ftLastWriteTime);
  return 1;
}

struct xb_dir_impl {
  HANDLE find;
  WIN32_FIND_DATAW data;
  int pending; /* `data` holds an entry not given yet (the first one) */
  char *name;  /* the last entry's name */
};

int xb_os_dir_open(const char *path, xb_dir *d, int32_t *err) {
  size_t len = strlen(path);
  char *pattern = malloc(len + 3);
  if (!pattern) {
    *err = ERROR_NOT_ENOUGH_MEMORY;
    return 0;
  }
  memcpy(pattern, path, len);
  if (len && !xb_platform_path_separator(path[len - 1])) pattern[len++] = '\\';
  pattern[len++] = '*';
  pattern[len] = '\0';
  wchar_t *w = wide_path(pattern, err);
  free(pattern);
  xb_dir out = w ? calloc(1, sizeof *out) : NULL;
  if (!out) {
    if (w) *err = ERROR_NOT_ENOUGH_MEMORY;
    free(w);
    return 0;
  }
  out->find = FindFirstFileW(w, &out->data);
  DWORD code = GetLastError();
  free(w);
  if (out->find == INVALID_HANDLE_VALUE) {
    free(out);
    *err = common_code(code);
    return 0;
  }
  out->pending = 1;
  *d = out;
  return 1;
}

int xb_os_dir_next(xb_dir d, xb_dir_entry *e) {
  if (!d->pending && !FindNextFileW(d->find, &d->data)) return 0;
  d->pending = 0;
  free(d->name);
  d->name = utf8_of(d->data.cFileName);
  if (!d->name) return 0;
  e->name = d->name;
  fill_entry(e, d->data.dwFileAttributes, d->data.nFileSizeHigh, d->data.nFileSizeLow, &d->data.ftLastWriteTime);
  return 1;
}

void xb_os_dir_close(xb_dir d) {
  FindClose(d->find);
  free(d->name);
  free(d);
}

int xb_os_names_may_differ_by_case(void) { return 0; }

const char *xb_os_dir_next_name(xb_dir d) {
  if (!d->pending && !FindNextFileW(d->find, &d->data)) return NULL;
  d->pending = 0;
  free(d->name);
  d->name = utf8_of(d->data.cFileName);
  return d->name;
}

int xb_os_names_case_sensitive(const char *dir) {
  (void)dir;
  return 0;
}

char *xb_os_cwd(int32_t *err) {
  DWORD n = GetCurrentDirectoryW(0, NULL);
  wchar_t *w = n ? malloc(n * sizeof *w) : NULL;
  if (!w || GetCurrentDirectoryW(n, w) == 0) {
    *err = w ? (int32_t)GetLastError() : ERROR_NOT_ENOUGH_MEMORY;
    free(w);
    return NULL;
  }
  char *out = utf8_of(w);
  free(w);
  if (!out) *err = ERROR_NOT_ENOUGH_MEMORY;
  return out;
}

int xb_os_chdir(const char *path, int32_t *err) {
  wchar_t *w = wide_path(path, err);
  if (!w) return 0;
  BOOL ok = SetCurrentDirectoryW(w);
  DWORD code = GetLastError();
  free(w);
  if (!ok) *err = common_code(code);
  return ok != 0;
}

int xb_os_dir_make(const char *path, int32_t *err) {
  wchar_t *w = wide_path(path, err);
  if (!w) return 0;
  BOOL ok = CreateDirectoryW(w, NULL);
  DWORD code = GetLastError();
  free(w);
  if (!ok) *err = common_code(code); /* ERROR_ALREADY_EXISTS: 5 */
  return ok != 0;
}

int xb_os_dir_remove(const char *path, int32_t *err) {
  wchar_t *w = wide_path(path, err);
  if (!w) return 0;
  BOOL ok = RemoveDirectoryW(w);
  DWORD code = GetLastError();
  free(w);
  if (ok) return 1;
  if (code == ERROR_FILE_NOT_FOUND) *err = XB_FERR_PATH;
  else if (code == ERROR_DIR_NOT_EMPTY || code == ERROR_DIRECTORY || code == ERROR_SHARING_VIOLATION)
    *err = XB_FERR_ACCESS; /* a file (ERROR_DIRECTORY) or a directory in use, as "." is (sharing): DOS says 5 */
  else *err = common_code(code);
  return 0;
}

int xb_platform_drive(void) {
  int32_t err;
  char *dir = xb_platform_cwd(&err);
  int letter = dir && dir[0] && dir[1] == ':' ? (unsigned char)dir[0] : 0;
  free(dir);
  if (letter >= 'a' && letter <= 'z') letter -= 'a' - 'A';
  return letter >= 'A' && letter <= 'Z' ? letter : 0;
}

int xb_platform_drive_exists(int letter) {
  return letter >= 'A' && letter <= 'Z' && ((GetLogicalDrives() >> (unsigned)(letter - 'A')) & 1u) != 0;
}

char *xb_platform_host_name(void) {
  wchar_t name[MAX_COMPUTERNAME_LENGTH + 1];
  DWORD n = MAX_COMPUTERNAME_LENGTH + 1;
  return GetComputerNameW(name, &n) && n ? utf8_of(name) : NULL;
}

int xb_os_disk_free(int drive, int64_t *bytes, int32_t *err) {
  if (drive < 0 || drive > 26) {
    *err = 15;
    return 0;
  }
  wchar_t root[4] = {(wchar_t)(L'A' + drive - 1), L':', L'\\', 0};
  ULARGE_INTEGER avail;
  if (!GetDiskFreeSpaceExW(drive ? root : NULL, &avail, NULL, NULL)) {
    *err = drive ? 15 : (int32_t)GetLastError();
    return 0;
  }
  *bytes = (int64_t)avail.QuadPart;
  return 1;
}

/* How often a pipe the standard input is is looked at for bytes. */
#define PIPE_LOOK_MS 10

/* A UTF-16 unit of a key: 1 with the code point in *code once it completes one (a high surrogate waits in *high for
 * its pair; a low one without it is none). */
static int console_unit(WCHAR unit, WCHAR *high, uint32_t *code) {
  if (xb_utf16_high(unit)) {
    *high = unit;
    return 0;
  }
  if (xb_utf16_low(unit)) {
    if (!*high) return 0;
    *code = xb_utf16_pair(*high, unit);
  } else {
    *code = unit;
  }
  *high = 0;
  return 1;
}

/* A console's characters as UTF-8, read from its input records (the presses of keys: releases, the mouse, focus and
 * size events passed over), so that a wait for one ends on time; the bytes of a character that did not fit wait for
 * the next read, and a high surrogate for its pair. One thread at a time reads (term/keys.c). */
static char consoleHeld[8];
static size_t consoleHeldLen;
static WCHAR consoleHigh;

static int64_t console_read(HANDLE in, void *buf, size_t n, int64_t ns) {
  int64_t deadline = xb_platform_monotonic_ns() + (ns > 0 ? ns : 0);
  for (;;) {
    if (consoleHeldLen) {
      size_t k = n < consoleHeldLen ? n : consoleHeldLen;
      memcpy(buf, consoleHeld, k);
      memmove(consoleHeld, consoleHeld + k, consoleHeldLen - k);
      consoleHeldLen -= k;
      return (int64_t)k;
    }
    DWORD records = 0;
    if (!GetNumberOfConsoleInputEvents(in, &records)) return -1;
    if (!records) {
      int64_t left = deadline - xb_platform_monotonic_ns();
      if (left <= 0) return 0;
      if (WaitForSingleObject(in, wait_ms(left)) == WAIT_FAILED) return -1;
      continue;
    }
    INPUT_RECORD r;
    DWORD got = 0;
    if (!ReadConsoleInputW(in, &r, 1, &got)) return -1;
    uint32_t code;
    if (!got || r.EventType != KEY_EVENT || !r.Event.KeyEvent.bKeyDown || !r.Event.KeyEvent.uChar.UnicodeChar ||
        !console_unit(r.Event.KeyEvent.uChar.UnicodeChar, &consoleHigh, &code))
      continue;
    uint16_t units16[2];
    int units = xb_utf16_units(code, units16);
    WCHAR pair[2] = {(WCHAR)units16[0], units > 1 ? (WCHAR)units16[1] : 0};
    int len = WideCharToMultiByte(CP_UTF8, 0, pair, units, consoleHeld, (int)sizeof consoleHeld, NULL, NULL);
    consoleHeldLen = len > 0 ? (size_t)len : 0;
  }
}

/* The VT driver's terminal is not Windows' (its console has a driver of its own, docs/terminal.md#drivers). */
int xb_platform_tty_open(void) { return 0; }

void xb_platform_tty_close(void) {}

void xb_platform_tty_mode(int mode, const char *enter, const char *stop, const char *end) {
  (void)mode;
  (void)enter;
  (void)stop;
  (void)end;
}

int xb_platform_tty_size(int32_t *rows, int32_t *cols) {
  (void)rows;
  (void)cols;
  return 0;
}

int xb_platform_tty_erase(void) { return 0x7F; }


unsigned xb_platform_tty_events(void) { return 0; }

void *xb_platform_library_open(const char *file, char *why, size_t n) {
  int32_t err = 0;
  wchar_t *w = wide_path(file, &err);
  HMODULE library = w ? LoadLibraryW(w) : NULL;
  DWORD code = w ? GetLastError() : (DWORD)err;
  free(w);
  if (!library && n) { /* the system's text, in UTF-8, without its line end and final period */
    wchar_t text[256];
    DWORD len = FormatMessageW(FORMAT_MESSAGE_FROM_SYSTEM | FORMAT_MESSAGE_IGNORE_INSERTS, NULL, code, 0, text,
                               (DWORD)(sizeof text / sizeof text[0]), NULL);
    while (len && (text[len - 1] == L'\r' || text[len - 1] == L'\n' || text[len - 1] == L'.')) --len;
    text[len] = L'\0';
    char *reason = len ? utf8_of(text) : NULL;
    snprintf(why, n, "%s", reason ? reason : "cannot be loaded");
    free(reason);
  }
  return (void *)library;
}

void *xb_platform_library_symbol(void *library, const char *name) {
  return (void *)(uintptr_t)GetProcAddress((HMODULE)library, name);
}

const char *xb_platform_terminal_driver(void) { return "CONSOLE"; }

/* The console the Console driver took (xb_platform_console_open): its handles; its modes, output codepage, cursor and
 * title as found at the first open, given back at the end (and while RUN's command runs: suspend); the title the
 * program set, shown again on resume; whether Ctrl+C is a key; the buffer's cell of the screen's top left (home); a
 * high surrogate of a key waiting for its pair. One thread at a time reads (term/keys.c), one writes (the output
 * lock); `taken`, which the reader looks at while the program's thread suspends, is atomic. */
static struct {
  HANDLE in, out;
  DWORD inMode, outMode;
  UINT outCp;
  CONSOLE_CURSOR_INFO cursor;
  WCHAR found[1024], title[1024];
  int opened, titled, raw;
  uint32_t taken;
  COORD origin;
  WCHAR high;
} console;

static int console_taken(void) { return (int)xb_atomic_load32(&console.taken, XB_ACQUIRE); }

/* The console's modes, codepage, cursor and title as found (quick edit too: ENABLE_EXTENDED_FLAGS applies it). */
static void console_give_back(void) {
  if (!console_taken()) return;
  xb_atomic_store32(&console.taken, 0, XB_RELEASE);
  SetConsoleMode(console.in, console.inMode | ENABLE_EXTENDED_FLAGS);
  SetConsoleMode(console.out, console.outMode);
  SetConsoleOutputCP(console.outCp);
  SetConsoleCursorInfo(console.out, &console.cursor);
  if (console.titled) SetConsoleTitleW(console.found);
}

/* The program's modes: keys, the mouse and the buffer's size reported, quick edit off, Ctrl+C a key once raw; the
 * output reading UTF-8 and xterm's sequences (the line output's, docs/terminal.md#the-line-output), where the console
 * has them; the program's title. */
static void console_take(void) {
  DWORD in = ENABLE_WINDOW_INPUT | ENABLE_MOUSE_INPUT | ENABLE_EXTENDED_FLAGS;
  if (!console.raw) in |= ENABLE_PROCESSED_INPUT;
  SetConsoleMode(console.in, in);
  if (!SetConsoleMode(console.out, console.outMode | ENABLE_PROCESSED_OUTPUT | ENABLE_VIRTUAL_TERMINAL_PROCESSING))
    SetConsoleMode(console.out, console.outMode | ENABLE_PROCESSED_OUTPUT);
  SetConsoleOutputCP(CP_UTF8);
  if (console.titled) SetConsoleTitleW(console.title);
  xb_atomic_store32(&console.taken, 1, XB_RELEASE);
}

/* Ctrl+C before the program reads a key, Ctrl+Break, the window closed, the session ending: the console given back,
 * then the system's own action (the program ends). */
static BOOL WINAPI console_ctrl(DWORD event) {
  (void)event;
  console_give_back();
  return FALSE;
}

int xb_platform_console_open(void) {
  HANDLE in = GetStdHandle(STD_INPUT_HANDLE), out = GetStdHandle(STD_OUTPUT_HANDLE);
  DWORD inMode, outMode;
  CONSOLE_CURSOR_INFO cursor;
  if (in == NULL || in == INVALID_HANDLE_VALUE || out == NULL || out == INVALID_HANDLE_VALUE ||
      !GetConsoleMode(in, &inMode) || !GetConsoleMode(out, &outMode) || !GetConsoleCursorInfo(out, &cursor))
    return 0;
  if (!console.opened) {
    console.opened = atexit(console_give_back) == 0;
    SetConsoleCtrlHandler(console_ctrl, TRUE);
  }
  console.in = in;
  console.out = out;
  console.inMode = inMode;
  console.outMode = outMode;
  console.outCp = GetConsoleOutputCP();
  console.cursor = cursor;
  if (!GetConsoleTitleW(console.found, sizeof console.found / sizeof console.found[0])) console.found[0] = 0;
  console.titled = console.raw = 0;
  console.high = 0;
  console_take();
  xb_platform_console_home();
  return 1;
}

void xb_platform_console_close(void) { console_give_back(); }

void xb_platform_console_suspend(void) { console_give_back(); }

void xb_platform_console_resume(void) {
  if (console.in && !console_taken()) console_take();
}

void xb_platform_console_raw(void) {
  console.raw = 1;
  if (console_taken()) console_take();
}

void xb_platform_console_home(void) {
  CONSOLE_SCREEN_BUFFER_INFO b;
  if (console_taken() && GetConsoleScreenBufferInfo(console.out, &b))
    console.origin = (COORD){b.srWindow.Left, b.srWindow.Top};
}

int xb_platform_console_size(int32_t *rows, int32_t *cols) {
  CONSOLE_SCREEN_BUFFER_INFO b;
  if (!console_taken() || !GetConsoleScreenBufferInfo(console.out, &b)) return 0;
  *rows = b.srWindow.Bottom - b.srWindow.Top + 1;
  *cols = b.srWindow.Right - b.srWindow.Left + 1;
  return 1;
}

/* The window shrunk to what fits both sizes, the buffer as wide as the window will be (no horizontal scroll) and at
 * least as high, then the window grown to its size: each step valid whatever the sizes before. A size past the
 * largest window the console can show changes nothing; one it does not take after all puts the buffer and the window
 * back as they were. */
int xb_platform_console_resize(int32_t rows, int32_t cols) {
  CONSOLE_SCREEN_BUFFER_INFO b;
  if (!console_taken() || rows <= 0 || cols <= 0 || !GetConsoleScreenBufferInfo(console.out, &b)) return 0;
  COORD largest = GetLargestConsoleWindowSize(console.out);
  if (rows > largest.Y || cols > largest.X) return 0;
  SHORT top = b.srWindow.Top, nowRows = (SHORT)(b.srWindow.Bottom - top + 1);
  SHORT nowCols = (SHORT)(b.srWindow.Right - b.srWindow.Left + 1);
  SMALL_RECT small = {0, top, (SHORT)((cols < nowCols ? cols : nowCols) - 1),
                      (SHORT)(top + (rows < nowRows ? rows : nowRows) - 1)};
  SetConsoleWindowInfo(console.out, TRUE, &small);
  COORD buffer = {(SHORT)cols, b.dwSize.Y > rows ? b.dwSize.Y : (SHORT)rows};
  SetConsoleScreenBufferSize(console.out, buffer);
  if (top + rows > buffer.Y) top = (SHORT)(buffer.Y - rows);
  SMALL_RECT window = {0, top, (SHORT)(cols - 1), (SHORT)(top + rows - 1)};
  SetConsoleWindowInfo(console.out, TRUE, &window);
  int32_t r, c;
  if (xb_platform_console_size(&r, &c) && r == rows && c == cols) return 1;
  SMALL_RECT least = {b.srWindow.Left, b.srWindow.Top, b.srWindow.Left, b.srWindow.Top};
  SetConsoleWindowInfo(console.out, TRUE, &least);
  SetConsoleScreenBufferSize(console.out, b.dwSize);
  SetConsoleWindowInfo(console.out, TRUE, &b.srWindow);
  return 0;
}

/* An input record as an event (0: none): a key pressed, or a character an Alt+keypad entry makes when Alt is let go
 * (its key up), a surrogate pair's halves joined; the mouse in the screen's cells (from home); the buffer's new
 * size. */
static int console_event(const INPUT_RECORD *r, xb_console_event *e) {
  memset(e, 0, sizeof *e);
  switch (r->EventType) {
  case KEY_EVENT: {
    const KEY_EVENT_RECORD *k = &r->Event.KeyEvent;
    uint32_t code = 0;
    if (!k->bKeyDown && !(k->wVirtualKeyCode == VK_MENU && k->uChar.UnicodeChar)) return 0;
    if (k->uChar.UnicodeChar && !console_unit(k->uChar.UnicodeChar, &console.high, &code)) return 0;
    e->kind = TERM_CONSOLE_KEY;
    e->key = k->bKeyDown ? k->wVirtualKeyCode : 0;
    e->chr = (int32_t)code;
    e->state = k->bKeyDown ? (int32_t)k->dwControlKeyState : 0;
    e->repeat = k->wRepeatCount ? k->wRepeatCount : 1;
    return 1;
  }
  case MOUSE_EVENT: {
    const MOUSE_EVENT_RECORD *m = &r->Event.MouseEvent;
    e->kind = TERM_CONSOLE_MOUSE;
    e->row = m->dwMousePosition.Y - console.origin.Y;
    e->col = m->dwMousePosition.X - console.origin.X;
    e->buttons = (int32_t)m->dwButtonState;
    e->flags = (int32_t)m->dwEventFlags;
    e->state = (int32_t)m->dwControlKeyState;
    return 1;
  }
  case WINDOW_BUFFER_SIZE_EVENT: e->kind = TERM_CONSOLE_SIZE; return 1;
  default: return 0;
  }
}

/* While the console is given back (RUN's command has it) nothing is read: the time waited, no event. */
int64_t xb_os_console_read(xb_console_event *events, size_t n, int64_t ns) {
  int64_t deadline = xb_platform_monotonic_ns() + (ns > 0 ? ns : 0);
  INPUT_RECORD records[64];
  for (;;) {
    int64_t left = deadline - xb_platform_monotonic_ns();
    if (!console_taken()) {
      if (left > 0) Sleep(wait_ms(left));
      return 0;
    }
    DWORD waiting = 0;
    if (!GetNumberOfConsoleInputEvents(console.in, &waiting)) return -1;
    if (!waiting) {
      if (left <= 0) return 0;
      DWORD ms = wait_ms(left);
      if (WaitForSingleObject(console.in, ms < 50 ? ms : 50) == WAIT_FAILED) return -1; /* looks at `taken` again */
      continue;
    }
    DWORD got = 0;
    size_t want = n < 64 ? n : 64;
    if (!ReadConsoleInputW(console.in, records, (DWORD)want, &got)) return -1;
    size_t made = 0;
    for (DWORD k = 0; k < got; ++k) made += (size_t)console_event(&records[k], &events[made]);
    if (made) return (int64_t)made;
  }
}

void xb_platform_console_cells(int32_t row, int32_t col, const uint16_t *chars, const uint16_t *attrs, int32_t n) {
  if (!console_taken() || n <= 0 || n > SHRT_MAX) return;
  CHAR_INFO in_place[256], *cells = n <= 256 ? in_place : malloc((size_t)n * sizeof *cells);
  if (!cells) return;
  for (int32_t k = 0; k < n; ++k) {
    WORD attr = attrs[k] & 0xFF;
    if (attrs[k] & XB_CONSOLE_LEADING) attr |= COMMON_LVB_LEADING_BYTE;
    if (attrs[k] & XB_CONSOLE_TRAILING) attr |= COMMON_LVB_TRAILING_BYTE;
    cells[k].Char.UnicodeChar = chars[k];
    cells[k].Attributes = attr;
  }
  SHORT left = (SHORT)(console.origin.X + col), top = (SHORT)(console.origin.Y + row);
  SMALL_RECT region = {left, top, (SHORT)(left + n - 1), top};
  WriteConsoleOutputW(console.out, cells, (COORD){(SHORT)n, 1}, (COORD){0, 0}, &region);
  if (cells != in_place) free(cells);
}

void xb_platform_console_cursor(int32_t row, int32_t col, int32_t size) {
  if (!console_taken()) return;
  CONSOLE_CURSOR_INFO info = {size > 0 && size <= 100 ? (DWORD)size : console.cursor.dwSize, size > 0};
  SetConsoleCursorInfo(console.out, &info);
  COORD at = {(SHORT)(console.origin.X + col), (SHORT)(console.origin.Y + row)};
  if (size > 0) SetConsoleCursorPosition(console.out, at);
}

/* UTF-8 as UTF-16 into `out` (at most `room` units, ended by 0): its units, 0 for none. */
static int console_wide(const char *utf8, size_t len, WCHAR *out, int room) {
  int units = len && len < INT_MAX ? MultiByteToWideChar(CP_UTF8, 0, utf8, (int)len, NULL, 0) : 0;
  if (units <= 0 || units >= room) return 0;
  MultiByteToWideChar(CP_UTF8, 0, utf8, (int)len, out, units);
  out[units] = 0;
  return units;
}

void xb_platform_console_title(const char *utf8) {
  int room = (int)(sizeof console.title / sizeof console.title[0]);
  if (!console_wide(utf8, strlen(utf8), console.title, room)) console.title[0] = 0;
  console.titled = 1;
  if (console_taken()) SetConsoleTitleW(console.title);
}

/* The standard error is the terminal too when it is the console the Console driver took (a process has one). */
int xb_platform_tty_stderr(void) {
  HANDLE err = GetStdHandle(STD_ERROR_HANDLE);
  DWORD mode;
  return console_taken() && err != NULL && err != INVALID_HANDLE_VALUE && GetConsoleMode(err, &mode);
}

void xb_platform_console_text(const char *utf8, size_t len) {
  if (!console_taken() || !len || len >= INT_MAX) return;
  int units = MultiByteToWideChar(CP_UTF8, 0, utf8, (int)len, NULL, 0);
  WCHAR *w = units > 0 ? malloc((size_t)units * sizeof *w) : NULL;
  DWORD put;
  if (w && MultiByteToWideChar(CP_UTF8, 0, utf8, (int)len, w, units) == units)
    WriteConsoleW(console.out, w, (DWORD)units, &put, NULL);
  free(w);
}

/* By the handle's kind: a console's key presses (console_read); a pipe looked at (PeekNamedPipe) every PIPE_LOOK_MS
 * until it holds bytes or the time is over (a broken one has ended; one the system cannot look into, as Wine's pipes
 * of the host, is read, which waits for bytes); a file read at once. */
int64_t xb_os_input_read(void *buf, size_t n, int64_t ns) {
  HANDLE in = GetStdHandle(STD_INPUT_HANDLE);
  if (in == NULL || in == INVALID_HANDLE_VALUE) return -1;
  DWORD kind = GetFileType(in), mode;
  if (kind == FILE_TYPE_CHAR && GetConsoleMode(in, &mode)) return console_read(in, buf, n, ns);
  if (kind == FILE_TYPE_PIPE) {
    int64_t deadline = xb_platform_monotonic_ns() + (ns > 0 ? ns : 0);
    for (;;) {
      DWORD held = 0;
      if (!PeekNamedPipe(in, NULL, 0, NULL, &held, NULL)) {
        if (GetLastError() == ERROR_BROKEN_PIPE) return -1;
        break;
      }
      if (held) break;
      int64_t left = deadline - xb_platform_monotonic_ns();
      if (left <= 0) return 0;
      DWORD ms = wait_ms(left);
      Sleep(ms < PIPE_LOOK_MS ? ms : PIPE_LOOK_MS);
    }
  }
  DWORD got = 0;
  if (!ReadFile(in, buf, n < FILE_CHUNK ? (DWORD)n : FILE_CHUNK, &got, NULL) || !got) return -1;
  return got;
}

/* The spooler's functions, loaded when first used (winspool.drv: the programs link nothing more for a printer). */
typedef BOOL(WINAPI *get_default_printer)(LPWSTR, LPDWORD);
typedef BOOL(WINAPI *open_printer)(LPWSTR, LPHANDLE, LPPRINTER_DEFAULTSW);
typedef DWORD(WINAPI *start_doc_printer)(HANDLE, DWORD, LPBYTE);
typedef BOOL(WINAPI *write_printer)(HANDLE, LPVOID, DWORD, LPDWORD);
typedef BOOL(WINAPI *end_doc_printer)(HANDLE);
typedef BOOL(WINAPI *close_printer)(HANDLE);

static struct {
  INIT_ONCE once;
  get_default_printer getDefault;
  open_printer open;
  start_doc_printer startDoc;
  write_printer write;
  end_doc_printer endDoc;
  close_printer close;
} spooler = {INIT_ONCE_STATIC_INIT, NULL, NULL, NULL, NULL, NULL, NULL};

static FARPROC spooler_function(HMODULE lib, const char *name) { return lib ? GetProcAddress(lib, name) : NULL; }

static BOOL CALLBACK load_spooler(PINIT_ONCE once, PVOID param, PVOID *context) {
  (void)once;
  (void)param;
  (void)context;
  /* A system library: from System32 alone (Windows 8 has the flag), never a file of that name the program's folder or
   * PATH holds. */
  HMODULE lib = LoadLibraryExW(L"winspool.drv", NULL, LOAD_LIBRARY_SEARCH_SYSTEM32);
  spooler.getDefault = (get_default_printer)(void (*)(void))spooler_function(lib, "GetDefaultPrinterW");
  spooler.open = (open_printer)(void (*)(void))spooler_function(lib, "OpenPrinterW");
  spooler.startDoc = (start_doc_printer)(void (*)(void))spooler_function(lib, "StartDocPrinterW");
  spooler.write = (write_printer)(void (*)(void))spooler_function(lib, "WritePrinter");
  spooler.endDoc = (end_doc_printer)(void (*)(void))spooler_function(lib, "EndDocPrinter");
  spooler.close = (close_printer)(void (*)(void))spooler_function(lib, "ClosePrinter");
  return TRUE;
}

static int spooler_loaded(void) {
  InitOnceExecuteOnce(&spooler.once, load_spooler, NULL, NULL);
  return spooler.getDefault && spooler.open && spooler.startDoc && spooler.write && spooler.endDoc && spooler.close;
}

struct xb_spool_impl {
  HANDLE printer;
};

int xb_os_spool_open(xb_spool *s, int32_t *err) {
  DWORD n = 0;
  if (!spooler_loaded() || (spooler.getDefault(NULL, &n), n == 0)) {
    *err = 2; /* no default printer */
    return 0;
  }
  wchar_t *name = malloc(n * sizeof *name);
  xb_spool out = name ? malloc(sizeof *out) : NULL;
  if (!out) {
    free(name);
    *err = ERROR_NOT_ENOUGH_MEMORY;
    return 0;
  }
  DOC_INFO_1W doc = {L"xbase", NULL, L"RAW"};
  int ok = spooler.getDefault(name, &n) && spooler.open(name, &out->printer, NULL);
  DWORD code = GetLastError();
  if (ok && !spooler.startDoc(out->printer, 1, (LPBYTE)&doc)) {
    code = GetLastError(); /* before ClosePrinter sets its own */
    spooler.close(out->printer);
    ok = 0;
  }
  free(name);
  if (!ok) {
    free(out);
    *err = common_code(code);
    return 0;
  }
  *s = out;
  return 1;
}

int xb_os_spool_write(xb_spool s, const void *buf, size_t n, int32_t *err) {
  const char *p = buf;
  while (n > 0) {
    DWORD put = 0, part = n < FILE_CHUNK ? (DWORD)n : FILE_CHUNK;
    if (!spooler.write(s->printer, (LPVOID)p, part, &put) || put == 0) {
      *err = common_code(GetLastError());
      return 0;
    }
    p += put;
    n -= put;
  }
  return 1;
}

int xb_os_spool_end(xb_spool s) {
  int handed = spooler.endDoc(s->printer) != 0;
  spooler.close(s->printer);
  free(s);
  return handed;
}

int xb_os_spool_ready(void) {
  DWORD n = 0;
  return spooler_loaded() && (spooler.getDefault(NULL, &n), n > 0);
}

int xb_os_run(const char *command) {
  int32_t err;
  wchar_t *w = wide_path(command, &err);
  if (!w) return -1;
  int status = _wsystem(w);
  free(w);
  return status;
}

char *xb_platform_getenv(const char *name) {
  int32_t err;
  wchar_t *w = wide_path(name, &err);
  if (!w) return NULL;
  DWORD n = GetEnvironmentVariableW(w, NULL, 0);
  wchar_t *value = n ? malloc(n * sizeof *value) : NULL;
  char *out = NULL;
  if (value && GetEnvironmentVariableW(w, value, n) < n) out = utf8_of(value);
  free(value);
  free(w);
  return out;
}

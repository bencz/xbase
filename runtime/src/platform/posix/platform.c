/* The POSIX interfaces this file uses (clock_gettime, localtime_r, threads,
 * files, directories), which a strict C11 build declares only on request;
 * 64-bit file offsets on 32-bit systems too; on macOS, the case sensitivity
 * of a volume (pathconf); on Linux, the thread's processor affinity and stack, and the futex. */
#define _POSIX_C_SOURCE 200809L
#if defined(__linux__)
#define _GNU_SOURCE
#endif
#define _FILE_OFFSET_BITS 64
#if defined(__APPLE__)
#define _DARWIN_C_SOURCE
#endif

#include "platform/atomic.h"
#include "platform/os.h"

#include <dirent.h>
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <poll.h>
#include <pthread.h>
#include <sched.h>
#include <signal.h>
#if defined(__FreeBSD__) || defined(__DragonFly__)
#include <pthread_np.h>
#endif
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/ioctl.h>
#include <sys/statvfs.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>
#if defined(__APPLE__)
#include <mach/mach.h>
#endif
#if defined(__linux__)
#include <linux/futex.h>
#include <sys/syscall.h>
#endif
#if defined(__GLIBC__) /* defined by the headers above */
#include <malloc.h>
#endif

int64_t xb_platform_monotonic_ns(void) {
  struct timespec now;
  clock_gettime(CLOCK_MONOTONIC, &now);
  return (int64_t)now.tv_sec * XB_NS_PER_SEC + now.tv_nsec;
}

size_t xb_platform_entropy(void *buf, size_t n) {
  unsigned char *out = buf;
  size_t got = 0;
  int fd = open("/dev/urandom", O_RDONLY | O_CLOEXEC);
  if (fd < 0) return 0;
  while (got < n) {
    ssize_t r = read(fd, out + got, n - got);
    if (r > 0) got += (size_t)r;
    else if (r < 0 && errno == EINTR) continue;
    else break;
  }
  close(fd);
  return got;
}

/* glibc gives each thread that allocates an arena of its own, up to eight per processor, each reserving 64 MB of
 * address space on a 64-bit system: with a worker per processor, and more for blocked ones, gigabytes reserved for
 * the little the runtime allocates there (its objects live in the collector's heap). A few arenas serve it. */
#define MALLOC_ARENAS 4

void xb_platform_init(void) {
#if defined(__GLIBC__)
  mallopt(M_ARENA_MAX, MALLOC_ARENAS);
#endif
}

int xb_platform_stack_bounds(const char **low, const char **high) {
  *low = *high = NULL;
#if defined(__APPLE__)
  pthread_t self = pthread_self();
  *high = (const char *)pthread_get_stackaddr_np(self); /* the address is the top */
  *low = *high - pthread_get_stacksize_np(self);
  return 1;
#elif defined(__linux__) || defined(__FreeBSD__) || defined(__DragonFly__)
  pthread_attr_t attr;
#if defined(__linux__)
  if (pthread_getattr_np(pthread_self(), &attr) != 0) return 0;
#else
  if (pthread_attr_init(&attr) != 0) return 0;
  if (pthread_attr_get_np(pthread_self(), &attr) != 0) {
    pthread_attr_destroy(&attr);
    return 0;
  }
#endif
  void *addr = NULL;
  size_t size = 0, guard = 0;
  int ok = pthread_attr_getstack(&attr, &addr, &size) == 0;
  pthread_attr_getguardsize(&attr, &guard); /* systems that report the stack with its guard: above it either way */
  pthread_attr_destroy(&attr);
  if (!ok) return 0;
  *low = (const char *)addr + guard;
  *high = (const char *)addr + size;
  return 1;
#else
  return 0;
#endif
}

unsigned xb_platform_cpu_count(void) {
#if defined(__linux__)
  cpu_set_t set;
  if (sched_getaffinity(0, sizeof set, &set) == 0 && CPU_COUNT(&set) > 0) return (unsigned)CPU_COUNT(&set);
#endif
  long n = sysconf(_SC_NPROCESSORS_ONLN);
  return n > 0 ? (unsigned)n : 1u;
}

size_t xb_platform_page_size(void) {
  long n = sysconf(_SC_PAGESIZE);
  return n > 0 ? (size_t)n : 4096;
}

/* A mapping of `size` + `align` bytes, the parts before and after the aligned range given back. */
void *xb_platform_pages_map(size_t size, size_t align) {
  if (size > SIZE_MAX - align) return NULL;
  char *raw = mmap(NULL, size + align, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
  if (raw == MAP_FAILED) return NULL;
  char *p = (char *)(((uintptr_t)raw + align - 1) & ~(uintptr_t)(align - 1));
  if (p > raw) munmap(raw, (size_t)(p - raw));
  size_t tail = (size_t)(raw + size + align - (p + size));
  if (tail) munmap(p + size, tail);
  return p;
}

void xb_platform_pages_unmap(void *p, size_t size) { munmap(p, size); }

/* Linux frees the pages at once (they read as zeros after); macOS counts them as reusable, out of the resident
 * memory, until they are reused (MADV_FREE_REUSE says so); elsewhere the portable advice. */
void xb_platform_pages_decommit(void *p, size_t size) {
#if defined(__linux__)
  madvise(p, size, MADV_DONTNEED);
#elif defined(__APPLE__)
  madvise(p, size, MADV_FREE_REUSABLE);
#else
  posix_madvise(p, size, POSIX_MADV_DONTNEED);
#endif
}

/* The pages of a stack below its frames come back as it touches them: no recommit. Linux frees them at once
 * (MADV_DONTNEED); elsewhere the advice may only mark them (macOS counts them resident until it reclaims them, the BSDs
 * deactivate them), so a new anonymous mapping takes the range's place, which POSIX says removes the pages there. */
void xb_platform_stack_give_back(const char *from, const char *to) {
#if defined(__linux__)
  madvise((void *)(uintptr_t)from, (size_t)(to - from), MADV_DONTNEED);
#else
  mmap((void *)(uintptr_t)from, (size_t)(to - from), PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED,
       -1, 0);
#endif
}

int xb_platform_pages_recommit(void *p, size_t size) {
#if defined(__APPLE__)
  uintptr_t page = xb_platform_page_size(), from = (uintptr_t)p & ~(page - 1); /* whole pages: rounded out */
  uintptr_t to = ((uintptr_t)p + size + page - 1) & ~(page - 1);
  madvise((void *)from, to - from, MADV_FREE_REUSE);
#else
  (void)p;
  (void)size;
#endif
  return 1;
}

size_t xb_platform_resident_bytes(void) {
#if defined(__linux__)
  FILE *f = fopen("/proc/self/statm", "r");
  if (!f) return 0;
  unsigned long pages = 0, resident = 0;
  int got = fscanf(f, "%lu %lu", &pages, &resident);
  fclose(f);
  return got == 2 ? (size_t)resident * xb_platform_page_size() : 0;
#elif defined(__APPLE__)
  mach_task_basic_info_data_t info;
  mach_msg_type_number_t count = MACH_TASK_BASIC_INFO_COUNT;
  if (task_info(mach_task_self(), MACH_TASK_BASIC_INFO, (task_info_t)&info, &count) != KERN_SUCCESS) return 0;
  return (size_t)info.resident_size;
#else
  return 0;
#endif
}

uint64_t xb_platform_memory_free(void) {
#if defined(__APPLE__)
  vm_statistics64_data_t vm;
  mach_msg_type_number_t count = HOST_VM_INFO64_COUNT;
  if (host_statistics64(mach_host_self(), HOST_VM_INFO64, (host_info64_t)&vm, &count) != KERN_SUCCESS) return 0;
  return (uint64_t)vm.free_count * (uint64_t)vm_page_size;
#elif defined(_SC_AVPHYS_PAGES)
  long pages = sysconf(_SC_AVPHYS_PAGES);
  return pages > 0 ? (uint64_t)pages * xb_platform_page_size() : 0;
#else
  return 0;
#endif
}

void xb_platform_os_name(char *buf, size_t n) {
  struct utsname u;
  if (uname(&u) == 0) snprintf(buf, n, "%s %s", u.sysname, u.release);
  else snprintf(buf, n, "POSIX");
}

size_t xb_platform_address_space(void) {
  struct rlimit limit;
  if (getrlimit(RLIMIT_AS, &limit) != 0 || limit.rlim_cur == RLIM_INFINITY || (uint64_t)limit.rlim_cur > SIZE_MAX)
    return SIZE_MAX;
  return (size_t)limit.rlim_cur;
}

struct xb_thread_impl {
  pthread_t thread;
  void (*fn)(void *);
  void *arg;
  uint32_t holders; /* the thread and its starter; when it was detached, the last of them to let go frees it */
};

static void *run_thread(void *p) {
  xb_thread t = p;
  t->fn(t->arg);
  if (xb_atomic_add32(&t->holders, (uint32_t)-1, XB_ACQ_REL) == 1) free(t); /* detached already */
  return NULL;
}

int xb_thread_start(xb_thread *t, size_t stack_size, void (*fn)(void *), void *arg) {
  pthread_attr_t attr;
  *t = malloc(sizeof **t);
  if (!*t) return 0;
  (*t)->fn = fn;
  (*t)->arg = arg;
  (*t)->holders = 2;
  if (stack_size) { /* systems refuse a size below their minimum, and some one that is no whole number of pages */
    long page = sysconf(_SC_PAGESIZE);
    size_t unit = page > 0 ? (size_t)page : 4096u;
    if (stack_size < (size_t)PTHREAD_STACK_MIN) stack_size = (size_t)PTHREAD_STACK_MIN;
    stack_size = (stack_size + unit - 1) / unit * unit;
  }
  int ok = pthread_attr_init(&attr) == 0;
  if (ok) {
    ok = (!stack_size || pthread_attr_setstacksize(&attr, stack_size) == 0) &&
         pthread_create(&(*t)->thread, &attr, run_thread, *t) == 0;
    pthread_attr_destroy(&attr);
  }
  if (!ok) {
    free(*t);
    *t = NULL;
  }
  return ok;
}

void xb_thread_join(xb_thread t) {
  pthread_join(t->thread, NULL);
  free(t);
}

void xb_thread_detach(xb_thread t) {
  pthread_detach(t->thread);
  if (xb_atomic_add32(&t->holders, (uint32_t)-1, XB_ACQ_REL) == 1) free(t); /* it has ended */
}

/* The process's end ends every thread and keeps its exit code (platform.h). */
void xb_platform_threads_wait(void) {}

void xb_thread_yield(void) { sched_yield(); }

struct xb_thread_value_impl {
  pthread_key_t key;
};

int xb_thread_value_new(xb_thread_value *v, void (*done)(void *value)) {
  *v = malloc(sizeof **v);
  if (*v && pthread_key_create(&(*v)->key, done) == 0) return 1;
  free(*v);
  *v = NULL;
  return 0;
}

void xb_thread_value_set(xb_thread_value v, void *value) { pthread_setspecific(v->key, value); }

struct xb_mutex_impl {
  pthread_mutex_t m;
};

int xb_mutex_init(xb_mutex *m) {
  *m = malloc(sizeof **m);
  if (*m && pthread_mutex_init(&(*m)->m, NULL) == 0) return 1;
  free(*m);
  *m = NULL;
  return 0;
}

void xb_mutex_destroy(xb_mutex *m) {
  pthread_mutex_destroy(&(*m)->m);
  free(*m);
}

void xb_mutex_lock(xb_mutex *m) { pthread_mutex_lock(&(*m)->m); }
int xb_mutex_trylock(xb_mutex *m) { return pthread_mutex_trylock(&(*m)->m) == 0; }
void xb_mutex_unlock(xb_mutex *m) { pthread_mutex_unlock(&(*m)->m); }

/* Timed waits measure the monotonic clock: the condition is bound to it where the system can (not macOS, which waits
 * for a relative time instead). */
struct xb_cond_impl {
  pthread_cond_t c;
};

int xb_cond_init(xb_cond *c) {
  pthread_condattr_t attr;
  *c = malloc(sizeof **c);
  if (!*c || pthread_condattr_init(&attr) != 0) {
    free(*c);
    *c = NULL;
    return 0;
  }
#if !defined(__APPLE__)
  int ok = pthread_condattr_setclock(&attr, CLOCK_MONOTONIC) == 0 && pthread_cond_init(&(*c)->c, &attr) == 0;
#else
  int ok = pthread_cond_init(&(*c)->c, &attr) == 0;
#endif
  pthread_condattr_destroy(&attr);
  if (!ok) {
    free(*c);
    *c = NULL;
  }
  return ok;
}

void xb_cond_destroy(xb_cond *c) {
  pthread_cond_destroy(&(*c)->c);
  free(*c);
}

void xb_cond_wait(xb_cond *c, xb_mutex *m) { pthread_cond_wait(&(*c)->c, &(*m)->m); }

int xb_cond_wait_ns(xb_cond *c, xb_mutex *m, int64_t ns) {
  if (ns < 0) ns = 0;
  if (ns > XB_WAIT_NS_MAX) ns = XB_WAIT_NS_MAX;
#if !defined(__APPLE__)
  int64_t deadline = xb_platform_monotonic_ns() + ns;
  struct timespec at = {(time_t)(deadline / XB_NS_PER_SEC), (long)(deadline % XB_NS_PER_SEC)};
  return pthread_cond_timedwait(&(*c)->c, &(*m)->m, &at) != ETIMEDOUT;
#else
  struct timespec in = {(time_t)(ns / XB_NS_PER_SEC), (long)(ns % XB_NS_PER_SEC)};
  return pthread_cond_timedwait_relative_np(&(*c)->c, &(*m)->m, &in) != ETIMEDOUT;
#endif
}

void xb_cond_signal(xb_cond *c) { pthread_cond_signal(&(*c)->c); }
void xb_cond_broadcast(xb_cond *c) { pthread_cond_broadcast(&(*c)->c); }

/* glibc's default lets readers that keep coming starve a waiting writer: its writer-preferring kind is asked for. */
struct xb_rwlock_impl {
  pthread_rwlock_t l;
};

int xb_rwlock_init(xb_rwlock *l) {
  pthread_rwlockattr_t attr;
  *l = malloc(sizeof **l);
  if (!*l || pthread_rwlockattr_init(&attr) != 0) {
    free(*l);
    *l = NULL;
    return 0;
  }
#if defined(__GLIBC__)
  pthread_rwlockattr_setkind_np(&attr, PTHREAD_RWLOCK_PREFER_WRITER_NONRECURSIVE_NP);
#endif
  int ok = pthread_rwlock_init(&(*l)->l, &attr) == 0;
  pthread_rwlockattr_destroy(&attr);
  if (!ok) {
    free(*l);
    *l = NULL;
  }
  return ok;
}

void xb_rwlock_destroy(xb_rwlock *l) {
  pthread_rwlock_destroy(&(*l)->l);
  free(*l);
}

void xb_rwlock_read_lock(xb_rwlock *l) { pthread_rwlock_rdlock(&(*l)->l); }
void xb_rwlock_read_unlock(xb_rwlock *l) { pthread_rwlock_unlock(&(*l)->l); }
void xb_rwlock_write_lock(xb_rwlock *l) { pthread_rwlock_wrlock(&(*l)->l); }
void xb_rwlock_write_unlock(xb_rwlock *l) { pthread_rwlock_unlock(&(*l)->l); }

void xb_platform_local_time(int *hour, int *minute, int *second, int *msec) {
  struct timespec ts;
  clock_gettime(CLOCK_REALTIME, &ts);
  struct tm tm;
  localtime_r(&ts.tv_sec, &tm);
  *hour = tm.tm_hour;
  *minute = tm.tm_min;
  *second = tm.tm_sec;
  *msec = (int)(ts.tv_nsec / 1000000);
}

void xb_platform_local_date(int *year, int *month, int *day) {
  time_t now = time(NULL);
  struct tm tm;
  localtime_r(&now, &tm);
  *year = tm.tm_year + 1900;
  *month = tm.tm_mon + 1;
  *day = tm.tm_mday;
}

/* The arguments are passed through as bytes: the program receives what the
 * shell gave it (UTF-8 under a UTF-8 locale). */
char **xb_platform_args(int argc, char **argv, int *count) {
  *count = argc;
  return argv;
}

int xb_platform_path_separator(char c) { return c == '/'; }

char xb_platform_dir_separator(void) { return '/'; }

const char *xb_platform_eol(void) { return "\n"; }

void xb_platform_with_registers(void (*fn)(void *), void *arg) {
  volatile int returned = 0;
  __builtin_unwind_init(); /* GCC and Clang: every callee-saved register is saved in this frame */
  fn(arg);
  returned = 1; /* a store after the call: fn(arg) is no tail call, which would free the frame first */
  (void)returned;
}

/* The DOS error number of an errno value (see platform.h). */
static int32_t dos_error(int e) {
  static const struct {
    int errno_value;
    int32_t dos;
  } table[] = {
    {ENOENT, 2},  {ENOTDIR, XB_FERR_PATH},  {EMFILE, 4},  {ENFILE, 4},   {EACCES, 5}, {EPERM, 5},
    {EROFS, 5},   {EISDIR, 5},   {EBADF, 6},   {ENOMEM, 8},   {EBUSY, 32}, {ETXTBSY, 32},
    {EEXIST, 80}, {EINVAL, 87},  {ENOSPC, 112}, {ENAMETOOLONG, 206},
#ifdef EDQUOT /* macOS declares it only outside strict POSIX */
    {EDQUOT, 112},
#endif
  };
  for (size_t i = 0; i < sizeof table / sizeof table[0]; ++i)
    if (table[i].errno_value == e) return table[i].dos;
  return XB_FERR_FAILURE;
}

/* The DOS error number of a failed read or write of handle `f`: a handle that is open but whose access does not allow
 * the operation (reading one opened FO_WRITE, writing one opened FO_READ) is "access denied" (5), as on DOS and
 * Windows, where POSIX says EBADF as for a handle that is not open (6). */
static int32_t io_error(xb_file f, int e) {
  return e == EBADF && fcntl((int)f, F_GETFL) != -1 ? 5 : dos_error(e);
}

/* The DOS error number of a failure on `path`: a missing directory on the way is "path not found" (3), as on
 * Windows, where errno says ENOENT whichever part is missing. */
static int32_t path_error(const char *path, int e) {
  const char *slash = strrchr(path, '/');
  if (e != ENOENT || !slash) return dos_error(e);
  size_t len = slash == path ? 1 : (size_t)(slash - path); /* "/name" is in the root */
  char *dir = malloc(len + 1);
  if (!dir) return dos_error(e);
  memcpy(dir, path, len);
  dir[len] = '\0';
  struct stat st;
  int found = stat(dir, &st) == 0 && S_ISDIR(st.st_mode);
  free(dir);
  return found ? dos_error(e) : XB_FERR_PATH;
}

static int open_as(const char *path, int flags, mode_t perms, xb_file *f, int32_t *err) {
  int fd;
  do {
    fd = open(path, flags | O_CLOEXEC, perms);
  } while (fd < 0 && errno == EINTR);
  if (fd < 0) {
    *err = path_error(path, errno);
    return 0;
  }
  *f = fd;
  return 1;
}

int xb_os_file_open(const char *path, int32_t mode, xb_file *f, int32_t *err) {
  static const int access[] = {O_RDONLY, O_WRONLY, O_RDWR};
  if (!open_as(path, access[mode & (FO_WRITE | FO_READWRITE)], 0, f, err)) return 0;
  struct stat st;
  if (fstat((int)*f, &st) == 0 && S_ISDIR(st.st_mode)) { /* a directory opens for reading on POSIX systems only */
    close((int)*f);
    *err = XB_FERR_ACCESS;
    return 0;
  }
  return 1;
}

/* A directory's descriptor that serves only to reach its names: one its user may search but not read (mode 0711)
 * opens too where the system has a flag for it. */
#if defined(O_PATH)
#define DIR_SEARCH O_PATH
#elif defined(O_SEARCH)
#define DIR_SEARCH O_SEARCH
#else
#define DIR_SEARCH O_RDONLY
#endif

/* Whether a file's status is a regular file's, of one name unless `linked`. */
static int is_regular(const struct stat *st, int linked) {
  return S_ISREG(st->st_mode) && (linked || st->st_nlink == 1);
}

/* A descriptor opened O_NONBLOCK (a FIFO without a writer, a terminal do not hold the open) kept when it is a regular
 * file (is_regular), made blocking again; closed otherwise. */
static int regular_fd(int fd, int linked, xb_file *f, int32_t *err) {
  struct stat st;
  int flags = -1;
  if (fstat(fd, &st) != 0 || !is_regular(&st, linked) || (flags = fcntl(fd, F_GETFL)) == -1 ||
      fcntl(fd, F_SETFL, flags & ~O_NONBLOCK) == -1) {
    close(fd);
    *err = XB_FERR_ACCESS;
    return 0;
  }
  *f = fd;
  return 1;
}

/* A name of directory `dir`, opened without following it when it is a symbolic link. */
static int open_beneath(int dir, const char *name, int flags) {
  int fd;
  do {
    fd = openat(dir, name, flags | O_NOFOLLOW | O_NOCTTY | O_CLOEXEC);
  } while (fd < 0 && errno == EINTR);
  return fd;
}

/* Why name `name` of directory `dir` did not open (errno `e`; `folder`: as a directory on the way): a symbolic link is
 * access denied, whatever O_NOFOLLOW made of it (ELOOP, EMLINK, EFTYPE, or ENOTDIR with O_DIRECTORY). */
static int32_t beneath_error(int dir, const char *name, int e, int folder) {
  struct stat st;
  if (fstatat(dir, name, &st, AT_SYMLINK_NOFOLLOW) == 0 && S_ISLNK(st.st_mode)) return XB_FERR_ACCESS;
  return folder && e == ENOENT ? XB_FERR_PATH : dos_error(e);
}

/* The directory holding the last name of `names` (a path beneath `root`, cut at each '/' here), reached from `root`
 * one name at a time without a link, and that name in `*last`; -1 with the error when it is not reached (the names'
 * rule is the caller's: platform/blocking.c). */
static int last_folder(const char *root, char *names, char **last, int32_t *err) {
  int dir;
  do {
    dir = open(root, DIR_SEARCH | O_DIRECTORY | O_CLOEXEC);
  } while (dir < 0 && errno == EINTR);
  if (dir < 0) *err = errno == ENOENT ? XB_FERR_PATH : dos_error(errno);
  char *slash;
  while (dir >= 0 && (slash = strchr(names, '/')) != NULL) {
    *slash = '\0';
    int fd = open_beneath(dir, names, DIR_SEARCH | O_DIRECTORY);
    if (fd < 0) *err = beneath_error(dir, names, errno, 1);
    close(dir);
    dir = fd;
    names = slash + 1;
  }
  *last = names;
  return dir;
}

/* With `f`, the file opened; else its identity in `*id` from its status, its folders alone opened. */
int xb_os_file_regular(const char *root, const char *rel, int linked, xb_file *f, xb_file_id *id, int32_t *err) {
  struct stat st;
  if (!root) {
    if (f) return open_as(rel, O_RDONLY | O_NONBLOCK | O_NOCTTY, 0, f, err) && regular_fd((int)*f, 1, f, err);
    if (stat(rel, &st) != 0) {
      *err = path_error(rel, errno);
      return 0;
    }
  } else {
    size_t len = strlen(rel);
    char *names = malloc(len + 1), *last;
    if (!names) {
      *err = XB_FERR_MEMORY;
      return 0;
    }
    memcpy(names, rel, len + 1);
    int dir = last_folder(root, names, &last, err), fd = -1, found = 0;
    if (dir >= 0 && f) {
      fd = open_beneath(dir, last, O_RDONLY | O_NONBLOCK);
      if (fd < 0) *err = beneath_error(dir, last, errno, 0);
    } else if (dir >= 0) {
      found = fstatat(dir, last, &st, AT_SYMLINK_NOFOLLOW) == 0;
      if (!found) *err = dos_error(errno);
    }
    if (dir >= 0) close(dir);
    free(names);
    if (f) return fd >= 0 && regular_fd(fd, linked, f, err);
    if (!found) return 0;
  }
  if (!is_regular(&st, linked || !root)) {
    *err = XB_FERR_ACCESS;
    return 0;
  }
  id->volume = (uint64_t)st.st_dev;
  id->index = (uint64_t)st.st_ino;
  return 1;
}

int xb_os_file_open_always(const char *path, int32_t mode, xb_file *f, int32_t *err) {
  (void)mode; /* the sharing is xb_platform_file_share's on POSIX systems */
  return open_as(path, O_RDWR | O_CREAT, 0666, f, err);
}

int xb_os_file_create(const char *path, int32_t attr, xb_file *f, int32_t *err) {
  return open_as(path, O_RDWR | O_CREAT | O_TRUNC, attr & XB_FA_READONLY ? 0444 : 0666, f, err);
}

int64_t xb_os_file_read(xb_file f, void *buf, size_t n, int32_t *err) {
  ssize_t got;
  do {
    got = read((int)f, buf, n);
  } while (got < 0 && errno == EINTR);
  if (got < 0) *err = io_error(f, errno);
  return got;
}

int64_t xb_os_file_read_at(xb_file f, int64_t pos, void *buf, size_t n, int32_t *err) {
  ssize_t got;
  do {
    got = pread((int)f, buf, n, (off_t)pos);
  } while (got < 0 && errno == EINTR);
  if (got < 0) *err = io_error(f, errno);
  return got;
}

/* Writes all `n` bytes at `pos` (-1: at the file's position). */
static int write_all(xb_file f, int64_t pos, const void *buf, size_t n, int32_t *err) {
  const char *p = buf;
  while (n > 0) {
    ssize_t put = pos < 0 ? write((int)f, p, n) : pwrite((int)f, p, n, (off_t)pos);
    if (put < 0 && errno == EINTR) continue;
    if (put <= 0) {
      *err = put < 0 ? io_error(f, errno) : XB_FERR_DISK_FULL; /* nothing written: no room */
      return 0;
    }
    p += put;
    if (pos >= 0) pos += put;
    n -= (size_t)put;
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
  static const int whence[] = {SEEK_SET, SEEK_CUR, SEEK_END};
  if ((off_t)offset != offset) { /* past what this system's offsets hold */
    *err = 25;
    return -1;
  }
  off_t pos = lseek((int)f, (off_t)offset, whence[origin]);
  if (pos < 0) *err = errno == EINVAL ? 25 : dos_error(errno);
  return pos;
}

int xb_os_file_share(xb_file f, int kind, int32_t *err) {
  int how = kind == XB_LOCK_WRITE ? LOCK_EX | LOCK_NB : kind == XB_LOCK_READ ? LOCK_SH | LOCK_NB : LOCK_UN;
  int r;
  do {
    r = flock((int)f, how);
  } while (r != 0 && errno == EINTR);
  if (r == 0) return 1;
  *err = errno == EWOULDBLOCK ? XB_FERR_SHARING : dos_error(errno);
  return 0;
}

int xb_os_file_lock(xb_file f, uint64_t pos, uint64_t len, int kind, int32_t *err) {
  if ((uint64_t)(off_t)pos != pos || (uint64_t)(off_t)len != len) {
    *err = 87;
    return 0;
  }
  struct flock l;
  memset(&l, 0, sizeof l);
  l.l_type = (short)(kind == XB_LOCK_WRITE ? F_WRLCK : kind == XB_LOCK_READ ? F_RDLCK : F_UNLCK);
  l.l_whence = SEEK_SET;
  l.l_start = (off_t)pos;
  l.l_len = (off_t)len;
  int r;
  do {
    r = fcntl((int)f, F_SETLK, &l);
  } while (r != 0 && errno == EINTR);
  if (r == 0) return 1;
  *err = errno == EACCES || errno == EAGAIN ? XB_FERR_LOCKED : dos_error(errno);
  return 0;
}

int xb_platform_locks_per_handle(void) { return 0; }

int xb_os_file_id(xb_file f, xb_file_id *id, int32_t *err) {
  struct stat st;
  if (fstat((int)f, &st) != 0) {
    *err = dos_error(errno);
    return 0;
  }
  id->volume = (uint64_t)st.st_dev;
  id->index = (uint64_t)st.st_ino;
  return 1;
}

int xb_os_path_id(const char *path, xb_file_id *id, int32_t *err) {
  struct stat st;
  if (stat(path, &st) != 0) {
    *err = path_error(path, errno);
    return 0;
  }
  id->volume = (uint64_t)st.st_dev;
  id->index = (uint64_t)st.st_ino;
  return 1;
}

void xb_platform_sleep_ms(uint32_t ms) {
  struct timespec t = {(time_t)(ms / 1000), (long)(ms % 1000) * 1000000L};
  if (ms == 0) t.tv_nsec = 1000; /* the shortest pause the clock gives */
  while (nanosleep(&t, &t) != 0 && errno == EINTR) {
  }
}

#if defined(__linux__)
/* The futex's timeout (relative: CLOCK_MONOTONIC's) as the kernel reads it, whatever the C library's time_t: a 32-bit
 * system has futex_time64 (Linux 5.1), of two 64-bit fields, and on an older kernel (ENOSYS) the futex of two longs
 * (a newer 32-bit system has only the first); a 64-bit system (and x32) only the futex, of its struct timespec. Any
 * return: the caller tests its condition again. */
void xb_platform_addr_wait(const uint32_t *addr, uint32_t expected, int64_t ns) {
  if (ns > XB_WAIT_NS_MAX) ns = XB_WAIT_NS_MAX;
  int64_t sec = ns / XB_NS_PER_SEC, nsec = ns % XB_NS_PER_SEC;
#if defined(SYS_futex_time64)
  struct {
    int64_t sec, nsec;
  } in64 = {sec, nsec};
  if (syscall(SYS_futex_time64, addr, FUTEX_WAIT_PRIVATE, expected, ns < 0 ? NULL : &in64, NULL, 0) == 0 ||
      errno != ENOSYS)
    return;
#if defined(SYS_futex)
  struct {
    long sec, nsec;
  } in32 = {(long)sec, (long)nsec}; /* XB_WAIT_NS_MAX's seconds fit */
  syscall(SYS_futex, addr, FUTEX_WAIT_PRIVATE, expected, ns < 0 ? NULL : &in32, NULL, 0);
#endif
#else
  struct timespec in = {(time_t)sec, (long)nsec};
  syscall(SYS_futex, addr, FUTEX_WAIT_PRIVATE, expected, ns < 0 ? NULL : &in, NULL, 0);
#endif
}

void xb_platform_addr_wake(const uint32_t *addr) { /* the thread that sleeps on the word, if any (core/sync.c) */
#if defined(SYS_futex)
  syscall(SYS_futex, addr, FUTEX_WAKE_PRIVATE, 1, NULL, NULL, 0);
#else
  syscall(SYS_futex_time64, addr, FUTEX_WAKE_PRIVATE, 1, NULL, NULL, 0);
#endif
}
#endif

int xb_os_file_truncate(xb_file f, int64_t size, int32_t *err) {
  if ((off_t)size != size) {
    *err = 25;
    return 0;
  }
  int r;
  do {
    r = ftruncate((int)f, (off_t)size);
  } while (r != 0 && errno == EINTR);
  if (r == 0) return 1;
  *err = dos_error(errno);
  return 0;
}

int xb_os_file_close(xb_file f, int32_t *err) {
  if (close((int)f) == 0 || errno == EINTR) return 1; /* after EINTR the descriptor is closed, as on Linux */
  *err = dos_error(errno);
  return 0;
}

int xb_os_file_sync(xb_file f, int32_t *err) {
  int r;
#if defined(__APPLE__) /* fsync leaves the data in the drive's cache there; a file system without it: fsync */
  if (fcntl((int)f, F_FULLFSYNC) == 0) return 1;
#endif
  do {
    r = fsync((int)f);
  } while (r != 0 && errno == EINTR);
  if (r == 0 || errno == EINVAL) return 1; /* EINVAL: a file that cannot be synchronized (a pipe), nothing held */
  *err = dos_error(errno);
  return 0;
}

int xb_os_file_erase(const char *path, int32_t *err) {
  struct stat st;
  if (lstat(path, &st) == 0 && S_ISDIR(st.st_mode)) {
    *err = XB_FERR_ACCESS;
    return 0;
  }
  if (unlink(path) == 0) return 1;
  *err = path_error(path, errno);
  return 0;
}

int xb_os_file_rename(const char *from, const char *to, int32_t *err) {
  struct stat target, source;
  if (lstat(to, &target) == 0 &&
      (lstat(from, &source) != 0 || source.st_dev != target.st_dev || source.st_ino != target.st_ino)) {
    *err = XB_FERR_ACCESS;
    return 0;
  }
  if (rename(from, to) == 0) return 1;
  int e = errno;
  *err = path_error(from, e);
  if (*err != XB_FERR_PATH) *err = path_error(to, e);
  return 0;
}

/* The entry of a file whose status is `st` and whose name is `name`. */
static void fill_entry(xb_dir_entry *e, const char *name, const struct stat *st) {
  e->name = name;
  e->size = S_ISREG(st->st_mode) ? (int64_t)st->st_size : 0;
  e->attrs = 0;
  if (S_ISDIR(st->st_mode)) e->attrs |= XB_FA_DIRECTORY;
  if (S_ISREG(st->st_mode)) e->attrs |= XB_FA_ARCHIVE;
  if (!(st->st_mode & S_IWUSR)) e->attrs |= XB_FA_READONLY;
  if (name[0] == '.' && strcmp(name, ".") != 0 && strcmp(name, "..") != 0) e->attrs |= XB_FA_HIDDEN;
  struct tm tm;
  time_t t = st->st_mtime;
  localtime_r(&t, &tm);
  e->year = tm.tm_year + 1900;
  e->month = tm.tm_mon + 1;
  e->day = tm.tm_mday;
  e->hour = tm.tm_hour;
  e->minute = tm.tm_min;
  e->second = tm.tm_sec;
}

/* The status of a path, or of the link itself when it leads nowhere. */
static int status_of(const char *path, struct stat *st) { return stat(path, st) == 0 || lstat(path, st) == 0; }

int xb_os_file_info(const char *path, char *name, xb_dir_entry *e, int32_t *err) {
  struct stat st;
  if (!status_of(path, &st)) {
    *err = path_error(path, errno);
    return 0;
  }
  fill_entry(e, name, &st);
  return 1;
}

struct xb_dir_impl {
  DIR *dir;
  char *path; /* the directory, then the name of the entry being read */
  size_t dirLen, cap;
};

int xb_os_dir_open(const char *path, xb_dir *d, int32_t *err) {
  const char *dirPath = path[0] ? path : ".";
  DIR *dir = opendir(dirPath);
  if (!dir) {
    *err = dos_error(errno);
    return 0;
  }
  xb_dir out = malloc(sizeof *out);
  size_t len = strlen(dirPath), cap = len + 2; /* the directory, a separator and the terminator */
  char *buf = out ? malloc(cap) : NULL;
  if (!buf) {
    free(out);
    closedir(dir);
    *err = XB_FERR_MEMORY;
    return 0;
  }
  memcpy(buf, dirPath, len);
  if (buf[len - 1] != '/') buf[len++] = '/';
  buf[len] = '\0';
  out->dir = dir;
  out->path = buf;
  out->dirLen = len;
  out->cap = cap;
  *d = out;
  return 1;
}

int xb_os_dir_next(xb_dir d, xb_dir_entry *e) {
  for (;;) {
    struct dirent *de = readdir(d->dir);
    if (!de) return 0;
    size_t len = strlen(de->d_name);
    if (d->dirLen + len + 1 > d->cap) {
      char *grown = realloc(d->path, d->dirLen + len + 1);
      if (!grown) return 0;
      d->path = grown;
      d->cap = d->dirLen + len + 1;
    }
    memcpy(d->path + d->dirLen, de->d_name, len + 1);
    struct stat st;
    if (status_of(d->path, &st)) { /* one that vanished since it was listed is left out */
      fill_entry(e, d->path + d->dirLen, &st);
      return 1;
    }
  }
}

void xb_os_dir_close(xb_dir d) {
  closedir(d->dir);
  free(d->path);
  free(d);
}

int xb_os_names_may_differ_by_case(void) { return 1; }

const char *xb_os_dir_next_name(xb_dir d) {
  struct dirent *de = readdir(d->dir);
  return de ? de->d_name : NULL;
}

int xb_os_names_case_sensitive(const char *dir) {
#if defined(_PC_CASE_SENSITIVE)
  return pathconf(dir[0] ? dir : ".", _PC_CASE_SENSITIVE) != 0;
#else
  (void)dir;
  return 1;
#endif
}

char *xb_os_cwd(int32_t *err) {
  for (size_t cap = 256;; cap *= 2) {
    char *buf = malloc(cap);
    if (!buf) {
      *err = 8;
      return NULL;
    }
    if (getcwd(buf, cap)) return buf;
    free(buf);
    if (errno != ERANGE) {
      *err = dos_error(errno);
      return NULL;
    }
  }
}

int xb_os_chdir(const char *path, int32_t *err) {
  if (chdir(path) == 0) return 1;
  *err = dos_error(errno);
  return 0;
}

int xb_os_dir_make(const char *path, int32_t *err) {
  if (mkdir(path, 0777) == 0) return 1;
  *err = errno == EEXIST ? XB_FERR_ACCESS : path_error(path, errno);
  return 0;
}

int xb_os_dir_remove(const char *path, int32_t *err) {
  if (rmdir(path) == 0) return 1;
  int e = errno; /* entries in it, a file, or "." (EINVAL): access denied, as DOS says */
  if (e == ENOENT) *err = XB_FERR_PATH;
  else if (e == ENOTEMPTY || e == EEXIST || e == ENOTDIR || e == EINVAL) *err = XB_FERR_ACCESS;
  else *err = dos_error(e);
  return 0;
}

int xb_platform_drive(void) { return 0; }

int xb_platform_drive_exists(int letter) {
  (void)letter;
  return 0;
}

char *xb_platform_host_name(void) {
  char name[256];
  if (gethostname(name, sizeof name) != 0) return NULL;
  name[sizeof name - 1] = '\0'; /* a name cut to fit may lack its NUL */
  size_t len = strlen(name);
  char *out = len ? malloc(len + 1) : NULL;
  if (out) memcpy(out, name, len + 1);
  return out;
}

int xb_os_disk_free(int drive, int64_t *bytes, int32_t *err) {
  struct statvfs fs;
  (void)drive;
  if (statvfs(".", &fs) != 0) {
    *err = dos_error(errno);
    return 0;
  }
  *bytes = (int64_t)fs.f_bavail * (int64_t)fs.f_frsize;
  return 1;
}

/* The terminal, while the VT driver has it: the modes found and the two it sets, the pipe the signals' handlers wake a
 * wait for input through, what they tell (TERM_TTY_*), the bytes that set the output's modes and put them back, and the
 * signals' dispositions found. What a handler reads is set before the handlers are installed or by single stores. */
static struct {
  volatile sig_atomic_t open, mode, changed;
  struct termios found, keysModes, rawModes;
  int wake[2];
  uint32_t events;
  const char *volatile enter, *volatile stop, *volatile end;
} tty = {.wake = {-1, -1}};

/* The signals that end the program, after which the terminal is put back; then those that stop it, continue it and
 * tell a new size. Each is handled only where the program found its default action (an ignored one stays ignored,
 * another program's handler, a debugger's or a sanitizer's, stays), and found again at the end. */
static const int kEndSignals[] = {SIGHUP, SIGINT, SIGQUIT, SIGTERM, SIGILL, SIGABRT, SIGFPE, SIGSEGV, SIGBUS};
static const int kOtherSignals[] = {SIGTSTP, SIGCONT, SIGWINCH};
#define END_SIGNALS (sizeof kEndSignals / sizeof kEndSignals[0])
#define TTY_SIGNALS (END_SIGNALS + sizeof kOtherSignals / sizeof kOtherSignals[0])
static struct sigaction ttyFound[TTY_SIGNALS];
static int ttyHandled[TTY_SIGNALS];

/* Writes a whole string to the standard output: async-signal-safe. */
static void tty_write(const char *text) {
  if (!text) return;
  size_t n = 0;
  while (text[n]) ++n;
  while (n) {
    ssize_t w = write(1, text, n);
    if (w < 0 && errno == EINTR) continue;
    if (w <= 0) return;
    text += w;
    n -= (size_t)w;
  }
}

static const struct termios *tty_modes(int mode) {
  return mode == TERM_TTY_RAW ? &tty.rawModes : mode == TERM_TTY_KEYS ? &tty.keysModes : &tty.found;
}

/* The input's modes as found, after `text` (async-signal-safe; SIGTTOU is held off in the handlers, so a program in
 * the background puts them back too). A sequence the program's output was in the middle of is cancelled first (CAN). */
static void tty_put_back(const char *text) {
  if (text) tty_write("\x18");
  tty_write(text);
  if (tty.changed) tcsetattr(0, TCSADRAIN, &tty.found);
}

/* The terminal taken again after a stop, when the program is in its foreground (continued in the background it waits
 * for its turn there: the shell's `fg` continues it again); whether it was. */
static int tty_take_again(void) {
  if (tcgetpgrp(0) != getpgrp()) return 0;
  if (tty.changed) tcsetattr(0, TCSADRAIN, tty_modes(tty.mode));
  tty_write(tty.enter);
  return 1;
}

static void tty_tell(uint32_t event) {
  xb_atomic_or32(&tty.events, event, XB_RELEASE);
  char b = 1;
  ssize_t w = write(tty.wake[1], &b, 1);
  (void)w; /* a full pipe already wakes the wait */
}

static void on_end_signal(int sig) {
  if (tty.open) {
    tty.open = 0;
    tty_put_back(tty.end);
  }
  raise(sig); /* the handler was reset (SA_RESETHAND): the signal's own action ends the program */
}

static void on_stop(int sig) {
  int saved = errno;
  tty_put_back(tty.stop);
  struct sigaction dfl, mine;
  memset(&dfl, 0, sizeof dfl);
  dfl.sa_handler = SIG_DFL;
  sigemptyset(&dfl.sa_mask);
  sigaction(sig, &dfl, &mine);
  sigset_t s;
  sigemptyset(&s);
  sigaddset(&s, sig);
  sigprocmask(SIG_UNBLOCK, &s, NULL);
  raise(sig); /* stopped here until SIGCONT */
  sigprocmask(SIG_BLOCK, &s, NULL);
  sigaction(sig, &mine, NULL);
  if (tty_take_again()) tty_tell(TERM_TTY_CONTINUED);
  errno = saved;
}

static void on_continue(int sig) {
  (void)sig;
  int saved = errno;
  if (tty_take_again()) tty_tell(TERM_TTY_CONTINUED);
  errno = saved;
}

static void on_resize(int sig) {
  (void)sig;
  int saved = errno;
  tty_tell(TERM_TTY_RESIZED);
  errno = saved;
}

static void tty_at_exit(void) {
  if (!tty.open) return;
  tty.open = 0;
  tty_put_back(tty.end);
}

static int tty_signal(size_t k) { return k < END_SIGNALS ? kEndSignals[k] : kOtherSignals[k - END_SIGNALS]; }

/* A signal's handler, where its default action was found: `ends` one that ends the program (reset to the signal's
 * own action as it runs), else one after which the calls it interrupted go on. */
static void tty_handle(size_t k, void (*handler)(int), int ends) {
  struct sigaction a;
  memset(&a, 0, sizeof a);
  a.sa_handler = handler;
  a.sa_flags = ends ? (int)SA_RESETHAND : SA_RESTART;
  sigemptyset(&a.sa_mask);
  sigaddset(&a.sa_mask, SIGTTOU); /* the modes are set even from the background */
  ttyHandled[k] = sigaction(tty_signal(k), NULL, &ttyFound[k]) == 0 && !(ttyFound[k].sa_flags & SA_SIGINFO) &&
                  ttyFound[k].sa_handler == SIG_DFL && sigaction(tty_signal(k), &a, NULL) == 0;
}

/* Sets the input's modes from a thread of the program, which a SIGTTOU would stop were the program not in the
 * terminal's foreground (blocked meanwhile: the system then sets them without one). */
static void tty_set(const struct termios *modes) {
  sigset_t ttou, was;
  sigemptyset(&ttou);
  sigaddset(&ttou, SIGTTOU);
  pthread_sigmask(SIG_BLOCK, &ttou, &was);
  tcsetattr(0, TCSADRAIN, modes);
  pthread_sigmask(SIG_SETMASK, &was, NULL);
}

int xb_platform_tty_open(void) {
  if (tty.open || !isatty(0) || !isatty(1) || tcgetpgrp(0) != getpgrp() || tcgetattr(0, &tty.found) != 0) return 0;
  if (tty.wake[0] < 0) {
    if (pipe(tty.wake) != 0) return 0;
    for (int k = 0; k < 2; ++k) {
      fcntl(tty.wake[k], F_SETFL, fcntl(tty.wake[k], F_GETFL) | O_NONBLOCK);
      fcntl(tty.wake[k], F_SETFD, FD_CLOEXEC);
    }
    atexit(tty_at_exit);
  }
  tty.keysModes = tty.found;
  tty.keysModes.c_iflag &= ~(tcflag_t)(IGNBRK | BRKINT | PARMRK | ISTRIP | INLCR | IGNCR | ICRNL | IXON);
  tty.keysModes.c_lflag &= ~(tcflag_t)(ECHO | ECHONL | ICANON | IEXTEN);
  tty.keysModes.c_cflag = (tty.keysModes.c_cflag & ~(tcflag_t)(CSIZE | PARENB)) | CS8;
  tty.keysModes.c_cc[VMIN] = 1;
  tty.keysModes.c_cc[VTIME] = 0;
  tty.rawModes = tty.keysModes;
  tty.rawModes.c_lflag &= ~(tcflag_t)ISIG;
  tty.mode = TERM_TTY_FOUND;
  tty.changed = 0;
  tty.enter = tty.stop = tty.end = NULL;
  tty.open = 1;
  for (size_t k = 0; k < TTY_SIGNALS; ++k)
    tty_handle(k, k < END_SIGNALS ? on_end_signal : tty_signal(k) == SIGTSTP ? on_stop
                                                    : tty_signal(k) == SIGCONT ? on_continue
                                                                               : on_resize,
               k < END_SIGNALS);
  return 1;
}

void xb_platform_tty_close(void) {
  if (!tty.open) return;
  for (size_t k = 0; k < TTY_SIGNALS; ++k)
    if (ttyHandled[k]) sigaction(tty_signal(k), &ttyFound[k], NULL);
  tty.open = 0;
  if (tty.changed) tty_set(&tty.found);
}

void xb_platform_tty_mode(int mode, const char *enter, const char *stop, const char *end) {
  if (!tty.open) return;
  tty.enter = enter;
  tty.stop = stop;
  tty.end = end;
  if (mode != TERM_TTY_FOUND) tty.changed = 1;
  tty.mode = mode;
  if (tty.changed) tty_set(tty_modes(mode));
}

int xb_platform_tty_size(int32_t *rows, int32_t *cols) {
  struct winsize w;
  if (ioctl(1, TIOCGWINSZ, &w) != 0 || !w.ws_row || !w.ws_col) return 0;
  *rows = w.ws_row;
  *cols = w.ws_col;
  return 1;
}

int xb_platform_tty_erase(void) {
  cc_t erase = tty.found.c_cc[VERASE];
  return erase && erase != _POSIX_VDISABLE ? erase : 0x7F;
}

int xb_platform_tty_stderr(void) { return isatty(2); }

unsigned xb_platform_tty_events(void) { return xb_atomic_xchg32(&tty.events, 0, XB_ACQUIRE); }

void *xb_platform_library_open(const char *file, char *why, size_t n) {
  void *library = dlopen(file, RTLD_NOW | RTLD_LOCAL);
  if (!library && n) {
    const char *reason = dlerror();
    size_t named = strlen(file); /* dlerror's text names the file first: the reason alone */
    if (reason && strncmp(reason, file, named) == 0 && strncmp(reason + named, ": ", 2) == 0) reason += named + 2;
    snprintf(why, n, "%s", reason ? reason : "cannot be loaded");
  }
  return library;
}

void *xb_platform_library_symbol(void *library, const char *name) { return dlsym(library, name); }

const char *xb_platform_terminal_driver(void) { return "VT"; }

/* Windows' console has no counterpart here: its driver does not open (the VT driver serves the terminal). */
int xb_platform_console_open(void) { return 0; }

void xb_platform_console_close(void) {}

void xb_platform_console_suspend(void) {}

void xb_platform_console_resume(void) {}

void xb_platform_console_raw(void) {}

void xb_platform_console_home(void) {}

int xb_platform_console_size(int32_t *rows, int32_t *cols) {
  (void)rows;
  (void)cols;
  return 0;
}

int xb_platform_console_resize(int32_t rows, int32_t cols) {
  (void)rows;
  (void)cols;
  return 0;
}

int64_t xb_os_console_read(xb_console_event *events, size_t n, int64_t ns) {
  (void)events;
  (void)n;
  (void)ns;
  return -1;
}

void xb_platform_console_cells(int32_t row, int32_t col, const uint16_t *chars, const uint16_t *attrs, int32_t n) {
  (void)row;
  (void)col;
  (void)chars;
  (void)attrs;
  (void)n;
}

void xb_platform_console_cursor(int32_t row, int32_t col, int32_t size) {
  (void)row;
  (void)col;
  (void)size;
}

void xb_platform_console_title(const char *utf8) { (void)utf8; }

void xb_platform_console_text(const char *utf8, size_t len) {
  (void)utf8;
  (void)len;
}

/* poll() for the time (whole milliseconds, rounded up, at most INT_MAX), then one read(). While the VT driver has the
 * terminal, a signal's handler wakes the wait through its pipe (0 then). */
int64_t xb_os_input_read(void *buf, size_t n, int64_t ns) {
  struct pollfd in[2] = {{0, POLLIN, 0}, {tty.wake[0], POLLIN, 0}};
  int64_t ms = ns <= 0 ? 0 : (ns + XB_NS_PER_MS - 1) / XB_NS_PER_MS;
  if (ms > INT_MAX) ms = INT_MAX;
  int ready;
  do {
    ready = poll(in, tty.wake[0] >= 0 ? 2 : 1, (int)ms);
  } while (ready < 0 && errno == EINTR);
  if (ready < 0) return -1;
  if (tty.wake[0] >= 0 && (in[1].revents & POLLIN)) {
    char drain[16];
    while (read(tty.wake[0], drain, sizeof drain) > 0) {
    }
  }
  if (ready == 0 || !(in[0].revents & (POLLIN | POLLHUP | POLLERR))) return 0;
  ssize_t got;
  do {
    got = read(0, buf, n);
  } while (got < 0 && errno == EINTR);
  return got > 0 ? got : -1;
}

#if !defined(P_tmpdir)
#define P_tmpdir "/tmp"
#endif

/* A print job: its bytes in a temporary file until it ends, then `lp` takes the file (no pipe: a printer command that
 * fails would end the program with SIGPIPE). */
struct xb_spool_impl {
  int fd;
  char path[sizeof P_tmpdir + 16];
};

int xb_os_spool_open(xb_spool *s, int32_t *err) {
  xb_spool out = malloc(sizeof *out);
  if (!out) {
    *err = 8;
    return 0;
  }
  snprintf(out->path, sizeof out->path, "%s/xbprintXXXXXX", P_tmpdir);
  out->fd = mkstemp(out->path);
  if (out->fd < 0) {
    *err = dos_error(errno);
    free(out);
    return 0;
  }
  *s = out;
  return 1;
}

int xb_os_spool_write(xb_spool s, const void *buf, size_t n, int32_t *err) {
  return write_all((xb_file)s->fd, -1, buf, n, err);
}

int xb_os_spool_end(xb_spool s) {
  close(s->fd);
  char command[sizeof s->path + 32];
  snprintf(command, sizeof command, "lp -s -o raw '%s' >/dev/null 2>&1", s->path); /* as written, as Windows' */
  int handed = xb_os_run(command) == 0;
  unlink(s->path);
  free(s);
  return handed;
}

/* A default destination of the spooler (`lpstat -d` names one). */
int xb_os_spool_ready(void) { return xb_os_run("lpstat -d 2>/dev/null | grep -q 'destination:'") == 0; }

int xb_os_run(const char *command) {
  int status = system(command);
  if (status == -1) return -1;
  return WIFEXITED(status) ? WEXITSTATUS(status) : -1;
}

char *xb_platform_getenv(const char *name) {
  const char *v = getenv(name);
  if (!v) return NULL;
  size_t len = strlen(v);
  char *copy = malloc(len + 1);
  if (copy) memcpy(copy, v, len + 1);
  return copy;
}

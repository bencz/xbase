/* Operating-system services. Each platform directory implements this
 * interface completely (posix/, win32/); nothing outside platform/ uses OS
 * APIs directly. */
#ifndef XB_PLATFORM_H
#define XB_PLATFORM_H

#include <stddef.h>
#include <stdint.h>
#include <stdio.h>

#include "fileio.ch"
#include "terminal.ch"

/* XB_NOINLINE keeps a rare path out of a hot function, which then needs no
 * frame of its own. XB_SCANS_STACKS marks the function that reads other
 * threads' stacks word by word (the collector's conservative scan): what it
 * reads may be written meanwhile (a blocked thread's results and buffers, never
 * the addresses it scans for) and lies between the variables of frames, which
 * the address and thread sanitizers would report. */
#if defined(_MSC_VER)
#define XB_THREAD_LOCAL __declspec(thread)
#define XB_NOINLINE __declspec(noinline)
#else
#define XB_THREAD_LOCAL _Thread_local
#define XB_NOINLINE __attribute__((noinline))
#endif
#if defined(__clang__) || (defined(__GNUC__) && __GNUC__ >= 8)
#define XB_SCANS_STACKS __attribute__((no_sanitize("address", "thread")))
#else
#define XB_SCANS_STACKS
#endif

/* Synchronization between threads. Each kind is created by its init function (0: no memory or no system object
 * available; the handle is then NULL) and freed by its destroy function, which nothing may be waiting on. The lock
 * functions never fail. No lock is recursive: the thread holding one never asks for it again (not even a second read
 * lock of a reader-writer lock, which waits behind a waiting writer). */

#define XB_NS_PER_SEC INT64_C(1000000000)
#define XB_NS_PER_MS INT64_C(1000000)
#define XB_NS_PER_US INT64_C(1000)

/* A mutex. */
typedef struct xb_mutex_impl *xb_mutex;
int xb_mutex_init(xb_mutex *m);
void xb_mutex_destroy(xb_mutex *m);
void xb_mutex_lock(xb_mutex *m);
int xb_mutex_trylock(xb_mutex *m); /* 1: taken, without waiting */
void xb_mutex_unlock(xb_mutex *m);

/* A condition variable, waited on with a mutex the waiter holds, which is released while it waits and taken again
 * before the wait returns. A wait may also return without a signal: the waiter tests its condition again.
 * xb_cond_wait_ns gives up after `ns` nanoseconds of the monotonic clock: 0 when it timed out. */
typedef struct xb_cond_impl *xb_cond;
#define XB_WAIT_NS_MAX ((int64_t)1 << 60) /* a longer timed wait is this long (about 36 years) */
int xb_cond_init(xb_cond *c);
void xb_cond_destroy(xb_cond *c);
void xb_cond_wait(xb_cond *c, xb_mutex *m);
int xb_cond_wait_ns(xb_cond *c, xb_mutex *m, int64_t ns);
void xb_cond_signal(xb_cond *c);    /* wakes one waiter, if any */
void xb_cond_broadcast(xb_cond *c); /* wakes them all */

/* A reader-writer lock: many readers, or one writer. Where the system lets the kind be chosen (glibc), a waiting
 * writer goes before readers that come after it; elsewhere the system's own policy decides. */
typedef struct xb_rwlock_impl *xb_rwlock;
int xb_rwlock_init(xb_rwlock *l);
void xb_rwlock_destroy(xb_rwlock *l);
void xb_rwlock_read_lock(xb_rwlock *l);
void xb_rwlock_read_unlock(xb_rwlock *l);
void xb_rwlock_write_lock(xb_rwlock *l);
void xb_rwlock_write_unlock(xb_rwlock *l);

/* Runs fn(arg), which may block the calling thread (a file's I/O, a wait), so that a collection does not wait for it:
 * the runtime provides it (gc.c). fn allocates nothing and changes no reference; it may read and write objects the
 * thread keeps rooted (a buffer a read fills), which do not move meanwhile. Nested, it simply calls fn. A worker of the
 * scheduler that runs it keeps its place while fn returns soon, and gives it to another when fn blocks (the monitor
 * finds it there: XB_BLOCK_MAY, core/sched.h); xb_sleeping_run is the same for what waits (a park, a pause, a
 * command), whose worker gives its place at once; xb_waiting_run for a short wait (for a lock of the runtime's, held a
 * moment), which keeps the worker's place. */
void xb_blocking_run(void (*fn)(void *), void *arg);
void xb_sleeping_run(void (*fn)(void *), void *arg);
void xb_waiting_run(void (*fn)(void *), void *arg);

/* fflush(stream) as a blocking operation (a full pipe holds it): the standard output before the standard error is
 * written, the program's output at its end. */
void xb_platform_flush(FILE *stream);

/* Threads. xb_thread_start runs fn(arg) on a new thread whose stack can grow to `stack_size` bytes (reserved, committed
 * as it is used; rounded up to the system's page and minimum; 0: the system's default): 0 when it could not be
 * created. xb_thread_join waits for the thread to end
 * and frees it; xb_thread_detach lets it go, freed when it ends (it may have ended already): every thread started is
 * joined or detached once. xb_thread_yield lets another thread that is ready run on the caller's processor (a
 * waiter's back-off). */
typedef struct xb_thread_impl *xb_thread;
int xb_thread_start(xb_thread *t, size_t stack_size, void (*fn)(void *), void *arg);
void xb_thread_join(xb_thread t);
void xb_thread_detach(xb_thread t);
/* Waits until every thread detached so far has ended at the system's level (past its last instruction), for the
 * process to end alone: on Windows a thread that ends while the process exits can give the process its own exit code
 * instead of the one the program set. POSIX systems end every thread with the process and keep the code given: nothing
 * to wait for. Called when those threads are known to be leaving (the program's end waited for them). */
void xb_platform_threads_wait(void);
void xb_thread_yield(void);
/* A value each thread holds of its own, given to `done` on that thread when it ends (a thread that set one, to
 * something not NULL): the system's thread keys with a destructor. xb_thread_value_new makes one (0 when the system has
 * none left), xb_thread_value_set sets the calling thread's. A thread the program did not start (one a C library made)
 * gets the call too: what the runtime made for it (rtl/callback.c) goes with it. */
typedef struct xb_thread_value_impl *xb_thread_value;
int xb_thread_value_new(xb_thread_value *v, void (*done)(void *value));
void xb_thread_value_set(xb_thread_value v, void *value);

/* The calling thread's stack as the system reserved it: `*low` the lowest address code may use (above its guard
 * pages), `*high` the end of the stack (it grows down from there): the stack error's limit (core/ctx.c) and the range
 * the collector scans (gc.c). 0, both NULL, when the system does not tell. */
int xb_platform_stack_bounds(const char **low, const char **high);

/* The calling thread's stack between `from` (its lowest address the program may use) and `to`, below every frame of
 * the thread (both whole pages), is used no more: its pages go back to the system and come back, zeroed or not, as the
 * stack grows into them again (on Windows, through a guard page set just below `to`, the thread's stack limit moved
 * up there, as a stack that never grew so deep has them). */
void xb_platform_stack_give_back(const char *from, const char *to);

/* The processors the program may run on (at least 1): those of its affinity where the system tells it (Linux), else
 * every processor online. */
unsigned xb_platform_cpu_count(void);

/* Memory for the collector's heap, in whole pages of the system, which it can give back. xb_platform_pages_map maps
 * `size` bytes (a multiple of the page size) readable, writable and zeroed, at an address aligned to `align` (a power
 * of two, a multiple of the page size): NULL when the system has no memory; xb_platform_pages_unmap gives a mapping
 * back whole (its address and size). xb_platform_pages_decommit lets the system take back the pages of [p, p + size),
 * which stay the caller's address range but lose their contents (the process's resident memory drops); before they are
 * used again, xb_platform_pages_recommit makes them readable and writable, zeroed or not (0: the system has no memory).
 * Decommit takes whole pages; recommit rounds its range out to the pages it touches. xb_platform_page_size: the
 * system's page size, a power of two. */
void *xb_platform_pages_map(size_t size, size_t align);
void xb_platform_pages_unmap(void *p, size_t size);
void xb_platform_pages_decommit(void *p, size_t size);
int xb_platform_pages_recommit(void *p, size_t size);
size_t xb_platform_page_size(void);

/* The memory of the process that is resident now (its working set), in bytes: 0 when the system does not tell. */
size_t xb_platform_resident_bytes(void);

/* The address space the system lets the process map, in bytes (a limit set on it, RLIMIT_AS; Windows' virtual space
 * of the process): SIZE_MAX when it tells none. */
size_t xb_platform_address_space(void);

/* The physical memory free now, in bytes: 0 when the system does not tell (Memory()). */
uint64_t xb_platform_memory_free(void);

/* The operating system's name and version ("Linux 6.8.0", "Darwin 23.4.0", "Windows 10.0.22631") into `buf` (`n`
 * bytes, NUL ended, cut to fit; OS()). */
void xb_platform_os_name(char *buf, size_t n);

/* One-time process setup, first thing in main. */
void xb_platform_init(void);

/* Nanoseconds of a monotonic clock (never set back, unaffected by changes of the date and time), from an origin of its
 * own: for intervals and deadlines. Usable before xb_platform_init too. */
int64_t xb_platform_monotonic_ns(void);

/* Bytes from the system's source of randomness (/dev/urandom; rand_s on Windows) into buf, at most n: how many it
 * gave (fewer when it cannot be read, as in a chroot without /dev). */
size_t xb_platform_entropy(void *buf, size_t n);
/* Fills buf with n random bytes (platform/random.c): the system's, the rest from the clock and addresses of the
 * process's memory, which no one outside the process can predict either. */
void xb_platform_random(void *buf, size_t n);

/* Calls fn(arg) with the thread's registers saved on its stack first, so a scan of the stack from inside fn sees every
 * pointer the thread holds (the collector's scan for the blocks to keep in place). The stack grows down on every
 * target. */
void xb_platform_with_registers(void (*fn)(void *), void *arg);

/* The program's command-line arguments in UTF-8 (argv[0], the program, first):
 * the array main() received where it already is UTF-8, else a converted copy
 * that lives as long as the process. */
char **xb_platform_args(int argc, char **argv, int *count);

/* Today's date in local time. */
void xb_platform_local_date(int *year, int *month, int *day);

/* The local time of day, to the millisecond. */
void xb_platform_local_time(int *hour, int *minute, int *second, int *msec);

/* Whether `c` separates the directories of a path ('/', and on Windows '\\'
 * and the ':' after a drive letter). */
int xb_platform_path_separator(char c);
/* The separator put between a directory and a name ('/'; '\\' on Windows). */
char xb_platform_dir_separator(void);

/* The system's end of a line of text ("\n"; "\r\n" on Windows): the lines of the text files tables are copied to. */
const char *xb_platform_eol(void);

/* Files. A file is the system's handle as an integer; paths are UTF-8 and name files as DOS names them: when nothing
 * has a path's exact spelling, a part of it that is not there is found among its directory's entries apart from the
 * letter case of ASCII letters (platform/blocking.c), where the file system tells cases apart; a file made where none
 * was found has the spelling given. A
 * function that fails returns 0 (a count or position: -1) and stores in
 * `*err` the code that FError() reports: a DOS error number, which Windows
 * reports itself and the POSIX errno values are translated to (2 file not
 * found, 3 path not found, 4 too many open files, 5 access denied, 6 invalid
 * handle, 8 not enough memory, 12 invalid access code, 15 invalid drive, 25
 * seek error, 32 sharing violation, 80 file exists, 87 invalid parameter, 112
 * disk full, 206 name too long; 31, general failure, for the others). */
typedef intptr_t xb_file;
#define XB_FERR_NOT_FOUND 2
#define XB_FERR_PATH 3
#define XB_FERR_ACCESS 5
#define XB_FERR_MEMORY 8
#define XB_FERR_SHARING 32
#define XB_FERR_FAILURE 31
#define XB_FERR_DISK_FULL 112

/* File attributes, as DOS numbers them: those FCreate() takes (fileio.ch),
 * and those Directory() tells besides. */
#define XB_FA_READONLY FC_READONLY
#define XB_FA_HIDDEN FC_HIDDEN
#define XB_FA_SYSTEM FC_SYSTEM
#define XB_FA_DIRECTORY 0x10
#define XB_FA_ARCHIVE 0x20

/* Opens an existing file (not a directory: 5) with an FOpen() mode
 * (fileio.ch: the access, 0 to 2, plus the sharing, which POSIX systems
 * ignore). */
int xb_platform_file_open(const char *path, int32_t mode, xb_file *f, int32_t *err);

/* Opens a file for reading and writing with an FOpen() sharing (as xb_platform_file_open), creating it, empty, when
 * there is none; a file that exists is not emptied. */
int xb_platform_file_open_always(const char *path, int32_t mode, xb_file *f, int32_t *err);

/* Opens a regular file for reading, others free to read and write it (FOpen()'s FO_READ + FO_SHARED), checked through
 * its handle: anything else (a directory, a pipe, a device, a socket) is 5, opened without waiting for a writer or a
 * line. With `root` NULL, `rel` is the file's path as xb_platform_file_open takes it (a link followed). With `root`, a
 * directory (searched only: one its user cannot list serves too), `rel` is a path beneath it: names between '/', none
 * empty, "." or ".." (nor holding '\\' or ':' on Windows), and the file is the one those names reach from `root`
 * without a symbolic link (on Windows: a junction or another name surrogate, or a name the system reads otherwise, a
 * short 8.3 one), and, unless `linked`, a file of one name (a hard link gives it another, which may be outside
 * `root`); a name or a file that breaks this is 5. */
int xb_platform_file_open_regular(const char *root, const char *rel, int linked, xb_file *f, int32_t *err);

/* Creates a file, or empties one that exists, open for reading and writing;
 * `attr` may make it read-only, hidden or system (XB_FA_*; POSIX keeps the
 * read-only one only). */
int xb_platform_file_create(const char *path, int32_t attr, xb_file *f, int32_t *err);

/* Reads up to `n` bytes: the count read, 0 at the end of the file. */
int64_t xb_platform_file_read(xb_file f, void *buf, size_t n, int32_t *err);

/* Writes the `n` bytes: 1 when all of them were written. */
int xb_platform_file_write(xb_file f, const void *buf, size_t n, int32_t *err);

/* The same at `pos` from the start, in one call (the position after is not specified): the reads and writes of
 * tables, memos and indexes. */
int64_t xb_platform_file_read_at(xb_file f, int64_t pos, void *buf, size_t n, int32_t *err);
int xb_platform_file_write_at(xb_file f, int64_t pos, const void *buf, size_t n, int32_t *err);

/* Moves to `offset` from the start (0), the current position (1) or the end
 * (2): the new position; before the start is 25. */
int64_t xb_platform_file_seek(xb_file f, int64_t offset, int origin, int32_t *err);

/* Makes the file `size` bytes long (the position stays where it was). */
int xb_platform_file_truncate(xb_file f, int64_t size, int32_t *err);

/* Closes the file: 1 when nothing failed. */
int xb_platform_file_close(xb_file f, int32_t *err);

/* Has the system write the file's data that it holds to the disk (COMMIT): 1 when nothing failed. */
int xb_platform_file_sync(xb_file f, int32_t *err);

/* Sharing and locks of the files of tables, memos and indexes (the database layer's protocol, docs/rdd.md).
 *
 * xb_platform_file_share: the file's sharing, taken after opening: XB_LOCK_WRITE exclusive, XB_LOCK_READ shared,
 * XB_LOCK_NONE given up; not waiting; refused: 32. POSIX takes a whole-file lock of its own kind for it (`flock`,
 * which belongs to the handle); on Windows the sharing is the share mode the file was opened with (FO_EXCLUSIVE or
 * FO_DENYNONE) and this does nothing.
 *
 * xb_platform_file_lock: a byte-range lock of `len` bytes at `pos`: XB_LOCK_READ (others may read-lock too),
 * XB_LOCK_WRITE, or XB_LOCK_NONE to release; never waiting: another process's conflicting lock fails at once with 33.
 * On POSIX systems the locks belong to the process: taking a range it holds changes its kind, releasing part of one
 * releases that part, and closing any handle of the file releases them all. On Windows they belong to the handle, and a
 * release names exactly a range locked before (xb_platform_locks_per_handle). */
#define XB_LOCK_NONE 0
#define XB_LOCK_READ 1
#define XB_LOCK_WRITE 2
#define XB_FERR_LOCKED 33
int xb_platform_file_share(xb_file f, int kind, int32_t *err);
int xb_platform_file_lock(xb_file f, uint64_t pos, uint64_t len, int kind, int32_t *err);
/* Whether locks belong to a handle (Windows) rather than to the process (POSIX). */
int xb_platform_locks_per_handle(void);

/* What tells one file from another whatever the path that names it: the device and inode on POSIX systems, the
 * volume serial number and the file index on Windows. */
typedef struct xb_file_id {
  uint64_t volume, index;
} xb_file_id;

static inline int xb_file_id_same(const xb_file_id *a, const xb_file_id *b) {
  return a->volume == b->volume && a->index == b->index;
}
int xb_platform_file_id(xb_file f, xb_file_id *id, int32_t *err);
/* The same for the file a path names, without opening it for reading or writing. */
int xb_platform_path_id(const char *path, xb_file_id *id, int32_t *err);
/* The same for the file xb_platform_file_open_regular( root, rel, linked ) would open, under its rules (0 and its
 * error where it would not open), without opening it where the system can tell (POSIX: only its folders are). */
int xb_platform_path_id_regular(const char *root, const char *rel, int linked, xb_file_id *id, int32_t *err);

/* Lets other threads and processes run for about `ms` milliseconds (0: gives up the rest of the time slice). */
void xb_platform_sleep_ms(uint32_t ms);

/* The standard input's bytes as they come (a terminal's keys, a pipe's or a file's bytes), for the terminal's keys
 * (term/keys.c): up to `n` read into `buf` once some are there, waiting up to `ns` nanoseconds (0: not at all) for
 * them; their count, 0 when none came in that time, -1 when the input has ended (or fails). A blocking operation. */
int64_t xb_platform_input_read(void *buf, size_t n, int64_t ns);

/* The terminal the program runs in, for a terminal driver (TerminalDevice, rtl/terminal.c). xb_platform_tty_open:
 * whether the standard input and output are both a terminal this platform can use, with the program in its
 * foreground (one started in the background leaves it alone); when so it is taken until xb_platform_tty_close: a
 * signal that ends the program (or exit()) puts the terminal back as it was found first, SIGTSTP puts it back while
 * the program is stopped and takes it again when it continues, SIGWINCH tells of a new size (each handled only where
 * the program found the signal's default action); each wakes a wait for the input (xb_platform_input_read returns 0
 * then) and is told by xb_platform_tty_events. */
int xb_platform_tty_open(void);
void xb_platform_tty_close(void);
/* The input's mode (terminal.ch's TERM_TTY_FOUND, TERM_TTY_KEYS, TERM_TTY_RAW), and the bytes (strings kept until the
 * next call, NULL: none) written when the program continues after a stop (`enter`: the output's modes), when it stops
 * (`stop`: them put back) and when a signal or exit() ends it (`end`). */
void xb_platform_tty_mode(int mode, const char *enter, const char *stop, const char *end);
/* The terminal's size in rows and columns: 0 when it does not tell. */
int xb_platform_tty_size(int32_t *rows, int32_t *cols);
/* The byte the terminal's Backspace sends, as its modes found say (DEL, 127, when they say none). */
int xb_platform_tty_erase(void);
/* Whether the standard error is the terminal too (on Windows: the console the Console driver took). */
int xb_platform_tty_stderr(void);
/* What happened since the last call (terminal.ch's TERM_TTY_RESIZED, TERM_TTY_CONTINUED). */
unsigned xb_platform_tty_events(void);

/* A library loaded at run time (the FFI's LIBRARY "file", docs/ffi.md): its handle, or NULL with the system's reason in
 * `why` (`n` bytes, NUL-terminated, UTF-8, without the file's name); a file name without a folder is looked for where
 * the system looks. A symbol of it: its address, NULL when it has none. Libraries are never unloaded. */
void *xb_platform_library_open(const char *file, char *why, size_t n);
void *xb_platform_library_symbol(void *library, const char *name);

/* The name of the driver opened when nothing chose another (libs/gt registers it; else the Stream): the platform's
 * terminal's, "VT" on POSIX systems, "CONSOLE" on Windows. */
const char *xb_platform_terminal_driver(void);

/* The Windows console, for the Console driver (ConsoleDevice, rtl/terminal.c); on other platforms none (open fails).
 * xb_platform_console_open: whether the standard input and output are both the console, which is taken: its input
 * reports keys, the mouse and its buffer's size (quick edit off, Ctrl+C the system's until xb_platform_console_raw),
 * its output reads UTF-8 and xterm's sequences (where the console has them); xb_platform_console_close, the
 * program's end (exit(), Ctrl+C, Ctrl+Break, the window closed) and xb_platform_console_suspend (RUN) give its modes,
 * output codepage, cursor and title back as they were found, xb_platform_console_resume takes it again as the
 * program had it. The screen's cells are counted from home: the buffer's cell where the window's top left was at
 * the last xb_platform_console_home (the open's), so that a window moved over the buffer changes nothing drawn. */
int xb_platform_console_open(void);
void xb_platform_console_close(void);
void xb_platform_console_suspend(void);
void xb_platform_console_resume(void);
void xb_platform_console_raw(void);
void xb_platform_console_home(void);
/* The window's size: 0 when there is no console. */
int xb_platform_console_size(int32_t *rows, int32_t *cols);
/* The window (and its buffer when smaller) made that size: whether it is now (else nothing changed). */
int xb_platform_console_resize(int32_t rows, int32_t cols);
/* An input event (terminal.ch's TERM_CONSOLE_*, its elements TERM_EVENT_*). */
typedef struct xb_console_event {
  int32_t kind, key, chr, state, repeat, row, col, buttons, flags;
} xb_console_event;
/* Up to `n` events once some are there, waiting up to `ns` nanoseconds (0: not at all): their count (0 while the
 * console is given back: RUN's command reads it), -1 when the console fails. A blocking operation: a wait. */
int64_t xb_platform_console_read(xb_console_event *events, size_t n, int64_t ns);
/* `n` cells of row `row` from column `col`: each a character of the Basic Multilingual Plane and an attribute (the
 * color in the low byte, Clipper's and the console's alike; XB_CONSOLE_LEADING or XB_CONSOLE_TRAILING for the halves
 * of a wide character). A blocking operation. */
#define XB_CONSOLE_LEADING 0x0100
#define XB_CONSOLE_TRAILING 0x0200
void xb_platform_console_cells(int32_t row, int32_t col, const uint16_t *chars, const uint16_t *attrs, int32_t n);
/* The cursor at a cell, its size a percent of the cell (0: hidden). A blocking operation. */
void xb_platform_console_cursor(int32_t row, int32_t col, int32_t size);
/* The window's title, UTF-8. */
void xb_platform_console_title(const char *utf8);
/* UTF-8 text written at the console's cursor as a stream's (new lines scroll the buffer). A blocking operation. */
void xb_platform_console_text(const char *utf8, size_t len);

/* The system's own wait on an address (Linux's futex, Windows' WaitOnAddress), where it has one: XB_PLATFORM_ADDR_WAIT
 * is 1 there, and the parking lot (core/sync.c) sleeps on it; elsewhere on condition variables. xb_platform_addr_wait
 * sleeps while the 32-bit value at `addr` is `expected`, until xb_platform_addr_wake of the address wakes the thread
 * sleeping on it (one: the lot's words have one each), or `ns` nanoseconds (ns < 0: no limit), or for no reason: the
 * caller tests its condition again. */
#if defined(__linux__) || defined(_WIN32)
#define XB_PLATFORM_ADDR_WAIT 1
void xb_platform_addr_wait(const uint32_t *addr, uint32_t expected, int64_t ns);
void xb_platform_addr_wake(const uint32_t *addr);
#else
#define XB_PLATFORM_ADDR_WAIT 0
#endif

/* Deletes a file (not a directory: 5). */
int xb_platform_file_erase(const char *path, int32_t *err);

/* Renames a file or directory; a new name that is another file that exists
 * is 5 (nothing is replaced). */
int xb_platform_file_rename(const char *from, const char *to, int32_t *err);

/* What Directory() tells of a file: its name (UTF-8, without the directory),
 * size, attributes (XB_FA_*) and time of last change, in local time. POSIX
 * systems mark names that start with a dot hidden (but "." and ".."), files
 * the owner cannot write read-only, and regular files archive. */
typedef struct xb_dir_entry {
  const char *name;
  int64_t size;
  uint32_t attrs;
  int year, month, day, hour, minute, second;
} xb_dir_entry;

/* The entry of one path, whose last part, the entry's name, is `name`: the entry's spelling is written over it when
 * the path names it otherwise spelled. */
int xb_platform_file_info(const char *path, char *name, xb_dir_entry *e, int32_t *err);

/* The path of the file there that `path` names otherwise spelled (malloc'ed), or NULL when it is there as spelled or
 * nothing is (a table's memo and order files follow the spelling its table was found by). */
char *xb_platform_path_found(const char *path);

/* The entries of a directory ("" is the current one), "." and ".." included,
 * one per xb_platform_dir_next (0 after the last); an entry's name lives
 * until the next call. */
typedef struct xb_dir_impl *xb_dir;
int xb_platform_dir_open(const char *path, xb_dir *d, int32_t *err);
int xb_platform_dir_next(xb_dir d, xb_dir_entry *e);
void xb_platform_dir_close(xb_dir d);

/* The current directory, malloc'ed (NULL on failure); changing it. */
char *xb_platform_cwd(int32_t *err);
int xb_platform_chdir(const char *path, int32_t *err);

/* Makes a directory, and removes an empty one, with the codes DOS gives for them where the system's differ: a name
 * that is there is 5 to make; a directory that is not there is 3 to remove, one with entries (or a file) 5. */
int xb_platform_dir_make(const char *path, int32_t *err);
int xb_platform_dir_remove(const char *path, int32_t *err);

/* Drives, where the system has them (Windows; other systems have none): the current drive's letter ('A' to 'Z'), 0
 * for none (a path of the network, or no drives); whether drive `letter` (upper case) is there. The path of a drive
 * alone ("D:") is its current directory, which xb_platform_chdir makes the current one. */
int xb_platform_drive(void);
int xb_platform_drive_exists(int letter);

/* The computer's name on the network (malloc'ed, UTF-8), NULL when it has none. */
char *xb_platform_host_name(void);

/* The bytes free on drive `drive` (0: the current one; on Windows 1 is A:,
 * 2 is B: and so on; elsewhere, without drives, the file system of the
 * current directory for any of them). */
int xb_platform_disk_free(int drive, int64_t *bytes, int32_t *err);

/* The system's default printer (DOS's PRN: the printer when SET PRINTER TO names no file): a print job opened,
 * written to, and handed to the spooler when it ends, as written (POSIX systems: its bytes kept in a temporary file,
 * then `lp -o raw`; Windows: the default printer, RAW data); ending it tells whether the spooler took it.
 * xb_platform_spool_ready: whether the system has a default printer (`lpstat -d` names one; IsPrinter()). */
typedef struct xb_spool_impl *xb_spool;
int xb_platform_spool_open(xb_spool *s, int32_t *err);
int xb_platform_spool_write(xb_spool s, const void *buf, size_t n, int32_t *err);
int xb_platform_spool_end(xb_spool s);
int xb_platform_spool_ready(void);

/* The value of an environment variable, malloc'ed; NULL when it is not set.
 * For GetEnv(), a language feature: the runtime never reads one to configure
 * itself. */
char *xb_platform_getenv(const char *name);

/* Runs a command line through the system's shell (sh -c; cmd.exe on Windows), its output on the program's, and waits
 * for it to end: its exit status, -1 when it could not start. For RUN, a language feature. */
int xb_platform_run(const char *command);

/* Sockets (platform/<platform>/net.c, platform/netaddr.c; docs/concurrency.md#sockets): TCP streams and UDP datagrams
 * over IPv4 and IPv6, every one non-blocking and not inherited by programs the process runs. The codes (families,
 * kinds, options, errors) are socket.ch's. An operation that fails says why in `*err`: its SOCKET_E* code and the
 * system's own; SOCKET_EAGAIN is an operation that would wait (a connection in progress, nothing to read, no room to
 * write). xb_platform_socket_accept retries past a connection gone before it was taken. xb_platform_socket_recv and
 * xb_platform_socket_send give the bytes they moved (0 read: the other side ended), -1 after an error; `from`/`to` an
 * address for datagrams (NULL for a stream): a datagram longer than `n` gives its first `n` bytes with
 * SOCKET_ETRUNCATED in `*err`. xb_platform_socket_connected tells how a connection that was in progress ended, once
 * the socket can be written. xb_platform_socket_close may block (a linger): xb_blocking_run. xb_platform_socket_wait
 * waits up to `ns` nanoseconds (< 0: no limit) for the socket to be readable (`write` 0: data, a connection, the end)
 * or writable: 1, 0 at the limit, -1 after an error (it blocks: xb_sleeping_run). An address is the system's, as
 * bytes; xb_platform_address_parse reads a numeric one (no name resolved) into `*a` with `port`: its family, 0 for
 * text that is none; xb_platform_address_text writes its numeric text: its family, 0 for none.
 * xb_platform_resolve gives the addresses a host name has (`family` SOCKET_ANY: both), each once, up to `max`, in the
 * system's order: 0 after an error (SOCKET_ENAME: none; SOCKET_ETIMEOUT: the name servers did not answer); it blocks
 * (xb_sleeping_run). */
typedef intptr_t xb_socket;
#define XB_SOCKET_NONE ((xb_socket)-1)
#define XB_SOCKADDR_MAX 128
#define XB_SOCKADDR_TEXT 64 /* the longest numeric text of an address, with its NUL */
typedef struct xb_sockaddr {
  uint32_t len;
  unsigned char bytes[XB_SOCKADDR_MAX];
} xb_sockaddr;
typedef struct xb_sock_error {
  int32_t code; /* SOCKET_E* (socket.ch), SOCKET_OK after a success */
  int32_t sys;  /* the system's code: errno, WSAGetLastError(), getaddrinfo's */
} xb_sock_error;
int xb_platform_socket_open(int family, int kind, xb_socket *s, xb_sock_error *err);
int xb_platform_socket_bind(xb_socket s, const xb_sockaddr *a, xb_sock_error *err);
int xb_platform_socket_listen(xb_socket s, int backlog, xb_sock_error *err);
int xb_platform_socket_accept(xb_socket s, xb_socket *out, xb_sock_error *err);
int xb_platform_socket_connect(xb_socket s, const xb_sockaddr *a, xb_sock_error *err);
int xb_platform_socket_connected(xb_socket s, xb_sock_error *err);
int64_t xb_platform_socket_recv(xb_socket s, void *buf, size_t n, xb_sockaddr *from, xb_sock_error *err);
int64_t xb_platform_socket_send(xb_socket s, const void *buf, size_t n, const xb_sockaddr *to, xb_sock_error *err);
int xb_platform_socket_shutdown(xb_socket s, int how, xb_sock_error *err);
void xb_platform_socket_close(xb_socket s);
int xb_platform_socket_set(xb_socket s, int option, int64_t value, xb_sock_error *err);
int xb_platform_socket_address(xb_socket s, int peer, xb_sockaddr *a, xb_sock_error *err);
int xb_platform_socket_wait(xb_socket s, int write, int64_t ns, xb_sock_error *err);
int xb_platform_address_parse(const char *text, uint16_t port, xb_sockaddr *a);
int xb_platform_address_text(const xb_sockaddr *a, char *out, size_t max, uint16_t *port);
int xb_platform_resolve(const char *host, int family, int kind, xb_sockaddr *out, uint32_t max, uint32_t *count,
                        xb_sock_error *err);

/* The poller of sockets (platform/<platform>/poller.c; docs/concurrency.md#io-reactor): epoll on Linux, kqueue on
 * macOS and the BSDs, which report a socket ready (readiness pollers), and an I/O completion port on Windows, which
 * reports an operation ended (a completion poller). xb_platform_poller_arm sets what socket `s` waits for
 * (XB_POLL_READ: data, a connection, the end; XB_POLL_WRITE: room, a connection made or failed), one shot: reported
 * once, then nothing until it is armed again; `key` comes back with its event; `*added` (0 the first time) says the
 * socket is known to the poller (a completion poller arms nothing: its events are the completions of the operations
 * under way in its slots, below). xb_platform_poller_forget drops a socket before it closes.
 * xb_platform_poller_wait gives up to `max` events once some come, waiting up to `ns` nanoseconds (< 0: no limit; 0:
 * not at all): their count (it blocks: xb_sleeping_run, unless `ns` is 0); xb_platform_poller_wake ends a wait from
 * another thread. */
typedef struct xb_poller_impl *xb_poller;
#define XB_POLL_READ 1u
#define XB_POLL_WRITE 2u
#define XB_POLL_EVENTS 64 /* the most events one wait gives */
typedef struct xb_poll_event {
  void *key;
  uint32_t ready; /* XB_POLL_READ, XB_POLL_WRITE (an error or the end: both) */
} xb_poll_event;
int xb_platform_poller_open(xb_poller *p);
int xb_platform_poller_arm(xb_poller p, xb_socket s, void *key, uint32_t want, int *added);
void xb_platform_poller_forget(xb_poller p, xb_socket s);
int xb_platform_poller_wait(xb_poller p, xb_poll_event *events, int max, int64_t ns);
void xb_platform_poller_wake(xb_poller p);

/* A completion poller runs a socket's asynchronous operations itself, in two slots, one for each line of the socket
 * (XB_POLL_READ: receives and accepts; XB_POLL_WRITE: sends and connects), each with at most one operation under way
 * in buffers of its own (never in the collector's memory); the slot's completion is the line's event, with `key`. A
 * readiness poller has no slots (xb_platform_poller_completes: 1 for a completion poller, 0 for a readiness one).
 * xb_platform_poller_attach gives socket `s` its slots (`slots[0]` the reads', `[1]`
 * the writes'; NULL for a readiness poller): 0 when the poller refuses the socket. The slot's line holder alone
 * (docs/concurrency.md#io-reactor) starts and takes its operations: xb_platform_io_accept, _connect, _connected,
 * _recv and _send are the platform's socket functions above when `slot` is NULL; with a slot, each takes the result of
 * the operation that ended there when there is one, else starts one (an operation that ends at once is taken in the
 * call), and is SOCKET_EAGAIN while one is under way. What a receive or an accept took is any next one's: the bytes a
 * receive got are given to the receives that follow, up to their sizes, in order; a send's or a connection's result is
 * its own operation's. xb_platform_poller_abandon: the slot's operation lost its owner (it ended without taking the
 * result): one under way is canceled (a receive or an accept that ended meanwhile keeps what it took for the next).
 * xb_platform_poller_take_only (by the line holder): while on, the slot's receives and accepts take a result there is
 * but start none (SOCKET_EAGAIN instead).
 * xb_platform_poller_slot_state: XB_SLOT_FREE, XB_SLOT_UNDER_WAY (its completion comes as an event) or XB_SLOT_DONE
 * (a result waits to be taken). xb_platform_poller_detach gives the slot back once its socket closed: freed now, or
 * when the completion of its operation under way comes (no event then names it). xb_platform_poller_owed: whether
 * operations are under way whose completions the poller must still take (the reactor serves it while there are). */
typedef struct xb_poll_slot xb_poll_slot;
enum { XB_SLOT_FREE, XB_SLOT_UNDER_WAY, XB_SLOT_DONE };
int xb_platform_poller_completes(void);
int xb_platform_poller_attach(xb_poller p, xb_socket s, void *key, xb_poll_slot *slots[2]);
void xb_platform_poller_abandon(xb_poll_slot *slot);
void xb_platform_poller_take_only(xb_poll_slot *slot, int on);
int xb_platform_poller_slot_state(const xb_poll_slot *slot);
void xb_platform_poller_detach(xb_poll_slot *slot);
int xb_platform_poller_owed(xb_poller p);
int xb_platform_io_accept(xb_poll_slot *slot, xb_socket s, xb_socket *out, xb_sock_error *err);
int xb_platform_io_connect(xb_poll_slot *slot, xb_socket s, const xb_sockaddr *a, xb_sock_error *err);
int xb_platform_io_connected(xb_poll_slot *slot, xb_socket s, xb_sock_error *err);
int64_t xb_platform_io_recv(xb_poll_slot *slot, xb_socket s, void *buf, size_t n, xb_sockaddr *from,
                            xb_sock_error *err);
int64_t xb_platform_io_send(xb_poll_slot *slot, xb_socket s, const void *buf, size_t n, const xb_sockaddr *to,
                            xb_sock_error *err);

#endif

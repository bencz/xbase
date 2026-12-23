/* The operating system's side of the platform functions that may block (platform/blocking.c runs each one through
 * xb_blocking_run): implemented in each platform directory, used by nothing else. */
#ifndef XB_PLATFORM_OS_H
#define XB_PLATFORM_OS_H

#include "platform/platform.h"

#include <limits.h>

int xb_os_file_open(const char *path, int32_t mode, xb_file *f, int32_t *err);
int xb_os_file_open_always(const char *path, int32_t mode, xb_file *f, int32_t *err);
/* xb_platform_file_open_regular with `f`; xb_platform_path_id_regular with `id` (f NULL). */
int xb_os_file_regular(const char *root, const char *rel, int linked, xb_file *f, xb_file_id *id, int32_t *err);
int xb_os_file_create(const char *path, int32_t attr, xb_file *f, int32_t *err);
int64_t xb_os_file_read(xb_file f, void *buf, size_t n, int32_t *err);
int xb_os_file_write(xb_file f, const void *buf, size_t n, int32_t *err);
int64_t xb_os_file_read_at(xb_file f, int64_t pos, void *buf, size_t n, int32_t *err);
int xb_os_file_write_at(xb_file f, int64_t pos, const void *buf, size_t n, int32_t *err);
int64_t xb_os_file_seek(xb_file f, int64_t offset, int origin, int32_t *err);
int xb_os_file_truncate(xb_file f, int64_t size, int32_t *err);
int xb_os_file_close(xb_file f, int32_t *err);
int xb_os_file_sync(xb_file f, int32_t *err);
int xb_os_file_share(xb_file f, int kind, int32_t *err);
int xb_os_file_lock(xb_file f, uint64_t pos, uint64_t len, int kind, int32_t *err);
int xb_os_file_id(xb_file f, xb_file_id *id, int32_t *err);
int xb_os_path_id(const char *path, xb_file_id *id, int32_t *err);
int xb_os_file_erase(const char *path, int32_t *err);
int xb_os_run(const char *command);
int xb_os_file_rename(const char *from, const char *to, int32_t *err);
int xb_os_file_info(const char *path, char *name, xb_dir_entry *e, int32_t *err);
int xb_os_dir_open(const char *path, xb_dir *d, int32_t *err);
int xb_os_dir_next(xb_dir d, xb_dir_entry *e);
void xb_os_dir_close(xb_dir d);
/* Whether file systems here may tell names apart by letter case (0 on Windows, which never does), and the next name
 * of a directory without its entry's details (NULL after the last; it lives until the next call). */
int xb_os_names_may_differ_by_case(void);
const char *xb_os_dir_next_name(xb_dir d);
/* Whether the file system of a directory ("" is the current one) tells names apart by letter case (Windows: no; macOS:
 * as the volume says; other POSIX systems: yes). */
int xb_os_names_case_sensitive(const char *dir);
char *xb_os_cwd(int32_t *err);
int xb_os_chdir(const char *path, int32_t *err);
int xb_os_dir_make(const char *path, int32_t *err);
int xb_os_dir_remove(const char *path, int32_t *err);
int xb_os_disk_free(int drive, int64_t *bytes, int32_t *err);
int xb_os_spool_open(xb_spool *s, int32_t *err);
int xb_os_spool_write(xb_spool s, const void *buf, size_t n, int32_t *err);
int xb_os_spool_end(xb_spool s);
int xb_os_spool_ready(void);
int64_t xb_os_input_read(void *buf, size_t n, int64_t ns);
int64_t xb_os_console_read(xb_console_event *events, size_t n, int64_t ns);
int xb_os_socket_wait(xb_socket s, int write, int64_t ns, xb_sock_error *err);
int xb_os_poller_wait(xb_poller p, xb_poll_event *events, int max, int64_t ns);
void xb_os_socket_close(xb_socket s);
int xb_os_resolve(const char *host, int family, int kind, xb_sockaddr *out, uint32_t max, uint32_t *count,
                  xb_sock_error *err);
/* Sockets' services started (Winsock; elsewhere nothing): whether they are. An address the system gave, of `len`
 * bytes, added to `out` (`*count` of them) unless it is there already or is no IPv4 or IPv6 one: whether it was. */
int xb_os_net_start(void);
int xb_os_address_take(xb_sockaddr *out, uint32_t *count, const void *sa, size_t len);

/* A wait of `ns` nanoseconds as the whole milliseconds the systems' waits take (poll, epoll, an I/O completion port):
 * rounded up, so that a wait never ends before its time; < 0 (no limit): -1; past INT_MAX milliseconds: INT_MAX. */
static inline int xb_os_wait_ms(int64_t ns) {
  if (ns < 0) return -1;
  int64_t ms = ns / XB_NS_PER_MS + (ns % XB_NS_PER_MS != 0);
  return ms > INT_MAX ? INT_MAX : (int)ms;
}

#endif

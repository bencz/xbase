/* The addresses of sockets, the same on every platform (platform.h): numeric text read and written, and a system's
 * address taken into an xb_sockaddr with a port. Only the headers differ: Winsock's or the BSD sockets'. */
#if defined(_WIN32)
#define _WIN32_WINNT 0x0602
#include <winsock2.h>
#include <ws2tcpip.h>
#else
#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>
#endif

#include "platform/os.h"

#include "socket.ch"

#include <string.h>

#if defined(_WIN32)
typedef size_t text_size; /* inet_ntop's size of its buffer */
#else
typedef socklen_t text_size;
#endif

/* The family of address `a` (AF_INET, AF_INET6, ...). */
static int family_of(const xb_sockaddr *a) {
  struct sockaddr sa;
  if (a->len < sizeof sa) return AF_UNSPEC;
  memcpy(&sa, a->bytes, sizeof sa);
  return sa.sa_family;
}

int xb_platform_address_parse(const char *text, uint16_t port, xb_sockaddr *a) {
  memset(a, 0, sizeof *a);
  if (!xb_os_net_start()) return 0;
  struct sockaddr_in v4;
  struct sockaddr_in6 v6;
  memset(&v4, 0, sizeof v4);
  memset(&v6, 0, sizeof v6);
  if (inet_pton(AF_INET, text, &v4.sin_addr) == 1) {
    v4.sin_family = AF_INET;
    v4.sin_port = htons(port);
    memcpy(a->bytes, &v4, sizeof v4);
    a->len = sizeof v4;
    return SOCKET_IPV4;
  }
  if (inet_pton(AF_INET6, text, &v6.sin6_addr) == 1) {
    v6.sin6_family = AF_INET6;
    v6.sin6_port = htons(port);
    memcpy(a->bytes, &v6, sizeof v6);
    a->len = sizeof v6;
    return SOCKET_IPV6;
  }
  return 0;
}

int xb_platform_address_text(const xb_sockaddr *a, char *out, size_t max, uint16_t *port) {
  int af = family_of(a);
  if (!xb_os_net_start()) return 0;
  if (af == AF_INET && a->len >= sizeof(struct sockaddr_in)) {
    struct sockaddr_in v4;
    memcpy(&v4, a->bytes, sizeof v4);
    *port = ntohs(v4.sin_port);
    return inet_ntop(AF_INET, &v4.sin_addr, out, (text_size)max) ? SOCKET_IPV4 : 0;
  }
  if (af == AF_INET6 && a->len >= sizeof(struct sockaddr_in6)) {
    struct sockaddr_in6 v6;
    memcpy(&v6, a->bytes, sizeof v6);
    *port = ntohs(v6.sin6_port);
    return inet_ntop(AF_INET6, &v6.sin6_addr, out, (text_size)max) ? SOCKET_IPV6 : 0;
  }
  return 0;
}

int xb_os_address_take(xb_sockaddr *out, uint32_t *count, const void *sa, size_t len) {
  struct sockaddr head;
  if (len < sizeof head || len > XB_SOCKADDR_MAX) return 0;
  memcpy(&head, sa, sizeof head);
  if (head.sa_family != AF_INET && head.sa_family != AF_INET6) return 0;
  for (uint32_t i = 0; i < *count; ++i) /* the system may give one address twice (localhost from two files) */
    if (out[i].len == len && memcmp(out[i].bytes, sa, len) == 0) return 0;
  xb_sockaddr *a = &out[*count];
  memset(a, 0, sizeof *a);
  memcpy(a->bytes, sa, len);
  a->len = (uint32_t)len;
  ++*count;
  return 1;
}

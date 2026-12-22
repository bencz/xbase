/* What the sockets of Windows (net.c) share with its poller (poller.c), which runs the asynchronous operations: the
 * system's error `e` (WSAGetLastError()'s) as the runtime's (socket.ch), kept in `*err` with the system's own; a
 * success. */
#ifndef XB_PLATFORM_WIN32_NET_H
#define XB_PLATFORM_WIN32_NET_H

#include "platform/platform.h"

void xb_os_net_fail(xb_sock_error *err, int e);
void xb_os_net_ok(xb_sock_error *err);

#endif

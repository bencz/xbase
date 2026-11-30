/* Terminal drivers written in xBase (docs/terminal.md#drivers-written-in-xbase): an object of a class that inherits
 * TerminalDriver (rtl/terminal.prg), registered by name as a C driver is; the runtime sends it a message for each of
 * the driver's functions it calls with a context, outside every lock (term/drivers.c routes them here). */
#ifndef XB_TERM_OBJDRIVER_H
#define XB_TERM_OBJDRIVER_H

#include "xbrt.h"

typedef struct xb_object_driver xb_object_driver;

/* Registers `self` (rooted for the program) under `name` (`len` bytes), as the default with `asDefault`. */
void xb_object_driver_register(const xb_item *self, const char *name, size_t len, int asDefault);
/* The driver written in xBase a registered structure stands for, NULL for a C driver. */
xb_object_driver *xb_object_driver_of(const xb_term_driver *d);

/* Open(): whether the device could be had; then Keyboard(), Mouse() and Erase() are read once. */
int xb_object_open(xb_ctx *ctx, xb_object_driver *od);
/* Show(), one thread at a time: one that asks while another shows has it show again after. */
void xb_object_show(xb_ctx *ctx, xb_object_driver *od);
/* Input( nMilliseconds ): its bytes (as many as `n`, the rest kept for the next read), -1 when it gives NIL (the input
 * has ended), 0 for another value or an error raised in it. xb_object_in_input: whether this thread runs Input(). */
int64_t xb_object_input(xb_ctx *ctx, xb_object_driver *od, void *buf, size_t n, int64_t ns);
int xb_object_in_input(void);
int xb_object_erase(const xb_object_driver *od);
/* Title( cTitle ) (UTF-8), SetSize( nRows, nCols ) (whether the device takes it), Suspend( lSuspended ), End(). */
void xb_object_title(xb_ctx *ctx, xb_object_driver *od, const char *title);
int xb_object_set_size(xb_ctx *ctx, xb_object_driver *od, int32_t rows, int32_t cols);
void xb_object_suspend(xb_ctx *ctx, xb_object_driver *od, int suspended);
void xb_object_end(xb_ctx *ctx, xb_object_driver *od);

#endif

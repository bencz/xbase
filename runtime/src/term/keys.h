/* The keyboard and the other events (docs/terminal.md#keys-and-events): one queue for the program, the KEYBOARD
 * command's keys first, then the device's (the driver's input, decoded as it is read), in a buffer of SET TYPEAHEAD's
 * size. Codes are inkey.ch's. */
#ifndef XB_TERM_KEYS_H
#define XB_TERM_KEYS_H

#include <stddef.h>
#include <stdint.h>

struct xb_ctx;

/* KEYBOARD: the keys waiting (the KEYBOARD's and the device's, a terminal's typed ahead and not read yet too) dropped,
 * then `codes` put first in line, before what the device gives; another thread's wait sees them. With n 0: CLEAR
 * TYPEAHEAD. */
void xb_keys_stuff(struct xb_ctx *ctx, const int32_t *codes, size_t n);
/* The keys typed ahead dropped (Alert()): the KEYBOARD's, and the device's when it is a terminal's keyboard, those it
 * has not read yet too (a stream's input, a pipe's or a file's, holds answers given ahead, which stay). */
void xb_keys_drop_typed(struct xb_ctx *ctx);

/* Inkey(): the next event of the kinds in `mask` (inkey.ch's INKEY_*; the KEYBOARD's keys come whatever it is), taken
 * from the queue and kept as the last one, those of other kinds before it dropped; the device's input is read while
 * none waits, until the monotonic clock reaches `deadline` (< 0: no limit; a time past: only what is there now). 0
 * when none came, or when the context's QUIT came first. */
int32_t xb_keys_take(struct xb_ctx *ctx, int32_t mask, int64_t deadline);
/* NextKey(): the next event of the kinds in `mask`, left in the queue (the KEYBOARD's first key even when it is 0); the
 * device's input read once, without waiting. */
int32_t xb_keys_peek(struct xb_ctx *ctx, int32_t mask);
/* A terminal's input read once, without waiting, all there is, its events put in the queue (those past the typeahead
 * lost), so that MLeftDown() and MRightDown() see the mouse as the terminal last reported it. A stream's (a pipe's, a
 * file's) is not: reading it would read ahead of the events the program took. */
void xb_keys_poll(struct xb_ctx *ctx);
/* An event of the device's that comes as no bytes (a driver's K_RESIZE, a window's keys and its close), put in the
 * queue as a named key, or a typed one with `kind` TERM_KEY_TYPED (terminal.ch): whether it is one (0, no key, and a snapshot are none); a mouse's report (terminal.ch's TERM_MOUSE_* action
 * and button, at a cell) made the event it makes (term/mouse.h), as a terminal's reports are. Any thread. */
int xb_keys_event(int32_t code, int kind);
void xb_keys_mouse(int action, int button, int32_t row, int32_t col);
/* SetCancel(): whether Alt+C from the device ends the program (xb_error_cancel), before the call; then `on` (1, 0;
 * -1: unchanged). xb_keys_cancel_key, xb_keys_close_key: whether SetKey() gave Alt+C, K_WINDOW_CLOSE a block, which
 * then runs instead of the program's end. */
int xb_keys_cancel(int on);
void xb_keys_cancel_key(int held);
void xb_keys_close_key(int held);

/* LastKey(): the last event taken (0 before any). */
int32_t xb_keys_last(void);
/* Where the last key taken came from (terminal.ch's TERM_KEY_*). */
int xb_keys_kind(void);
/* Whether a wait for a key may end with one the user types: the driver reads a terminal's keyboard, its input has not
 * ended, and the driver's own code reading it (its Input()) is not what runs. */
int xb_keys_user_answers(void);

/* SET TYPEAHEAD: the size of the device's buffer before the call; then, unless `size` is negative, the size given (0,
 * or from 50 to 4096: a number below brought up to 50, one above down to 4096), the keys waiting dropped. */
int32_t xb_keys_typeahead(int32_t size);
/* SET EVENTMASK: the mask Inkey() uses when it is given none, before the call; then `mask`, unless it is negative. */
int32_t xb_keys_mask(int32_t mask);

#endif

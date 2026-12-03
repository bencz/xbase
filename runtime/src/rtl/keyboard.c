/* The keyboard's functions (docs/terminal.md#keys-and-events) over the queue of term/keys.h. */
#include "xbrt_int.h"

#include "core/numeric.h"
#include "rtl/flows.h"
#include "term/keys.h"

#include <stdlib.h>

/* An event mask argument, or SET EVENTMASK's when it is no number. */
static int32_t mask_arg(uint32_t argc, const xb_item *argv, uint32_t k) {
  int64_t mask = xb_num_arg(argc, argv, k, -1);
  return mask < 0 ? xb_keys_mask(-1) : xb_clamp_i32(mask);
}

/* Inkey( [nSeconds], [nMask] ): the next event of nMask's kinds, waiting up to nSeconds (in fractions too) for one; 0
 * or a negative number waits until one comes, no number not at all; 0 when none came. */
void xbf_INKEY(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  int64_t deadline = 0;
  if (argc > 0 && xb_is_number(&argv[0])) {
    double ns = xb_num_value(&argv[0]) * (double)XB_NS_PER_SEC;
    if (!(ns > 0)) deadline = -1;
    else deadline = xb_deadline_after_ns(ns < (double)XB_WAIT_NS_MAX ? (int64_t)ns : XB_WAIT_NS_MAX);
  }
  xb_set_int(ret, xb_keys_take(ctx, mask_arg(argc, argv, 1), deadline));
}

/* NextKey( [nMask] ): the next event of nMask's kinds, left waiting; 0 for none. */
void xbf_NEXTKEY(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_int(ret, xb_keys_peek(ctx, mask_arg(argc, argv, 0)));
}

/* SetCancel( [lCancel] ): whether Alt+C ends the program (.T. at the start), before the call; then lCancel when it is
 * a logical. */
void xbf_SETCANCEL(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  xb_set_logical(ret, xb_keys_cancel(argc && argv[0].type == XB_T_LOGICAL ? argv[0].v.l : -1));
}

/* __CancelKey( lHeld ): SetKey()'s word on Alt+C, whether it has a block (which runs instead of the cancel). */
void xbf___CANCELKEY(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  xb_set_nil(ret);
  xb_keys_cancel_key(argc && argv[0].type == XB_T_LOGICAL && argv[0].v.l);
}

/* __CloseKey( lHeld ): SetKey()'s word on K_WINDOW_CLOSE, whether it has a block (which runs instead of the end). */
void xbf___CLOSEKEY(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  xb_set_nil(ret);
  xb_keys_close_key(argc && argv[0].type == XB_T_LOGICAL && argv[0].v.l);
}

/* LastKey(): the last event Inkey() or a wait state took. */
void xbf_LASTKEY(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_set_int(ret, xb_keys_last());
}

/* A KEYBOARD's value as keys: a string's bytes, a number's code (xbase's: Clipper takes strings only). */
static void put_keys(const xb_item *v, int32_t **codes, size_t *n, size_t *cap) {
  size_t more = v->type == XB_T_STRING ? v->v.s->len : xb_is_number(v) ? 1 : 0;
  if (*n + more > *cap) {
    *cap = (*n + more) * 2;
    int32_t *grown = realloc(*codes, *cap * sizeof **codes);
    if (!grown) xb_gc_fatal("out of memory");
    *codes = grown;
  }
  if (v->type == XB_T_STRING) {
    const unsigned char *p = (const unsigned char *)xb_str_data(v->v.s);
    for (size_t k = 0; k < more; ++k) (*codes)[(*n)++] = p[k];
  } else if (more) {
    (*codes)[(*n)++] = xb_clamp_i32(xb_num_to_i64(v));
  }
}

/* __KeyKind(): where the last key taken came from: 0 a driver posted it, 1 a sequence named it (a cursor or a function
 * key), 2 a byte typed it (a character, a control key, a KEYBOARD's code). Clipper's codes give End and Ctrl+F (and
 * others) the same number: MemoEdit() tells them apart by it. */
void xbf___KEYKIND(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_set_int(ret, xb_keys_kind());
}

/* __KeyboardTyped() (Alert()): the keys typed ahead dropped (xb_keys_drop_typed). */
void xbf___KEYBOARDTYPED(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_keys_drop_typed(ctx);
}

/* __Keyboard( [xKeys] ) (KEYBOARD, CLEAR TYPEAHEAD): the keys waiting dropped, then xKeys's put first in line: a
 * string's bytes, a number's code, an array's strings and numbers in order. */
void xbf___KEYBOARD(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  int32_t *codes = NULL;
  size_t n = 0, cap = 0;
  if (argc > 0 && argv[0].type == XB_T_ARRAY) {
    const xb_array *a = argv[0].v.p;
    for (size_t k = 0; k < xb_array_length(a); ++k) {
      xb_item element;
      if (xb_array_get(a, k, &element)) put_keys(&element, &codes, &n, &cap);
    }
  } else if (argc > 0) {
    put_keys(&argv[0], &codes, &n, &cap);
  }
  xb_keys_stuff(ctx, codes, n);
  free(codes);
}

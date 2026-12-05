#include "xbrt_int.h"

#include <inttypes.h>
#include <stdio.h>

xb_str *xb_item_display(const xb_ctx *ctx, const xb_item *it) {
  switch ((xb_type)it->type) {
    case XB_T_NIL:
      return xb_str_new("NIL", 3);
    case XB_T_LOGICAL:
      return xb_str_new(it->v.l ? ".T." : ".F.", 3);
    case XB_T_INT:
    case XB_T_UINT:
    case XB_T_DOUBLE: {
      int width, dec;
      xb_num_shown_field(ctx, it, &width, &dec);
      return xb_num_to_str(it, width, dec);
    }
    case XB_T_STRING:
      return it->v.s;
    case XB_T_DATE: {
      char out[XB_DATE_TEXT_SIZE];
      size_t n = xb_date_format(it->v.i, xb_settings_date_format(ctx->env->settings), out);
      return xb_str_new(out, n);
    }
    case XB_T_SYMBOL: { /* @NAME() */
      const char *name = ((const xb_funcref *)it->v.p)->name;
      size_t n = strlen(name);
      xb_str *s = xb_str_alloc(n + 3);
      xb_str_buffer(s)[0] = '@';
      memcpy(xb_str_buffer(s) + 1, name, n);
      memcpy(xb_str_buffer(s) + 1 + n, "()", 2);
      return s;
    }
    case XB_T_POINTER: { /* its address in hexadecimal */
      char out[2 + 2 * sizeof(uintptr_t) + 1];
      int n = snprintf(out, sizeof out, "0x%" PRIxPTR, (uintptr_t)it->v.p);
      return xb_str_new(out, n > 0 ? (size_t)n : 0);
    }
    case XB_T_ARRAY:
    case XB_T_BLOCK:
    case XB_T_OBJECT:
    case XB_T_HASH: /* shown as nothing, as in Clipper */
      return xb_str_empty();
    default:
      return xb_str_new("<?>", 3);
  }
}

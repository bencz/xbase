/* A C function of the uses_cnative program: Twice( n ). */
#include "xbrt.h"

void xbf_TWICE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  (void)ctx;
  xb_set_int(ret, argc && argv[0].type == XB_T_INT ? 2 * argv[0].v.i : 0);
}

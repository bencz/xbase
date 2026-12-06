/* DBFFOX (rdd_fox_locks.prg): the runtime's DBFCDX with FoxPro's lock scheme (XB_LOCKS_FOXPRO), which no driver of the
 * runtime's own takes, registered by a library's INIT procedure (rdd_fox_locks.rt). The runtime's table of DBFCDX is
 * not part of xbrt.h: the test reaches it as the runtime's own files do (rdd/rdd.h), the program linking the runtime's
 * library. */
#include "xbrt.h"

extern const xb_rdd xb_rdd_dbfcdx;

static xb_rdd fox;

void xbf_FOXREGISTER(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  (void)ctx, (void)argc, (void)argv;
  fox = xb_rdd_dbfcdx;
  fox.name = "DBFFOX";
  fox.lockScheme = XB_LOCKS_FOXPRO;
  xb_rdd_register(&fox, 0, 0);
  xb_set_nil(ret);
}

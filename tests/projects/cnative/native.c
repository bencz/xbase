/* The C functions of the test library CNATIVE, to the xBase calling convention (xbrt.h): CScale( n ), n scaled
 * (scale.h); CText( c ), c between brackets. */
#include "xbrt.h"

#include "scale.h"

#include <stdlib.h>
#include <string.h>

void XB_LIBRARY_NATIVE(CNATIVE, CSCALE)(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  (void)ctx;
  xb_set_int(ret, argc && argv[0].type == XB_T_INT ? scaled(argv[0].v.i) : 0);
}

void XB_LIBRARY_NATIVE(CNATIVE, CTEXT)(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  (void)ctx;
  if (!argc || argv[0].type != XB_T_STRING) {
    xb_set_nil(ret);
    return;
  }
  size_t len = argv[0].v.s->len;
  char *text = malloc(len + 2);
  if (!text) return;
  text[0] = '[';
  memcpy(text + 1, xb_str_data(argv[0].v.s), len);
  text[len + 1] = ']';
  xb_set_str(ret, xb_str_new(text, len + 2));
  free(text);
}

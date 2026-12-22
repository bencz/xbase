/* What the index formats share of their keys (rdd/index.h). */
#include "rdd/index.h"

#include "core/numeric.h"

void xb_index_double_key_shape(const xb_item *v, char type, uint32_t *len, uint32_t *dec) {
  *dec = 0;
  if (type == 'C') *len = v->v.s->len > UINT32_MAX ? UINT32_MAX : (uint32_t)v->v.s->len;
  else *len = type == 'L' ? 1 : XB_INDEX_NUMBER_LEN;
}

int xb_index_double_value_key(const xb_index_info *info, const xb_item *v, unsigned char *out, size_t *used) {
  uint32_t len = info->keyLen;
  *used = len;
  switch (info->type) {
  case 'C': {
    if (v->type != XB_T_STRING) return 0;
    size_t n = v->v.s->len < len ? v->v.s->len : len;
    memcpy(out, xb_str_data(v->v.s), n);
    memset(out + n, ' ', len - n);
    *used = n;
    return 1;
  }
  case 'N':
    if (!xb_is_number(v) || len != XB_INDEX_NUMBER_LEN) return 0;
    xb_index_number_key(xb_num_value(v), out);
    return 1;
  case 'D':
    if (v->type != XB_T_DATE || len != XB_INDEX_NUMBER_LEN) return 0;
    xb_index_number_key((double)v->v.i, out);
    return 1;
  default:
    if (v->type != XB_T_LOGICAL) return 0;
    out[0] = v->v.l ? 'T' : 'F';
    return 1;
  }
}

int xb_index_bytes_compare(const xb_index_info *info, const unsigned char *a, const unsigned char *b, size_t len) {
  int c = memcmp(a, b, len);
  return info->descend ? -c : c;
}

int xb_index_stored_ascending(const xb_index_info *info) {
  XB_UNUSED(info);
  return 0;
}

void xb_index_header_text(const unsigned char *h, size_t max, char *out) {
  size_t n = 0;
  while (n < max && n < XB_INDEX_KEY_MAX && h[n]) ++n;
  while (n && h[n - 1] == ' ') --n;
  memcpy(out, h, n);
  out[n] = '\0';
}

void xb_index_double_key_value(const xb_index_info *info, const unsigned char *key, uint16_t dec, xb_item *r) {
  switch (info->type) {
  case 'C': xb_set_str(r, xb_str_new((const char *)key, info->keyLen)); return;
  case 'D': xb_set_date(r, (int64_t)xb_index_key_number(key)); return;
  case 'L': xb_set_logical(r, key[0] == 'T'); return;
  default: xb_set_double(r, xb_index_key_number(key), dec); return; /* the key keeps no decimals */
  }
}

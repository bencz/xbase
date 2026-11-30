/* A list of the runtime's own (malloc'ed, not the collector's) grown one element at a time. */
#ifndef XB_CORE_GROW_H
#define XB_CORE_GROW_H

#include "gc/gc.h"

#include <stdlib.h>

/* `list` (of `len` elements of `size` bytes, room for `*cap`) with room for one more: the room doubled (from 8) when it
 * is full. Out of memory is fatal. */
static inline void *xb_grow_for_one(void *list, size_t len, size_t *cap, size_t size) {
  if (len < *cap) return list;
  size_t more = *cap ? 2 * *cap : 8;
  void *grown = realloc(list, more * size);
  if (!grown) xb_gc_fatal("out of memory");
  *cap = more;
  return grown;
}

#endif

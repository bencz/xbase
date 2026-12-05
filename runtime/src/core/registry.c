/* Drivers registered by name (core/registry.h). */
#include "core/registry.h"

#include "core/grow.h"
#include "core/sync.h"
#include "xbrt_int.h"

#include <string.h>

static int same_name(const char *a, size_t len, const char *b) {
  for (size_t i = 0; i < len; ++i)
    if (!b[i] || xb_ascii_upper(a[i]) != xb_ascii_upper(b[i])) return 0;
  return b[len] == '\0';
}

/* The runtime's own drivers, added at the first use. */
static void seed_locked(xb_registry *r) {
  if (r->seeded) return;
  r->seeded = 1;
  r->seed(r);
}

static xb_registered *find_locked(xb_registry *r, const char *name, size_t len) {
  seed_locked(r);
  for (size_t k = 0; k < r->len; ++k)
    if (same_name(name, len, r->list[k].name)) return &r->list[k];
  return NULL;
}

static void add_locked(xb_registry *r, const char *name, const void *driver, int builtIn) {
  r->list = xb_grow_for_one(r->list, r->len, &r->cap, sizeof *r->list);
  r->list[r->len++] = (xb_registered){name, driver, builtIn};
}

void xb_registry_seed(xb_registry *r, const char *name, const void *driver) { add_locked(r, name, driver, 1); }

int xb_registry_add(xb_registry *r, const char *name, const void *driver, int asDefault, int keep) {
  xb_word_lock(&r->lock);
  xb_registered *was = find_locked(r, name, strlen(name));
  int kept = was && keep && !was->builtIn;
  if (was && !kept) {
    was->name = name;
    was->driver = driver;
    was->builtIn = 0;
  } else if (!was) {
    add_locked(r, name, driver, 0);
  }
  if (asDefault && !kept) r->preferred = name;
  xb_word_unlock(&r->lock);
  return !kept;
}

const void *xb_registry_find(xb_registry *r, const char *name, size_t len) {
  xb_word_lock(&r->lock);
  const xb_registered *d = find_locked(r, name, len);
  const void *driver = d ? d->driver : NULL;
  xb_word_unlock(&r->lock);
  return driver;
}

size_t xb_registry_list(xb_registry *r, xb_registered *out, size_t cap) {
  xb_word_lock(&r->lock);
  seed_locked(r);
  size_t n = r->len;
  for (size_t k = 0; k < n && k < cap; ++k) out[k] = r->list[k];
  xb_word_unlock(&r->lock);
  return n;
}

const void *xb_registry_preferred(xb_registry *r) {
  xb_word_lock(&r->lock);
  const xb_registered *d = r->preferred ? find_locked(r, r->preferred, strlen(r->preferred)) : NULL;
  const void *driver = d ? d->driver : NULL;
  xb_word_unlock(&r->lock);
  return driver;
}

/* Drivers registered by name, the terminal's (term/drivers.c) and the work areas' (rdd/area.c): the runtime's own
 * first, each replaced by a driver registered under its name; then the others. A driver registered with `keep` gives
 * way to a driver of its name that is not the runtime's, registered before or after it. The default registered is the
 * name's driver: a replacement of it is the default. Names match in any letter case; they are the drivers' own,
 * kept for the run. Under a word lock: drivers register from any thread. */
#ifndef XB_CORE_REGISTRY_H
#define XB_CORE_REGISTRY_H

#include <stddef.h>
#include <stdint.h>

typedef struct xb_registered {
  const char *name;
  const void *driver;
  int builtIn;
} xb_registered;

typedef struct xb_registry {
  uint32_t lock;
  void (*seed)(struct xb_registry *r); /* the runtime's own added (xb_registry_seed) at the first use, under the lock */
  int seeded;
  xb_registered *list;
  size_t len, cap;
  const char *preferred; /* the name of the default registered, NULL for none */
} xb_registry;

/* From the registry's seed: one of the runtime's drivers under `name`. */
void xb_registry_seed(xb_registry *r, const char *name, const void *driver);
/* Registers `driver` under `name` (asDefault: the default): whether it is the name's driver now. */
int xb_registry_add(xb_registry *r, const char *name, const void *driver, int asDefault, int keep);
/* The driver of a name, NULL for none. */
const void *xb_registry_find(xb_registry *r, const char *name, size_t len);
/* The default's driver, NULL when none was registered. */
const void *xb_registry_preferred(xb_registry *r);
/* The drivers in the registry's order: the first `cap` into `out`; how many there are. */
size_t xb_registry_list(xb_registry *r, xb_registered *out, size_t cap);

#endif

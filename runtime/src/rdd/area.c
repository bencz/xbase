/* Work areas: the table of each task's areas, aliases, and navigation as the language sees it (see rdd.h). */
#include "rdd/rdd.h"

#include "rdd/flex.h"
#include "rdd/memo.h"
#include "rdd/order.h"
#include "rdd/six.h"

#include "core/file.h"
#include "core/registry.h"
#include "core/text.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* The drivers by name (core/registry.h): the runtime's (DBF names its DBFNTX driver, as in Clipper), then those
 * registered (xb_rdd_register); the default of environments that chose none (RddSetDefault()) is the one registered
 * as the default, else DBFNTX's driver. */
static void seed(xb_registry *r) {
  xb_registry_seed(r, "DBF", &xb_rdd_dbf);
  xb_registry_seed(r, xb_rdd_dbf.name, &xb_rdd_dbf);
  xb_registry_seed(r, xb_rdd_dbfndx.name, &xb_rdd_dbfndx);
  xb_registry_seed(r, xb_rdd_dbfcdx_plain.name, &xb_rdd_dbfcdx_plain);
  xb_registry_seed(r, xb_rdd_dbfcdx.name, &xb_rdd_dbfcdx);
  xb_registry_seed(r, xb_rdd_dbfmdx.name, &xb_rdd_dbfmdx);
  xb_registry_seed(r, xb_rdd_dbfmemo.name, &xb_rdd_dbfmemo);
  xb_registry_seed(r, xb_rdd_dbfblob.name, &xb_rdd_dbfblob);
  xb_registry_seed(r, xb_rdd_dbffpt.name, &xb_rdd_dbffpt);
  xb_registry_seed(r, xb_rdd_dbfdbt.name, &xb_rdd_dbfdbt);
  xb_registry_seed(r, xb_rdd_dbfsmt.name, &xb_rdd_dbfsmt);
  xb_registry_seed(r, xb_rdd_dbfnsx.name, &xb_rdd_dbfnsx);
  xb_registry_seed(r, xb_rdd_sixcdx.name, &xb_rdd_sixcdx);
  xb_registry_seed(r, xb_rdd_sdf.name, &xb_rdd_sdf);
  xb_registry_seed(r, xb_rdd_delim.name, &xb_rdd_delim);
}

static xb_registry drivers = {.seed = seed};

int xb_rdd_register(const xb_rdd *rdd, int asDefault, int keep) {
  return xb_registry_add(&drivers, rdd->name, rdd, asDefault, keep);
}

const xb_rdd *xb_rdd_find(const char *name, size_t len) { return xb_registry_find(&drivers, name, len); }

size_t xb_rdd_list(xb_registered *out, size_t cap) { return xb_registry_list(&drivers, out, cap); }

const xb_rdd *xb_rdd_default(xb_ctx *ctx) {
  const xb_rdd *rdd = ctx->env->settings->rddDefault;
  if (!rdd) rdd = xb_registry_preferred(&drivers);
  return rdd ? rdd : xb_rdd_find(xb_rdd_dbf.name, strlen(xb_rdd_dbf.name));
}

void *xb_area_state(const xb_area *a) { return a->state; }
void xb_area_set_state(xb_area *a, void *state) { a->state = state; }
void xb_area_set_fields(xb_area *a, xb_field_info *fields, uint32_t count) {
  a->fields = fields;
  a->nfields = count;
}
xb_field_info *xb_area_fields(const xb_area *a) { return a->fields; }
uint32_t xb_area_recno(const xb_area *a) { return a->recno; }
int xb_area_is_shared(const xb_area *a) { return a->shared; }
int xb_area_is_readonly(const xb_area *a) { return a->readonly; }

xb_area *xb_area_at(xb_ctx *ctx, uint32_t n) {
  return n >= 1 && n <= ctx->env->areaCap ? ctx->env->areas[n - 1] : NULL;
}

xb_area *xb_area_current(xb_ctx *ctx) { return xb_area_at(ctx, ctx->env->areaCurrent); }

xb_area *xb_area_settled(xb_ctx *ctx, uint32_t n) {
  xb_area *a = xb_area_at(ctx, n);
  if (!a || !a->relPending) return a;
  xb_area_settle(ctx, a);
  return xb_area_at(ctx, n); /* the relation's expression may close it */
}

xb_area *xb_area_record(xb_ctx *ctx) { return xb_area_settled(ctx, ctx->env->areaCurrent); }

int xb_area_eval(xb_ctx *ctx, xb_area *a, const xb_item *block, xb_item *r) {
  uint32_t before = ctx->env->areaCurrent;
  ctx->env->areaCurrent = a->number;
  xb_item b = *block;
  xb_gc_root_push(ctx, &b);
  xb_block_call(ctx, r, &b, 0, r);
  xb_gc_root_pop(ctx, 1);
  if (ctx->env->areaCurrent == a->number) ctx->env->areaCurrent = before;
  return !(xb_pending_get(ctx) && xb_pending(ctx));
}

uint32_t xb_area_number(int64_t n) { return n >= 1 && n <= XB_AREA_MAX ? (uint32_t)n : 0; }

/* The area of an alias (any letter case, `len` bytes), 0 for none. */
static uint32_t area_of_alias(xb_ctx *ctx, const char *alias, size_t len) {
  if (len == 0) return 0; /* the areas of the copies between files have no alias */
  for (uint32_t k = 0; k < ctx->env->areaCap; ++k)
    if (ctx->env->areas[k] && xb_name_is(alias, len, ctx->env->areas[k]->alias)) return k + 1;
  return 0;
}

/* The area a one-letter name gives, A to K (areas 1 to 11); 0 for another name. */
static uint32_t letter_area(const char *s, size_t len) {
  char letter = len == 1 ? xb_ascii_upper(s[0]) : 0;
  return letter >= 'A' && letter <= 'K' ? (uint32_t)(letter - 'A' + 1) : 0;
}

static size_t without_trailing_blanks(const char *s, size_t len) {
  while (len > 0 && s[len - 1] == ' ') --len;
  return len;
}

int64_t xb_area_named(xb_ctx *ctx, const char *s, size_t len) {
  size_t i = 0;
  while (i < len && s[i] == ' ') ++i;
  if (i < len && s[i] >= '0' && s[i] <= '9') {
    int64_t n = 0;
    for (; i < len && s[i] >= '0' && s[i] <= '9' && n <= XB_AREA_MAX; ++i) n = n * 10 + (s[i] - '0');
    return n <= XB_AREA_MAX ? n : -1;
  }
  len = without_trailing_blanks(s, len);
  uint32_t n = letter_area(s, len);
  if (!n) n = area_of_alias(ctx, s, len);
  return n ? (int64_t)n : -1;
}

uint32_t xb_area_aliased(xb_ctx *ctx, const char *name, size_t len) {
  return area_of_alias(ctx, name, without_trailing_blanks(name, len));
}

/* The class function of WorkArea (rdd/tables.prg, a module of the runtime). */
void xbf_WORKAREA(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv);

int xb_area_object(xb_ctx *ctx, uint32_t n, xb_item *r) {
  xb_area *a = xb_area_at(ctx, n);
  if (!a) {
    xb_area_unused_error(ctx, "AREA");
    return 0;
  }
  if (a->object.type != XB_T_NIL) {
    *r = a->object;
    return 1;
  }
  xb_item args[2];
  xb_set_nil(&args[0]);
  xb_gc_root_push(ctx, &args[0]);
  xbf_WORKAREA(ctx, &args[0], 0, NULL); /* an object of the class, then New( n ) */
  xb_set_int(&args[1], n);
  xb_set_nil(r);
  if (!xb_pending(ctx)) xb_op_send(ctx, r, "NEW", 2, args);
  xb_gc_root_pop(ctx, 1);
  if (xb_pending(ctx)) return 0;
  if ((a = xb_area_at(ctx, n)) != NULL) a->object = *r; /* the class's code may have closed it */
  return 1;
}

/* __AreaObject( [xArea] ): the WorkArea object of the area an alias or a number names (the current area without one);
 * an alias of no area is BASE/1002, an area with no table DBCMD/2001. */
void xbf___AREAOBJECT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  uint32_t n = ctx->env->areaCurrent;
  if (argc > 0 && argv[0].type != XB_T_NIL && !xb_area_lookup(ctx, &argv[0], &n)) return;
  xb_area_object(ctx, n, ret);
}

/* __AreaCheck( nArea, nGeneration ): whether the table numbered nGeneration (__AreaGeneration) is still the one open in
 * the area; else "Workarea not in use" (DBCMD/2001, raised) and .F. */
void xbf___AREACHECK(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  const xb_area *a = xb_area_at(ctx, xb_area_number(xb_num_arg(argc, argv, 0, 0)));
  int same = a && (int64_t)a->generation == xb_num_arg(argc, argv, 1, -1);
  if (!same) xb_area_unused_error(ctx, "AREA");
  xb_set_logical(ret, same);
}

/* __AreaGeneration( nArea ): the number of the table open in the area (different for each table opened), 0 when none
 * is. */
void xbf___AREAGENERATION(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  const xb_area *a = xb_area_at(ctx, xb_area_number(xb_num_arg(argc, argv, 0, 0)));
  xb_set_int(ret, a ? (int64_t)a->generation : 0);
}

/* __AreaWritable( nArea ): whether the area's table was opened for writing (not READONLY). */
void xbf___AREAWRITABLE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  const xb_area *a = xb_area_at(ctx, xb_area_number(xb_num_arg(argc, argv, 0, 0)));
  xb_set_logical(ret, a && !a->readonly);
}

/* __AreaPacks( nArea ): how many times the area's table was packed or zapped (its records renumbered) since it was
 * opened. */
void xbf___AREAPACKS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  const xb_area *a = xb_area_at(ctx, xb_area_number(xb_num_arg(argc, argv, 0, 0)));
  xb_set_int(ret, a ? (int64_t)a->packs : 0);
}

uint32_t xb_area_free(xb_ctx *ctx) {
  uint32_t n = 1;
  while (xb_area_at(ctx, n)) ++n;
  return n;
}

void xb_area_error(xb_ctx *ctx, const xb_area *a, int32_t gencode, int32_t subcode, const char *operation,
                   int32_t oscode) {
  if (xb_pending(ctx)) return; /* the driver raised its own */
  xb_error_of(ctx, a->rdd->name, gencode, subcode, operation, NULL, oscode, 0, 0, NULL, 0, NULL);
}

void xb_area_memory_error(xb_ctx *ctx, const char *operation) {
  xb_item ignored; /* the error block's value, if it returns: the operation fails all the same */
  xb_set_nil(&ignored);
  xb_gc_root_push(ctx, &ignored);
  xb_error_memory(ctx, &ignored, operation, 0, NULL);
  xb_gc_root_pop(ctx, 1);
}

void xb_area_unused_error(xb_ctx *ctx, const char *fn) {
  xb_error_of(ctx, XB_DBCMD, EG_NOTABLE, 2001, fn, NULL, 0, 0, 0, NULL, 0, NULL);
}

int xb_area_writable(xb_ctx *ctx, xb_area *a) {
  if (!a->readonly) return 1;
  xb_area_error(ctx, a, EG_READONLY, 1025, "", 0);
  return 0;
}

/* The slot of record `recno` in the area's set of locked records, or of the free slot where it would go (linear
 * probing; the set is at most half full). */
static uint32_t lock_slot(const xb_area *a, uint32_t recno) {
  uint32_t i = (uint32_t)((recno * UINT64_C(0x9E3779B97F4A7C15)) >> 32) & a->lockSetMask;
  while (a->lockSet[i] && a->lockSet[i] != recno) i = (i + 1) & a->lockSetMask;
  return i;
}

static int lock_held(const xb_area *a, uint32_t recno) { return a->lockSet && a->lockSet[lock_slot(a, recno)]; }

/* Record `recno` joins the set (twice as many slots as records, at least 16). */
static void lock_set_add(xb_area *a, uint32_t recno) {
  if (!a->lockSet || (a->nlocks + 1) * 2 > a->lockSetMask + 1) {
    uint32_t n = a->lockSet ? (a->lockSetMask + 1) * 2 : 16;
    uint32_t *old = a->lockSet, oldSlots = old ? a->lockSetMask + 1 : 0;
    a->lockSet = calloc(n, sizeof *a->lockSet);
    if (!a->lockSet) xb_gc_fatal("out of memory");
    a->lockSetMask = n - 1;
    for (uint32_t k = 0; k < oldSlots; ++k)
      if (old[k]) a->lockSet[lock_slot(a, old[k])] = old[k];
    free(old);
  }
  a->lockSet[lock_slot(a, recno)] = recno;
}

/* Record `recno` leaves the set: the records after it that probing would no longer reach move back (no tombstones). */
static void lock_set_remove(xb_area *a, uint32_t recno) {
  uint32_t i = lock_slot(a, recno), mask = a->lockSetMask;
  if (!a->lockSet[i]) return;
  for (uint32_t j = (i + 1) & mask; a->lockSet[j]; j = (j + 1) & mask) {
    uint32_t home = (uint32_t)((a->lockSet[j] * UINT64_C(0x9E3779B97F4A7C15)) >> 32) & mask;
    int reachable = i <= j ? (home > i && home <= j) : (home > i || home <= j);
    if (reachable) continue;
    a->lockSet[i] = a->lockSet[j];
    i = j;
  }
  a->lockSet[i] = 0;
}

int xb_area_has_lock(const xb_area *a, uint32_t recno) { return !a->shared || a->flocked || lock_held(a, recno); }

int xb_area_record_writable(xb_ctx *ctx, xb_area *a) {
  if (!xb_area_writable(ctx, a)) return 0;
  if (xb_area_has_lock(a, a->recno)) return 1;
  xb_area_error(ctx, a, EG_UNLOCKED, 1022, "", 0);
  return 0;
}

int xb_area_exclusive(xb_ctx *ctx, xb_area *a) {
  if (!a->shared) return 1;
  xb_area_error(ctx, a, EG_SHARED, 1023, "", 0);
  return 0;
}

/* Writes the current record's change (its index entries first), before the locks that allowed it go. */
static int settle(xb_ctx *ctx, xb_area *a) {
  int32_t err = 0;
  if (!xb_area_cold(ctx, a) || a->closed) return 0;
  if (a->rdd->flush(ctx, a, 0, &err)) return 1;
  xb_area_error(ctx, a, EG_WRITE, 1011, "", err);
  return 0;
}

/* A record lock the area holds now joins its list. */
static void add_lock(xb_area *a, uint32_t recno) {
  if (a->nlocks == a->lockCap) {
    uint32_t cap = a->lockCap ? a->lockCap * 2 : 8;
    uint32_t *grown = realloc(a->locks, cap * sizeof *grown);
    if (!grown) xb_gc_fatal("out of memory");
    a->locks = grown;
    a->lockCap = cap;
  }
  lock_set_add(a, recno);
  a->locks[a->nlocks++] = recno;
}

/* Releases lock `i` of the area's list. */
static int release(xb_ctx *ctx, xb_area *a, uint32_t i) {
  int32_t err = 0;
  uint32_t recno = a->locks[i];
  memmove(&a->locks[i], &a->locks[i + 1], (a->nlocks - i - 1) * sizeof *a->locks);
  --a->nlocks;
  lock_set_remove(a, recno);
  if (a->rdd->lock(ctx, a, recno, 0, &err)) return 1;
  xb_area_error(ctx, a, EG_LOCK, 1038, "", err);
  return 0;
}

/* Releases the area's record locks but `keep` (0: none). */
static int release_records(xb_ctx *ctx, xb_area *a, uint32_t keep) {
  int ok = 1;
  for (uint32_t i = a->nlocks; i-- > 0;)
    if (a->locks[i] != keep) ok = release(ctx, a, i) && ok;
  return ok;
}

int xb_area_lock(xb_ctx *ctx, xb_area *a, uint32_t recno, int add) {
  if (!a->shared || a->flocked) return 1;
  xb_area_pin(a);
  int ok = settle(ctx, a);
  int32_t err = 0;
  if (ok && !recno) { /* the file: the record locks go first, whether it is had or not */
    ok = release_records(ctx, a, 0) && a->rdd->lock(ctx, a, 0, 1, &err);
    a->flocked = ok;
  } else if (ok) {
    if (!add) ok = release_records(ctx, a, recno);
    if (ok && !lock_held(a, recno)) {
      ok = a->rdd->lock(ctx, a, recno, 1, &err);
      if (ok) add_lock(a, recno);
    }
  }
  if (!ok && err && err != XB_FERR_LOCKED) xb_area_error(ctx, a, EG_LOCK, 1038, "", err); /* not a conflict */
  xb_area_unpin(a);
  return ok;
}

int xb_area_unlock_records(xb_ctx *ctx, xb_area *a) {
  if (!a->shared) return 1;
  xb_area_pin(a);
  int ok = settle(ctx, a) && release_records(ctx, a, 0);
  xb_area_unpin(a);
  return ok;
}

int xb_area_unlock(xb_ctx *ctx, xb_area *a, uint32_t recno) {
  if (!a->shared) return 1;
  xb_area_pin(a);
  int ok = settle(ctx, a);
  if (ok && recno) {
    uint32_t i = 0;
    if (lock_held(a, recno)) /* its place in the list, searched only when the set holds it */
      while (a->locks[i] != recno) ++i;
    if (i < a->nlocks && a->locks[i] == recno) ok = release(ctx, a, i);
  } else if (ok) {
    ok = release_records(ctx, a, 0);
    int32_t err = 0;
    if (a->flocked && !a->rdd->lock(ctx, a, 0, 0, &err)) {
      xb_area_error(ctx, a, EG_LOCK, 1038, "", err);
      ok = 0;
    }
    a->flocked = 0;
  }
  xb_area_unpin(a);
  return ok;
}

int xb_area_append(xb_ctx *ctx, xb_area *a, int release) {
  int32_t err = 0;
  xb_area_pin(a);
  int ok = xb_area_drop_pending(ctx, a) && !a->closed && xb_area_cold(ctx, a) && !a->closed &&
           xb_six_trigger(ctx, a, EVENT_APPEND, 0, NULL) &&
           (!a->shared || !release || xb_area_unlock_records(ctx, a));
  uint32_t recno = 0;
  if (ok && !a->rdd->append(ctx, a, &recno, &err)) {
    if (a->shared && err == XB_FERR_LOCKED) xb_error_of(ctx, a->rdd->name, EG_APPENDLOCK, 1024, "", NULL, err,
                                                        XB_ERR_DEFAULT, 0, NULL, 0, NULL);
    else xb_area_error(ctx, a, EG_WRITE, 1011, "", err);
    ok = 0;
  }
  if (ok) {
    a->recno = recno;
    a->bof = a->eof = 0;
    a->touched = 1;
    xb_area_left(a);
    if (a->shared && !a->flocked) add_lock(a, recno);
    xb_area_hot(ctx, a, 1); /* a new record: its keys go in when it is written */
  }
  xb_area_unpin(a);
  return ok;
}

void xb_order_conditions_clear(xb_order_conditions *c) {
  memset(c, 0, sizeof *c);
  xb_set_nil(&c->cond);
  xb_set_nil(&c->condText);
  xb_set_nil(&c->whileBlock);
  xb_set_nil(&c->evalBlock);
}

void xb_area_pin(xb_area *a) { ++a->pins; }

static void area_free(xb_area *a) {
  free(a->recordMap);
  free(a->endValues);
  for (uint32_t k = 0; k < a->nrelations; ++k) free(a->relations[k]);
  free(a->relations);
  free(a->alias);
  free(a->production);
  free(a->placedDir);
  free(a->locks);
  free(a->lockSet);
  free(a);
}

void xb_area_unpin(xb_area *a) {
  if (--a->pins == 0 && a->closed) area_free(a);
}

/* Closes the table of `a`, already taken out of the table of areas, then raises a close error. Its trigger's
 * POSTCLOSE event comes in between. */
static void close_table(xb_ctx *ctx, xb_area *a) {
  int32_t err = 0;
  int ok = a->rdd->close(ctx, a, &err);
  free(a->endValues);
  a->endValues = NULL;
  a->nfields = 0;
  a->closed = 1;
  if (xb_six_triggered(a)) {
    ++a->pins; /* freed below, not by the trigger's unpin */
    xb_six_trigger(ctx, a, EVENT_POSTCLOSE, 0, NULL);
    --a->pins;
  }
  if (!ok) xb_area_error(ctx, a, EG_CLOSE, 1012, "", err);
  if (!a->pins) area_free(a);
}

/* xb_area_close; `asked`: the trigger's PRECLOSE event may refuse it. Whether the area is free after. */
static int close_area(xb_ctx *ctx, uint32_t n, int asked) {
  xb_area *a = xb_area_at(ctx, n);
  if (!a) return 1;
  xb_area_pin(a); /* the keys of a changed record, the relations' expressions, the trigger may close the area */
  if (xb_six_triggered(a) && xb_area_cold(ctx, a) && !a->closed &&
      !xb_six_trigger(ctx, a, EVENT_PRECLOSE, 0, NULL) && asked && !a->closed) {
    xb_area_unpin(a);
    return 0;
  }
  a->closing = 1;
  a->relPending = NULL;
  if (!a->closed) xb_area_relations_clear(ctx, a);
  if (!a->closed) xb_area_relations_detach(ctx, a);
  if (!a->closed) xb_area_orders_close(ctx, a);
  int still = !a->closed && xb_area_at(ctx, n) == a;
  xb_area_unpin(a);
  if (!still) return xb_area_at(ctx, n) == NULL;
  ctx->env->areas[n - 1] = NULL;
  close_table(ctx, a);
  return 1;
}

void xb_area_close(xb_ctx *ctx, uint32_t n) { close_area(ctx, n, 0); }

int xb_area_close_asked(xb_ctx *ctx, uint32_t n) { return close_area(ctx, n, 1); }

int xb_area_orders_close(xb_ctx *ctx, xb_area *a) {
  int ok = xb_area_cold(ctx, a);
  if (a->closed) return 0;
  if (a->hot) { /* the change could not have its keys: it goes too, never the record without them */
    xb_dbf_rollback(ctx, a);
    a->hot = a->touched = 0;
  }
  while (a->norders) {
    xb_order *o = a->orders[--a->norders];
    ok = xb_order_close(ctx, a, o) && ok;
  }
  free(a->orders);
  a->orders = NULL;
  a->order = 0;
  return ok;
}

xb_order *xb_area_order(xb_area *a) { return a->order ? a->orders[a->order - 1] : NULL; }

/* Passes over the areas at the end of a flow, after which no table opens any more. */
#define CLOSE_PASSES 8

static int any_open(const xb_ctx *ctx) {
  for (uint32_t n = 0; n < ctx->env->areaCap; ++n)
    if (ctx->env->areas[n]) return 1;
  return 0;
}

/* Code the closes run (a trigger's events) may open tables, in areas passed already: they close too, and after
 * CLOSE_PASSES passes an opening is refused, so the flow ends with every table written and closed. */
void xb_area_close_all(xb_ctx *ctx) {
  for (uint32_t pass = 1; pass <= CLOSE_PASSES + 1 && any_open(ctx); ++pass) {
    if (pass > CLOSE_PASSES) ctx->env->areasEnding = 1;
    for (uint32_t n = 1; n <= ctx->env->areaCap; ++n) xb_area_close(ctx, n);
  }
  ctx->env->areasEnding = 0;
}

int xb_area_name_legal(const char *s, size_t len) {
  for (size_t i = 0; i < len; ++i) {
    char c = xb_ascii_upper(s[i]);
    if (!((c >= 'A' && c <= 'Z') || c == '_' || (i > 0 && c >= '0' && c <= '9'))) return 0;
  }
  return len > 0;
}

/* An alias another area has, or a letter that names an area (`legal`): DBCMD/1011; one that is not a name: 1010. */
static void alias_error(xb_ctx *ctx, const char *alias, size_t aliasLen, int legal) {
  char text[64];
  snprintf(text, sizeof text, "%.*s", (int)(aliasLen < 63 ? aliasLen : 63), alias);
  xb_error_of(ctx, XB_DBCMD, legal ? EG_DUPALIAS : EG_BADALIAS, legal ? 1011 : 1010, text, NULL, 0, XB_ERR_DEFAULT, 0,
              NULL, 0, NULL);
}

/* xb_area_open, and xb_area_open_with without an alias (`alias` NULL). */
static int area_open_found(xb_ctx *ctx, uint32_t n, const xb_rdd *rdd, const char *path, const char *alias,
                           size_t aliasLen, int readonly, int exclusive, const xb_text_open *text) {
  static XB_ALIGN8 uint64_t generations;
  if (!xb_area_close_asked(ctx, n)) return 0; /* its trigger kept the table there */
  if (ctx->env->areasEnding) { /* the flow's tables are closing for good (xb_area_close_all) */
    xb_error_of(ctx, rdd->name, EG_OPEN, 1001, "", path, 0, 0, 0, NULL, 0, NULL);
    return 0;
  }
  aliasLen = alias ? without_trailing_blanks(alias, aliasLen) : 0;
  int legal = !alias || xb_area_name_legal(alias, aliasLen);
  uint32_t taken = alias && legal ? area_of_alias(ctx, alias, aliasLen) : 0;
  if (taken && taken != n) { /* before the file is opened: the area using it would refuse the opening otherwise */
    alias_error(ctx, alias, aliasLen, 1);
    return 0;
  }
  rdd = xb_rdd_dbfmemo_now(rdd); /* the driver DBFMEMO's tables get from now */
  xb_area *a = calloc(1, sizeof *a);
  if (!a) xb_gc_fatal("out of memory");
  a->number = n;
  a->rdd = rdd;
  a->readonly = readonly;
  a->shared = !exclusive;
  a->scheme = xb_lock_scheme_of(ctx->env->settings->db.lockScheme); /* SET DBFLOCKSCHEME's, else the driver's own */
  if (!a->scheme) a->scheme = xb_lock_scheme_of(xb_lock_scheme_default(rdd));
  a->generation = xb_atomic_add64(&generations, 1, XB_RELAXED) + 1;
  xb_order_conditions_clear(&a->pending);
  for (uint16_t tries = 1;; ++tries) {
    xb_open_failure why = {0, text && text->create ? EG_CREATE : EG_OPEN, text && text->create ? 1004 : 1001, NULL};
    if (text ? rdd->open_with(ctx, a, path, text->fields, text->count, text->create, text->delimiter, &why)
             : rdd->open(ctx, a, path, readonly, exclusive, &why))
      break;
    int r = 0; /* the driver raised its own when one is pending */
    if (!xb_pending(ctx))
      r = xb_error_of(ctx, rdd->name, why.gencode, why.subcode, "", why.file ? why.file : path, why.oscode,
                      XB_ERR_RETRY | XB_ERR_DEFAULT, 0, NULL, tries, NULL);
    free(why.file);
    if (r != 2) {
      free(a);
      return 0;
    }
  }
  xb_area *outer = ctx->env->opening; /* an area an error block opens while this one closes another */
  ctx->env->opening = a;
  if (alias && (!legal || letter_area(alias, aliasLen) || xb_name_is(alias, aliasLen, "M"))) {
    ctx->env->opening = outer;
    close_table(ctx, a);
    alias_error(ctx, alias, aliasLen, legal);
    return 0;
  }
  a->alias = malloc(aliasLen + 1);
  if (!a->alias) xb_gc_fatal("out of memory");
  for (size_t i = 0; i < aliasLen; ++i) a->alias[i] = xb_ascii_upper(alias[i]);
  a->alias[aliasLen] = '\0';
  xb_set_nil(&a->filter);
  xb_set_str(&a->filter_text, xb_str_empty());
  xb_set_nil(&a->locate);
  xb_set_nil(&a->object);
  xb_set_nil(&a->six);
  xb_area_close(ctx, n); /* what an error block opened there meanwhile */
  if (n > ctx->env->areaCap) {
    uint32_t cap = ctx->env->areaCap ? ctx->env->areaCap : 16;
    while (cap < n) cap *= 2;
    xb_area **grown = realloc(ctx->env->areas, cap * sizeof *grown);
    if (!grown) xb_gc_fatal("out of memory");
    memset(grown + ctx->env->areaCap, 0, (cap - ctx->env->areaCap) * sizeof *grown);
    ctx->env->areas = grown;
    ctx->env->areaCap = cap;
  }
  ctx->env->areas[n - 1] = a;
  ctx->env->opening = outer;
  if (rdd->index && rdd->index->tagged) {
    a->production = xb_file_path_replace_ext(path, rdd->index->ext);
    size_t start, ext, len = strlen(a->production);
    xb_file_name_parts(a->production, len, &start, &ext);
    if (rdd->index->productionOnPath && !start && !xb_file_exists(a->production)) { /* SET DEFAULT's, SET PATH's */
      char *found = xb_file_found_path(ctx, a->production, len, NULL);
      if (xb_file_exists(found)) {
        free(a->production);
        a->production = found;
      } else {
        free(found);
      }
    }
    xb_area_pin(a);
    int ok = xb_area_open_production(ctx, a);
    int closed = a->closed;
    xb_area_unpin(a);
    if (closed) return 0;
    if (!ok) { /* the production file the table's header names is not there: no table opened */
      xb_area_close(ctx, n);
      return 0;
    }
  }
  return xb_area_top(ctx, a);
}

/* Opens the table by the spelling found where `path` names it otherwise spelled (platform.h), so that its memo and
 * production order files are those beside the table opened. */
static int area_open(xb_ctx *ctx, uint32_t n, const xb_rdd *rdd, const char *path, const char *alias, size_t aliasLen,
                     int readonly, int exclusive, const xb_text_open *text) {
  char *found = xb_platform_path_found(path);
  int ok = area_open_found(ctx, n, rdd, found ? found : path, alias, aliasLen, readonly, exclusive, text);
  free(found);
  return ok;
}

int xb_area_open(xb_ctx *ctx, uint32_t n, const xb_rdd *rdd, const char *path, const char *alias, size_t aliasLen,
                 int readonly, int exclusive) {
  return area_open(ctx, n, rdd, path, alias, aliasLen, readonly, exclusive, NULL);
}

int xb_area_open_with(xb_ctx *ctx, uint32_t n, const xb_rdd *rdd, const char *path, int readonly, int exclusive,
                      const xb_text_open *text) {
  return area_open(ctx, n, rdd, path, NULL, 0, readonly, exclusive, text);
}

void xb_areas_mark(xb_env *env, int (*mark)(xb_item *)) {
  if (env->opening && env->opening->rdd->mark) env->opening->rdd->mark(env->opening, mark);
  for (uint32_t k = 0; k < env->areaCap; ++k) {
    xb_area *a = env->areas[k];
    if (!a) continue;
    mark(&a->filter);
    mark(&a->filter_text);
    mark(&a->locate);
    mark(&a->object);
    mark(&a->six);
    for (uint32_t i = 0; a->endValues && i < a->nfields; ++i) mark(&a->endValues[i]);
    if (!a->closed && a->rdd->mark) a->rdd->mark(a, mark);
    xb_order_conditions *c = &a->pending;
    mark(&c->cond);
    mark(&c->condText);
    mark(&c->whileBlock);
    mark(&c->evalBlock);
    for (uint32_t i = 0; i < a->norders; ++i) xb_order_mark(a->orders[i], mark);
    for (uint32_t i = 0; i < a->nrelations; ++i) {
      mark(&a->relations[i]->block);
      mark(&a->relations[i]->text);
    }
  }
}

void xb_area_left(xb_area *a) {
  a->endHidden = 0;
  free(a->endValues); /* made again by the next assignment at the end: a move costs nothing without one */
  a->endValues = NULL;
}

/* Makes `recno` the current record, raw: the blank record after the last outside 1 .. lastrec. A record that cannot
 * be read leaves the area there too. `children`: the relations' child areas follow it. */
static int go_to(xb_ctx *ctx, xb_area *a, uint32_t recno, int children) {
  int32_t err = 0;
  if (!xb_area_cold(ctx, a) || a->closed) return 0;
  uint32_t last = a->rdd->lastrec(ctx, a, recno ? recno : XB_LASTREC_FRESH);
  a->found = 0;
  if (!a->rdd->flush(ctx, a, 0, &err)) {
    xb_area_error(ctx, a, EG_WRITE, 1011, "", err);
    return 0;
  }
  if (recno < 1 || recno > last) recno = last + 1;
  int ok = a->rdd->go(ctx, a, recno, &err);
  a->recno = ok ? recno : last + 1;
  a->eof = a->recno > last;
  xb_area_left(a);
  if (children && a->nrelations) xb_area_sync_children(ctx, a);
  if (!ok) xb_area_error(ctx, a, EG_READ, 1010, "", err);
  return ok;
}

static int go_raw(xb_ctx *ctx, xb_area *a, uint32_t recno) { return go_to(ctx, a, recno, 1); }

int xb_area_visit(xb_ctx *ctx, xb_area *a, uint32_t recno) { return go_to(ctx, a, recno, 0); }

static int mapped(const xb_area *a, uint32_t recno) {
  uint32_t i = recno - 1;
  return recno && i / 8 < a->mapBytes && (a->recordMap[i / 8] >> (i % 8) & 1);
}

void xb_area_map_start(xb_area *a) {
  xb_area_map_drop(a);
  a->recordMap = calloc(1, 1);
  if (!a->recordMap) xb_gc_fatal("out of memory");
  a->mapBytes = 1;
}

void xb_area_map_add(xb_area *a, uint32_t recno) {
  if (!a->recordMap || !recno) return;
  uint32_t i = recno - 1;
  if (i / 8 >= a->mapBytes) {
    uint32_t bytes = a->mapBytes;
    while (i / 8 >= bytes) bytes = bytes > UINT32_MAX / 2 ? UINT32_MAX : bytes * 2;
    uint8_t *grown = realloc(a->recordMap, bytes);
    if (!grown) xb_gc_fatal("out of memory");
    memset(grown + a->mapBytes, 0, bytes - a->mapBytes);
    a->recordMap = grown;
    a->mapBytes = bytes;
  }
  a->recordMap[i / 8] |= (uint8_t)(1u << (i % 8));
}

uint64_t xb_area_map_count(const xb_area *a) {
  uint64_t n = 0;
  for (uint32_t k = 0; a->recordMap && k < a->mapBytes; ++k)
    for (uint8_t b = a->recordMap[k]; b; b &= (uint8_t)(b - 1)) ++n;
  return n;
}

void xb_area_map_drop(xb_area *a) {
  free(a->recordMap);
  a->recordMap = NULL;
  a->mapBytes = 0;
}

int xb_area_visible(xb_ctx *ctx, xb_area *a) {
  if (ctx->env->settings->set_deleted && (!xb_area_load(ctx, a) || a->closed)) return -1;
  if (ctx->env->settings->set_deleted && a->rdd->deleted(ctx, a)) return 0;
  if (a->recordMap && !mapped(a, a->recno)) return 0;
  if (a->filter.type != XB_T_BLOCK) return 1;
  xb_item r, block = a->filter;
  xb_set_nil(&r);
  xb_gc_root_push(ctx, &r);
  xb_gc_root_push(ctx, &block);
  ++a->keying; /* the navigation that asks holds the controlling order */
  xb_block_call(ctx, &r, &block, 0, &r); /* no arguments; argv stays a valid address */
  --a->keying;
  xb_gc_root_pop(ctx, 2);
  if ((xb_pending_get(ctx) && xb_pending(ctx)) || a->closed) return -1;
  return r.type != XB_T_LOGICAL || r.v.l;
}

/* The record after (`dir` 1) or before (-1) the current one in the controlling order (the record order when there
 * is none; from the blank record after the last, the last one): 1 with it in `recno`, 0 for none, -1 after an error
 * (raised). */
static int step(xb_ctx *ctx, xb_area *a, int dir, uint32_t *recno) {
  xb_order *o = xb_area_order(a);
  if (o) return xb_order_step(ctx, a, o, dir, recno);
  /* the count read again only to reach past the records known: from EOF backward (the last), or forward */
  uint32_t upTo = a->eof ? (dir < 0 ? XB_LASTREC_FRESH : 0) : dir < 0 ? a->recno - 1 : a->recno + 1;
  uint32_t last = a->rdd->lastrec(ctx, a, upTo);
  if (a->eof) *recno = dir < 0 ? last : 0;
  else *recno = dir < 0 ? a->recno - 1 : a->recno + 1;
  return *recno >= 1 && *recno <= last;
}

/* The first (`dir` 1) or last (-1) record of the controlling order, as step(). */
static int edge(xb_ctx *ctx, xb_area *a, int dir, uint32_t *recno) {
  xb_order *o = xb_area_order(a);
  if (o) return xb_order_edge(ctx, a, o, dir, recno);
  uint32_t last = a->rdd->lastrec(ctx, a, dir > 0 ? 1 : XB_LASTREC_FRESH);
  *recno = dir > 0 ? 1 : last;
  return last > 0;
}

/* Goes to the record a step() or edge() gave (`r` its result): the blank record after the last for none. */
static int arrive(xb_ctx *ctx, xb_area *a, int r, uint32_t recno) {
  if (r < 0 || a->closed) return -1;
  return go_raw(ctx, a, r ? recno : 0) ? r : -1;
}

/* From the current record, the first that shows going `dir` (+1 or -1), the record itself included: 1 found, 0 none
 * (left on the blank record after the last), -1 after an error. */
static int seek_visible(xb_ctx *ctx, xb_area *a, int dir) {
  for (;;) {
    if (a->eof) return 0;
    int v = xb_area_visible(ctx, a);
    if (v) return v;
    uint32_t recno;
    int r = step(ctx, a, dir, &recno);
    r = arrive(ctx, a, r, recno);
    if (r <= 0) return r;
  }
}

int xb_area_edge_raw(xb_ctx *ctx, xb_area *a, int dir) {
  if (!xb_area_cold(ctx, a) || a->closed) return -1;
  uint32_t recno;
  int r = edge(ctx, a, dir, &recno);
  return arrive(ctx, a, r, recno);
}

int xb_area_step_raw(xb_ctx *ctx, xb_area *a, int dir) {
  if (!xb_area_cold(ctx, a) || a->closed) return -1;
  uint32_t recno;
  xb_order *o = xb_area_order(a);
  int r = o ? xb_order_step_raw(ctx, a, o, dir, &recno) : step(ctx, a, dir, &recno);
  return arrive(ctx, a, r, recno);
}

int xb_area_goto(xb_ctx *ctx, xb_area *a, uint32_t recno) {
  if (!xb_area_drop_pending(ctx, a) || !go_raw(ctx, a, recno)) return 0;
  a->bof = a->eof; /* a record that is not there: both */
  return 1;
}

/* The first (`dir` 1) or last (-1) record that shows; `a` pinned. */
static int go_end(xb_ctx *ctx, xb_area *a, int dir) {
  if (!xb_area_drop_pending(ctx, a) || a->closed) return 0;
  if (!xb_area_cold(ctx, a) || a->closed) return 0; /* the record's entries before the order is read */
  uint32_t recno;
  int e = edge(ctx, a, dir, &recno);
  if (arrive(ctx, a, e, recno) < 0) return 0;
  int r = seek_visible(ctx, a, dir);
  if (r < 0) return 0;
  a->bof = a->eof;
  return 1;
}

int xb_area_top(xb_ctx *ctx, xb_area *a) {
  xb_area_pin(a);
  int ok = go_end(ctx, a, 1);
  xb_area_unpin(a);
  return ok;
}

int xb_area_bottom(xb_ctx *ctx, xb_area *a) {
  xb_area_pin(a);
  int ok = go_end(ctx, a, -1);
  xb_area_unpin(a);
  return ok;
}

/* None shows before the record a backward move started from: BOF, on the first record that shows; with none, at the
 * end with Eof() false. */
static int at_bof(xb_ctx *ctx, xb_area *a) {
  if (!go_end(ctx, a, 1)) return 0;
  a->bof = 1;
  a->endHidden = a->eof;
  return 1;
}

int xb_area_arrive(xb_ctx *ctx, xb_area *a, uint32_t recno, int dir) {
  xb_area_pin(a);
  int r = xb_area_drop_pending(ctx, a) && !a->closed && go_raw(ctx, a, recno) ? seek_visible(ctx, a, dir) : -1;
  int ok = r >= 0;
  if (r == 0 && dir < 0 && recno) {
    ok = at_bof(ctx, a);
  } else if (ok) {
    a->bof = a->eof;
  }
  xb_area_unpin(a);
  return ok;
}

/* xb_area_skip with `a` pinned. */
static int skip(xb_ctx *ctx, xb_area *a, int64_t n) {
  if (!xb_area_settle(ctx, a) || a->closed) return 0;
  if (n == 0) { /* the end a backward skip left keeps its Eof() */
    int hidden = a->endHidden;
    uint32_t at = a->recno;
    if (!go_raw(ctx, a, at)) return 0;
    a->endHidden = hidden && a->eof && a->recno == at;
    return 1;
  }
  if (!xb_area_cold(ctx, a) || a->closed) return 0; /* the record's entries before the order is read */
  uint32_t recno;
  if (n > 0) {
    int hidden = a->endHidden;
    a->bof = 0;
    xb_area_left(a);
    if (hidden && a->nrelations) xb_area_sync_children(ctx, a); /* Eof() true now: the children go to their end */
    for (; n > 0 && !a->eof; --n) {
      int r = step(ctx, a, 1, &recno);
      if (arrive(ctx, a, r, recno) < 0) return 0;
      if (seek_visible(ctx, a, 1) < 0) return 0;
    }
    return 1;
  }
  for (; n < 0; ++n) {
    int r = step(ctx, a, -1, &recno);
    r = arrive(ctx, a, r, recno);
    if (r > 0) r = seek_visible(ctx, a, -1);
    if (r < 0) return 0;
    if (r == 0) return at_bof(ctx, a);
    a->bof = a->eof = 0;
  }
  return 1;
}

int xb_area_skip(xb_ctx *ctx, xb_area *a, int64_t n) {
  xb_area_pin(a);
  int ok = skip(ctx, a, n);
  xb_area_unpin(a);
  return ok;
}

/* xb_area_seek with `a` pinned, its pending relational move dropped and its record written. */
static int seek(xb_ctx *ctx, xb_area *a, const xb_item *v, int soft, int last) {
  xb_order *o = xb_area_order(a);
  unsigned char key[XB_INDEX_KEY_MAX];
  size_t used;
  if (!o) {
    xb_error_of(ctx, a->rdd->name, EG_NOORDER, 1201, "", NULL, 0, XB_ERR_DEFAULT, 0, NULL, 0, NULL);
    return 0;
  }
  if (!xb_order_value_key(o, v, key, &used)) { /* a value of another type than the key's finds nothing */
    if (o->format->dbase3) { /* but for Clipper's DBFNDX, an error */
      xb_error_of(ctx, a->rdd->name, EG_DATATYPE, 1020, "", NULL, 0, 0, 0, NULL, 0, NULL);
      return 0;
    }
    if (!go_raw(ctx, a, 0)) return 0;
    a->bof = 0;
    return 1;
  }
  uint32_t recno;
  int match = 0;
  int r = xb_order_seek(ctx, a, o, key, used, last, &recno, &match); /* LAST: the last entry at or before the key */
  r = arrive(ctx, a, r, recno);
  if (r > 0) r = seek_visible(ctx, a, last ? -1 : 1);
  int ok = r >= 0;
  match = r > 0 && xb_order_cursor_matches(o, key, used);
  if (ok && !match && (!soft || (last && r == 0))) ok = go_raw(ctx, a, 0);
  a->bof = 0;
  a->found = ok && match;
  return ok;
}

int xb_area_seek(xb_ctx *ctx, xb_area *a, const xb_item *v, int soft, int last) {
  xb_area_pin(a);
  int ok = xb_area_drop_pending(ctx, a) && !a->closed && xb_area_cold(ctx, a) && !a->closed;
  ok = ok && seek(ctx, a, v, soft, last);
  xb_area_unpin(a);
  return ok;
}

int64_t xb_area_field_index(const xb_area *a, const char *name, size_t len) {
  for (uint32_t k = 0; k < a->nfields; ++k)
    if (xb_name_is(name, len, a->fields[k].name)) return k;
  return -1;
}

int xb_area_load(xb_ctx *ctx, xb_area *a) {
  int32_t err = 0;
  if (a->rdd->load(ctx, a, &err)) return 1;
  a->recno = a->rdd->lastrec(ctx, a, XB_LASTREC_FRESH) + 1; /* the driver is on the blank record after the last */
  a->bof = a->eof = 1;
  xb_area_left(a);
  xb_area_error(ctx, a, EG_READ, 1010, "", err);
  return 0;
}

/* The trigger's GET event of a value read: what it leaves in `r` is the value, whatever it returns (the reference's
 * FieldGet()). */
static int got(xb_ctx *ctx, xb_area *a, uint32_t field, xb_item *r) {
  if (!xb_six_triggered(a)) return 1;
  xb_six_trigger(ctx, a, EVENT_GET, field + 1, r);
  return !xb_pending(ctx);
}

int xb_area_field_get(xb_ctx *ctx, xb_area *a, uint32_t field, xb_item *r) {
  int32_t err = 0;
  if (a->eof && a->endValues && a->endValues[field].type != XB_T_NIL) {
    *r = a->endValues[field];
    return got(ctx, a, field, r);
  }
  if (a->rdd->get(ctx, a, field, r, &err)) return got(ctx, a, field, r);
  xb_set_nil(r);
  xb_area_error(ctx, a, EG_READ, 1010, "", err);
  return 0;
}

xb_memo *xb_area_flex(xb_ctx *ctx, const xb_area *a, xb_dbf_facts *f) {
  if (!xb_dbf_facts_of(ctx, a, f) && !xb_blob_facts_of(a, f)) return NULL;
  return f->hasMemo && xb_memo_typed(f->memoFormat, f->memo) ? f->memo : NULL;
}

int xb_area_flex_refused(xb_ctx *ctx, const xb_area *a, const xb_dbf_facts *f) {
  return xb_error_of(ctx, a->rdd->name, EG_UNSUPPORTED, 1020, "", f->memoPath, 0, XB_ERR_DEFAULT, 0, NULL, 0, NULL) ==
         1;
}

/* Whether field `field` is a memo of a FlexFile file (rdd/flex.h), which takes values of every type it holds; its
 * facts in *f. */
static int flex_memo(xb_ctx *ctx, const xb_area *a, uint32_t field, xb_dbf_facts *f) {
  return a->fields[field].type == 'M' && xb_area_flex(ctx, a, f);
}

/* The error of a value a field refuses (XB_PUT_TYPE, XB_PUT_WIDTH): 1 when the error block took the default. A
 * FlexFile memo refuses only a value it does not hold. */
static int put_refused(xb_ctx *ctx, const xb_area *a, uint32_t field, const xb_item *v, int r) {
  xb_dbf_facts f;
  if (r == XB_PUT_TYPE && flex_memo(ctx, a, field, &f)) return xb_area_flex_refused(ctx, a, &f);
  int32_t subcode = r == XB_PUT_TYPE ? 1020 : 1021;
  return xb_error_of(ctx, a->rdd->name, r == XB_PUT_TYPE ? EG_DATATYPE : EG_DATAWIDTH, subcode, a->fields[field].name,
                     NULL, 0, XB_ERR_DEFAULT, 1, v, 0, NULL) == 1;
}

/* Whether field `field` takes `v` (XB_PUT_*), as a record stores it: with `stored`, the value it then holds (a number
 * too wide: the stars; a memo: the string, or a FlexFile memo's value of another type it holds). */
static int field_stored(xb_ctx *ctx, const xb_area *a, uint32_t field, const xb_item *v, xb_item *stored) {
  const xb_field_info *fi = &a->fields[field];
  xb_dbf_facts f;
  size_t n;
  if (v->type != XB_T_STRING && flex_memo(ctx, a, field, &f)) {
    int r = xb_flex_size(v, xb_fpt_room(f.memo), &n) ? XB_PUT_OK : XB_PUT_TYPE;
    if (stored && r == XB_PUT_OK) *stored = *v;
    return r;
  }
  char *scratch = malloc(fi->len ? fi->len : 1);
  if (!scratch) xb_gc_fatal("out of memory");
  int r = xb_field_store(fi, scratch, v);
  if (stored && r != XB_PUT_TYPE) {
    *stored = *v;
    if (fi->type == 'M') stored->width = XB_STR_MEMO;
    else xb_field_decode(fi, scratch, stored);
  }
  free(scratch);
  return r;
}

/* A field assigned at the end (`a` pinned): the value, as the field stores it, kept in the area until it moves (as
 * Clipper keeps it in its record buffer); the file is not written. */
static int end_put(xb_ctx *ctx, xb_area *a, uint32_t field, const xb_item *v) {
  xb_item stored;
  xb_set_nil(&stored);
  int r = field_stored(ctx, a, field, v, &stored);
  if (r == XB_PUT_TYPE) return put_refused(ctx, a, field, v, r);
  if (r != XB_PUT_OK && !put_refused(ctx, a, field, v, r)) return 0;
  if (a->closed) return 0; /* the error's handler closed it */
  if (!a->endValues) {
    a->endValues = malloc(a->nfields * sizeof *a->endValues);
    if (!a->endValues) xb_gc_fatal("out of memory");
    for (uint32_t i = 0; i < a->nfields; ++i) xb_set_nil(&a->endValues[i]);
  }
  a->endValues[field] = stored;
  return 1;
}

static int field_put(xb_ctx *ctx, xb_area *a, uint32_t field, const xb_item *v);

/* The value the trigger's PUT event leaves is the one written; nothing when it refused. */
int xb_area_field_put(xb_ctx *ctx, xb_area *a, uint32_t field, const xb_item *v) {
  if (!xb_six_triggered(a)) return field_put(ctx, a, field, v);
  xb_item value = *v;
  xb_gc_root_push(ctx, &value);
  xb_area_pin(a);
  int ok = xb_six_trigger(ctx, a, EVENT_PUT, field + 1, &value) && field_put(ctx, a, field, &value);
  xb_area_unpin(a);
  xb_gc_root_pop(ctx, 1);
  return ok;
}

static int field_put(xb_ctx *ctx, xb_area *a, uint32_t field, const xb_item *v) {
  if (a->eof) { /* the lock as for a record: the end's number */
    xb_area_pin(a);
    int ok = xb_area_record_writable(ctx, a) && end_put(ctx, a, field, v);
    xb_area_unpin(a);
    return ok;
  }
  if (!xb_area_record_writable(ctx, a) || !xb_area_hot(ctx, a, 0) || a->closed) return 0;
  int32_t err = 0;
  int r = a->rdd->put(ctx, a, field, v, &err);
  if (r == XB_PUT_OK || r == XB_PUT_WIDTH) a->touched = 1;
  if (r == XB_PUT_OK) return 1;
  if (r == XB_PUT_FAILED) {
    xb_area_error(ctx, a, EG_WRITE, 1011, "", err);
    return 0;
  }
  return put_refused(ctx, a, field, v, r);
}

int xb_area_field_check(xb_ctx *ctx, xb_area *a, uint32_t field, const xb_item *v) {
  int r = field_stored(ctx, a, field, v, NULL);
  return r == XB_PUT_OK || put_refused(ctx, a, field, v, r);
}

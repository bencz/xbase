/* The order (index) functions of the language over the work areas' orders (rdd/order.h). An order is named by its
 * position (from 1) or its name, in any letter case; a function with no order to tell about gives its empty value. */
#include "rdd/order.h"

#include "core/file.h"
#include "core/numeric.h"

#include "ord.ch"
#include "set.ch"

#include <stdlib.h>
#include <string.h>

/* The order an argument names in area `a` (a number from 1, or a name; 0, NIL or absent: the controlling one): its
 * position from 1, 0 for none. */
static uint32_t order_arg(const xb_area *a, uint32_t argc, const xb_item *argv, uint32_t k) {
  if (!a || argc <= k || argv[k].type == XB_T_NIL) return a ? a->order : 0;
  if (xb_is_number(&argv[k])) {
    int64_t n = xb_num_to_i64(&argv[k]);
    if (n == 0) return a->order;
    return n >= 1 && n <= a->norders ? (uint32_t)n : 0;
  }
  if (argv[k].type != XB_T_STRING) return 0;
  return xb_area_order_named(a, xb_str_data(argv[k].v.s), argv[k].v.s->len, NULL);
}

static xb_order *order_at(xb_area *a, uint32_t n) { return n ? a->orders[n - 1] : NULL; }

/* A bag's path: its name with the driver's extension (".ntx") when it has none, in the directory of a table a database
 * placed when it has none of its own (xb_area.placedDir), where a file is made (`create`) or found (SET DEFAULT, SET
 * PATH: core/file.h); malloc'ed. */
static char *bag_path(xb_ctx *ctx, const xb_area *a, const xb_str *name, int create) {
  const char *ext = a->rdd->index->ext;
  size_t start, stem, len = name->len;
  xb_file_name_parts(xb_str_data(name), len, &start, &stem);
  char *placed = NULL;
  if (a->placedDir && start == 0) {
    size_t dir = strlen(a->placedDir);
    placed = malloc(dir + len + 1);
    if (!placed) xb_gc_fatal("out of memory");
    memcpy(placed, a->placedDir, dir);
    memcpy(placed + dir, xb_str_data(name), len);
    placed[dir + len] = '\0';
    len += dir;
  }
  const char *text = placed ? placed : xb_str_data(name);
  char *path = create ? xb_file_new_path(ctx, text, len, ext) : xb_file_found_path(ctx, text, len, ext);
  free(placed);
  return path;
}

/* The order arguments `k` and `bagK` name: a name in file cBag when that is given, as order_arg() otherwise. */
static uint32_t order_in_bag(xb_ctx *ctx, const xb_area *a, uint32_t argc, const xb_item *argv, uint32_t k,
                             uint32_t bagK) {
  const xb_str *bag = xb_db_str_arg(argc, argv, bagK);
  if (!a || !a->rdd->index || !bag || !bag->len || argc <= k || argv[k].type != XB_T_STRING)
    return order_arg(a, argc, argv, k);
  const xb_order_bag *in = xb_area_bag_of_name(ctx, a, bag);
  return in ? xb_area_order_named(a, xb_str_data(argv[k].v.s), argv[k].v.s->len, in) : 0;
}

xb_order_bag *xb_area_bag_of_name(xb_ctx *ctx, const xb_area *a, const xb_str *name) {
  char *path = bag_path(ctx, a, name, 0);
  xb_bag_name named;
  xb_bag_name_of(&named, path);
  xb_order_bag *b = xb_area_bag_named(a, &named);
  free(path);
  return b;
}

/* The order [xOrder], [cBag] name where 0 is none (the order to make controlling, the flags ordIsUnique() and
 * ordDescend() tell): as order_in_bag() otherwise. */
static uint32_t order_or_none(xb_ctx *ctx, const xb_area *a, uint32_t argc, const xb_item *argv) {
  if (argc > 0 && xb_is_number(&argv[0]) && xb_num_to_i64(&argv[0]) == 0) return 0;
  return order_in_bag(ctx, a, argc, argv, 0, 1);
}

uint32_t xb_order_arg(xb_ctx *ctx, const xb_area *a, uint32_t argc, const xb_item *argv, int zeroNone) {
  return zeroNone ? order_or_none(ctx, a, argc, argv) : order_in_bag(ctx, a, argc, argv, 0, 1);
}

/* The area's first order of the file `n` names, 0 for none. */
static uint32_t bag_open(const xb_area *a, const xb_bag_name *n) {
  for (uint32_t i = 0; i < a->norders; ++i)
    if (xb_bag_is(a->orders[i]->bag, n)) return i + 1;
  return 0;
}

/* Closes order number `n` (1-based) of the area. */
static int close_order(xb_ctx *ctx, xb_area *a, uint32_t n) {
  xb_order *o = a->orders[n - 1];
  memmove(&a->orders[n - 1], &a->orders[n], (a->norders - n) * sizeof *a->orders);
  --a->norders;
  if (a->order == n) a->order = 0;
  else if (a->order > n) --a->order;
  return xb_order_close(ctx, a, o);
}

/* Whether the area's driver has its order files' format here: "Operation not supported" otherwise. */
static int orders_known(xb_ctx *ctx, const xb_area *a, const char *fn) {
  if (a->rdd->index) return 1;
  xb_error_of(ctx, a->rdd->name, EG_UNSUPPORTED, 1000, fn, NULL, 0, 0, 0, NULL, 0, NULL);
  return 0;
}

/* Whether the area's orders may change now: not while one of its key or condition blocks runs ("Operation not
 * supported" for the function `fn` then). */
static int orders_free(xb_ctx *ctx, xb_area *a, const char *fn) {
  if (!a->keying) return 1;
  xb_error_of(ctx, XB_DBCMD, EG_UNSUPPORTED, 1050, fn, NULL, 0, 0, 0, NULL, 0, NULL);
  return 0;
}

static void clear_pending(xb_area *a) { xb_order_conditions_clear(&a->pending); }

/* ordCondSet( [cFor], [bFor], [lAll], [bWhile], [bEval], [nInterval], [nStart], [nNext], [nRecord], [lRest],
 * [lDescend], [lCompound], [lAdditive], [lCurrent], [lCustom], [lNoOptimize] ): the conditions and settings of the
 * next order made in the current area (xb_order_conditions; lAll is the default, lCompound is NTX's one order per
 * file, lCustom makes an empty order whose entries are the program's in a format that keeps such orders: CDX); NIL, as
 * Clipper's (its documentation says lSuccess). */
void xbf_ORDCONDSET(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  xb_area *a = xb_db_used(ctx, "ORDCONDSET");
  if (!a || !orders_free(ctx, a, "ORDCONDSET")) return;
  clear_pending(a);
  const xb_str *text = xb_db_str_arg(argc, argv, 0);
  xb_order_conditions *c = &a->pending;
  if (text && text->len) c->condText = argv[0];
  if (argc > 1 && argv[1].type == XB_T_BLOCK) c->cond = argv[1];
  if (argc > 3 && argv[3].type == XB_T_BLOCK) c->whileBlock = argv[3];
  if (argc > 4 && argv[4].type == XB_T_BLOCK) c->evalBlock = argv[4];
  c->every = xb_num_arg(argc, argv, 5, 1);
  c->start = xb_num_arg(argc, argv, 6, 0);
  c->next = xb_num_arg(argc, argv, 7, 0);
  c->record = xb_num_arg(argc, argv, 8, 0);
  c->rest = xb_db_logical_arg(argc, argv, 9);
  c->descend = xb_db_logical_arg(argc, argv, 10);
  c->additive = xb_db_logical_arg(argc, argv, 12);
  c->current = xb_db_logical_arg(argc, argv, 13);
  c->custom = xb_db_logical_arg(argc, argv, 14); /* lNoOptimize, the 16th, asks nothing of an order here */
}

/* _dtxCondSet( cFor, bFor ): ordCondSet( cFor, bFor ), the FOR condition of the next order made; NIL. Clipper's
 * internal function of its first condition settings: further arguments are not taken. */
void xbf__DTXCONDSET(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xbf_ORDCONDSET(ctx, ret, argc < 2 ? argc : 2, argv);
}

/* ordCreate( [cBag], [cOrder], cKey, [bKey], [lUnique] ): builds the order from the records and opens it as the
 * controlling order, the others closed (but the production file's and its own file's) unless ordCondSet() asked to
 * keep them; then the first record. lUnique defaults to SET UNIQUE. One order per file (NTX): the file is cBag, else
 * cOrder, made anew. A tagged format (CDX): tag cOrder of file cBag (no cBag: the production file, named as the
 * table), added or replacing the tag of the name; without cOrder, file cBag made anew with one tag named as the
 * file. A production file made here is noted in the table's header. */
static void create_order(xb_ctx *ctx, const char *fn, const xb_str *bag, const xb_str *tag, const xb_str *keyText,
                         const xb_item *keyBlock, const xb_item *unique) {
  xb_area *a = xb_db_record(ctx, fn);
  if (!a || !orders_known(ctx, a, fn) || !orders_free(ctx, a, fn)) return;
  int tagged = a->rdd->index->tagged, named = tag && tag->len;
  if (bag && !bag->len) bag = NULL;
  if ((!bag && !named) || !keyText || !keyText->len) {
    xb_error_of(ctx, XB_DBCMD, EG_ARG, 1006, fn, NULL, 0, 0, 0, NULL, 0, NULL);
    return;
  }
  xb_area_pin(a); /* the error's handler may close the area */
  int taken = xb_order_conditions_taken(ctx, a); /* before the orders of the file go */
  if (!taken && !a->closed) clear_pending(a);
  xb_area_unpin(a);
  if (!taken) return;
  char *path = !tagged ? bag_path(ctx, a, bag ? bag : tag, 1) : bag ? bag_path(ctx, a, bag, 1) : NULL;
  if (!path) {
    path = malloc(strlen(a->production) + 1);
    if (!path) xb_gc_fatal("out of memory");
    strcpy(path, a->production);
  }
  char *name = NULL;
  if (tagged && named) {
    name = malloc(tag->len + 1);
    if (!name) xb_gc_fatal("out of memory");
    memcpy(name, xb_str_data(tag), tag->len);
    name[tag->len] = '\0';
  }
  int fresh = !name;
  xb_bag_name file;
  xb_bag_name_of(&file, path);
  xb_area_pin(a);
  int ok = xb_area_cold(ctx, a);
  uint32_t same = ok && !a->closed ? bag_open(a, &file) : 0, rank = UINT32_MAX;
  int wasOpen = same != 0;
  if (same && fresh) { /* the file is made anew: its orders go */
    while (ok && !a->closed && (same = bag_open(a, &file)) != 0) ok = close_order(ctx, a, same);
  } else if (same) { /* a tag of the name is replaced: in a format that keeps its place, its order keeps its own */
    const xb_order_bag *b = a->orders[same - 1]->bag;
    uint32_t old = xb_area_order_named(a, name, strlen(name), b);
    if (old && a->rdd->index->keepsPlace) {
      rank = 0;
      for (uint32_t i = 0; i + 1 < old; ++i) rank += a->orders[i]->bag == b;
    }
    if (old) ok = close_order(ctx, a, old);
  }
  xb_order *o = NULL;
  if (ok && !a->closed) { /* built while the other orders are open: USECURRENT, REST, ... walk the controlling one */
    int isUnique = unique && unique->type == XB_T_LOGICAL ? unique->v.l != 0 : ctx->env->settings->set_unique;
    o = xb_order_create(ctx, a, path, name, fresh, keyText, keyBlock, isUnique);
  }
  if (o && !a->closed && !a->pending.additive) xb_area_orders_clear(ctx, a, o->bag);
  if (!a->closed) clear_pending(a);
  if (o && a->closed) {
    xb_order_close(ctx, a, o);
    o = NULL;
  }
  if (o) {
    a->order = xb_area_add_order_at(a, o, rank);
    int32_t err = 0;
    if (o->bag->production && !wasOpen && !a->rdd->set_production(ctx, a, 1, &err))
      xb_area_error(ctx, a, EG_WRITE, 1011, "", err);
    if (!a->closed) xb_area_top(ctx, a);
  }
  xb_area_unpin(a);
  free(name);
  free(path);
}

void xbf_ORDCREATE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  create_order(ctx, "ORDCREATE", xb_db_str_arg(argc, argv, 0), xb_db_str_arg(argc, argv, 1),
               xb_db_str_arg(argc, argv, 2), argc > 3 ? &argv[3] : NULL, argc > 4 ? &argv[4] : NULL);
}

/* dbCreateIndex( cFile, cKey, [bKey], [lUnique] ): ordCreate( cFile, , cKey, bKey, lUnique ). */
void xbf_DBCREATEINDEX(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  create_order(ctx, "DBCREATEINDEX", xb_db_str_arg(argc, argv, 0), NULL, xb_db_str_arg(argc, argv, 1),
               argc > 2 ? &argv[2] : NULL, argc > 3 ? &argv[3] : NULL);
}

/* dbCreateInd(): dbCreateIndex() under the name Clipper documents (its first 10 characters, which Clipper keeps). */
void xbf_DBCREATEIND(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xbf_DBCREATEINDEX(ctx, ret, argc, argv);
}

/* ordDestroy( xOrder, [cBag] ): the order (in file cBag when given) leaves its file and closes; a file left without
 * orders is erased. Nothing when there is no such order. */
void xbf_ORDDESTROY(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  xb_area *a = xb_db_record(ctx, "ORDDESTROY");
  if (!a || !orders_known(ctx, a, "ORDDESTROY") || !orders_free(ctx, a, "ORDDESTROY") || argc == 0 ||
      argv[0].type == XB_T_NIL)
    return;
  if (!xb_area_writable(ctx, a)) return;
  xb_area_pin(a);
  uint32_t n = 0;
  if (xb_area_cold(ctx, a) && !a->closed) /* the order found once the change is written: its handler may close it */
    n = order_in_bag(ctx, a, argc, argv, 0, 1);
  if (n) {
    xb_order *o = a->orders[n - 1];
    memmove(&a->orders[n - 1], &a->orders[n], (a->norders - n) * sizeof *a->orders);
    --a->norders;
    if (a->order == n) a->order = 0;
    else if (a->order > n) --a->order;
    xb_order_destroy(ctx, a, o);
  }
  xb_area_unpin(a);
}

/* ordCount( [cBag] ): the orders open in the current area (in file cBag when given). */
void xbf_ORDCOUNT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_area *a = xb_area_current(ctx);
  const xb_str *bag = xb_db_str_arg(argc, argv, 0);
  int64_t n = 0;
  if (a && a->rdd->index) {
    char *path = bag && bag->len ? bag_path(ctx, a, bag, 0) : NULL;
    xb_bag_name named = {NULL, {0, 0}, 0};
    if (path) xb_bag_name_of(&named, path);
    for (uint32_t i = 0; i < a->norders; ++i) n += !path || xb_bag_is(a->orders[i]->bag, &named);
    free(path);
  }
  xb_set_int(ret, n);
}

/* ordListAdd( cBag ), dbSetIndex( cBag ): opens the order of a file (not again when it is open); when no order was
 * controlling, it becomes the controlling one, and the first record current. */
static void add_bag(xb_ctx *ctx, const char *fn, uint32_t argc, xb_item *argv) {
  xb_area *a = xb_db_used(ctx, fn);
  const xb_str *bag = xb_db_str_arg(argc, argv, 0);
  if (!a || !bag || !bag->len || !orders_known(ctx, a, fn) || !orders_free(ctx, a, fn)) return;
  char *path = bag_path(ctx, a, bag, 0);
  xb_bag_name named;
  xb_bag_name_of(&named, path);
  xb_area_pin(a);
  if (!bag_open(a, &named) && xb_area_cold(ctx, a) && !a->closed) {
    xb_order **list = NULL;
    uint32_t n = xb_order_open(ctx, a, path, &list), first = 0;
    for (uint32_t i = 0; i < n; ++i) {
      if (a->closed) xb_order_close(ctx, a, list[i]);
      else if (!first) first = xb_area_add_order(a, list[i]);
      else xb_area_add_order(a, list[i]);
    }
    free(list);
    if (n && !a->closed && !a->order) {
      a->order = first;
      xb_area_top(ctx, a);
    }
  }
  xb_area_unpin(a);
  free(path);
}

void xbf_ORDLISTADD(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  add_bag(ctx, "ORDLISTADD", argc, argv);
}

void xbf_DBSETINDEX(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  add_bag(ctx, "DBSETINDEX", argc, argv);
}

/* ordListClear(), dbClearIndex(): the orders closed but the production file's; the record order is controlling. */
static void clear_orders(xb_ctx *ctx, const char *fn) {
  xb_area *a = xb_area_current(ctx);
  if (!a || !orders_free(ctx, a, fn)) return;
  xb_area_pin(a);
  xb_area_orders_clear(ctx, a, NULL);
  xb_area_unpin(a);
}

void xbf_ORDLISTCLEAR(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  clear_orders(ctx, "ORDLISTCLEAR");
}

void xbf_DBCLEARINDEX(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  clear_orders(ctx, "DBCLEARINDEX");
}

/* dbClearInd(): dbClearIndex() under the name Clipper documents (its first 10 characters, which Clipper keeps). */
void xbf_DBCLEARIND(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xbf_DBCLEARINDEX(ctx, ret, argc, argv);
}

/* ordListRebuild(), dbReindex(): every order's file made again from the records; then the first record. */
static void rebuild(xb_ctx *ctx, const char *fn) {
  xb_area *a = xb_db_record(ctx, fn);
  if (!a || !xb_area_writable(ctx, a) || !xb_area_exclusive(ctx, a) || !orders_free(ctx, a, fn)) return;
  xb_area_pin(a);
  if (xb_area_cold(ctx, a) && !a->closed) xb_area_orders_rebuild(ctx, a, &a->pending.evalBlock, a->pending.every);
  if (!a->closed) {
    clear_pending(a); /* ordCondSet()'s EVAL served the rebuild */
    xb_area_top(ctx, a);
  }
  xb_area_unpin(a);
}

void xbf_ORDLISTREBUILD(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  rebuild(ctx, "ORDLISTREBUILD");
}

void xbf_DBREINDEX(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  rebuild(ctx, "DBREINDEX");
}

/* ordSetFocus( [xOrder] ): the controlling order's name before the call ("" for none); xOrder (0 or one that is not
 * there: none) makes another controlling. The record stays. */
void xbf_ORDSETFOCUS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_area *a = xb_area_current(ctx);
  xb_order *before = a ? xb_area_order(a) : NULL;
  xb_set_text(ret, before ? before->name : "");
  if (a && argc > 0 && argv[0].type != XB_T_NIL) a->order = order_or_none(ctx, a, argc, argv);
}

/* dbSetOrder( nOrder ): as ordSetFocus() with a number; NIL, as Clipper's. */
void xbf_DBSETORDER(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  xb_area *a = xb_db_used(ctx, "DBSETORDER");
  if (!a) return;
  if (argc > 0 && xb_is_number(&argv[0])) a->order = order_or_none(ctx, a, argc, argv);
}

/* dbSeek( xKey, [lSoft], [lLast] ): SEEK in the controlling order (lSoft defaults to SET SOFTSEEK): Found(). */
void xbf_DBSEEK(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_area *a = xb_db_used(ctx, "DBSEEK");
  xb_set_logical(ret, 0);
  if (!a) return;
  if (argc == 0) {
    xb_error_of(ctx, XB_DBCMD, EG_ARG, 1001, "DBSEEK", NULL, 0, 0, 0, NULL, 0, NULL);
    return;
  }
  int soft = argc > 1 && argv[1].type == XB_T_LOGICAL ? argv[1].v.l : ctx->env->settings->set_softseek;
  xb_item nil;
  xb_set_nil(&nil);
  if (!xb_area_seek(ctx, a, argc > 0 ? &argv[0] : &nil, soft, xb_db_logical_arg(argc, argv, 2))) return;
  a = xb_area_current(ctx);
  xb_set_logical(ret, a && a->found);
}

void xbf_INDEXORD(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_area *a = xb_area_current(ctx);
  xb_set_int(ret, a ? a->order : 0);
}

/* IndexKey( [nOrder] ), ordKey( [xOrder] ): the order's key expression ("" for none; 0 or none given: the
 * controlling order's). */
void xbf_INDEXKEY(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_area *a = xb_area_current(ctx);
  int64_t n = xb_num_arg(argc, argv, 0, 0);
  xb_order *o = a ? order_at(a, n == 0 ? a->order : n >= 1 && n <= a->norders ? (uint32_t)n : 0) : NULL;
  xb_set_text(ret, o ? o->info.key : "");
}

void xbf_ORDKEY(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_area *a = xb_area_current(ctx);
  xb_order *o = a ? order_at(a, order_arg(a, argc, argv, 0)) : NULL;
  xb_set_text(ret, o ? o->info.key : "");
}

void xbf_ORDFOR(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_area *a = xb_area_current(ctx);
  xb_order *o = a ? order_at(a, order_arg(a, argc, argv, 0)) : NULL;
  xb_set_text(ret, o ? o->info.cond : "");
}

/* ordName( [nOrder] ): the order's name (upper case). */
void xbf_ORDNAME(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_area *a = xb_area_current(ctx);
  xb_order *o = a ? order_at(a, order_arg(a, argc, argv, 0)) : NULL;
  xb_set_text(ret, o ? o->name : "");
}

/* ordNumber( cName ): the order's position, 0 for none. */
void xbf_ORDNUMBER(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_area *a = xb_area_current(ctx);
  xb_set_int(ret, a && argc > 0 && argv[0].type == XB_T_STRING ? order_arg(a, argc, argv, 0) : 0);
}

/* ordBagName( [xOrder] ): the order's file name, as given, without directories and extension. */
void xbf_ORDBAGNAME(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_area *a = xb_area_current(ctx);
  xb_order *o = a ? order_at(a, order_arg(a, argc, argv, 0)) : NULL;
  if (!o) {
    xb_set_text(ret, "");
    return;
  }
  size_t start, ext;
  const char *path = o->bag->path;
  xb_file_name_parts(path, strlen(path), &start, &ext);
  xb_set_str(ret, xb_str_new(path + start, ext - start));
}

void xbf_ORDISUNIQUE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_area *a = xb_area_current(ctx);
  xb_order *o = a ? order_at(a, order_or_none(ctx, a, argc, argv)) : NULL;
  xb_set_logical(ret, o && o->info.unique);
}

/* Whether the order is walked descending: as its file says, unless SET DESCENDING turned it. */
static int descending(const xb_order *o) { return (o->info.descend != 0) != (o->flip != 0); }

/* Walks the order descending (`on`) or ascending, whatever its file says, until it closes. */
static void set_descending(xb_order *o, int on) { o->flip = (on != 0) != (o->info.descend != 0); }

/* ordDescend( [xOrder], [cBag], [lDescend] ): whether the order is descending; lDescend (SET DESCENDING) turns it. */
void xbf_ORDDESCEND(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_area *a = xb_area_current(ctx);
  xb_order *o = a ? order_at(a, order_or_none(ctx, a, argc, argv)) : NULL;
  xb_set_logical(ret, o && descending(o));
  if (o && argc > 2 && argv[2].type == XB_T_LOGICAL) set_descending(o, argv[2].v.l);
}

/* ordBagExt(), IndexExt(): the extension of the order files of the current area's driver (none open: the default
 * driver's). */
void xbf_ORDBAGEXT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  const xb_area *a = xb_area_current(ctx);
  const xb_index_format *f = (a ? a->rdd : xb_rdd_default(ctx))->index;
  xb_set_text(ret, f ? f->ext : "");
}

void xbf_INDEXEXT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) { xbf_ORDBAGEXT(ctx, ret, argc, argv); }

/* ordScope( nScope, [xValue] ): the controlling order's scope bound before (0 top, 1 bottom; NIL for none);
 * xValue sets it (a codeblock: evaluated again before each navigation), NIL clears it. nScope 2 sets both bounds
 * (NIL or no xValue: clears them) and gives NIL. The record stays where it is. */
/* The current area for a function on its scope: a scoped relation's pending move made, which sets it. */
static xb_area *scope_area(xb_ctx *ctx, const char *fn) {
  xb_area *a = xb_db_used(ctx, fn);
  if (!a || xb_area_settle_scoped(ctx, a)) return xb_area_current(ctx);
  return NULL;
}

void xbf_ORDSCOPE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_area *a = scope_area(ctx, "ORDSCOPE");
  xb_order *o = a ? xb_area_order(a) : NULL;
  if (!o) return;
  int64_t which = xb_num_arg(argc, argv, 0, 0);
  xb_item nil;
  xb_set_nil(&nil);
  const xb_item *v = argc > 1 ? &argv[1] : &nil;
  xb_area_pin(a); /* a codeblock may close the area */
  if (which == 2) {
    if (xb_order_set_scope(ctx, a, o, 0, v)) xb_order_set_scope(ctx, a, o, 1, v);
  } else {
    int bound = which == 0 ? 0 : 1;
    *ret = o->scope[bound].value;
    if (argc > 1) xb_order_set_scope(ctx, a, o, bound, v);
  }
  xb_area_unpin(a);
}

/* ordKeyCount( [xOrder] ): the order's entries in its scope (the filter and SET DELETED do not count); with no
 * order, LastRec(). */
static void key_count(xb_ctx *ctx, xb_area *a, xb_order *o, xb_item *ret) {
  xb_set_int(ret, 0);
  uint64_t n = a->rdd->lastrec(ctx, a, XB_LASTREC_FRESH);
  xb_area_pin(a);
  int ok = !o || (xb_area_cold(ctx, a) && !a->closed && xb_order_count(ctx, a, o, &n));
  xb_area_unpin(a);
  if (ok) xb_set_int(ret, (int64_t)n);
}

void xbf_ORDKEYCOUNT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_int(ret, 0);
  xb_area *a = scope_area(ctx, "ORDKEYCOUNT");
  if (a) key_count(ctx, a, order_at(a, order_arg(a, argc, argv, 0)), ret);
}

/* ordKeyNo( [xOrder] ): the current record's position among the order's entries in its scope, 0 when it has none
 * there; with no order, RecNo(). */
static void key_no(xb_ctx *ctx, xb_area *a, xb_order *o, xb_item *ret) {
  xb_set_int(ret, 0);
  uint64_t n = a->recno;
  xb_area_pin(a);
  int ok = !o || (xb_area_cold(ctx, a) && !a->closed && xb_order_position(ctx, a, o, &n));
  xb_area_unpin(a);
  if (ok) xb_set_int(ret, (int64_t)n);
}

void xbf_ORDKEYNO(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_int(ret, 0);
  xb_area *a = xb_db_record(ctx, "ORDKEYNO");
  if (a) key_no(ctx, a, order_at(a, order_arg(a, argc, argv, 0)), ret);
}

/* ordKeyGoto( nKeyNo ): to the record of the controlling order's entry nKeyNo in its scope (past the last: the end),
 * then forward to the first that shows; .F. for a position below 1. With no order, GO nKeyNo. */
void xbf_ORDKEYGOTO(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_logical(ret, 0);
  xb_area *a = xb_db_used(ctx, "ORDKEYGOTO");
  if (!a || argc == 0 || !xb_is_number(&argv[0])) return;
  int64_t n = xb_num_to_i64(&argv[0]);
  xb_order *o = xb_area_order(a);
  if (!o) {
    xb_set_logical(ret, xb_area_goto(ctx, a, xb_recno_of(n)));
    return;
  }
  if (n < 1) return;
  xb_area_pin(a);
  uint32_t recno = 0;
  int ok = xb_area_cold(ctx, a) && !a->closed && xb_order_nth(ctx, a, o, (uint64_t)n, &recno) && !a->closed &&
           xb_area_arrive(ctx, a, recno, 1);
  xb_area_unpin(a);
  xb_set_logical(ret, ok);
}

/* ordKeyVal(): the current record's key in the controlling order (a number with the key's width and decimals), NIL
 * when it has no entry or there is no order. */
static void key_val(xb_ctx *ctx, xb_area *a, xb_order *o, xb_item *ret) {
  if (!o || a->eof) return;
  unsigned char key[XB_INDEX_KEY_MAX];
  int in = 0;
  xb_area_pin(a);
  int ok = xb_order_record_key(ctx, a, o, key, &in) && !a->closed;
  xb_area_unpin(a);
  if (ok && in) xb_order_key_value(o, key, xb_decimals(ctx), ret);
}

void xbf_ORDKEYVAL(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_area *a = xb_db_record(ctx, "ORDKEYVAL");
  if (a) key_val(ctx, a, xb_area_order(a), ret);
}

/* ordSkipUnique( [nDirection] ): to the next key's first record (nDirection below 0: the previous key's last) in the
 * controlling order (xb_order_skip_unique); with no order, SKIP nDirection. .T. but after an error. */
static void skip_unique(xb_ctx *ctx, xb_area *a, xb_order *o, const xb_item *direction, xb_item *ret) {
  int64_t n = direction && xb_is_number(direction) ? xb_num_to_i64(direction) : 1;
  xb_area_pin(a);
  int ok = o ? xb_area_cold(ctx, a) && !a->closed && xb_order_skip_unique(ctx, a, o, n < 0 ? -1 : 1)
             : xb_area_skip(ctx, a, n);
  xb_area_unpin(a);
  xb_set_logical(ret, ok);
}

void xbf_ORDSKIPUNIQUE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_logical(ret, 0);
  xb_area *a = xb_db_record(ctx, "ORDSKIPUNIQUE");
  if (a) skip_unique(ctx, a, xb_area_order(a), argc > 0 ? &argv[0] : NULL, ret);
}

/* ordKeyAdd( [xOrder], [cBag], [xKey] ), ordKeyDel(): the current record's entry of key xKey (NIL or none: its key)
 * comes into or leaves a custom order (none named: the controlling one) when the record meets the order's condition
 * (xb_order_key_change); .F. at the end, with no such order, for a removal of an entry that is not there, and after an
 * error. An order that is not custom is the driver's 1052 Argument error (SIXCDX's: nothing, .F.). */
static void key_change(xb_ctx *ctx, xb_area *a, xb_order *o, const xb_item *key, const char *fn, int add,
                       xb_item *ret) {
  xb_set_logical(ret, 0);
  if (!o || a->eof) return;
  if (!o->info.custom) {
    if (!o->format->customQuiet) xb_error_of(ctx, a->rdd->name, EG_ARG, 1052, fn, NULL, 0, 0, 0, NULL, 0, NULL);
    return;
  }
  int done = 0;
  xb_area_pin(a);
  int ok = xb_order_key_change(ctx, a, o, key && key->type != XB_T_NIL ? key : NULL, add, &done);
  xb_area_unpin(a);
  xb_set_logical(ret, ok && done);
}

static void key_change_of(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv, const char *fn, int add) {
  xb_set_logical(ret, 0);
  xb_area *a = xb_db_record(ctx, fn);
  if (a)
    key_change(ctx, a, order_at(a, order_in_bag(ctx, a, argc, argv, 0, 1)), argc > 2 ? &argv[2] : NULL, fn, add, ret);
}

void xbf_ORDKEYADD(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  key_change_of(ctx, ret, argc, argv, "ORDKEYADD", 1);
}

void xbf_ORDKEYDEL(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  key_change_of(ctx, ret, argc, argv, "ORDKEYDEL", 0);
}

void xbf_SET(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv);

void xb_db_setting(xb_ctx *ctx, int which, const xb_item *v, xb_item *ret) {
  xb_item args[2];
  xb_set_int(&args[0], which);
  if (v) args[1] = *v;
  xbf_SET(ctx, ret, v ? 2 : 1, args);
}

/* dbOrderInfo( nInfo, [cBag], [xOrder], [xNew] ): what ord.ch's DBOI_ codes tell of the order (none named: the
 * controlling one), xNew changing what a code says it changes; a code of none, NIL. With no order: the empty value of
 * the code's type, but the bag's extension, the orders open, and the positions and counts of the record order
 * (RecNo(), LastRec()), as the order functions give them. */
void xbf_DBORDERINFO(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  if (argc < 1 || !xb_is_number(&argv[0])) {
    xb_error_of(ctx, XB_DBCMD, EG_ARG, 1033, "DBORDERINFO", NULL, 0, 0, argc, argv, 0, NULL);
    return;
  }
  xb_area *a = xb_db_record(ctx, "DBORDERINFO");
  if (!a) return;
  uint32_t n = order_in_bag(ctx, a, argc, argv, 2, 1);
  xb_order *o = order_at(a, n);
  const xb_item *v = argc > 3 && argv[3].type != XB_T_NIL ? &argv[3] : NULL;
  int64_t info = xb_num_to_i64(&argv[0]);
  switch (info) {
  case DBOI_CONDITION: xb_set_text(ret, o ? o->info.cond : ""); break;
  case DBOI_EXPRESSION: xb_set_text(ret, o ? o->info.key : ""); break;
  case DBOI_POSITION:
  case DBOI_KEYNORAW: key_no(ctx, a, o, ret); break;
  case DBOI_RECNO: xb_set_int(ret, a->recno); break;
  case DBOI_NAME: xb_set_text(ret, o ? o->name : ""); break;
  case DBOI_NUMBER: xb_set_int(ret, n); break;
  case DBOI_BAGNAME: {
    size_t start = 0, ext = 0;
    if (o) xb_file_name_parts(o->bag->path, strlen(o->bag->path), &start, &ext);
    xb_set_str(ret, o ? xb_str_new(o->bag->path + start, ext - start) : xb_str_empty());
    break;
  }
  case DBOI_BAGEXT: xb_set_text(ret, a->rdd->index ? a->rdd->index->ext : ""); break;
  case DBOI_ORDERCOUNT: xbf_ORDCOUNT(ctx, ret, argc > 1 ? 1 : 0, &argv[1]); break;
  case DBOI_FILEHANDLE:
    if (o) xb_set_int(ret, (int64_t)o->format->handle(o->bag->bag));
    break;
  case DBOI_ISCOND: xb_set_logical(ret, o && o->info.cond[0]); break;
  case DBOI_ISDESC:
    xb_set_logical(ret, o && descending(o));
    if (o && v && v->type == XB_T_LOGICAL) set_descending(o, v->v.l);
    break;
  case DBOI_UNIQUE: xb_set_logical(ret, o && o->info.unique); break;
  case DBOI_FULLPATH: xb_set_text(ret, o ? o->bag->path : ""); break;
  case DBOI_KEYTYPE: xb_set_str(ret, o ? xb_str_new(&o->info.type, 1) : xb_str_empty()); break;
  case DBOI_KEYSIZE: xb_set_int(ret, o ? o->info.keyLen : 0); break;
  case DBOI_KEYDEC: xb_set_int(ret, o ? o->info.keyDec : 0); break;
  case DBOI_KEYCOUNT:
  case DBOI_KEYCOUNTRAW: key_count(ctx, a, o, ret); break;
  case DBOI_SETCODEBLOCK:
    if (o) *ret = o->key;
    break;
  case DBOI_HPLOCKING: xb_set_logical(ret, 0); break;
  case DBOI_KEYADD:
  case DBOI_KEYDELETE:
    key_change(ctx, a, o, v, "DBORDERINFO", info == DBOI_KEYADD, ret);
    break;
  case DBOI_KEYVAL: key_val(ctx, a, o, ret); break;
  case DBOI_SCOPETOP:
  case DBOI_SCOPEBOTTOM:
  case DBOI_SCOPETOPCLEAR:
  case DBOI_SCOPEBOTTOMCLEAR: {
    int bound = info == DBOI_SCOPETOP || info == DBOI_SCOPETOPCLEAR ? TOPSCOPE : BOTTOMSCOPE;
    int clear = info == DBOI_SCOPETOPCLEAR || info == DBOI_SCOPEBOTTOMCLEAR;
    if (!o || !xb_area_settle_scoped(ctx, a) || xb_area_current(ctx) != a) break;
    xb_item nil;
    xb_set_nil(&nil);
    if (clear) xb_set_logical(ret, 1);
    else *ret = o->scope[bound].value;
    xb_area_pin(a); /* a codeblock may close the area */
    if (clear || v) xb_order_set_scope(ctx, a, o, bound, clear ? &nil : v);
    xb_area_unpin(a);
    break;
  }
  case DBOI_CUSTOM: /* written into the file; a change of the record not written yet moves its entries first */
    xb_set_logical(ret, o && o->info.custom);
    if (o && v && v->type == XB_T_LOGICAL && o->format->custom && (v->v.l != 0) != o->info.custom &&
        xb_area_writable(ctx, a)) {
      int32_t err = 0;
      xb_area_pin(a);
      int ok = xb_area_cold(ctx, a) && !a->closed;
      if (ok && !o->format->set_custom(ctx, o->tag, v->v.l, &err))
        xb_error_of(ctx, a->rdd->name, EG_WRITE, 1011, "", o->bag->path, err, 0, 0, NULL, 0, NULL);
      else if (ok) {
        o->info.custom = v->v.l != 0;
        o->info.partial = 1; /* entries the program kept: records may lack theirs (sx_Thermometer()) */
      }
      xb_area_unpin(a);
    }
    break;
  case DBOI_SKIPUNIQUE:
    if (o) skip_unique(ctx, a, o, v, ret);
    else xb_set_logical(ret, 0);
    break;
  case DBOI_KEYSINCLUDED: xb_set_int(ret, a->keysIncluded); break;
  case DBOI_OPTLEVEL: xb_set_int(ret, 0); break;
  case DBOI_STRICTREAD: xb_db_setting(ctx, _SET_STRICTREAD, v, ret); break;
  case DBOI_OPTIMIZE: xb_db_setting(ctx, _SET_OPTIMIZE, v, ret); break;
  case DBOI_AUTOOPEN: xb_db_setting(ctx, _SET_AUTOPEN, v, ret); break;
  case DBOI_AUTOORDER: xb_db_setting(ctx, _SET_AUTORDER, v, ret); break;
  case DBOI_AUTOSHARE: xb_db_setting(ctx, _SET_AUTOSHARE, v, ret); break;
  default: break; /* DBOI_LOCKOFFSET and the codes of none */
  }
}

/* ordKeyRelPos( [nNewPos] ) (the reference's): the current record's place among the controlling order's entries in
 * its scope as a fraction ((ordKeyNo() - 0.5) / ordKeyCount(); 1 at the end, 0 with no entries); with nNewPos, first
 * to the entry that fraction of them falls on (the first for 0 or less, the last for 1 or more), then forward to the
 * first record that shows, else back to the last that does; the place after. No order: RecNo() among LastRec(). */
void xbf_ORDKEYRELPOS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_double(ret, 0, 2);
  xb_area *a = xb_db_record(ctx, "ORDKEYRELPOS");
  if (!a) return;
  xb_area_pin(a);
  int ok = xb_area_cold(ctx, a) && !a->closed;
  if (ok && argc > 0 && xb_is_number(&argv[0])) {
    double f = xb_num_value(&argv[0]);
    xb_order *o = xb_area_order(a);
    uint64_t count = o ? 0 : a->rdd->lastrec(ctx, a, XB_LASTREC_FRESH);
    uint32_t recno = 0;
    ok = !o || (xb_order_count(ctx, a, o, &count) && !a->closed);
    if (ok && count) {
      uint64_t n = f >= 1 ? count : f > 0 ? (uint64_t)(f * (double)count) + 1 : 1; /* NaN: the first */
      if (n > count) n = count;
      ok = o ? xb_order_nth(ctx, a, o, n, &recno) && !a->closed : (recno = (uint32_t)n, 1);
    }
    ok = ok && xb_area_arrive(ctx, a, recno, 1) && !a->closed;
    if (ok && a->eof && count) ok = xb_area_bottom(ctx, a) && !a->closed; /* none shows from there on */
  }
  xb_order *o = ok ? xb_area_order(a) : NULL; /* the filter may have changed the focus */
  uint64_t count = 0, at = 0;
  if (ok) {
    count = o ? 0 : a->rdd->lastrec(ctx, a, XB_LASTREC_FRESH);
    ok = !o || (xb_order_count(ctx, a, o, &count) && !a->closed);
  }
  if (ok && !a->eof) {
    at = a->recno;
    ok = !o || xb_order_position(ctx, a, o, &at);
  }
  xb_area_unpin(a);
  if (!ok || !count) return;
  xb_set_double(ret, a->eof ? 1.0 : at ? ((double)at - 0.5) / (double)count : 0.0, 2);
}

/* ordWildSeek( cPattern, [lContinue], [lBackward] ) (the reference's): to the first record (lBackward: the last) that
 * shows whose entry in the controlling order has a key that starts with a match of cPattern (`*` any run of
 * characters, `?` one, letter case kept), from the top (bottom), or after the current record with lContinue; .F. at
 * the end (back: on the first record with Bof()) when none does. No order, or one whose keys are not strings: .F., no
 * move. A pattern that is not a string is DBCMD/1001. */
void xbf_ORDWILDSEEK(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_logical(ret, 0);
  xb_area *a = xb_db_record(ctx, "ORDWILDSEEK");
  if (!a) return;
  if (argc < 1 || argv[0].type != XB_T_STRING) {
    xb_error_of(ctx, XB_DBCMD, EG_ARG, 1001, "ORDWILDSEEK", NULL, 0, 0, argc, argv, 0, NULL);
    return;
  }
  xb_order *o = xb_area_order(a);
  if (!o || o->info.type != 'C') return;
  xb_item pattern = argv[0];
  int cont = xb_db_logical_arg(argc, argv, 1), dir = xb_db_logical_arg(argc, argv, 2) ? -1 : 1, found = 0;
  xb_gc_root_push(ctx, &pattern);
  xb_area_pin(a);
  int ok = (cont || (dir > 0 ? xb_area_top(ctx, a) : xb_area_bottom(ctx, a))) && !a->closed && xb_area_cold(ctx, a) &&
           !a->closed;
  int inclusive = !cont; /* the record arrived at is tried too */
  while (ok && (o = xb_area_order(a)) != NULL && o->info.type == 'C') {
    uint32_t recno;
    int r = xb_order_wild(ctx, a, o, xb_str_data(pattern.v.s), pattern.v.s->len, dir, inclusive, &recno);
    ok = r >= 0;
    if (r <= 0) break;
    ok = xb_area_arrive(ctx, a, recno, dir) && !a->closed;
    if (!ok || a->eof || a->bof) break;
    if (a->recno == recno) {
      found = 1;
      break;
    }
    inclusive = 1;
  }
  if (ok && !found && !a->closed) {
    if (dir > 0) {
      xb_area_goto(ctx, a, 0);
    } else if (xb_area_top(ctx, a) && !a->closed) {
      a->bof = 1;
    }
  }
  xb_area_unpin(a);
  xb_gc_root_pop(ctx, 1);
  xb_set_logical(ret, found);
}

/* ordFindRec( nRecord, [lContinue] ) (the reference's): to record nRecord when the controlling order has an entry for
 * it in its scope (.T.; with lContinue, one after the current record's entry); else to the end (.F.; also without an
 * order). The filter and SET DELETED do not count, as for GO. */
void xbf_ORDFINDREC(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_logical(ret, 0);
  xb_area *a = xb_db_record(ctx, "ORDFINDREC");
  if (!a) return;
  int64_t n = argc > 0 && xb_is_number(&argv[0]) ? xb_num_to_i64(&argv[0]) : 0;
  int cont = xb_db_logical_arg(argc, argv, 1), found = 0;
  xb_order *o = xb_area_order(a);
  xb_area_pin(a);
  int ok = xb_area_cold(ctx, a) && !a->closed;
  if (ok && o && n > 0 && n <= UINT32_MAX) {
    uint64_t from = 0, at = 0;
    ok = !cont || (xb_order_position(ctx, a, o, &from) && !a->closed);
    if (ok && (from || !cont)) {
      ok = xb_area_goto(ctx, a, (uint32_t)n) && !a->closed;
      if (ok && !a->eof) ok = xb_order_position(ctx, a, o, &at) && !a->closed;
      found = ok && at > from;
    }
  }
  if (ok && !found) xb_area_goto(ctx, a, 0);
  xb_area_unpin(a);
  xb_set_logical(ret, found);
}

/* ordSkipRaw( [nRecords] ) (the reference's): moves nRecords (1 without it; back below 0) in the controlling order,
 * the filter and SET DELETED aside, to the end (Eof()) past the last, to the first with Bof() before it. NIL. */
void xbf_ORDSKIPRAW(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  xb_area *a = xb_db_record(ctx, "ORDSKIPRAW");
  if (!a) return;
  int64_t n = argc > 0 && xb_is_number(&argv[0]) ? xb_num_to_i64(&argv[0]) : 1;
  int dir = n < 0 ? -1 : 1;
  xb_area_pin(a);
  int ok = xb_area_settle(ctx, a) && !a->closed; /* a pending relational move first, as SKIP does */
  for (uint64_t left = n < 0 ? 0 - (uint64_t)n : (uint64_t)n; ok && left > 0 && !a->closed; --left) {
    if (a->eof && dir > 0) break;
    int r = xb_area_step_raw(ctx, a, dir);
    if (r < 0) break;
    if (r > 0) a->bof = 0;
    if (r == 0 && dir < 0) { /* before the first: on it, at the start */
      if (xb_area_edge_raw(ctx, a, 1) >= 0) a->bof = 1;
      break;
    }
    if (r == 0) break;
  }
  xb_area_unpin(a);
}

/* Closes the area's (pinned) orders of the order file at `path`, the current record's change written first: whether
 * some were open; `*production` (when given) whether that was the production file; `*ok` 0 after an error. */
static int bag_clear(xb_ctx *ctx, xb_area *a, const char *path, int *production, int *ok) {
  int closed = 0;
  xb_bag_name named;
  xb_bag_name_of(&named, path);
  *ok = xb_area_cold(ctx, a) && !a->closed; /* the current record's keys before its orders go */
  for (uint32_t n = a->norders; n > 0 && *ok && !a->closed; --n)
    if (xb_bag_is(a->orders[n - 1]->bag, &named)) {
      if (production) *production = a->orders[n - 1]->bag->production;
      *ok = close_order(ctx, a, n);
      closed = 1;
    }
  return closed;
}

/* ordBagClear( cBag ) (the reference's): closes the orders of order file cBag (found as ordListAdd() finds it; a
 * number: the file of the order of that position); .T. when some were open and are closed, .F. when none was. */
void xbf_ORDBAGCLEAR(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_logical(ret, 0);
  xb_area *a = xb_area_current(ctx);
  if (!a || !a->rdd->index || argc < 1 || !orders_free(ctx, a, "ORDBAGCLEAR")) return;
  char *path = NULL;
  if (argv[0].type == XB_T_STRING && argv[0].v.s->len) {
    path = bag_path(ctx, a, argv[0].v.s, 0);
  } else if (xb_is_number(&argv[0])) {
    xb_order *o = order_at(a, order_arg(a, argc, argv, 0));
    if (o) path = xb_text_dup(o->bag->path, strlen(o->bag->path));
  }
  if (!path) return;
  int ok = 1;
  xb_area_pin(a);
  int closed = bag_clear(ctx, a, path, NULL, &ok);
  xb_area_unpin(a);
  free(path);
  xb_set_logical(ret, closed && ok);
}

int xb_area_bag_drop(xb_ctx *ctx, xb_area *a, const char *path, const char *fn) {
  if (!a->rdd->index || !orders_free(ctx, a, fn)) return 0;
  int ok = 1, production = 0, erased = 0;
  xb_area_pin(a);
  int closed = bag_clear(ctx, a, path, &production, &ok);
  if (closed && ok && !a->closed) ok = xb_order_file_erase(ctx, a, path, production, &erased);
  xb_area_unpin(a);
  return closed && ok && erased;
}

/* ordCustom( [xOrder], [cBag], [lNew] ) (the reference's): dbOrderInfo( DBOI_CUSTOM, cBag, xOrder, lNew ), each
 * argument of another type taken as not given. */
void xbf_ORDCUSTOM(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_logical(ret, 0);
  if (!xb_db_used(ctx, "ORDCUSTOM")) return;
  xb_item args[4];
  xb_set_int(&args[0], DBOI_CUSTOM);
  for (uint32_t k = 1; k < 4; ++k) xb_set_nil(&args[k]);
  if (argc > 0 && (argv[0].type == XB_T_STRING || xb_is_number(&argv[0]))) args[2] = argv[0];
  if (argc > 1 && argv[1].type == XB_T_STRING) args[1] = argv[1];
  if (argc > 2 && argv[2].type == XB_T_LOGICAL) args[3] = argv[2];
  xbf_DBORDERINFO(ctx, ret, 4, args);
}

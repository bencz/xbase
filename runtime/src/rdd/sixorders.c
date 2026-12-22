/* SIx 3's functions of orders and drivers that need the runtime's own state (rdd/sixorders.prg has the others, over
 * the order functions): how changes keep an order (sx_Chill(), sx_Freeze()), the order being made, wildcard matches,
 * packed dates, file names, the production file check and the turbo flags (docs/rdd.md#six-functions). */
#include "rdd/order.h"

#include "core/bytes.h"
#include "core/error.h"
#include "core/file.h"
#include "core/numeric.h"
#include "core/text.h"
#include "types/types.h"

#include "ord.ch"
#include "rdd/sixorders.ch"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

void xbf_DBORDERINFO(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv);

/* An area's turbo flag (xb_area.turbo). */
enum { TURBO_SETTING, TURBO_OFF, TURBO_ON };

static int mode_of(const xb_order *o) {
  if (o->info.custom) return SIX_MODE_FROZEN;
  return o->chill ? SIX_MODE_CHANGES : o->info.partial ? SIX_MODE_PARTIAL : SIX_MODE_FULL;
}

/* __sxOrderMode( nOrder, [nMode] ): how changes keep the current area's order at position nOrder (0 or another value:
 * none), rdd/sixorders.ch's SIX_MODE_: every record's entry; the same in an order that lacks records (built from some,
 * or chilled since, or custom once); only the entries records have (sx_Chill()); none, the order being custom
 * (sx_Freeze()); none for no order. nMode SIX_MODE_FULL ends the chill, SIX_MODE_CHANGES starts it (not in a custom
 * order), SIX_MODE_FROZEN makes the order custom (dbOrderInfo( DBOI_CUSTOM ), where its format keeps custom orders).
 * The mode after. */
void xbf___SXORDERMODE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_int(ret, SIX_MODE_NONE);
  xb_area *a = xb_area_current(ctx);
  int64_t n = argc > 0 && xb_is_number(&argv[0]) ? xb_num_to_i64(&argv[0]) : 0;
  if (!a || n < 1 || n > a->norders) return;
  xb_order *o = a->orders[n - 1];
  int64_t mode = argc > 1 && xb_is_number(&argv[1]) ? xb_num_to_i64(&argv[1]) : 0;
  if (mode == SIX_MODE_FULL || mode == SIX_MODE_CHANGES) { /* a change of the record not written yet moves first */
    xb_area_pin(a);
    int gone = !xb_area_cold(ctx, a) || a->closed || n > a->norders || a->orders[n - 1] != o;
    xb_area_unpin(a);
    if (gone) return;
  }
  if (mode == SIX_MODE_FULL) {
    o->chill = 0;
  } else if (mode == SIX_MODE_CHANGES && !o->info.custom) {
    o->chill = 1;
    o->info.partial = 1;
  } else if (mode == SIX_MODE_FROZEN && !o->info.custom) {
    xb_item args[4], r;
    xb_set_int(&args[0], DBOI_CUSTOM);
    xb_set_nil(&args[1]);
    args[2] = argv[0];
    xb_set_logical(&args[3], 1);
    xb_set_nil(&r);
    xb_area_pin(a);
    xbf_DBORDERINFO(ctx, &r, 4, args);
    int gone = a->closed || n > a->norders || a->orders[n - 1] != o; /* an error's handler may close it */
    xb_area_unpin(a);
    if (gone) return;
    if (o->info.custom) o->chill = 0;
  }
  xb_set_int(ret, mode_of(o));
}

/* sx_IsReindex(): whether the current area's orders are being made again (REINDEX, PACK, ZAP) and one is being made
 * now (from its EVAL block). */
void xbf_SX_ISREINDEX(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  const xb_area *a = xb_area_current(ctx);
  xb_set_logical(ret, a && a->making && a->remaking);
}

/* sx_Step(): the EVERY of the order being made in the current area, else of the pending ordCondSet() (0: none). */
void xbf_SX_STEP(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  const xb_area *a = xb_area_current(ctx);
  xb_set_int(ret, !a ? 0 : a->making ? a->makingEvery : a->pending.every);
}

/* sx_I_IndexName(), sx_I_TagName(): the file (its path, as DBOI_FULLPATH tells it) and the name of the order being
 * made in the current area; "" when none is. */
void xbf_SX_I_INDEXNAME(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  const xb_area *a = xb_area_current(ctx);
  xb_set_text(ret, a && a->making ? a->making->bag->path : "");
}

void xbf_SX_I_TAGNAME(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  const xb_area *a = xb_area_current(ctx);
  xb_set_text(ret, a && a->making ? a->making->name : "");
}

/* sx_WildMatch( cPattern, cValue ): whether cValue starts with a match of cPattern (`*` any run, `?` one character,
 * letter case kept: ordWildSeek()'s rule, xb_wild_match's XB_WILD_PREFIX); .F. for an empty pattern or arguments that
 * are not strings. */
void xbf_SX_WILDMATCH(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  int match = argc > 1 && argv[0].type == XB_T_STRING && argv[0].v.s->len && argv[1].type == XB_T_STRING &&
              xb_wild_match(xb_str_data(argv[1].v.s), argv[1].v.s->len, xb_str_data(argv[0].v.s), argv[0].v.s->len,
                            XB_WILD_PREFIX);
  xb_set_logical(ret, match);
}

/* A packed date (SIx's): three bytes, big-endian, of the year's 15 bits, the month's 4 and the day's 5; the empty date
 * all zeros. */
#define PACKED_DATE 3
#define PACKED_YEAR_SHIFT 9
#define PACKED_MONTH_SHIFT 5
#define PACKED_MONTH_MASK 0x0F
#define PACKED_DAY_MASK 0x1F

/* sx_DToP( dDate ): the date packed (anything else: the empty date's). */
void xbf_SX_DTOP(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  int year, month, day;
  xb_date_decode(argc > 0 && argv[0].type == XB_T_DATE ? argv[0].v.i : 0, &year, &month, &day);
  unsigned char packed[PACKED_DATE];
  xb_put_be24(packed, (uint32_t)year << PACKED_YEAR_SHIFT | (uint32_t)month << PACKED_MONTH_SHIFT | (uint32_t)day);
  xb_set_str(ret, xb_str_new((const char *)packed, PACKED_DATE));
}

/* sx_PToD( cPacked ): the date of the first three bytes; the empty date for a shorter string, anything else, or bytes
 * that are no date. */
void xbf_SX_PTOD(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  int64_t jd = 0;
  if (argc > 0 && argv[0].type == XB_T_STRING && argv[0].v.s->len >= PACKED_DATE) {
    uint32_t v = xb_get_be24((const unsigned char *)xb_str_data(argv[0].v.s));
    jd = xb_date_encode((int)(v >> PACKED_YEAR_SHIFT), (int)(v >> PACKED_MONTH_SHIFT & PACKED_MONTH_MASK),
                        (int)(v & PACKED_DAY_MASK));
  }
  xb_set_date(ret, jd);
}

/* sx_FNameParser( cFile, [lPath], [lExtension] ): the file's name, without blanks around it, as SET DIRSEPARATOR,
 * SET FILECASE and SET DIRCASE change it (xb_file_name), with its directory and its extension only when asked for, its
 * name and extension without blanks around them; "" for what is not a string. */
void xbf_SX_FNAMEPARSER(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  if (argc < 1 || argv[0].type != XB_T_STRING) {
    xb_set_str(ret, xb_str_empty());
    return;
  }
  const char *given = xb_str_data(argv[0].v.s);
  size_t givenLen = argv[0].v.s->len;
  xb_file_unblank(&given, &givenLen);
  char *name = xb_file_name(ctx, given, givenLen);
  size_t len = strlen(name), start, ext;
  xb_file_name_parts(name, len, &start, &ext);
  const char *stem = name + start, *extension = name + ext;
  size_t stemLen = ext - start, extLen = len - ext;
  xb_file_unblank(&stem, &stemLen);
  xb_file_unblank(&extension, &extLen);
  int withPath = xb_db_logical_arg(argc, argv, 1), withExt = xb_db_logical_arg(argc, argv, 2);
  size_t dir = withPath ? start : 0, total = dir + stemLen + (withExt ? extLen : 0);
  xb_str *s = xb_str_alloc(total);
  char *out = xb_str_buffer(s);
  memcpy(out, name, dir);
  memcpy(out + dir, stem, stemLen);
  if (withExt) memcpy(out + dir + stemLen, extension, extLen);
  free(name);
  xb_set_str(ret, s);
}

/* sx_Version( [nType] ): the runtime's version ("0.1.0"); 3: with xbase's name, as Version() gives it; 1 and 2, the
 * date and time of the build, which xbase does not keep: the empty date and "". */
void xbf_SX_VERSION(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  int64_t type = xb_num_arg(argc, argv, 0, 0);
  char text[32];
  snprintf(text, sizeof text, "%s%d.%d.%d", type == 3 ? "xbase " : "", XB_VERSION_MAJOR, XB_VERSION_MINOR,
           XB_VERSION_PATCH);
  if (type == 1) xb_set_date(ret, 0);
  else if (type == 2) xb_set_text(ret, "");
  else xb_set_text(ret, text);
}

/* sx_Error(): 0. SIx's last error code; xbase's errors go to the error block. */
void xbf_SX_ERROR(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_set_int(ret, 0);
}

/* A flag of the settings got and, given a logical, set (`which` picks it from the environment's own settings). */
static void setting_flag(xb_ctx *ctx, xb_item *ret, const xb_item *v, int *(*which)(xb_settings *)) {
  int was = *which(ctx->env->settings);
  xb_set_logical(ret, was);
  if (v && v->type == XB_T_LOGICAL && (v->v.l != 0) != was) *which(xb_settings_own(ctx)) = v->v.l != 0;
}

static int *strict_struct(xb_settings *s) { return &s->db.strictStruct; }
static int *turbo(xb_settings *s) { return &s->db.turbo; }

/* sx_StrXCheck( [lStrict], [cDriver] ): whether USE opens the production order file as the table's header says (with
 * no regard to SET AUTOPEN and whether the file is there: one the header names must be), rather than when SET AUTOPEN
 * is on and the file is there (the default); lStrict sets it, for every driver (cDriver one of no name: DBCMD/2019, as
 * rddInfo()'s). The setting before. */
void xbf_SX_STRXCHECK(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  if (!xb_db_driver_arg(ctx, argc, argv, 1)) {
    xb_error_of(ctx, XB_DBCMD, EG_ARG, 2019, "SX_STRXCHECK", NULL, 0, 0, argc, argv, 0, NULL);
    return;
  }
  setting_flag(ctx, ret, argc > 0 ? &argv[0] : NULL, strict_struct);
}

/* sx_SetTurbo( [lOn], [cDriver] ): the turbo (dirty read) setting before the call; lOn sets it, for every driver.
 * Kept and told only: xbase always reads orders under their locks. A driver of no name is BASE/3012. */
void xbf_SX_SETTURBO(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  if (!xb_db_driver_arg(ctx, argc, argv, 1)) {
    xb_fn_arg_error(ctx, ret, 3012, "SX_SETTURBO", argc, argv);
    return;
  }
  setting_flag(ctx, ret, argc > 0 ? &argv[0] : NULL, turbo);
}

/* sx_TurboArea( [lOn] ): the current area's turbo flag before the call (as sx_SetTurbo() says until the area gets its
 * own); lOn gives it its own, another value (NIL given too) gives it back to sx_SetTurbo(). .F. without a table. */
void xbf_SX_TURBOAREA(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_area *a = xb_area_current(ctx);
  if (!a) {
    xb_set_logical(ret, 0);
    return;
  }
  xb_set_logical(ret, a->turbo == TURBO_SETTING ? ctx->env->settings->db.turbo : a->turbo == TURBO_ON);
  if (argc > 0) a->turbo = argv[0].type != XB_T_LOGICAL ? TURBO_SETTING : argv[0].v.l ? TURBO_ON : TURBO_OFF;
}

/* __sxBags(): the position among the current area's order files (in the order of their first orders) of the file of
 * each of its orders, in their order: an array; {} without a table. */
void xbf___SXBAGS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  const xb_area *a = xb_area_current(ctx);
  xb_array *bags = xb_array_alloc(a ? a->norders : 0);
  xb_item *items = xb_array_items(bags);
  int64_t seen = 0;
  for (uint32_t i = 0; a && i < a->norders; ++i) {
    uint32_t first = 0;
    while (a->orders[first]->bag != a->orders[i]->bag) ++first;
    xb_set_int(&items[i], first == i ? ++seen : items[first].v.i);
  }
  xb_set_array(ret, bags);
}

/* __sxBagOrders( cBag ): the positions of the current area's orders in the order file cBag names (found as
 * ordListAdd() finds it, once); {} for none. */
void xbf___SXBAGORDERS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  const xb_area *a = xb_area_current(ctx);
  const xb_order_bag *b = a && a->rdd->index && argc > 0 && argv[0].type == XB_T_STRING && argv[0].v.s->len
                              ? xb_area_bag_of_name(ctx, a, argv[0].v.s)
                              : NULL;
  uint32_t count = 0;
  for (uint32_t i = 0; b && i < a->norders; ++i) count += a->orders[i]->bag == b;
  xb_array *orders = xb_array_alloc(count);
  xb_item *items = xb_array_items(orders);
  for (uint32_t i = 0, k = 0; b && i < a->norders; ++i)
    if (a->orders[i]->bag == b) xb_set_int(&items[k++], (int64_t)i + 1);
  xb_set_array(ret, orders);
}

/* __sxBagDrop( cPath ): closes the current area's orders of the order file at cPath (DBOI_FULLPATH's) and erases it,
 * the table's header telling of no production file any more when it was that (xb_area_bag_drop): whether it did. */
void xbf___SXBAGDROP(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_logical(ret, 0);
  xb_area *a = xb_area_current(ctx);
  if (!a || argc < 1 || argv[0].type != XB_T_STRING || !argv[0].v.s->len) return;
  char *path = xb_text_dup(xb_str_data(argv[0].v.s), argv[0].v.s->len);
  xb_set_logical(ret, xb_area_bag_drop(ctx, a, path, "SX_KILLTAG"));
  free(path);
}

/* __sxIni( nArea, [hSections] ): the INI sections _sx_IniInit() read for the table open in area nArea (NIL for none,
 * and for an area without a table), which go with the table when it closes; hSections (a hash, or NIL) replaces them.
 */
void xbf___SXINI(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  int64_t n = xb_num_arg(argc, argv, 0, 0);
  xb_area *a = n >= 1 && n <= UINT32_MAX ? xb_area_at(ctx, (uint32_t)n) : NULL;
  if (!a) return;
  *ret = a->six;
  if (argc > 1 && (argv[1].type == XB_T_HASH || argv[1].type == XB_T_NIL)) a->six = argv[1];
}

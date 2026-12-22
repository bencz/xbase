/* Set( nSetting [, xNewValue] ): returns the setting's value before the call. */
#include "xbrt_int.h"

#include "set.ch"

#include "core/codepage.h"
#include "core/numeric.h"
#include "core/text.h"
#include "term/console.h"
#include "term/keys.h"
#include "types/types.h"
#include "rtl/language.ch"

#include <stdlib.h>
#include <string.h>

/* Logical settings also accept "ON"/"OFF" (any case), the form SET commands
 * pass; any other value leaves the setting unchanged. */
static int set_logical(const xb_item *v, int old) {
  if (v->type == XB_T_LOGICAL) return v->v.l != 0;
  if (v->type == XB_T_STRING) {
    const xb_str *s = v->v.s;
    char c0 = s->len > 0 ? xb_ascii_lower(xb_str_data(s)[0]) : 0;
    char c1 = s->len > 1 ? xb_ascii_lower(xb_str_data(s)[1]) : 0;
    char c2 = s->len > 2 ? xb_ascii_lower(xb_str_data(s)[2]) : 0;
    if (c0 == 'o' && c1 == 'n') return 1;
    if (c0 == 'o' && c1 == 'f' && c2 == 'f') return 0;
  }
  return old;
}

/* A logical setting of GET, READ and the menus, by its number. */
static int *get_flag(xb_settings *s, int64_t which) {
  switch (which) {
  case _SET_BELL: return &s->get.bell;
  case _SET_CONFIRM: return &s->get.confirm;
  case _SET_ESCAPE: return &s->get.escape;
  case _SET_INSERT: return &s->get.insert;
  case _SET_EXIT: return &s->get.exit;
  case _SET_INTENSITY: return &s->get.intensity;
  case _SET_SCOREBOARD: return &s->get.scoreboard;
  case _SET_DELIMITERS: return &s->get.delimiters;
  case _SET_WRAP: return &s->get.wrap;
  default: return &s->get.mcenter;
  }
}

/* A logical database setting by its number. */
static int *db_flag(xb_settings *s, int64_t which) {
  switch (which) {
  case _SET_STRICTREAD: return &s->db.strictRead;
  case _SET_OPTIMIZE: return &s->db.optimize;
  case _SET_HARDCOMMIT: return &s->db.hardCommit;
  default: return &s->db.autoOpen;
  }
}

/* _SET_DELIMCHARS's new value from `text`: its first two characters (in the codepage), one character twice; an empty
 * string leaves the old one. */
static void set_delimiters(xb_ctx *ctx, const char *text, size_t len) {
  const xb_codepage *cp = xb_codepage_of(ctx);
  size_t one = xb_cp_offset(cp, text, len, 1), two = xb_cp_offset(cp, text, len, 2);
  if (!len || two >= sizeof ctx->env->settings->get.delimchars) return;
  char *d = xb_settings_own(ctx)->get.delimchars;
  if (two == one) { /* one character: twice */
    memcpy(d, text, one);
    memcpy(d + one, text, one);
    d[2 * one] = '\0';
  } else {
    memcpy(d, text, two);
    d[two] = '\0';
  }
}

/* _SET_FILECASE's and _SET_DIRCASE's value (XB_CASE_*), -1 for none. */
static int case_setting(const xb_item *v) {
  static const char *const names[] = {"MIXED", "LOWER", "UPPER"};
  if (v->type == XB_T_STRING) {
    for (int k = 0; k < 3; ++k)
      if (xb_name_is(xb_str_data(v->v.s), v->v.s->len, names[k])) return k;
    return -1;
  }
  int64_t n = xb_is_number(v) ? xb_num_to_i64(v) : -1;
  return n >= XB_CASE_MIXED && n <= XB_CASE_UPPER ? (int)n : -1;
}

static int is_year(char c) { return xb_ascii_lower(c) == 'y'; }

/* The first run of Ys of a date format: its length, and in `start` its
 * position (0 when there is none). */
static size_t year_run(const char *fmt, size_t *start) {
  size_t i = 0;
  while (fmt[i] && !is_year(fmt[i])) ++i;
  size_t n = 0;
  while (is_year(fmt[i + n])) ++n;
  *start = n ? i : 0;
  return n;
}

void xbf_SET(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  if (argc < 1 || !xb_is_number(&argv[0])) return;
  int64_t which = xb_num_to_i64(&argv[0]);
  const xb_item *value = argc > 1 ? &argv[1] : NULL;

  switch (which) {
    case _SET_EXACT:
      xb_set_logical(ret, ctx->env->settings->set_exact);
      if (value) xb_settings_own(ctx)->set_exact = set_logical(value, ctx->env->settings->set_exact);
      break;
    case _SET_FIXED:
      xb_set_logical(ret, ctx->env->settings->set_fixed);
      if (value) xb_settings_own(ctx)->set_fixed = set_logical(value, ctx->env->settings->set_fixed);
      break;
    case _SET_DECIMALS:
      xb_set_int(ret, ctx->set_decimals);
      if (value && xb_is_number(value)) {
        int64_t n = xb_num_to_i64(value);
        /* the numbers keep their decimals in 16 bits (xb_decimals): more is the error of a negative count, where the
         * reference keeps the number and formats with it modulo 65536 */
        if (n < 0 || n > UINT16_MAX) xb_error_in(ctx, "SET", NULL, EG_ARG, 2020, "SET", 0, argc, argv);
        else ctx->set_decimals = (int32_t)n;
      }
      break;
    case _SET_DATEFORMAT: {
      const char *was = xb_settings_date_format(ctx->env->settings);
      xb_set_str(ret, xb_str_new(was, strlen(was)));
      if (value && value->type == XB_T_STRING) {
        xb_ctx_set_date_format(ctx, xb_str_data(value->v.s), value->v.s->len);
        size_t start;
        xb_settings *own = ctx->env->settings; /* its own now */
        own->century = year_run(xb_settings_date_format(own), &start) >= 4;
      }
      break;
    }
    case _SET_EPOCH:
      xb_set_int(ret, ctx->env->settings->epoch);
      if (value && xb_is_number(value)) {
        int64_t n = xb_num_to_i64(value);
        if (n < 0) xb_error_in(ctx, "SET", NULL, EG_ARG, 2020, "SET", 0, argc, argv);
        else xb_settings_own(ctx)->epoch = n > INT32_MAX ? INT32_MAX : (int32_t)n;
      }
      break;
    case _SET_PATH:
    case _SET_DEFAULT: { /* a string, kept as it is given (core/file.c reads it); another value leaves it */
      int text = which == _SET_PATH ? XB_SET_TEXT_PATH : XB_SET_TEXT_DEFAULT;
      const char *was = xb_settings_text(ctx->env->settings, text);
      xb_set_str(ret, xb_str_new(was, strlen(was)));
      if (value && value->type == XB_T_STRING)
        xb_settings_text_set(ctx, text, xb_str_data(value->v.s), value->v.s->len);
      break;
    }
    case _SET_TIMEFORMAT: { /* kept for Set() alone (xbase has no time values): a string as given, NIL "" (the
                               reference's); another value leaves it */
      const char *was = xb_settings_text(ctx->env->settings, XB_SET_TEXT_TIME);
      xb_set_str(ret, xb_str_new(was, strlen(was)));
      if (value && (value->type == XB_T_STRING || value->type == XB_T_NIL))
        xb_settings_text_set(ctx, XB_SET_TEXT_TIME, value->type == XB_T_STRING ? xb_str_data(value->v.s) : "",
                             value->type == XB_T_STRING ? value->v.s->len : 0);
      break;
    }
    case _SET_DELETED:
      xb_set_logical(ret, ctx->env->settings->set_deleted);
      if (value) xb_settings_own(ctx)->set_deleted = set_logical(value, ctx->env->settings->set_deleted);
      break;
    case _SET_EXCLUSIVE:
      xb_set_logical(ret, !ctx->env->settings->set_shared);
      if (value) xb_settings_own(ctx)->set_shared = !set_logical(value, !ctx->env->settings->set_shared);
      break;
    case _SET_SOFTSEEK:
      xb_set_logical(ret, ctx->env->settings->set_softseek);
      if (value) xb_settings_own(ctx)->set_softseek = set_logical(value, ctx->env->settings->set_softseek);
      break;
    case _SET_UNIQUE:
      xb_set_logical(ret, ctx->env->settings->set_unique);
      if (value) xb_settings_own(ctx)->set_unique = set_logical(value, ctx->env->settings->set_unique);
      break;
    case _SET_CONSOLE: /* the program's console: one for every thread (term/console.h); -1 leaves it */
      xb_set_logical(ret, xb_console_screen(value ? set_logical(value, -1) : -1));
      break;
    case _SET_ALTERNATE:
      xb_set_logical(ret, xb_console_alternate(value ? set_logical(value, -1) : -1));
      break;
    case _SET_ALTFILE: { /* the file's path ("" for none); a name opens that one (appended to with a third argument
                            .T.), an empty one closes it */
      char *was = xb_console_alternate_path();
      xb_set_str(ret, xb_str_new(was ? was : "", was ? strlen(was) : 0));
      free(was);
      if (value && value->type == XB_T_STRING)
        xb_console_alternate_open(ctx, "SET", xb_str_data(value->v.s), value->v.s->len,
                                  argc > 2 && argv[2].type == XB_T_LOGICAL && argv[2].v.l);
      break;
    }
    case _SET_PRINTER: /* the program's printer: one for every thread (term/console.h) */
      xb_set_logical(ret, xb_console_printer(value ? set_logical(value, -1) : -1));
      break;
    case _SET_DEVICE: { /* a string: "PRINTER" (any letter case, blanks after it aside), else the screen; another
                           value leaves it. It gives "PRINTER" or "SCREEN" (Clipper's gives the string set). */
      int printer = -1;
      if (value && value->type == XB_T_STRING) {
        size_t len = value->v.s->len;
        while (len && xb_str_data(value->v.s)[len - 1] == ' ') --len;
        printer = xb_name_is(xb_str_data(value->v.s), len, "PRINTER");
      }
      const char *was = xb_console_device(printer) ? "PRINTER" : "SCREEN";
      xb_set_str(ret, xb_str_new(was, strlen(was)));
      break;
    }
    case _SET_PRINTFILE: { /* as _SET_ALTFILE: the path ("" for the default printer); a name opens that one */
      char *was = xb_console_printer_path();
      xb_set_str(ret, xb_str_new(was ? was : "", was ? strlen(was) : 0));
      free(was);
      if (value && value->type == XB_T_STRING)
        xb_console_printer_open(ctx, "SET", xb_str_data(value->v.s), value->v.s->len,
                                argc > 2 && argv[2].type == XB_T_LOGICAL && argv[2].v.l);
      break;
    }
    case _SET_MARGIN: /* columns from 0; a negative number or another value leaves it */
      xb_set_int(ret, xb_console_margin(-1));
      if (value && xb_is_number(value) && xb_num_to_i64(value) >= 0)
        xb_console_margin(xb_clamp_i32(xb_num_to_i64(value)));
      break;
    case _SET_BELL:
    case _SET_CONFIRM:
    case _SET_ESCAPE:
    case _SET_INSERT:
    case _SET_EXIT:
    case _SET_INTENSITY:
    case _SET_SCOREBOARD:
    case _SET_DELIMITERS:
    case _SET_WRAP:
    case _SET_MCENTER: {
      int was = *get_flag(ctx->env->settings, which);
      xb_set_logical(ret, was);
      if (value && set_logical(value, was) != was) *get_flag(xb_settings_own(ctx), which) = !was;
      break;
    }
    case _SET_DELIMCHARS: {
      const char *d = ctx->env->settings->get.delimchars;
      xb_set_str(ret, xb_str_new(d, strlen(d)));
      if (value && value->type == XB_T_STRING) set_delimiters(ctx, xb_str_data(value->v.s), value->v.s->len);
      break;
    }
    case _SET_MESSAGE: /* a row from 0 (0: none); a negative number or another value leaves it */
      xb_set_int(ret, ctx->env->settings->get.message);
      if (value && xb_is_number(value) && xb_num_to_i64(value) >= 0)
        xb_settings_own(ctx)->get.message = xb_clamp_i32(xb_num_to_i64(value));
      break;
    case _SET_CANCEL: /* the program's keyboard: one for every thread */
      xb_set_logical(ret, xb_keys_cancel(-1));
      if (value) xb_keys_cancel(set_logical(value, ret->v.l));
      break;
    case _SET_TYPEAHEAD: /* the program's keyboard: one for every thread */
      xb_set_int(ret, xb_keys_typeahead(-1));
      if (value && xb_is_number(value)) xb_keys_typeahead(xb_clamp_i32(xb_num_to_i64(value))); /* negative: kept */
      break;
    case _SET_EVENTMASK:
      xb_set_int(ret, xb_keys_mask(-1));
      if (value && xb_is_number(value)) xb_keys_mask(xb_clamp_i32(xb_num_to_i64(value))); /* negative: kept */
      break;
    case _SET_VIDEOMODE: /* kept for Set() alone (no screen mode changes here): a number from 0 (its integer part);
                            another value leaves it; NIL until one is set */
      if (ctx->env->settings->videoMode >= 0) xb_set_int(ret, ctx->env->settings->videoMode);
      if (value && xb_is_number(value) && xb_num_to_i64(value) >= 0)
        xb_settings_own(ctx)->videoMode = xb_clamp_i32(xb_num_to_i64(value));
      break;
    case _SET_MBLOCKSIZE: /* 1 to 65535 (FPT's 16 bits); another value leaves it (Clipper keeps any number's low 16
                             bits, 0 too, which makes memo files no program can read) */
      xb_set_int(ret, ctx->env->settings->db.memoBlock);
      if (value && xb_is_number(value) && xb_num_to_i64(value) >= 1 && xb_num_to_i64(value) <= UINT16_MAX)
        xb_settings_own(ctx)->db.memoBlock = (uint32_t)xb_num_to_i64(value);
      break;
    case _SET_MFILEEXT: { /* a string, its first XB_MEMO_EXT_MOST bytes; another value leaves it */
      const char *ext = ctx->env->settings->db.memoExt;
      xb_set_str(ret, xb_str_new(ext, strlen(ext)));
      if (value && value->type == XB_T_STRING) {
        size_t len = value->v.s->len < XB_MEMO_EXT_MOST ? value->v.s->len : XB_MEMO_EXT_MOST;
        char *to = xb_settings_own(ctx)->db.memoExt;
        memcpy(to, xb_str_data(value->v.s), len);
        to[len] = '\0';
      }
      break;
    }
    case _SET_STRICTREAD:
    case _SET_OPTIMIZE:
    case _SET_HARDCOMMIT:
    case _SET_AUTOPEN: {
      int was = *db_flag(ctx->env->settings, which);
      xb_set_logical(ret, was);
      if (value && set_logical(value, was) != was) *db_flag(xb_settings_own(ctx), which) = !was;
      break;
    }
    case _SET_DBFLOCKSCHEME: /* a number (rdd/rdd.h; one of no scheme: the drivers' own); a negative one is an error */
      xb_set_int(ret, ctx->env->settings->db.lockScheme);
      if (value && xb_is_number(value)) {
        int64_t v = xb_num_to_i64(value);
        if (v < 0) xb_error_in(ctx, "SET", NULL, EG_ARG, 2020, "SET", 0, argc, argv);
        else xb_settings_own(ctx)->db.lockScheme = v;
      }
      break;
    case _SET_FILECASE: /* "MIXED", "LOWER", "UPPER" (any case) or their numbers 0 to 2; another value is an error */
    case _SET_DIRCASE: {
      int *c = which == _SET_FILECASE ? &ctx->env->settings->file.fileCase : &ctx->env->settings->file.dirCase;
      xb_set_int(ret, *c);
      if (!value) break;
      int to = case_setting(value);
      if (to < 0) xb_error_in(ctx, "SET", NULL, EG_ARG, 2020, "SET", 0, argc, argv);
      else if (to != *c) *(which == _SET_FILECASE ? &xb_settings_own(ctx)->file.fileCase
                                                  : &xb_settings_own(ctx)->file.dirCase) = to;
      break;
    }
    case _SET_DIRSEPARATOR: { /* a string's first character, an ASCII one but NUL; another value leaves it */
      char sep = ctx->env->settings->file.dirSep ? ctx->env->settings->file.dirSep : xb_platform_dir_separator();
      xb_set_str(ret, xb_str_new(&sep, 1));
      char to = value && value->type == XB_T_STRING && value->v.s->len ? xb_str_data(value->v.s)[0] : 0;
      if (to > 0 && (unsigned char)to < 0x80) xb_settings_own(ctx)->file.dirSep = to;
      break;
    }
    case _SET_AUTORDER: /* an order's position (0: none); a negative number is an error, as for _SET_DECIMALS */
    case _SET_AUTOSHARE: {
      int64_t *n = which == _SET_AUTORDER ? &ctx->env->settings->db.autoOrder : &ctx->env->settings->db.autoShare;
      xb_set_int(ret, *n);
      if (value && xb_is_number(value)) {
        int64_t v = xb_num_to_i64(value);
        if (v < 0 && which == _SET_AUTORDER) xb_error_in(ctx, "SET", NULL, EG_ARG, 2020, "SET", 0, argc, argv);
        else if (which == _SET_AUTORDER) xb_settings_own(ctx)->db.autoOrder = v;
        else xb_settings_own(ctx)->db.autoShare = v;
      }
      break;
    }
    case _SET_LANGUAGE: { /* a name the runtime has no language for leaves it as it is */
      const xb_array *texts = xb_language(ctx);
      if (texts && texts->len >= LANG_ID) *ret = xb_array_items(texts)[LANG_ID - 1];
      if (value && value->type == XB_T_STRING) xb_language_select(ctx, xb_str_data(value->v.s), value->v.s->len);
      break;
    }
    case _SET_EOL: { /* a string (its first XB_EOL_MOST bytes; "" the system's line end); another value leaves it */
      const char *eol = xb_settings_eol(ctx->env->settings);
      xb_set_str(ret, xb_str_new(eol, strlen(eol)));
      if (value && value->type == XB_T_STRING) {
        xb_settings_eol_copy(xb_settings_own(ctx)->eol, xb_str_data(value->v.s), value->v.s->len);
      }
      break;
    }
    case _SET_DATABASE: /* a Database, NIL for none; another value leaves it as it is */
      *ret = ctx->env->database;
      if (value && (value->type == XB_T_NIL ||
                    (value->type == XB_T_OBJECT && xb_class_kind_of(value->v.p, "DATABASE"))))
        ctx->env->database = *value;
      break;
    case _SET_CODEPAGE: { /* a name the runtime has no codepage for leaves it as it is */
      const xb_codepage *cp = xb_codepage_of(ctx);
      xb_set_str(ret, xb_str_new(cp->name, strlen(cp->name)));
      if (value && value->type == XB_T_STRING) {
        const xb_codepage *chosen = xb_codepage_find(xb_str_data(value->v.s), value->v.s->len);
        if (chosen) xb_settings_own(ctx)->codepage = chosen;
      }
      break;
    }
    default:
      break;
  }
}

/* __SetCentury( [lOn] ): returns the setting before the call. Changing it
 * rewrites the first run of Ys of the date format as YYYY or YY, or puts
 * one in front when there is none, and the format in upper case. */
void xbf___SETCENTURY(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  int old = ctx->env->settings->century;
  xb_set_logical(ret, old);
  if (argc < 1) return;
  int now = set_logical(&argv[0], old);
  if (now == old) return;
  xb_settings_own(ctx)->century = now; /* the new picture's settings copy it */
  const char *old_fmt = xb_settings_date_format(ctx->env->settings);
  const char *year = now ? "YYYY" : "YY";
  size_t start;
  size_t run = year_run(old_fmt, &start);
  size_t len = strlen(old_fmt), end = start + run;
  size_t n = len - (end - start) + strlen(year);
  char *fmt = malloc(n);
  if (!fmt) xb_gc_fatal("out of memory");
  size_t o = 0;
  for (size_t i = 0; i < start; ++i) fmt[o++] = xb_ascii_upper(old_fmt[i]);
  for (const char *y = year; *y; ++y) fmt[o++] = *y;
  for (size_t i = end; i < len; ++i) fmt[o++] = xb_ascii_upper(old_fmt[i]);
  xb_ctx_set_date_format(ctx, fmt, n);
  free(fmt);
}

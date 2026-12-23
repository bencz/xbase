/* JSON (RFC 8259) in the runtime (docs/json.md): JsonEncode() writes a value as JSON text, JsonDecode() reads JSON
 * text into values, or into the variables of an object through its class's reflection.
 *
 * Writing and reading walk the values with a stack of their own, not the C stack, and stop at JSON_MAX_DEPTH levels
 * of arrays, hashes and objects; each level's container is a root while it is walked, so that both serve collections
 * other threads ask for (every JSON_POLL values) as they go; writing runs no destructor meanwhile (one could change a
 * hash being written), reading and filling do. Filling an object recurses, at most JSON_MAX_DEPTH deep.
 * Writing fills a growing buffer of the C heap, made a string at the end; reading writes each string once into its own
 * memory (measured first). Strings are UTF-8 in the text; in the program they are bytes in the codepage of SET
 * CODEPAGE, converted both ways when it is not UTF-8. */
#include "xbrt_int.h"

#include "core/codepage.h"
#include "core/numeric.h"
#include "core/text.h"
#include "json.ch"

#include <stdlib.h>
#include <string.h>

/* Arrays, hashes and objects nested deeper than this are an error, written or read. */
#define JSON_MAX_DEPTH 512
#define JSON_STRINGIZE(x) #x
#define JSON_TEXT(x) JSON_STRINGIZE(x)
#define TOO_DEEP "Nesting deeper than " JSON_TEXT(JSON_MAX_DEPTH) " levels"
/* The values written or read between two tests of the pending requests (a collection another thread asks for). */
#define JSON_POLL 1024
/* The levels kept in the frame of the writer or the reader before it allocates room for the deepest ones. */
#define JSON_NEAR_LEVELS 16
#define JSON_INDENT 2

/* A byte a string's text holds as it is: printable ASCII but the quote and the backslash. */
static inline int plain_byte(unsigned char c) { return c >= 0x20 && c < 0x80 && c != '"' && c != '\\'; }

static inline int is_digit(char c) { return c >= '0' && c <= '9'; }

/* An ISO 8601 date, "YYYY-MM-DD", of a day number of years 0 to 9999: 1, else 0. */
#define JSON_DATE_SIZE 10
static int iso_date(int64_t jd, char out[JSON_DATE_SIZE]) {
  int year, month, day;
  xb_date_decode(jd, &year, &month, &day);
  if (!month || year > 9999) return 0;
  char digits[XB_DATE_DIGITS_SIZE];
  xb_date_to_digits(jd, digits);
  memcpy(out, digits, 4);
  out[4] = '-';
  memcpy(out + 5, digits + 4, 2);
  out[7] = '-';
  memcpy(out + 8, digits + 6, 2);
  return 1;
}

/* The day number of an ISO 8601 date, "YYYY-MM-DD" of a calendar date of years 0 to 9999: 1, else 0. */
static int iso_date_read(const char *s, size_t n, int64_t *jd) {
  if (n != JSON_DATE_SIZE || s[4] != '-' || s[7] != '-') return 0;
  char digits[XB_DATE_DIGITS_SIZE];
  memcpy(digits, s, 4);
  memcpy(digits + 4, s + 5, 2);
  memcpy(digits + 6, s + 8, 2);
  digits[XB_DATE_DIGITS_SIZE - 1] = '\0';
  if (!xb_date_digits_valid(digits)) return 0;
  *jd = xb_date_from_digits(digits);
  return 1;
}

/* Writing. */

#define DATE_OUTSIDE "JSON has no form for a date outside the years 0 to 9999"
#define NOT_FINITE "JSON has no form for an infinity or a NaN"

typedef struct enc_level {
  xb_item value;      /* the array, hash or object being written */
  xb_item walked;     /* what is read of it: a shared array or hash as one read saw it (a local copy), else itself */
  uint64_t next;      /* its next element; a hash's next entry of its store (holes skipped); an object's next
                         variable */
  uint64_t written;   /* the elements written */
  const char **names; /* an object's variables as declared (xb_object_fields), room kept for the next objects */
  uint32_t *slots;
  uint32_t count, cap;
} enc_level;

/* Each level's value and what is read of it are roots while it is written (a shared array or hash is copied, as one
 * read saw it, so that what other threads change meanwhile writes no key twice): the first levels in the writer's
 * frame, the deeper ones in memory allocated once, so their addresses stay put. */
typedef struct encoder {
  xb_ctx *ctx;
  xb_buffer out;
  const xb_codepage *cp;
  int utf8, pretty;
  int full;    /* no memory held the text */
  int tooLong; /* the text grew past the longest string (it stops there, before memory runs out) */
  enc_level *near, *far; /* JSON_NEAR_LEVELS in the writer's frame, the others allocated when first needed */
  uint32_t depth, used;  /* the levels written now; those ever used, whose names and slots are freed at the end */
  int32_t gencode;     /* the failure's generic code (EG_ARG, EG_LIMIT), 0 while there is none */
  const char *failure; /* its description */
  uint32_t maxDepth;   /* the levels allowed: JSON_MAX_DEPTH, or fewer for __JsonEncodePlain */
  int plain;           /* __JsonEncodePlain: an object stops the writing, as a failure that raises nothing */
} encoder;

static int enc_fail(encoder *e, int32_t gencode, const char *what) {
  e->gencode = gencode;
  e->failure = what;
  return 0;
}

static inline void put(encoder *e, const char *p, size_t n) {
  if (e->out.len > XB_STR_MAX_LEN - n) e->tooLong = 1;
  else if (!xb_buffer_add(&e->out, p, n)) e->full = 1;
}
static inline void put_char(encoder *e, char c) { put(e, &c, 1); }

/* A new line indented for `depth` levels (pretty text only). */
static void put_line(encoder *e, uint32_t depth) {
  static const char blanks[] = "                                                                ";
  put_char(e, '\n');
  for (size_t n = (size_t)depth * JSON_INDENT; n;) {
    size_t k = n < sizeof blanks - 1 ? n : sizeof blanks - 1;
    put(e, blanks, k);
    n -= k;
  }
}

/* A string's bytes as a JSON string: the quote, the backslash and control characters escaped; other characters as
 * UTF-8, read in the codepage (in UTF-8, a byte that starts no valid sequence is U+FFFD, as everywhere in the
 * runtime). */
static void put_string(encoder *e, const char *s, size_t n) {
  put_char(e, '"');
  size_t from = 0, i = 0;
  while (i < n) {
    unsigned char c = (unsigned char)s[i];
    if (plain_byte(c)) {
      ++i;
      continue;
    }
    size_t len = 1;
    uint32_t code = c;
    if (c >= 0x80) {
      code = xb_cp_decode(e->cp, s, n, i, &len);
      if (e->utf8 && len > 1) { /* a valid sequence: kept as it is */
        i += len;
        continue;
      }
    }
    put(e, s + from, i - from);
    if (c >= 0x80) {
      char u[4];
      put(e, u, xb_cp_encode(xb_codepage_utf8(), code, u));
    } else {
      char esc[6] = {'\\', 0, '0', '0', xb_hex_char(c >> 4, 0), xb_hex_char(c & 15, 0)};
      size_t k = 2;
      switch (c) {
        case '"': esc[1] = '"'; break;
        case '\\': esc[1] = '\\'; break;
        case '\b': esc[1] = 'b'; break;
        case '\f': esc[1] = 'f'; break;
        case '\n': esc[1] = 'n'; break;
        case '\r': esc[1] = 'r'; break;
        case '\t': esc[1] = 't'; break;
        default:
          esc[1] = 'u';
          k = 6;
      }
      put(e, esc, k);
    }
    i += len;
    from = i;
  }
  put(e, s + from, n - from);
  put_char(e, '"');
}


static enc_level *enc_level_at(encoder *e, uint32_t k) {
  return k < JSON_NEAR_LEVELS ? &e->near[k] : &e->far[k - JSON_NEAR_LEVELS];
}

static enc_level *enc_push(encoder *e, const xb_item *v) {
  if (e->depth == JSON_NEAR_LEVELS && !e->far) {
    e->far = malloc((JSON_MAX_DEPTH - JSON_NEAR_LEVELS) * sizeof *e->far);
    if (!e->far) xb_gc_fatal("out of memory");
  }
  enc_level *l = enc_level_at(e, e->depth++);
  if (e->depth > e->used) { /* a level used for the first time: no room for an object's variables yet */
    l->names = NULL;
    l->slots = NULL;
    l->cap = 0;
    e->used = e->depth;
  }
  l->value = *v;
  l->walked = *v;
  xb_gc_root_push(e->ctx, &l->value);
  xb_gc_root_push(e->ctx, &l->walked);
  if (v->type == XB_T_ARRAY && xb_is_shared(v->v.p)) xb_set_array(&l->walked, xb_array_snapshot(e->ctx, v->v.p));
  else if (v->type == XB_T_HASH && xb_is_shared(v->v.p)) xb_hash_snapshot(&l->walked, v->v.p);
  l->next = 0;
  l->written = 0;
  return l;
}

/* A key of the hash level `l` writes: a string as it is, a number as its text, a date as ISO 8601 ("" for the empty
 * date). A name a string key of the same hash has too is an error: the text would hold one name twice. */
static int put_key(encoder *e, const enc_level *l, const xb_item *key) {
  if (key->type == XB_T_STRING) {
    put_string(e, xb_str_data(key->v.s), key->v.s->len);
    return 1;
  }
  char text[XB_NUM_ROUND_TRIP_SIZE];
  size_t n = 0;
  if (key->type == XB_T_DATE) {
    if (key->v.i && !iso_date(key->v.i, text)) return enc_fail(e, EG_ARG, DATE_OUTSIDE);
    n = key->v.i ? JSON_DATE_SIZE : 0;
  } else if (!(n = xb_num_round_trip_text(key, text))) {
    return enc_fail(e, EG_ARG, NOT_FINITE);
  }
  xb_item name; /* only read before anything else allocates */
  xb_set_str(&name, xb_str_new(text, n));
  xb_hash *h = l->walked.v.p;
  int64_t at = xb_hash_find(h, &name);
  if (at >= 0 && h->entries[at].key.type == XB_T_STRING && h->entries[at].key.v.s->len == n &&
      !memcmp(xb_str_data(h->entries[at].key.v.s), text, n))
    return enc_fail(e, EG_ARG, "Two keys of a hash have one name in JSON");
  put_string(e, text, n);
  return 1;
}

/* An object's variables into its level (xb_object_fields). */
static void enc_fields(enc_level *l, const xb_object *o) {
  uint32_t n = xb_object_fields(o, 0, NULL, NULL, NULL);
  if (n > l->cap) {
    const char **names = realloc(l->names, n * sizeof *names);
    if (names) l->names = names;
    uint32_t *slots = realloc(l->slots, n * sizeof *slots);
    if (slots) l->slots = slots;
    if (!names || !slots) xb_gc_fatal("out of memory");
    l->cap = n;
  }
  l->count = xb_object_fields(o, 0, NULL, l->names, l->slots);
}

/* Writes `v`: a value at once, or the start of an array, a hash or an object, whose level is pushed. 0 on a failure. */
static int enc_value(encoder *e, const xb_item *v) {
  char text[XB_NUM_ROUND_TRIP_SIZE];
  switch (v->type) {
    case XB_T_NIL: put(e, "null", 4); return 1;
    case XB_T_LOGICAL:
      if (v->v.l) put(e, "true", 4);
      else put(e, "false", 5);
      return 1;
    case XB_T_INT:
    case XB_T_UINT:
    case XB_T_DOUBLE: {
      size_t n = xb_num_round_trip_text(v, text);
      if (!n) return enc_fail(e, EG_ARG, NOT_FINITE);
      put(e, text, n);
      return 1;
    }
    case XB_T_STRING: put_string(e, xb_str_data(v->v.s), v->v.s->len); return 1;
    case XB_T_DATE: {
      char date[JSON_DATE_SIZE];
      if (!v->v.i) put(e, "null", 4);
      else if (iso_date(v->v.i, date)) put_string(e, date, sizeof date);
      else return enc_fail(e, EG_ARG, DATE_OUTSIDE);
      return 1;
    }
    case XB_T_ARRAY:
    case XB_T_HASH:
    case XB_T_OBJECT: break;
    case XB_T_BLOCK: return enc_fail(e, EG_ARG, "JSON has no form for a codeblock");
    case XB_T_SYMBOL: return enc_fail(e, EG_ARG, "JSON has no form for a function reference");
    case XB_T_POINTER: return enc_fail(e, EG_ARG, "JSON has no form for a pointer");
    default: return enc_fail(e, EG_ARG, "JSON has no form for the value");
  }
  if (v->type == XB_T_OBJECT && e->plain) return 0;
  if (v->type == XB_T_OBJECT && ((const xb_object *)v->v.p)->cls->ctype)
    return enc_fail(e, EG_ARG, "JSON has no form for a C structure");
  for (uint32_t k = 0; k < e->depth; ++k)
    if (enc_level_at(e, k)->value.v.p == v->v.p)
      return enc_fail(e, EG_ARG, "A value contains itself: JSON has no form for it");
  if (e->depth == e->maxDepth) return enc_fail(e, EG_LIMIT, TOO_DEEP);
  enc_level *l = enc_push(e, v);
  if (v->type == XB_T_OBJECT) enc_fields(l, v->v.p);
  put_char(e, v->type == XB_T_ARRAY ? '[' : '{');
  return 1;
}

/* The next value of the innermost level into `v`, its separator and key written before it; 0 when the level has no
 * more (its end is written and it is popped), -1 on a failure. */
static int enc_next(encoder *e, xb_item *v) {
  enc_level *l = enc_level_at(e, e->depth - 1);
  xb_item key;
  int found = 0, keyed = l->value.type != XB_T_ARRAY;
  const char *name = NULL;
  switch (l->walked.type) {
    case XB_T_ARRAY: found = xb_array_get(l->walked.v.p, (size_t)l->next++, v); break;
    case XB_T_HASH: {
      const xb_hash *h = l->walked.v.p;
      while (l->next < h->used && h->entries[l->next].key.type == XB_T_NIL) ++l->next; /* holes */
      if (l->next < h->used) {
        key = h->entries[l->next].key;
        *v = h->entries[l->next++].value;
        found = 1;
      }
      break;
    }
    default:
      if (l->next < l->count) {
        name = l->names[l->next];
        xb_object_get(l->value.v.p, l->slots[l->next++], v);
        found = 1;
      }
  }
  if (!found) {
    if (l->written && e->pretty) put_line(e, e->depth - 1);
    put_char(e, keyed ? '}' : ']');
    --e->depth;
    xb_gc_root_pop(e->ctx, 2);
    return 0;
  }
  if (l->written++) put_char(e, ',');
  if (e->pretty) put_line(e, e->depth);
  if (keyed) {
    if (name) put_string(e, name, strlen(name));
    else if (!put_key(e, l, &key)) return -1;
    if (e->pretty) put(e, ": ", 2);
    else put_char(e, ':');
  }
  return 1;
}

/* Writes `first` (argv[0] or NIL) whole: 1 when it went through, 0 when it failed (or, plain, met an object).
 * `*stopped`: a pending request (an error, BREAK, QUIT) stopped it. */
static int enc_walk(encoder *e, uint32_t argc, const xb_item *argv, int *stopped) {
  xb_item v; /* the value written now */
  xb_set_nil(&v);
  if (argc) v = argv[0];
  xb_gc_root_push(e->ctx, &v);
  int ok = enc_value(e, &v);
  for (uint32_t steps = 1; ok && e->depth && !e->full && !e->tooLong; ++steps) {
    /* every value is in a root; no destructor runs: it could change a hash being written (a key written twice) */
    if (steps % JSON_POLL == 0 && xb_pending_get(e->ctx) && xb_pending_safepoint(e->ctx)) {
      *stopped = 1;
      break;
    }
    int next = enc_next(e, &v);
    if (next > 0) ok = enc_value(e, &v);
    else ok = next == 0;
  }
  xb_gc_root_pop(e->ctx, 1 + 2 * e->depth);
  for (uint32_t k = 0; k < e->used; ++k) {
    free(enc_level_at(e, k)->names);
    free(enc_level_at(e, k)->slots);
  }
  free(e->far);
  return ok;
}

/* The text of argv[0] into `ret`, with `pretty` lines, at most `maxDepth` levels deep. Plain (__JsonEncodePlain), a
 * value JsonEncode would not write (an object, a failure, text that does not fit) leaves `ret` NIL and raises
 * nothing; else such a value is BASE/9063, whose handler's value is the result. */
static void encode(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv, int pretty, int plain, uint32_t maxDepth) {
  const char *op = plain ? "__JSONENCODEPLAIN" : "JSONENCODE";
  char inPlace[XB_TEXT_IN_PLACE];
  enc_level near[JSON_NEAR_LEVELS];
  encoder e = {.ctx = ctx, .out = {inPlace, 0, sizeof inPlace, 0}, .cp = xb_codepage_of(ctx), .near = near};
  e.utf8 = e.cp == xb_codepage_utf8();
  e.pretty = pretty;
  e.plain = plain;
  e.maxDepth = maxDepth;
  int stopped = 0, ok = enc_walk(&e, argc, argv, &stopped);
  if (stopped || (plain && (!ok || e.full || e.tooLong))) {
    xb_buffer_free(&e.out);
    return;
  }
  if (e.full) {
    xb_buffer_free(&e.out);
    xb_error_memory(ctx, ret, op, argc, argv);
    return;
  }
  if (!ok) {
    xb_buffer_free(&e.out);
    xb_error_in_described(ctx, op, ret, e.gencode, JSON_ERROR_ENCODE, e.failure, op, NULL, XB_ERR_SUBSTITUTE, argc,
                          argv);
    return;
  }
  if (e.tooLong) {
    xb_buffer_free(&e.out);
    xb_error_overflow(ctx, ret, op, argc, argv);
    return;
  }
  xb_str *text = xb_str_try_alloc(e.out.len);
  if (text) {
    memcpy(xb_str_buffer(text), e.out.p, e.out.len);
    xb_set_str(ret, text);
  } else if (!plain) {
    xb_error_memory(ctx, ret, op, argc, argv);
  }
  xb_buffer_free(&e.out);
}

/* JsonEncode( xValue, [lPretty] ): the JSON text of the value (docs/json.md); with lPretty, one value a line, indented
 * two blanks a level. A value JSON has no form for, a value inside itself and nesting deeper than 512 levels are
 * BASE/9063, whose handler's value is the result. */
void xbf_JSONENCODE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  if (argc > 1 && argv[1].type != XB_T_NIL && argv[1].type != XB_T_LOGICAL) {
    xb_fn_arg_error(ctx, ret, JSON_ERROR_ENCODE, "JSONENCODE", argc, argv);
    return;
  }
  encode(ctx, ret, argc, argv, argc > 1 && argv[1].type == XB_T_LOGICAL && argv[1].v.l, 0, JSON_MAX_DEPTH);
}

/* __JsonEncodePlain( xValue, [nMaxDepth] ): JsonEncode( xValue )'s text in one walk when the value holds no object and
 * nests at most nMaxDepth levels (512 at most, and without it), else NIL with no error: what JsonSerializer writes as
 * JsonEncode does, given its MaxDepth (docs/json.md). nMaxDepth that is no number from 1 is BASE/9063. */
void xbf___JSONENCODEPLAIN(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  int64_t depth = xb_num_arg(argc, argv, 1, JSON_MAX_DEPTH);
  if ((argc > 1 && argv[1].type != XB_T_NIL && !xb_is_number(&argv[1])) || depth < 1) {
    xb_fn_arg_error(ctx, ret, JSON_ERROR_ENCODE, "__JSONENCODEPLAIN", argc, argv);
    return;
  }
  encode(ctx, ret, argc, argv, 0, 1, depth < JSON_MAX_DEPTH ? (uint32_t)depth : JSON_MAX_DEPTH);
}

/* Reading. */

/* A level being read: the array or hash it fills, the key its next value takes, where that key starts in the text. */
typedef struct dec_level {
  xb_item container;
  xb_item key;
  size_t keyAt;
} dec_level;

typedef struct decoder {
  const char *s;
  size_t len, pos;
  const xb_codepage *cp;
  int utf8;
  int exact;           /* the serializer's reading (__JsonRead): "-0" a double, its sign kept */
  int32_t gencode;     /* the failure's generic code, 0 while there is none */
  const char *failure; /* its description */
  size_t at;           /* the byte it concerns */
} decoder;

static int dec_fail(decoder *d, size_t at, int32_t gencode, const char *what) {
  d->gencode = gencode;
  d->failure = what;
  d->at = at;
  return 0;
}

/* A string's syntax error: SIZE_MAX, read_string's failure. */
static size_t string_fail(decoder *d, size_t at, const char *what) {
  dec_fail(d, at, EG_SYNTAX, what);
  return SIZE_MAX;
}

static void skip_blanks(decoder *d) {
  while (d->pos < d->len) {
    char c = d->s[d->pos];
    if (c != ' ' && c != '\t' && c != '\n' && c != '\r') return;
    ++d->pos;
  }
}

/* The value of four hexadecimal digits at `at`, or -1. */
static int32_t hex4(const decoder *d, size_t at) {
  if (d->len - at < 4) return -1;
  int32_t v = 0;
  for (size_t k = 0; k < 4; ++k) {
    int digit = xb_hex_digit(d->s[at + k]);
    if (digit < 0) return -1;
    v = v * 16 + digit;
  }
  return v;
}

/* The string whose opening quote is at d->pos, in the codepage: its length, its bytes written to `out` unless it is
 * NULL (a first pass checks the text and measures it; the second writes what it measured); d->pos past the closing
 * quote. `asIs` tells (after the first pass) whether the string is its text's bytes as they are. SIZE_MAX on a
 * failure. A \u escape of a surrogate alone is U+FFFD, as the FFI reads UTF-16 (RFC 8259 leaves it open). */
static size_t read_string(decoder *d, char *out, int *asIs) {
  const char *s = d->s;
  size_t n = d->len, i = d->pos + 1, len = 0;
  *asIs = 1;
  for (;;) {
    size_t from = i;
    while (i < n && plain_byte((unsigned char)s[i])) ++i;
    if (out) memcpy(out + len, s + from, i - from);
    len += i - from;
    if (i >= n) return string_fail(d, d->pos, "Unterminated string");
    unsigned char c = (unsigned char)s[i];
    if (c == '"') {
      d->pos = i + 1;
      return len;
    }
    if (c < 0x20) return string_fail(d, i, "Control character in a string");
    uint32_t code;
    size_t take;
    if (c == '\\') {
      if (i + 1 >= n) return string_fail(d, d->pos, "Unterminated string");
      static const char escapes[] = "\"\\/bfnrt", values[] = "\"\\/\b\f\n\r\t";
      const char *e = s[i + 1] ? strchr(escapes, s[i + 1]) : NULL;
      take = 2;
      if (e) {
        code = (unsigned char)values[e - escapes];
      } else if (s[i + 1] == 'u') {
        int32_t u = hex4(d, i + 2);
        if (u < 0) return string_fail(d, i, "Invalid \\u escape");
        code = (uint32_t)u;
        take = 6;
        int32_t low = xb_utf16_high(code) && i + 7 < n && s[i + 6] == '\\' && s[i + 7] == 'u' ? hex4(d, i + 8) : -1;
        if (low >= 0 && xb_utf16_low((uint32_t)low)) {
          code = xb_utf16_pair(code, (uint32_t)low);
          take = 12;
        } else if (xb_utf16_surrogate(code)) {
          code = 0xFFFD;
        }
      } else {
        return string_fail(d, i, "Invalid escape");
      }
      *asIs = 0;
    } else {
      code = xb_cp_decode(xb_codepage_utf8(), s, n, i, &take);
      if (take == 1) return string_fail(d, i, "Invalid UTF-8");
      if (d->utf8) { /* kept as it is */
        if (out) memcpy(out + len, s + i, take);
        len += take;
        i += take;
        continue;
      }
      *asIs = 0;
    }
    char u[4];
    size_t m = xb_cp_put(d->utf8 ? xb_codepage_utf8() : d->cp, code, u);
    if (out) memcpy(out + len, u, m);
    len += m;
    i += take;
  }
}

/* The string at d->pos into `v` (a root). */
static int dec_string(decoder *d, xb_item *v) {
  size_t start = d->pos;
  int asIs;
  size_t len = read_string(d, NULL, &asIs);
  if (len == SIZE_MAX) return 0;
  if (asIs) {
    xb_set_str(v, xb_str_new(d->s + start + 1, len));
    return 1;
  }
  size_t end = d->pos;
  d->pos = start;
  if (len <= 1) { /* xb_str_new's shared strings of a byte */
    char one[4];
    read_string(d, one, &asIs);
    xb_set_str(v, xb_str_new(one, len));
  } else {
    xb_str *str = xb_str_alloc(len);
    read_string(d, xb_str_buffer(str), &asIs);
    xb_set_str(v, str);
  }
  d->pos = end;
  return 1;
}

/* The number at d->pos into `v`: an integer when it has no fraction nor exponent and fits 64 bits (signed, else
 * unsigned), else a double, the nearest one, with as many decimals as it shows (its fraction's digits less its
 * exponent). Read exactly (d->exact), "-0" is the double -0.0 with no decimals, and a negative zero written with a
 * point or an exponent has one decimal at least: __JsonNumber tells the first, a number written as an integer, from
 * the others. */
static int dec_number(decoder *d, xb_item *v) {
  const char *s = d->s;
  size_t n = d->len, start = d->pos, i = start;
  int neg = s[i] == '-', isDouble = 0, wide = 0;
  if (neg) ++i;
  if (i >= n || !is_digit(s[i])) return dec_fail(d, i, EG_SYNTAX, "Digit expected in a number");
  uint64_t whole = 0, mantissa = 0; /* the integer; the first significant digits */
  size_t significant = 0;
  int64_t fraction = 0, exponent = 0;
  if (s[i] == '0' && i + 1 < n && is_digit(s[i + 1])) return dec_fail(d, i, EG_SYNTAX, "Leading zero in a number");
  for (; i < n && is_digit(s[i]); ++i) {
    unsigned digit = (unsigned)(s[i] - '0');
    if (whole > (UINT64_MAX - digit) / 10) wide = 1;
    else whole = whole * 10 + digit;
    if ((significant || digit) && ++significant <= XB_NUM_EXACT_DIGITS) mantissa = mantissa * 10 + digit;
  }
  if (i < n && s[i] == '.') {
    isDouble = 1;
    if (++i >= n || !is_digit(s[i])) return dec_fail(d, i, EG_SYNTAX, "Digit expected in a number");
    for (; i < n && is_digit(s[i]); ++i, ++fraction) {
      unsigned digit = (unsigned)(s[i] - '0');
      if ((significant || digit) && ++significant <= XB_NUM_EXACT_DIGITS) mantissa = mantissa * 10 + digit;
    }
  }
  if (i < n && (s[i] == 'e' || s[i] == 'E')) {
    isDouble = 1;
    int down = 0;
    if (++i < n && (s[i] == '+' || s[i] == '-')) down = s[i++] == '-';
    if (i >= n || !is_digit(s[i])) return dec_fail(d, i, EG_SYNTAX, "Digit expected in a number");
    for (; i < n && is_digit(s[i]); ++i)
      if (exponent < 1000000000) exponent = exponent * 10 + (s[i] - '0'); /* far past any double's: it stays there */
    if (down) exponent = -exponent;
  }
  d->pos = i;
  if (!isDouble && !wide) {
    if (!neg) {
      if (whole <= (uint64_t)INT64_MAX) xb_set_int(v, (int64_t)whole);
      else xb_set_uint(v, whole);
      return 1;
    }
    if (whole == 0 && d->exact) {
      xb_set_double(v, -0.0, 0);
      return 1;
    }
    if (whole <= (uint64_t)INT64_MAX) {
      xb_set_int(v, -(int64_t)whole);
      return 1;
    }
    if (whole == (uint64_t)INT64_MAX + 1) {
      xb_set_int(v, INT64_MIN);
      return 1;
    }
  }
  double value = xb_num_decimal(mantissa, significant, exponent - fraction, s + start + neg, i - start - (size_t)neg);
  if (!xb_dbl_finite(value)) return dec_fail(d, start, EG_NUMOVERFLOW, "Number out of range");
  int64_t dec = fraction - exponent;
  if (d->exact && neg && value == 0 && dec < 1) dec = 1;
  xb_set_double(v, neg ? -value : value, (uint16_t)(dec < 0 ? 0 : dec > UINT16_MAX ? UINT16_MAX : dec));
  return 1;
}

/* The key of a hash's next entry, a string at d->pos (after blanks), and the colon after it. */
static int dec_key(decoder *d, dec_level *l) {
  skip_blanks(d);
  if (d->pos >= d->len || d->s[d->pos] != '"') return dec_fail(d, d->pos, EG_SYNTAX, "Expected a string key");
  l->keyAt = d->pos;
  if (!dec_string(d, &l->key)) return 0;
  skip_blanks(d);
  if (d->pos >= d->len || d->s[d->pos] != ':') return dec_fail(d, d->pos, EG_SYNTAX, "Expected ':'");
  ++d->pos;
  return 1;
}

/* Reads the text into `*v` (a root). Each level's container and key are roots while it is read: the first ones in the
 * reader's frame, the deeper ones in memory allocated once, so their addresses stay put. */
static int decode(xb_ctx *ctx, decoder *d, xb_item *v) {
  dec_level near[JSON_NEAR_LEVELS], *far = NULL;
  uint32_t depth = 0;
  int ok = 1;
  for (uint32_t steps = 1;; ++steps) {
    if (steps % JSON_POLL == 0 && xb_pending_get(ctx) && xb_pending_gc(ctx)) { /* stopped: no failure of the text */
      ok = 0;
      d->failure = NULL;
      break;
    }
    skip_blanks(d);
    if (d->pos >= d->len) {
      ok = dec_fail(d, d->pos, EG_SYNTAX, "Expected a value");
      break;
    }
    char c = d->s[d->pos];
    if (c == '[' || c == '{') {
      if (depth == JSON_MAX_DEPTH) {
        ok = dec_fail(d, d->pos, EG_LIMIT, TOO_DEEP);
        break;
      }
      if (depth == JSON_NEAR_LEVELS && !far) {
        far = malloc((JSON_MAX_DEPTH - JSON_NEAR_LEVELS) * sizeof *far);
        if (!far) xb_gc_fatal("out of memory");
      }
      dec_level *l = depth < JSON_NEAR_LEVELS ? &near[depth] : &far[depth - JSON_NEAR_LEVELS];
      xb_set_nil(&l->container);
      xb_set_nil(&l->key);
      xb_gc_root_push(ctx, &l->container);
      xb_gc_root_push(ctx, &l->key);
      ++depth;
      ++d->pos;
      if (c == '[') xb_set_array(&l->container, xb_array_alloc(0));
      else xb_set_hash(&l->container, xb_hash_alloc());
      skip_blanks(d);
      if (d->pos < d->len && d->s[d->pos] == (c == '[' ? ']' : '}')) {
        ++d->pos;
        *v = l->container;
        xb_gc_root_pop(ctx, 2);
        --depth;
      } else {
        if (c == '{' && !(ok = dec_key(d, l))) break;
        continue;
      }
    } else if (c == '"') {
      if (!(ok = dec_string(d, v))) break;
    } else if (c == '-' || is_digit(c)) {
      if (!(ok = dec_number(d, v))) break;
    } else if (d->len - d->pos >= 4 && !memcmp(d->s + d->pos, "true", 4)) {
      xb_set_logical(v, 1);
      d->pos += 4;
    } else if (d->len - d->pos >= 5 && !memcmp(d->s + d->pos, "false", 5)) {
      xb_set_logical(v, 0);
      d->pos += 5;
    } else if (d->len - d->pos >= 4 && !memcmp(d->s + d->pos, "null", 4)) {
      xb_set_nil(v);
      d->pos += 4;
    } else {
      ok = dec_fail(d, d->pos, EG_SYNTAX, "Expected a value");
      break;
    }
    /* `*v` is the value just read: into its container, until a container goes on with another value. */
    int more = 0;
    while (ok && depth && !more) {
      dec_level *l = depth - 1 < JSON_NEAR_LEVELS ? &near[depth - 1] : &far[depth - 1 - JSON_NEAR_LEVELS];
      int array = l->container.type == XB_T_ARRAY;
      if (array) {
        xb_array_append(ctx, l->container.v.p, v);
      } else {
        xb_hash *h = l->container.v.p;
        uint32_t before = h->len;
        xb_hash_set(h, &l->key, v);
        if (h->len == before) {
          ok = dec_fail(d, l->keyAt, EG_SYNTAX, "Duplicate key");
          break;
        }
      }
      skip_blanks(d);
      char close = array ? ']' : '}';
      if (d->pos < d->len && d->s[d->pos] == ',') {
        ++d->pos;
        more = 1;
        if (!array) ok = dec_key(d, l);
      } else if (d->pos < d->len && d->s[d->pos] == close) {
        ++d->pos;
        *v = l->container;
        xb_gc_root_pop(ctx, 2);
        --depth;
      } else {
        ok = dec_fail(d, d->pos, EG_SYNTAX, array ? "Expected ',' or ']'" : "Expected ',' or '}'");
      }
    }
    if (!ok || !depth) break;
  }
  xb_gc_root_pop(ctx, 2 * depth);
  free(far);
  if (!ok) return 0;
  skip_blanks(d);
  if (d->pos < d->len) return dec_fail(d, d->pos, EG_SYNTAX, "Text after the value");
  return 1;
}

/* The decoder's failure as BASE/9064, its description with the byte, line and column (from 1) it concerns. */
static void dec_error(xb_ctx *ctx, xb_item *ret, const decoder *d, uint32_t argc, xb_item *argv) {
  size_t line = 1, column = 1;
  for (size_t i = 0; i < d->at; ++i) {
    if (d->s[i] == '\n') {
      ++line;
      column = 1;
    } else {
      ++column;
    }
  }
  const size_t numbers[3] = {d->at + 1, line, column};
  const char *words[3] = {" at byte ", " (line ", ", column "};
  char inPlace[XB_TEXT_IN_PLACE];
  xb_buffer text = {inPlace, 0, sizeof inPlace, 0};
  xb_buffer_put(&text, d->failure, strlen(d->failure));
  for (int k = 0; k < 3; ++k) {
    char digits[XB_NUM_ROUND_TRIP_SIZE];
    xb_item number;
    xb_set_uint(&number, numbers[k]);
    xb_buffer_put(&text, words[k], strlen(words[k]));
    xb_buffer_put(&text, digits, xb_num_round_trip_text(&number, digits));
  }
  xb_buffer_put(&text, ")", 2); /* with the NUL */
  xb_error_in_described(ctx, "JSONDECODE", ret, d->gencode, JSON_ERROR_DECODE, text.p, "JSONDECODE", NULL,
                        XB_ERR_SUBSTITUTE, argc, argv);
  xb_buffer_free(&text);
}

/* The variables of `object` (a root) from the hash `from` (a root, read from JSON): each key that names a variable an
 * assignment from outside reaches (any letter case) assigns it, through the message; others are left alone. A
 * variable holding an object takes a JSON object into that object, the same way; one holding a date takes a date from
 * an ISO 8601 string, the empty date from "" or null. 0 with an error pending. */
static int fill(xb_ctx *ctx, xb_item *ret, xb_item *object, xb_item *from, uint32_t argc, xb_item *argv) {
  uint32_t count = xb_object_fields(object->v.p, 1, NULL, NULL, NULL);
  const char **names = malloc((count ? count : 1) * sizeof *names);
  uint32_t *slots = malloc((count ? count : 1) * sizeof *slots);
  if (!names || !slots) xb_gc_fatal("out of memory");
  xb_object_fields(object->v.p, 1, names, NULL, slots);
  xb_item args[2], key, now; /* the object and the value; the entry's key; the variable's value */
  for (int k = 0; k < 2; ++k) xb_set_nil(&args[k]);
  xb_set_nil(&key);
  xb_set_nil(&now);
  xb_gc_root_push(ctx, &args[0]);
  xb_gc_root_push(ctx, &args[1]);
  xb_gc_root_push(ctx, &key);
  xb_gc_root_push(ctx, &now);
  int ok = 1;
  char *message = NULL;
  size_t room = 0;
  for (int64_t pos = 1; ok && xb_hash_entry(from->v.p, pos, &key, &args[1]); ++pos) {
    if (pos % JSON_POLL == 0 && xb_pending_get(ctx) && xb_pending_gc(ctx)) { /* every value here is in a root */
      ok = 0;
      break;
    }
    const char *name = NULL;
    uint32_t slot = 0;
    for (uint32_t k = 0; k < count && !name; ++k) {
      size_t len = strlen(names[k]);
      if (len == key.v.s->len && xb_name_is(xb_str_data(key.v.s), len, names[k])) {
        name = names[k];
        slot = slots[k];
      }
    }
    if (!name) continue;
    xb_object_get(object->v.p, slot, &now);
    if (now.type == XB_T_OBJECT && args[1].type == XB_T_HASH && !((const xb_object *)now.v.p)->cls->ctype) {
      ok = fill(ctx, ret, &now, &args[1], argc, argv);
      continue;
    }
    if (now.type == XB_T_DATE && (args[1].type == XB_T_NIL || args[1].type == XB_T_STRING)) {
      int64_t jd = 0;
      if (args[1].type == XB_T_STRING && args[1].v.s->len &&
          !iso_date_read(xb_str_data(args[1].v.s), args[1].v.s->len, &jd)) {
        char text[XB_MESSAGE_TEXT_SIZE];
        const char *cls = ((const xb_object *)object->v.p)->cls->name;
        xb_error_in_described(ctx, "JSONDECODE", ret, EG_DATATYPE, JSON_ERROR_DECODE,
                              "A date variable takes a date as YYYY-MM-DD", xb_message_text(text, cls, name), NULL,
                              XB_ERR_SUBSTITUTE, argc, argv);
        ok = 0;
        break;
      }
      xb_set_date(&args[1], jd);
    }
    size_t len = strlen(name) + 2; /* "_NAME" assigns */
    if (len > room) {
      free(message);
      message = malloc(len);
      if (!message) xb_gc_fatal("out of memory");
      room = len;
    }
    message[0] = '_';
    memcpy(message + 1, name, len - 1);
    args[0] = *object;
    xb_item done;
    xb_op_send(ctx, &done, message, 2, args);
    ok = !(xb_pending_get(ctx) & XB_PENDING_UNWIND);
  }
  free(message);
  free(names);
  free(slots);
  xb_gc_root_pop(ctx, 4);
  return ok;
}

/* JsonDecode( cJson, [oObject] ): the value of the JSON text (docs/json.md): objects as hashes, their keys in order,
 * arrays as arrays, numbers, strings, logicals and NIL; with oObject, a JSON object fills its variables and the object
 * is the result. Text that is not JSON (each byte checked: strict RFC 8259 in UTF-8), nesting deeper than 512 levels,
 * a duplicate key and a number past the doubles are BASE/9064, the byte, line and column in the description, whose
 * handler's value is the result. `exact`: __JsonRead's numbers (dec_number). */
static void decode_text(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv, int exact) {
  if (!argc || argv[0].type != XB_T_STRING || (argc > 1 && argv[1].type != XB_T_NIL && argv[1].type != XB_T_OBJECT) ||
      (argc > 1 && argv[1].type == XB_T_OBJECT && ((const xb_object *)argv[1].v.p)->cls->ctype)) {
    xb_fn_arg_error(ctx, ret, JSON_ERROR_DECODE, "JSONDECODE", argc, argv);
    return;
  }
  /* The text's bytes stay where they are: the argument keeps them alive, the address here pins them. */
  decoder d = {xb_str_data(argv[0].v.s), argv[0].v.s->len, 0, xb_codepage_of(ctx), 0, exact, 0, NULL, 0};
  d.utf8 = d.cp == xb_codepage_utf8();
  if (d.len >= 3 && !memcmp(d.s, "\xEF\xBB\xBF", 3)) d.pos = 3; /* a byte order mark: RFC 8259 lets a reader skip it */
  xb_item v;
  xb_set_nil(&v);
  xb_gc_root_push(ctx, &v);
  if (!decode(ctx, &d, &v)) {
    xb_gc_root_pop(ctx, 1);
    if (d.failure) dec_error(ctx, ret, &d, argc, argv);
    return;
  }
  if (argc < 2 || argv[1].type == XB_T_NIL) {
    *ret = v;
    xb_gc_root_pop(ctx, 1);
    return;
  }
  if (v.type != XB_T_HASH) {
    xb_gc_root_pop(ctx, 1);
    xb_error_in_described(ctx, "JSONDECODE", ret, EG_DATATYPE, JSON_ERROR_DECODE,
                          "An object takes a JSON object", "JSONDECODE", NULL, XB_ERR_SUBSTITUTE, argc, argv);
    return;
  }
  if (fill(ctx, ret, &argv[1], &v, argc, argv)) *ret = argv[1];
  xb_gc_root_pop(ctx, 1);
}

void xbf_JSONDECODE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  decode_text(ctx, ret, argc, argv, 0);
}

/* __JsonRead( cJson ): JsonDecode( cJson ) for the serializer (rtl/jsonserializer.prg), which reads numbers as .NET
 * does: "-0" is the double -0.0 (dec_number), so that a DOUBLE keeps the sign and __JsonNumber still knows it was
 * written as an integer. Its errors are JsonDecode's. */
void xbf___JSONREAD(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  decode_text(ctx, ret, argc ? 1 : 0, argv, 1);
}

/* __JsonNumber( nJson, cType ): the number __JsonRead read (nJson) as a value of the numeric type cType (INTEGER,
 * UNSIGNED, DOUBLE, NUMERIC; any letter case), NIL when the type does not take it. INTEGER and UNSIGNED take only a
 * number written as an integer, as .NET reads one (no point, no exponent: an integer item, or "-0"), within their
 * range: 2.0 or 1e2 is neither. DOUBLE takes any number, as a double (one decimal for an integer's, as `n + 0.0`
 * gives); NUMERIC any number as read. Anything else, nJson no number or cType no numeric type, is NIL. */
void xbf___JSONNUMBER(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  xb_set_nil(ret);
  if (argc < 2 || argv[1].type != XB_T_STRING) return;
  char buf[32];
  char *name = xb_name_upper("", xb_str_data(argv[1].v.s), argv[1].v.s->len, buf, sizeof buf);
  const xb_type_name *t = xb_type_name_find(name);
  xb_name_upper_free(name, buf);
  const xb_item *n = &argv[0];
  if (!t || (n->type != XB_T_INT && n->type != XB_T_UINT && n->type != XB_T_DOUBLE)) return;
  const uint32_t ints = 1u << XB_T_INT, uints = 1u << XB_T_UINT, doubles = 1u << XB_T_DOUBLE;
  /* "-0", which only __JsonRead gives as a double without decimals */
  int negativeZero = n->type == XB_T_DOUBLE && n->v.d == 0 && copysign(1.0, n->v.d) < 0 && n->dec == 0;
  if (t->tags == (ints | doubles)) {
    *ret = *n;
  } else if (t->tags == doubles) {
    if (n->type == XB_T_DOUBLE) *ret = *n;
    else xb_set_double(ret, n->type == XB_T_INT ? (double)n->v.i : (double)n->v.u, 1);
  } else if (t->tags == ints) {
    if (n->type == XB_T_INT) *ret = *n;
    else if (negativeZero) xb_set_int(ret, 0);
  } else if (t->tags == uints) {
    if (n->type == XB_T_UINT) *ret = *n;
    else if (n->type == XB_T_INT && n->v.i >= 0) xb_set_uint(ret, (uint64_t)n->v.i);
    else if (negativeZero) xb_set_uint(ret, 0);
  }
}

/* __JsonDate( cText ): the date of an ISO 8601 "YYYY-MM-DD" of years 0 to 9999, the empty date of "", NIL for anything
 * else: JSON's dates as JsonDecode reads them into a date variable, for the serializer (rtl/jsonserializer.prg). */
void xbf___JSONDATE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  int64_t jd = 0;
  const xb_str *s = argc && argv[0].type == XB_T_STRING ? argv[0].v.s : NULL;
  if (s && (!s->len || iso_date_read(xb_str_data(s), s->len, &jd))) xb_set_date(ret, jd);
  else xb_set_nil(ret);
}

/* Array functions of the language. */
#include "rtl/collections.h"

#include "core/shared.h"

#include <stdlib.h>
#include <string.h>

/* Array( n1 [, n2 ...] ): nested arrays of NIL, in form `elems`; NULL when no memory holds one (sizes the program
 * chose). */
static xb_array *make_dims(xb_ctx *ctx, uint32_t ndims, const xb_item *dims, xb_item *holder, uint32_t elems) {
  int64_t n = xb_num_to_i64(&dims[0]);
  if (n < 0) n = 0;
  xb_array *a = xb_array_try_alloc((uint64_t)n, elems);
  if (!a) return NULL;
  xb_set_array(holder, a); /* keeps `a` reachable while sub-arrays are allocated */
  if (ndims > 1) {
    xb_item sub;
    xb_set_nil(&sub);
    xb_gc_root_push(ctx, &sub);
    for (int64_t i = 0; i < n; ++i) {
      if (!make_dims(ctx, ndims - 1, dims + 1, &sub, elems)) {
        xb_gc_root_pop(ctx, 1);
        return NULL;
      }
      a = holder->v.p;
      xb_array_items(a)[i] = sub;
      xb_gc_write_item(a, (size_t)i); /* `a` may have aged while the sub-array was allocated */
    }
    xb_gc_root_pop(ctx, 1);
  }
  return a;
}

void xbf_ARRAY(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  if (argc == 0) return;
  for (uint32_t i = 0; i < argc; ++i) {
    if (!xb_is_number(&argv[i])) return; /* NIL, no error */
    if (xb_num_value(&argv[i]) < 0) {
      xb_error_in(ctx, "ARRAY", NULL, EG_BOUND, 1131, "array dimension", 0, argc, argv);
      return;
    }
  }
  /* One dimension: an array of NILs, whose first store gives it its form. More: arrays of items, rows included,
   * whose first stores, one per row, would each go to the runtime (a fast loop changes no form), and the loops that
   * fill them row by row on to their generic copies. */
  if (!make_dims(ctx, argc, argv, ret, argc == 1 ? XB_ELEMS_NIL : XB_ELEMS_ITEMS)) {
    xb_set_nil(ret);
    xb_error_memory(ctx, ret, "ARRAY", argc, argv);
  }
}

void xbf_AADD(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  if (argc < 1 || argv[0].type != XB_T_ARRAY) {
    xb_fn_arg_error(ctx, ret, 1123, "AADD", argc, argv);
    return;
  }
  xb_item nil;
  xb_set_nil(&nil);
  xb_array_append(ctx, argv[0].v.p, argc > 1 ? &argv[1] : &nil); /* argv[1] is rooted (a frame slot) */
  *ret = argc > 1 ? argv[1] : nil;
}

void xbf_ASIZE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  if (argc < 2 || argv[0].type != XB_T_ARRAY || !xb_is_number(&argv[1])) {
    xb_error_in(ctx, "ASIZE", NULL, EG_ARG, 2023, "ASIZE", 0, argc, argv);
    return;
  }
  int64_t n = xb_num_to_i64(&argv[1]);
  if (!xb_array_resize_try(ctx, argv[0].v.p, n < 0 ? 0 : (uint64_t)n)) {
    xb_error_memory(ctx, ret, "ASIZE", argc, argv);
    return;
  }
  *ret = argv[0];
}

void xbf_ATAIL(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  if (argc < 1 || argv[0].type != XB_T_ARRAY) return;
  xb_array_last(argv[0].v.p, ret);
}

/* AClone( aSource ): a copy, the arrays and hashes inside it copied too
 * (xb_clone_deep). */
void xbf_ACLONE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  if (argc < 1 || argv[0].type != XB_T_ARRAY) return;
  xb_clone_deep(ctx, ret, &argv[0]);
}

/* ASort( aTarget, [nStart], [nCount], [bOrder] ): sorts the elements from
 * nStart (1 when missing or 0; past the end: nothing), nCount of them (the
 * rest when missing, 0 or too many), in place, and returns the array (NIL for
 * anything else). The sort is stable (xb_merge_sort of positions; numbers of
 * one type, without bOrder: radix_sort). bOrder
 * receives two elements and answers whether the first goes before the second
 * (xb_order_answer); without it, xb_value_less orders them. A negative nStart
 * sorts nothing; a negative nCount means the rest. */
typedef struct {
  xb_ctx *ctx;
  const xb_item *array; /* the rooted argument: the array is read through it after every block call */
  const xb_item *block;
  xb_item *call;        /* rooted: the block's two arguments, then its result */
  int failed;           /* the block left a request to unwind (a BREAK, a QUIT): the sort stops */
} sorter;

static int sort_less(void *arg, size_t i, size_t j) {
  sorter *s = arg;
  if (s->failed) return 0;
  /* The block may shrink the array, or share it: the elements are read whole. */
  const xb_array *a = s->array->v.p;
  if (!xb_array_get(a, i, &s->call[0]) || !xb_array_get(a, j, &s->call[1])) return 0;
  if (!xb_calls_run(s->ctx, s->block, s->call, 2)) {
    s->failed = 1;
    return 0;
  }
  return xb_order_answer(&s->call[2]);
}

/* The order xb_value_less gives two integers, or two doubles (NaN before
 * nothing), for a range whose elements are all of that type. */
static int int_less(const xb_item *items, size_t i, size_t j) { return items[i].v.i < items[j].v.i; }
static int double_less(const xb_item *items, size_t i, size_t j) {
  return xb_order_double(items[i].v.d, items[j].v.d) == -1;
}
XB_DEFINE_MERGE_SORT(sort_ints, const xb_item *, int_less)
XB_DEFINE_MERGE_SORT(sort_doubles, const xb_item *, double_less)

/* The positions pos[0 .. n-1] of items of one number type (XB_T_INT or XB_T_DOUBLE) put in the values' order: a stable
 * radix sort of the values as unsigned keys (the sign flipped; a negative double's bits all flipped; -0.0 as 0.0, which
 * compares equal), RADIX_BITS a pass (digits whose counts fit the cache), the counts of every pass taken in one read of
 * the keys, a pass skipped when every key has the same digit there, the keys and positions going back and forth
 * between two buffers. False (nothing done) for a double NaN, which orders before nothing: the merge sort keeps its
 * rule. */
#define RADIX_BITS 11
#define RADIX_SIZE ((size_t)1 << RADIX_BITS)
#define RADIX_PASSES ((64 + RADIX_BITS - 1) / RADIX_BITS)
#define RADIX_MIN 256 /* fewer elements: the merge sort, without the counts' cost */
static int radix_sort(size_t *pos, size_t n, const xb_item *items, uint32_t type) {
  uint64_t *key = malloc(2 * n * sizeof *key);
  size_t *tmp = malloc(n * sizeof *tmp), *count = calloc(RADIX_PASSES * RADIX_SIZE, sizeof *count);
  if (!key || !tmp || !count) xb_gc_fatal("out of memory");
  int ok = 1;
  for (size_t k = 0; k < n && ok; ++k) {
    const xb_item *it = &items[pos[k]];
    uint64_t v;
    if (type == XB_T_INT) {
      v = (uint64_t)it->v.i ^ ((uint64_t)1 << 63);
    } else {
      double d = it->v.d;
      if (d != d) ok = 0;
      if (d == 0.0) d = 0.0;
      uint64_t bits;
      memcpy(&bits, &d, sizeof bits);
      v = bits >> 63 ? ~bits : bits | ((uint64_t)1 << 63);
    }
    key[k] = v;
    for (unsigned p = 0; p < RADIX_PASSES; ++p) ++count[p * RADIX_SIZE + ((v >> (p * RADIX_BITS)) & (RADIX_SIZE - 1))];
  }
  uint64_t *keys = key, *otherKeys = key + n;
  size_t *at = pos, *otherAt = tmp;
  for (unsigned p = 0; ok && p < RADIX_PASSES; ++p) {
    unsigned shift = p * RADIX_BITS;
    size_t *c = &count[p * RADIX_SIZE];
    if (c[(keys[0] >> shift) & (RADIX_SIZE - 1)] == n) continue; /* one digit: the order stays */
    size_t sum = 0;
    for (size_t d = 0; d < RADIX_SIZE; ++d) {
      size_t here = c[d];
      c[d] = sum;
      sum += here;
    }
    for (size_t k = 0; k < n; ++k) {
      size_t to = c[(keys[k] >> shift) & (RADIX_SIZE - 1)]++;
      otherKeys[to] = keys[k];
      otherAt[to] = at[k];
    }
    uint64_t *swapKeys = keys;
    keys = otherKeys;
    otherKeys = swapKeys;
    size_t *swapAt = at;
    at = otherAt;
    otherAt = swapAt;
  }
  if (ok && at != pos) memcpy(pos, at, n * sizeof *pos);
  free(key);
  free(tmp);
  free(count);
  return ok;
}

/* The type every element of items[first .. first+n-1] has, else XB_T_NIL. */
static uint32_t common_type(const xb_item *items, size_t first, size_t n) {
  uint32_t t = items[first].type;
  for (size_t k = 1; k < n; ++k)
    if (items[first + k].type != t) return XB_T_NIL;
  return t;
}

static const xb_proc asort_proc = XB_RUNTIME_PROC("ASORT", 0);

typedef struct {
  const xb_ctx *ctx;
  const xb_item *items;
} value_order;

static int value_less_at(void *arg, size_t i, size_t j) {
  const value_order *v = arg;
  return xb_value_less(v->ctx, &v->items[i], &v->items[j]);
}

/* pos[0 .. n-1], the positions first .. first+n-1 of items, put in the order xb_value_less gives their values,
 * stable; pos has room for 2n (the merge sort's half). No code runs and the collector allocates nothing, so a shared
 * array is sorted so under its lock. */
static void order_values(const xb_ctx *ctx, size_t *pos, size_t first, size_t n, const xb_item *items) {
  uint32_t same = common_type(items, first, n);
  if ((same == XB_T_INT || same == XB_T_DOUBLE) && n >= RADIX_MIN && radix_sort(pos, n, items, same)) return;
  if (same == XB_T_INT) {
    sort_ints(pos, pos + n, n, items);
  } else if (same == XB_T_DOUBLE) {
    sort_doubles(pos, pos + n, n, items);
  } else {
    value_order v = {ctx, items};
    xb_merge_sort(pos, pos + n, n, value_less_at, &v);
  }
}

/* The elements at pos[0 .. n-1] put at first .. first+n-1 in that order, whole under the lock of a shared array (the
 * caller holds it). Nothing allocates until they are back. */
static void place(xb_array *a, const size_t *pos, size_t first, size_t n) {
  xb_item *vals = malloc(n * sizeof *vals + 1);
  if (!vals) xb_gc_fatal("out of memory");
  xb_item *items = xb_array_items(a);
  for (size_t k = 0; k < n; ++k) vals[k] = items[pos[k]];
  for (size_t k = 0; k < n; ++k) {
    xb_seq_store(&items[first + k], &vals[k]);
    xb_gc_write_item(a, first + k); /* a young element may move to another card */
  }
  free(vals);
}

static size_t *positions(size_t first, size_t n) {
  size_t *pos = malloc(2 * n * sizeof *pos);
  if (!pos) xb_gc_fatal("out of memory");
  for (size_t k = 0; k < n; ++k) pos[k] = first + k;
  return pos;
}

/* __ScanValue( xTarget, xSearch, nStart, nCount ): the position of the first
 * of the nCount elements of an array (or values of a hash) from nStart
 * (1-based, within it) that matches xSearch as AScan matches
 * (xb_value_matches: values of one comparable kind, with SET EXACT for
 * strings, or two NILs; arrays, blocks and objects never match); 0 when none
 * does. For AScan and HScan (rtl/collections.prg). */
void xbf___SCANVALUE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_int(ret, 0);
  if (argc < 4 || !xb_is_number(&argv[2]) || !xb_is_number(&argv[3])) return;
  int64_t start = xb_num_to_i64(&argv[2]), count = xb_num_to_i64(&argv[3]);
  if (start < 1 || count < 1) return;
  size_t end = (size_t)(start - 1 + count);
  if (argv[0].type == XB_T_ARRAY) {
    const xb_array *a = argv[0].v.p;
    xb_item v;
    for (size_t i = (size_t)start - 1; i < end && xb_array_get(a, i, &v); ++i)
      if (xb_value_matches(ctx, &v, &argv[1])) {
        xb_set_int(ret, (int64_t)i + 1);
        return;
      }
  } else if (argv[0].type == XB_T_HASH && !xb_is_shared(argv[0].v.p)) {
    xb_hash *h = argv[0].v.p;
    xb_hash_compact(h); /* positions are entries */
    for (size_t i = (size_t)start - 1; i < h->len && i < end; ++i)
      if (xb_value_matches(ctx, &h->entries[i].value, &argv[1])) {
        xb_set_int(ret, (int64_t)i + 1);
        return;
      }
  } else if (argv[0].type == XB_T_HASH) {
    xb_item v; /* compared before anything else runs: no root needed */
    for (size_t i = (size_t)start - 1; i < end && xb_hash_entry(argv[0].v.p, (int64_t)i + 1, NULL, &v); ++i)
      if (xb_value_matches(ctx, &v, &argv[1])) {
        xb_set_int(ret, (int64_t)i + 1);
        return;
      }
  }
}

/* __ValueMatches( xValue, xSearch ): whether xValue matches xSearch as AScan
 * matches (xb_value_matches). */
void xbf___VALUEMATCHES(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_logical(ret, argc > 1 && xb_value_matches(ctx, &argv[0], &argv[1]));
}

/* __ValueLess( x, y ): whether x goes before y in the order ASort gives
 * values without a block (xb_value_less). */
void xbf___VALUELESS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  xb_set_logical(ret, argc > 1 && xb_value_less(ctx, &argv[0], &argv[1]));
}

/* AFill( aTarget, xValue, [nStart], [nCount] ): the range from nStart (xb_range_start), up to nCount elements (the
 * rest of the array without it; none when it is 0; a negative count, as in Clipper, is the rest from the first element
 * and nothing from another) takes the value (xb_array_fill); without a value nothing changes. Returns aTarget;
 * anything but an array is BASE/6004. */
void xbf_AFILL(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  if (argc < 1 || argv[0].type != XB_T_ARRAY) {
    xb_error(ctx, NULL, EG_ARG, 6004, "AFILL", 0, argc, argv);
    return;
  }
  *ret = argv[0];
  if (argc < 2) return;
  xb_array *a = argv[0].v.p;
  size_t len = xb_array_length(a);
  uint64_t start = xb_range_start(argc, argv, 2, len);
  if (!start) return;
  uint64_t last = len;
  if (argc > 3 && xb_is_number(&argv[3])) {
    int64_t count = xb_num_to_i64(&argv[3]); /* Int( nCount ) */
    if (count == 0 || (count < 0 && start != 1)) return;
    if (count > 0 && (uint64_t)count <= last - start) last = start + (uint64_t)count - 1;
  }
  xb_array_fill(a, (size_t)(start - 1), (size_t)last, &argv[1]);
}

/* ACopy( aSource, aTarget, [nStart], [nCount], [nTargetPos] ): copies the range of aSource (xb_range_start,
 * xb_range_count) into aTarget from nTargetPos (missing or 0: 1; past the end or negative: the last position), as many
 * elements as fit, in order. Returns aTarget (NIL unless both are arrays). */
void xbf_ACOPY(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  if (argc < 2 || argv[0].type != XB_T_ARRAY || argv[1].type != XB_T_ARRAY) return;
  *ret = argv[1];
  xb_array *src = argv[0].v.p, *dst = argv[1].v.p;
  size_t srcLen = xb_array_length(src), dstLen = xb_array_length(dst);
  uint64_t start = xb_range_start(argc, argv, 2, srcLen);
  if (!start || !dstLen) return;
  uint64_t count = xb_range_count(argc, argv, 3, srcLen - start + 1);
  size_t target = 1;
  if (argc > 4 && xb_is_number(&argv[4])) {
    double pos = trunc(xb_num_value(&argv[4])); /* Int( nTargetPos ) */
    if (pos < 0 || pos > (double)dstLen) target = dstLen;
    else if (pos > 0) target = (size_t)pos;
  }
  if (count > dstLen - target + 1) count = dstLen - target + 1;
  xb_array_copy(dst, target - 1, src, (size_t)(start - 1), (size_t)count);
}

/* __RangeStart( nLen, [nStart] ): where the range of a collection of nLen
 * items starts, as the collection functions take nStart (xb_range_start): 1
 * by default, 0 when the range is empty. For the runtime's xBase code. */
void xbf___RANGESTART(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  int64_t len = argc && xb_is_number(&argv[0]) ? xb_num_to_i64(&argv[0]) : 0;
  xb_set_int(ret, (int64_t)xb_range_start(argc, argv, 1, len > 0 ? (size_t)len : 0));
}

/* __RangeCount( nRest, [nCount] ): how many items of the nRest from the
 * start the range takes (xb_range_count): all of them by default. */
void xbf___RANGECOUNT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  int64_t rest = argc && xb_is_number(&argv[0]) ? xb_num_to_i64(&argv[0]) : 0;
  xb_set_int(ret, (int64_t)xb_range_count(argc, argv, 1, rest > 0 ? (uint64_t)rest : 0));
}

/* The 1-based position argument of AIns and ADel (0 or missing is 1), as a
 * 0-based index, or -1 below the first (the array leaves one past its end alone). */
static int64_t element_index(uint32_t argc, const xb_item *argv) {
  int64_t n = argc > 1 && xb_is_number(&argv[1]) ? xb_num_to_i64(&argv[1]) : 0;
  if (n == 0) n = 1;
  return n >= 1 && (uint64_t)(n - 1) <= SIZE_MAX ? n - 1 : -1; /* the array tells whether it is within it */
}

/* AIns( aTarget, nPosition ): the elements from nPosition (0 is 1) move one place up
 * (the last one is lost) and nPosition becomes NIL; the array keeps its
 * length. Returns the array (NIL for anything else). */
void xbf_AINS(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  if (argc < 1 || argv[0].type != XB_T_ARRAY) return;
  *ret = argv[0];
  int64_t at = element_index(argc, argv);
  if (at >= 0) xb_array_insert(argv[0].v.p, (size_t)at);
}

/* ADel( aTarget, nPosition ): the elements after nPosition (0 is 1) move one
 * place down and the last becomes NIL; the array keeps its length. Returns the
 * array (NIL for anything else). */
void xbf_ADEL(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  if (argc < 1 || argv[0].type != XB_T_ARRAY) return;
  *ret = argv[0];
  int64_t at = element_index(argc, argv);
  if (at >= 0) xb_array_delete(argv[0].v.p, (size_t)at);
}

/* The range ASort( aTarget, [nStart], [nCount], [bOrder] ) sorts in an array of `len` elements: 0 when it has fewer
 * than two. */
static size_t sort_range(uint32_t argc, const xb_item *argv, size_t len, size_t *first) {
  uint64_t start = xb_range_start(argc, argv, 1, len);
  if (!start) return 0;
  uint64_t rest = len - start + 1, count = rest;
  if (argc > 2 && xb_is_number(&argv[2])) {
    int64_t v = xb_num_to_i64(&argv[2]);
    if (v >= 1 && (uint64_t)v < rest) count = (uint64_t)v;
  }
  if (count < 2 || count > XB_ARRAY_MAX_LEN) return 0; /* no array is longer: bounds the buffer below */
  *first = (size_t)(start - 1);
  return (size_t)count;
}

void xbf_ASORT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv);

/* ASort of a shared array without a block, under its lock: one operation among the other threads' writes. */
static void sort_locked(const xb_ctx *ctx, uint32_t argc, const xb_item *argv, xb_array *a) {
  xb_seq_lock(a);
  size_t first = 0, n = sort_range(argc, argv, a->len, &first);
  if (n) {
    size_t *pos = positions(first, n);
    order_values(ctx, pos, first, n, xb_array_items(a));
    place(a, pos, first, n);
    free(pos);
  }
  xb_seq_unlock(a);
}

/* Copies of a shared array that other threads' writes may overtake before a sort ends otherwise. */
#define SORT_TRIES 2

/* ASort of a shared array, one operation among the other threads' writes. A copy (all the elements as one read saw
 * them) is sorted, as a block may run any code, and the sorted range goes back under the lock only while the array
 * still holds what the copy was made of: when another thread changed the range meanwhile (an element of it, or a
 * length that gives another range), the sort starts again from a new copy. After SORT_TRIES such copies it always
 * ends: without a block, which runs no code and allocates nothing, it sorts the array itself under the lock; with
 * one (which may keep writing the array itself), the last copy goes back to the elements that still hold what it
 * was made of, and those changed meanwhile keep their new values, as if those writes came after the sort. */
static void sort_shared(xb_ctx *ctx, uint32_t argc, xb_item *argv) {
  xb_array *a = argv[0].v.p;
  const int block = argc > 3 && argv[3].type == XB_T_BLOCK;
  xb_item args[4], seen, sorted;
  xb_set_nil(&seen);
  xb_set_nil(&sorted);
  for (uint32_t k = 0; k < 4; ++k) xb_set_nil(&args[k]);
  for (uint32_t k = 1; k < argc && k < 4; ++k) args[k] = argv[k];
  for (uint32_t k = 0; k < 4; ++k) xb_gc_root_push(ctx, &args[k]);
  xb_gc_root_push(ctx, &seen);
  xb_gc_root_push(ctx, &sorted);
  for (unsigned tries = 0;; ++tries) {
    if (!block && tries == SORT_TRIES) {
      sort_locked(ctx, argc, argv, a);
      break;
    }
    xb_set_array(&seen, xb_array_snapshot(ctx, a));
    size_t first = 0, n = sort_range(argc, argv, ((const xb_array *)seen.v.p)->len, &first);
    if (!n) break;
    xb_set_array(&args[0], xb_array_snapshot(ctx, seen.v.p)); /* local: the block never sees it */
    xbf_ASORT(ctx, &sorted, argc < 4 ? argc : 4, args);
    if (xb_pending_get(ctx) & XB_PENDING_UNWIND) break;
    int last = tries + 1 == SORT_TRIES; /* with a block */
    size_t at = 0;
    xb_seq_lock(a);
    const xb_array *was = seen.v.p, *copy = args[0].v.p;
    xb_item *items = xb_array_items(a); /* shared: items, as the snapshots */
    const xb_item *wasItems = xb_array_items(was), *copyItems = xb_array_items(copy);
    int same = sort_range(argc, argv, a->len, &at) == n && at == first &&
               memcmp(&items[first], &wasItems[first], n * sizeof(xb_item)) == 0;
    for (size_t k = first; (same || last) && k < first + n && k < a->len; ++k) {
      if (memcmp(&items[k], &wasItems[k], sizeof(xb_item)) != 0) continue; /* written meanwhile */
      xb_seq_store(&items[k], &copyItems[k]);
      xb_gc_write_item(a, k);
    }
    xb_seq_unlock(a);
    if (same || last) break;
  }
  xb_gc_root_pop(ctx, 6);
}

void xbf_ASORT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  if (argc < 1 || argv[0].type != XB_T_ARRAY) return;
  *ret = argv[0];
  if (xb_is_shared(argv[0].v.p)) {
    sort_shared(ctx, argc, argv);
    return;
  }
  const size_t len = ((const xb_array *)argv[0].v.p)->len;
  size_t first = 0, n = sort_range(argc, argv, len, &first);
  if (!n) return;
  size_t *pos = positions(first, n);
  xb_array *a = argv[0].v.p;
  if (argc < 4 || argv[3].type != XB_T_BLOCK) { /* no code runs: the array stays local */
    order_values(ctx, pos, first, n, xb_array_items(a));
    place(a, pos, first, n);
    free(pos);
    return;
  }
  xb_item call[3];
  xb_frame frame;
  xb_calls_begin(ctx, call, 3, &frame, &asort_proc);
  sorter s = {ctx, &argv[0], &argv[3], call, 0};
  xb_merge_sort(pos, pos + n, n, sort_less, &s);
  xb_calls_end(ctx, &frame, 3);
  if (!s.failed && xb_is_shared(argv[0].v.p)) { /* the block shared it (it stored it where others reach) */
    free(pos);
    sort_shared(ctx, argc, argv);
    return;
  }
  if (!s.failed) { /* a block may have shrunk the array: the positions still in it go first */
    a = argv[0].v.p;
    size_t kept = 0;
    for (size_t k = 0; k < n; ++k)
      if (pos[k] < a->len) pos[kept++] = pos[k];
    place(a, pos, first, kept);
  }
  free(pos);
}

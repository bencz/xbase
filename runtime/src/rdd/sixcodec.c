/* SIx's compression and cipher (rdd/six.h), byte for byte as the reference writes them.
 *
 * The compression is LZSS as Haruhiko Okumura published it (free to use), with a ring of 2048 bytes: the places of the
 * ring are kept in binary trees, one for each first byte, ordered by the XB_LZSS_MAX bytes from each place; a place
 * goes in as its byte comes, and the longest match met on its way in (the first one of that length) is the item
 * written for the bytes ahead. A match shorter than XB_LZSS_MIN goes as a byte. The ring starts as blanks, its first
 * place XB_LZSS_RING - XB_LZSS_MAX; the bytes ahead are kept after it too (its first XB_LZSS_MAX - 1 bytes again past
 * its end), so a match reads them straight. Expanding writes each byte into the ring as it comes, a match's bytes
 * included (a match may read the bytes it is writing). */
#include "rdd/six.h"

#include "core/bytes.h"

#include <stdlib.h>
#include <string.h>

#define LZ_NONE XB_LZSS_RING                  /* a link to no place */
#define LZ_ROOTS (XB_LZSS_RING + 1)           /* the trees' roots, by first byte, after the places */
#define LZ_MASK (XB_LZSS_RING - 1)
#define LZ_START (XB_LZSS_RING - XB_LZSS_MAX) /* where the ring starts to be written */
#define LZ_HIGH 0xF0                          /* the bits of a match's second byte that hold its place's high bits */
#define LZ_LENGTH 0x0F                        /* its bits that hold the length less XB_LZSS_MIN */

typedef struct lz_trees {
  unsigned char ring[XB_LZSS_RING + XB_LZSS_MAX - 1];
  int up[XB_LZSS_RING + 1], left[XB_LZSS_RING + 1], right[LZ_ROOTS + 256];
  int matchAt, matchLen;
} lz_trees;

/* The next input byte, -1 at the end. */
static int lz_get(xb_lzss_io *io) {
  if (io->in == io->inEnd && !io->fill(io)) return -1;
  return *io->in++;
}

static int lz_put(xb_lzss_io *io, unsigned char c) {
  if (io->outAt == io->outEnd && !io->flush(io, 0)) return 0;
  *io->outAt++ = c;
  return 1;
}

/* Place `r` goes into its tree; the longest match met on the way is matchAt, matchLen (a place equal over all
 * XB_LZSS_MAX bytes leaves the tree, `r` taking its links). */
static void lz_insert(lz_trees *t, int r) {
  const unsigned char *key = &t->ring[r];
  int p = LZ_ROOTS + key[0], cmp = 1;
  t->left[r] = t->right[r] = LZ_NONE;
  t->matchLen = 0;
  for (;;) {
    int *child = cmp >= 0 ? &t->right[p] : &t->left[p];
    if (*child == LZ_NONE) {
      *child = r;
      t->up[r] = p;
      return;
    }
    p = *child;
    int i = 1;
    while (i < XB_LZSS_MAX && (cmp = key[i] - t->ring[p + i]) == 0) ++i;
    if (i > t->matchLen) {
      t->matchAt = p;
      t->matchLen = i;
      if (i >= XB_LZSS_MAX) break;
    }
  }
  t->up[r] = t->up[p];
  t->left[r] = t->left[p];
  t->right[r] = t->right[p];
  t->up[t->left[p]] = r;
  t->up[t->right[p]] = r;
  if (t->right[t->up[p]] == p) t->right[t->up[p]] = r;
  else t->left[t->up[p]] = r;
  t->up[p] = LZ_NONE;
}

/* Place `p` leaves its tree (when in one): the greatest place of its left subtree takes its links. */
static void lz_remove(lz_trees *t, int p) {
  if (t->up[p] == LZ_NONE) return;
  int q;
  if (t->right[p] == LZ_NONE) {
    q = t->left[p];
  } else if (t->left[p] == LZ_NONE) {
    q = t->right[p];
  } else {
    q = t->left[p];
    if (t->right[q] != LZ_NONE) {
      do q = t->right[q];
      while (t->right[q] != LZ_NONE);
      t->right[t->up[q]] = t->left[q];
      t->up[t->left[q]] = t->up[q];
      t->left[q] = t->left[p];
      t->up[t->left[p]] = q;
    }
    t->right[q] = t->right[p];
    t->up[t->right[p]] = q;
  }
  t->up[q] = t->up[p];
  if (t->right[t->up[p]] == p) t->right[t->up[p]] = q;
  else t->left[t->up[p]] = q;
  t->up[p] = LZ_NONE;
}

/* The group of items so far (its flags byte first) to the output. */
static int lz_group(xb_lzss_io *io, const unsigned char *group, int n) {
  for (int i = 0; i < n; ++i)
    if (!lz_put(io, group[i])) return 0;
  return 1;
}

static int compress(xb_lzss_io *io, lz_trees *t) {
  for (int i = LZ_ROOTS; i < LZ_ROOTS + 256; ++i) t->right[i] = LZ_NONE;
  for (int i = 0; i < XB_LZSS_RING; ++i) t->up[i] = LZ_NONE;
  memset(t->ring, ' ', sizeof t->ring);
  int r = LZ_START, s = 0, len = 0, c;
  for (; len < XB_LZSS_MAX && (c = lz_get(io)) >= 0; ++len) t->ring[r + len] = (unsigned char)c;
  if (len == 0) return 1;
  for (int i = 1; i <= XB_LZSS_MAX; ++i) lz_insert(t, r - i);
  lz_insert(t, r);
  unsigned char group[1 + 2 * 8]; /* the flags, then up to eight items of two bytes */
  unsigned flag = 1;
  int n = 1;
  group[0] = 0;
  do {
    if (t->matchLen > len) t->matchLen = len;
    if (t->matchLen < XB_LZSS_MIN) {
      t->matchLen = 1;
      group[0] = (unsigned char)(group[0] | flag);
      group[n++] = t->ring[r];
    } else {
      group[n++] = (unsigned char)t->matchAt;
      group[n++] = (unsigned char)(((t->matchAt >> 4) & LZ_HIGH) | (t->matchLen - XB_LZSS_MIN));
    }
    flag <<= 1;
    if (flag > 0xFF) {
      if (!lz_group(io, group, n)) return 0;
      group[0] = 0;
      n = 1;
      flag = 1;
    }
    int taken = t->matchLen, i = 0;
    for (; i < taken && (c = lz_get(io)) >= 0; ++i) {
      lz_remove(t, s);
      t->ring[s] = (unsigned char)c;
      if (s < XB_LZSS_MAX - 1) t->ring[s + XB_LZSS_RING] = (unsigned char)c;
      s = (s + 1) & LZ_MASK;
      r = (r + 1) & LZ_MASK;
      lz_insert(t, r);
    }
    for (; i < taken; ++i) { /* the input ended: the bytes ahead run out */
      lz_remove(t, s);
      s = (s + 1) & LZ_MASK;
      r = (r + 1) & LZ_MASK;
      if (--len) lz_insert(t, r);
    }
  } while (len > 0);
  return n == 1 || lz_group(io, group, n);
}

int xb_lzss_compress(xb_lzss_io *io) {
  lz_trees *t = malloc(sizeof *t);
  if (!t) xb_gc_fatal("out of memory");
  int ok = compress(io, t);
  free(t);
  return ok && io->flush(io, 1);
}

int xb_lzss_expand(xb_lzss_io *io) {
  unsigned char ring[XB_LZSS_RING];
  memset(ring, ' ', sizeof ring);
  unsigned flags = 0;
  int r = LZ_START, c, high;
  for (;;) {
    flags >>= 1;
    if (!(flags & 0x100)) { /* a new group: its flags byte, and a bit that tells when its eight are done */
      if ((c = lz_get(io)) < 0) break;
      flags = (unsigned)c | 0xFF00;
    }
    if ((c = lz_get(io)) < 0) break;
    if (flags & 1) {
      if (!lz_put(io, (unsigned char)c)) return 0;
      ring[r] = (unsigned char)c;
      r = (r + 1) & LZ_MASK;
      continue;
    }
    if ((high = lz_get(io)) < 0) break; /* half a match: the end, as the reference reads it */
    int at = c | (high & LZ_HIGH) << 4, n = (high & LZ_LENGTH) + XB_LZSS_MIN;
    for (int k = 0; k < n; ++k) {
      unsigned char b = ring[(at + k) & LZ_MASK];
      if (!lz_put(io, b)) return 0;
      ring[r] = b;
      r = (r + 1) & LZ_MASK;
    }
  }
  return io->flush(io, 1);
}

/* The cipher. Each byte gets a 16-bit number: turned right by the number's low 3 bits, then the number's low byte
 * added (mod 256); deciphering undoes both. The numbers come from a 32-bit state multiplied by SIX_MULTIPLIER (mod
 * 2^32) before each byte but the first: a byte's number is the state's high half made odd, plus the next of the key's
 * SIX_WORDS overlapping little-endian 16-bit words (bytes 0-1, 1-2, ... 6-7, then again), mod 2^16. The first number,
 * and the state, come from those words folded in turn into a 32-bit seed (its halves exchanged, times SIX_FOLD, plus
 * the word), made odd: its low half is the first number, the seed with its halves exchanged the state. */
#define SIX_WORDS 7
#define SIX_MULTIPLIER 0x278DDE6Du
#define SIX_FOLD 17u
#define SIX_HALF 0xFFFFu

typedef struct six_numbers {
  const unsigned char *key;
  uint32_t state;
  unsigned number;
  int word;
} six_numbers;

static uint32_t halves_exchanged(uint32_t v) { return v << 16 | v >> 16; }

static void six_numbers_start(six_numbers *g, const unsigned char *key) {
  uint32_t seed = 0;
  for (int w = 0; w < SIX_WORDS; ++w) seed = halves_exchanged(seed) * SIX_FOLD + xb_get_le16(key + w);
  seed |= 1u;
  g->key = key;
  g->word = 0;
  g->number = seed & SIX_HALF;
  g->state = halves_exchanged(seed);
}

static void six_numbers_next(six_numbers *g) {
  g->state *= SIX_MULTIPLIER;
  g->number = ((g->state >> 16 | 1u) + xb_get_le16(g->key + g->word)) & SIX_HALF;
  g->word = (g->word + 1) % SIX_WORDS;
}

/* `c` (a byte) turned right by `n` bits, 0 to 8. */
static unsigned turned_right(unsigned c, unsigned n) { return (c >> n | c << (8 - n)) & 0xFFu; }

static void six_cipher(const unsigned char *src, unsigned char *dst, size_t n, const unsigned char *key, int back) {
  six_numbers g;
  six_numbers_start(&g, key);
  for (size_t i = 0; i < n; ++i, six_numbers_next(&g)) {
    unsigned turn = g.number & 7u, add = g.number & 0xFFu;
    dst[i] = (unsigned char)(back ? turned_right((src[i] - add) & 0xFFu, 8 - turn)
                                  : (turned_right(src[i], turn) + add) & 0xFFu);
  }
}

void xb_six_encrypt(const unsigned char *src, unsigned char *dst, size_t n, const unsigned char *key) {
  six_cipher(src, dst, n, key, 0);
}

void xb_six_decrypt(const unsigned char *src, unsigned char *dst, size_t n, const unsigned char *key) {
  six_cipher(src, dst, n, key, 1);
}

void xb_six_password_key(const char *password, size_t len, unsigned char *key) {
  unsigned char plain[XB_SIX_KEY] = {0};
  memcpy(plain, password, len < XB_SIX_KEY ? len : XB_SIX_KEY);
  xb_six_encrypt(plain, key, XB_SIX_KEY, plain);
}

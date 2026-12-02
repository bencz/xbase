/* The macro compiler: text to a tree (the compiler's expression grammar and
 * precedence, parser/Expressions.cpp), then the tree to code in the
 * compiler's evaluation order (xir/GenExpr.cpp).
 *
 * A compiled function is an array: item 1 its code (a string of bytes), the
 * other items its constants (numbers, strings, the functions of the
 * codeblocks it makes). The code starts with a header of two 32-bit words,
 * nparams and nslots (the parameters, the stack and one scratch item).
 * Operations are a byte, then their operands as 32-bit words in the host's
 * order (the code never leaves the process):
 *   MO_CONST k              push constant k (an item of the array)
 *   MO_MV_GET v             push the memory variable v (MO_MV_REF: a
 *                           reference to it); MO_MV_SET v pops a value into
 *                           it. v is a permanent name's number, or
 *                           XB_MACRO_NAMED | k for constant k, the name's
 *                           text: the code keeps no number another name may
 *                           take (core/memvar.c)
 *   MO_MV_FIELD v           an undeclared name read: the current work area's
 *                           field of the variable's name, else as MO_MV_GET
 *   MO_LOCAL_* s            the same for the codeblock's parameter s
 *   MO_CAPTURE_* k          the same for the codeblock's captured variable k:
 *                           a parameter of a codeblock around it (at any
 *                           depth), shared through a cell
 *   MO_FIELD a k            push field k (a name) of the work area of alias
 *                           a (XB_MACRO_NO_ALIAS: the current one;
 *                           XB_MACRO_STACK_ALIAS: the item it pops);
 *                           MO_FIELD_SET a k pops a value into it (with
 *                           XB_MACRO_STACK_ALIAS, the alias first, below)
 *   MO_AREA t               pops an alias and makes its work area current,
 *                           pushing the number of the one current before
 *                           (after the error of an alias that names none,
 *                           NIL, and a jump to t); MO_AREA_END pops a value
 *                           and that number, makes the area current again and
 *                           pushes the value
 *   MO_UNARY u, MO_BINARY b, MO_STEP inc   operators (macro.h)
 *   MO_JUMP t, MO_JUMP_FALSE t, MO_JUMP_TRUE t   t a code offset; the
 *                           conditional ones pop a condition
 *   MO_OPERATOR_JUMP k t    a jump to t when the top is an object whose class
 *                           overloads operator k (a string), popping nothing
 *   MO_POP, MO_PICK n (push a copy of the item n below the top), MO_INSERT n
 *                           (move the top n places down)
 *   MO_ARRAY n, MO_HASH n (n pairs), MO_INDEX, MO_INDEX_SET (pops base,
 *                           index, value), MO_REF_INDEX
 *   MO_CALL entry argc      the entry's address in the next pointer-sized
 *                           bytes; MO_NO_FUNC k argc: error 1001 on name k
 *   MO_SEND k argc          message k to the first of argc items
 *   MO_BLOCK k n s...       a codeblock running function k, with n captured
 *                           variables, each a parameter s of the function
 *                           making it (its slot moves into a cell) or, with
 *                           XB_MACRO_FROM_CAPTURE, one of its captures: a
 *                           codeblock sees the parameters of the codeblocks
 *                           around it (Clipper's macros see none of them)
 *   MO_MACRO set            `&`: pops the text (and, to set, a value)
 *   MO_RETURN               the top is the result */
#include "macro/macro.h"

#include "rdd/rdd.h"

#include <stddef.h>
#include <stdlib.h>
#include <string.h>

/* Nesting of expressions the parser follows, and height of the tree it
 * makes (a chain of operators, a[1][2]..., o:a:b...), before it calls the
 * text an error, so that parsing and generating keep the C stack small: the
 * compiler's limit (Parser::kMaxExprNesting). */
#define MAX_NESTING 1024

typedef enum nkind {
  N_NIL, N_TRUE, N_FALSE, N_NUMBER, N_STRING, N_VAR, N_ARG, N_FIELD, N_CALL, N_UNARY, N_BINARY, N_AND, N_OR,
  N_ASSIGN, N_INCDEC, N_IIF, N_REF, N_LIST, N_ARRAY, N_HASH, N_INDEX, N_BLOCK, N_SEND, N_MACRO, N_AREA,
} nkind;

typedef struct node node;
struct node {
  nkind kind;
  int op;                   /* N_UNARY, N_BINARY: MU_* / MB_*; N_ASSIGN: MB_* of a compound one, else -1;
                               N_INCDEC: 1 increment */
  int flag;                 /* N_INCDEC: prefix; N_SEND: written with arguments; N_VAR: M->name */
  int parens;               /* written ( expr ) */
  uint32_t height;          /* of the tree below it, for MAX_NESTING */
  const char *name;         /* N_VAR, N_CALL, N_SEND, N_FIELD: upper case, NUL-terminated (arena) */
  size_t nameLen;
  const char *alias;        /* N_FIELD, N_AREA: the alias as a name (NULL: `a`, else the current work area) */
  size_t aliasLen;
  const mtoken *tok;        /* N_NUMBER, N_STRING */
  node *a, *b, *c;          /* operands; N_FIELD, N_AREA: `a` the alias's expression, `b` N_AREA's body */
  node **list;              /* arguments, elements, body; N_HASH keys and values alternating; N_BLOCK params */
  uint32_t n;
};

/* Nodes and names live in an arena freed after compiling. */
typedef struct chunk {
  struct chunk *next;
  size_t used;
  max_align_t room[];
} chunk;
#define CHUNK_BYTES 8192

typedef struct parser {
  mlexer lx;
  chunk *arena;             /* the chunk allocations come from, then the others */
  int error;
  int depth;
} parser;

static void *alloc(parser *p, size_t n) {
  n = (n + sizeof(max_align_t) - 1) / sizeof(max_align_t) * sizeof(max_align_t);
  if (n > CHUNK_BYTES) { /* a chunk of its own, behind the current one */
    chunk *c = malloc(sizeof(chunk) + n);
    if (!c) xb_gc_fatal("out of memory");
    c->used = n;
    c->next = p->arena ? p->arena->next : NULL;
    if (p->arena) {
      p->arena->next = c;
    } else {
      p->arena = c;
      c->used = CHUNK_BYTES; /* full: the next allocation takes a new chunk */
    }
    return c->room;
  }
  if (!p->arena || CHUNK_BYTES - p->arena->used < n) {
    chunk *c = malloc(sizeof(chunk) + CHUNK_BYTES);
    if (!c) xb_gc_fatal("out of memory");
    c->next = p->arena;
    c->used = 0;
    p->arena = c;
  }
  void *at = (char *)p->arena->room + p->arena->used;
  p->arena->used += n;
  return at;
}

static node *mk(parser *p, nkind k) {
  node *n = alloc(p, sizeof *n);
  memset(n, 0, sizeof *n);
  n->kind = k;
  n->op = -1;
  return n;
}

static const char *upper_name(parser *p, const char *s, size_t len) {
  char *u = alloc(p, len + 1);
  for (size_t i = 0; i < len; ++i) u[i] = xb_ascii_upper(s[i]);
  u[len] = 0;
  return u;
}

/* A growing list of nodes. */
typedef struct nlist {
  node **v;
  uint32_t n, cap;
} nlist;

static void push(parser *p, nlist *l, node *x) {
  if (l->n == l->cap) {
    uint32_t cap = l->cap ? l->cap * 2 : 4;
    node **v = alloc(p, cap * sizeof *v);
    if (l->n) memcpy(v, l->v, l->n * sizeof *v);
    l->v = v;
    l->cap = cap;
  }
  l->v[l->n++] = x;
}

/* The current token; after an error, the end: every loop stops there. */
static mtok cur(const parser *p) { return p->error ? MT_END : p->lx.tok.kind; }
static void advance(parser *p) { xb_mlex_next(&p->lx); }
static int accept(parser *p, mtok k) {
  if (cur(p) != k) return 0;
  advance(p);
  return 1;
}
static void fail(parser *p) { p->error = 1; }
static void expect(parser *p, mtok k) {
  if (!accept(p, k)) fail(p);
}
/* The token `n` places after the current one. */
static mtoken peek(const parser *p, int n) {
  mlexer copy = p->lx;
  while (n-- > 0) xb_mlex_next(&copy);
  return copy.tok;
}
static mtok ahead(const parser *p) { return peek(p, 1).kind; }
/* `&name`, the identifier right after the `&` (no blanks between). */
static int at_amp_name(const parser *p) {
  mtoken t = peek(p, 1);
  return cur(p) == MT_AMP && t.kind == MT_IDENT && !t.spaceBefore;
}
static int is_word(const parser *p, const char *w) {
  const mtoken *t = &p->lx.tok;
  size_t n = strlen(w);
  if (t->kind != MT_IDENT || t->len != n) return 0;
  for (size_t i = 0; i < n; ++i)
    if (xb_ascii_upper(t->text[i]) != w[i]) return 0;
  return 1;
}
static const mtoken *keep(parser *p) {
  mtoken *t = alloc(p, sizeof *t);
  *t = p->lx.tok;
  return t;
}

static int is_lvalue(const node *n) {
  return n->kind == N_VAR || n->kind == N_FIELD || n->kind == N_INDEX || n->kind == N_MACRO ||
         (n->kind == N_SEND && !n->flag);
}

/* What `@` may pass by reference: a variable or an element, not parenthesized. */
static int is_ref_target(const node *n) { return (n->kind == N_VAR || n->kind == N_INDEX) && !n->parens; }

static node *parse_expr(parser *p);
static node *parse_postfix(parser *p);
static void fail(parser *p);

/* A node made from its operands (a, b, c and the list): its height, and an
 * error past the limit. */
static node *grown(parser *p, node *n) {
  uint32_t h = 0;
  const node *kids[3] = {n->a, n->b, n->c};
  for (int k = 0; k < 3; ++k)
    if (kids[k] && kids[k]->height > h) h = kids[k]->height;
  for (uint32_t k = 0; k < n->n && n->list; ++k)
    if (n->list[k]->height > h) h = n->list[k]->height;
  n->height = h + 1;
  if (n->height > MAX_NESTING) fail(p);
  return n;
}

static int enter(parser *p) {
  if (++p->depth > MAX_NESTING) {
    fail(p);
    return 0;
  }
  return 1;
}

static node *parse_assign(parser *p);

/* Arguments or elements up to `close`; an empty one is NIL. `refs`: `@` may
 * pass a variable or an element by reference. */
static void parse_args(parser *p, nlist *out, mtok close, int refs) {
  if (cur(p) == close) return;
  for (;;) {
    if (cur(p) == MT_COMMA || cur(p) == close) {
      push(p, out, mk(p, N_NIL));
    } else if (cur(p) == MT_AT && ahead(p) == MT_IDENT && peek(p, 2).kind == MT_LPAREN) {
      push(p, out, parse_expr(p)); /* @name(): a value, which an operator or a message may follow */
    } else if (cur(p) == MT_AT) {
      advance(p);
      node *r = mk(p, N_REF);
      r->a = parse_postfix(p);
      if (!refs || !is_ref_target(r->a)) fail(p);
      push(p, out, grown(p, r));
    } else {
      push(p, out, parse_expr(p));
    }
    if (!accept(p, MT_COMMA)) break;
  }
}

static node *list_node(parser *p, nkind k, const nlist *l) {
  node *n = mk(p, k);
  n->list = l->v;
  n->n = l->n;
  return grown(p, n);
}

/* {| params | exprs }, {=>}, { k => v, ... } or { elems } (the brace is current). */
static node *parse_braced(parser *p) {
  advance(p);
  if (accept(p, MT_PIPE)) {
    nlist params = {0}, body = {0};
    if (cur(p) != MT_PIPE) {
      do {
        if (cur(p) != MT_IDENT) {
          fail(p);
          break;
        }
        node *v = mk(p, N_VAR);
        v->name = upper_name(p, p->lx.tok.text, p->lx.tok.len);
        v->nameLen = p->lx.tok.len;
        push(p, &params, v);
        advance(p);
      } while (accept(p, MT_COMMA));
    }
    expect(p, MT_PIPE);
    do {
      push(p, &body, parse_expr(p));
    } while (accept(p, MT_COMMA));
    expect(p, MT_RBRACE);
    node *b = list_node(p, N_BLOCK, &body);
    b->a = list_node(p, N_LIST, &params);
    return b;
  }
  if (accept(p, MT_FATARROW)) {
    expect(p, MT_RBRACE);
    return mk(p, N_HASH);
  }
  nlist elems = {0};
  if (cur(p) == MT_COMMA || cur(p) == MT_RBRACE || cur(p) == MT_AT) {
    parse_args(p, &elems, MT_RBRACE, 0);
    expect(p, MT_RBRACE);
    return list_node(p, N_ARRAY, &elems);
  }
  node *first = parse_expr(p);
  if (accept(p, MT_FATARROW)) {
    nlist kv = {0};
    push(p, &kv, first);
    push(p, &kv, parse_expr(p));
    while (accept(p, MT_COMMA)) {
      push(p, &kv, parse_expr(p));
      expect(p, MT_FATARROW);
      push(p, &kv, parse_expr(p));
    }
    expect(p, MT_RBRACE);
    node *h = list_node(p, N_HASH, &kv);
    h->n /= 2;
    return h;
  }
  push(p, &elems, first);
  if (accept(p, MT_COMMA)) {
    nlist rest = {0};
    parse_args(p, &rest, MT_RBRACE, 0);
    if (rest.n == 0) push(p, &rest, mk(p, N_NIL)); /* { a, } has a NIL last */
    for (uint32_t k = 0; k < rest.n; ++k) push(p, &elems, rest.v[k]);
  }
  expect(p, MT_RBRACE);
  return list_node(p, N_ARRAY, &elems);
}

/* What follows `->` after an alias (`alias` as a name, else the expression `area`, else none: FIELD->): a field
 * name, or with an alias a parenthesized expression (list) evaluated with its work area current. */
static node *parse_aliased(parser *p, node *area, const char *alias, size_t aliasLen) {
  node *n;
  if (cur(p) == MT_LPAREN && (area || alias)) {
    advance(p);
    nlist body = {0};
    push(p, &body, parse_expr(p));
    while (accept(p, MT_COMMA)) push(p, &body, parse_expr(p));
    expect(p, MT_RPAREN);
    n = mk(p, N_AREA);
    n->b = body.n == 1 ? body.v[0] : list_node(p, N_LIST, &body);
  } else if (cur(p) == MT_IDENT) {
    n = mk(p, N_FIELD);
    n->name = upper_name(p, p->lx.tok.text, p->lx.tok.len);
    n->nameLen = p->lx.tok.len;
    advance(p);
  } else {
    fail(p);
    return mk(p, N_NIL);
  }
  n->a = area;
  n->alias = alias;
  n->aliasLen = aliasLen;
  return grown(p, n);
}

/* A name's node: M->name and MEMVAR->name are memory variables; alias->name a field of the alias's work area,
 * FIELD->name (and _FIELD->name) one of the current work area, FIELD->alias->name one of the alias's. */
static node *parse_name(parser *p) {
  const mtoken t = p->lx.tok;
  advance(p);
  node *v = mk(p, N_VAR);
  v->name = upper_name(p, t.text, t.len);
  v->nameLen = t.len;
  if (!accept(p, MT_ARROW)) return v;
  if ((!strcmp(v->name, "M") || !strcmp(v->name, "MEMVAR")) && cur(p) == MT_IDENT) {
    v->flag = 1;
    v->name = upper_name(p, p->lx.tok.text, p->lx.tok.len);
    v->nameLen = p->lx.tok.len;
    advance(p);
    return v;
  }
  if (strcmp(v->name, "FIELD") && strcmp(v->name, "_FIELD")) return parse_aliased(p, NULL, v->name, v->nameLen);
  if (cur(p) != MT_IDENT || ahead(p) != MT_ARROW) return parse_aliased(p, NULL, NULL, 0);
  const char *alias = upper_name(p, p->lx.tok.text, p->lx.tok.len); /* FIELD->alias->name, not ->( expr ) */
  size_t aliasLen = p->lx.tok.len;
  advance(p);
  advance(p);
  if (cur(p) != MT_IDENT) fail(p);
  return parse_aliased(p, NULL, alias, aliasLen);
}

/* A macro inside the macro, `&name` or `&name.` (the `&` is current): the
 * variable holding its text. The text was substituted before it was
 * compiled, so a name joined to other identifiers (`&name.suffix`,
 * `prefix&name.`) is one substitution could not make: an error, as in
 * Clipper. */
static node *parse_macro_name(parser *p) {
  advance(p);
  node *v = mk(p, N_VAR);
  v->name = upper_name(p, p->lx.tok.text, p->lx.tok.len);
  v->nameLen = p->lx.tok.len;
  advance(p);
  if (cur(p) == MT_DOT && !p->lx.tok.spaceBefore) advance(p); /* the dot ends the name */
  if (cur(p) == MT_IDENT && !p->lx.tok.spaceBefore) fail(p);
  return v;
}

static node *parse_primary(parser *p) {
  const mtoken *t = &p->lx.tok;
  switch (t->kind) {
  case MT_NUMBER:
  case MT_STRING: {
    node *n = mk(p, t->kind == MT_NUMBER ? N_NUMBER : N_STRING);
    n->tok = keep(p);
    advance(p);
    return n;
  }
  case MT_AT: { /* @name(): a function reference; what follows (:Name) applies to it */
    advance(p);
    node *r = mk(p, N_REF);
    r->a = parse_primary(p);
    if (r->a->kind != N_CALL || r->a->n != 0) fail(p);
    return grown(p, r);
  }
  case MT_TRUE: advance(p); return mk(p, N_TRUE);
  case MT_FALSE: advance(p); return mk(p, N_FALSE);
  case MT_LBRACE: return parse_braced(p);
  case MT_LPAREN: {
    advance(p);
    node *e = parse_expr(p);
    if (cur(p) == MT_COMMA) {
      nlist l = {0};
      push(p, &l, e);
      while (accept(p, MT_COMMA)) push(p, &l, parse_expr(p));
      e = list_node(p, N_LIST, &l);
    }
    expect(p, MT_RPAREN);
    e->parens = 1;
    if (accept(p, MT_ARROW)) return parse_aliased(p, e, NULL, 0); /* ( expr )->: the work area it names */
    return e;
  }
  case MT_AMP: { /* a macro inside the macro: &( expr ), or a macro name; before ->, the text is an alias */
    node *m = mk(p, N_MACRO);
    if (at_amp_name(p)) {
      m->a = parse_macro_name(p);
    } else if (ahead(p) == MT_LPAREN) {
      advance(p);
      advance(p);
      m->a = parse_expr(p);
      expect(p, MT_RPAREN);
    } else {
      fail(p);
      return m;
    }
    if (accept(p, MT_ARROW)) return parse_aliased(p, m->a, NULL, 0);
    return grown(p, m);
  }
  case MT_IDENT: {
    mtoken amp = peek(p, 1), after = peek(p, 2);
    if (amp.kind == MT_AMP && !amp.spaceBefore && after.kind == MT_IDENT && !after.spaceBefore) { /* prefix&name */
      fail(p);
      return mk(p, N_NIL);
    }
    if (ahead(p) == MT_LPAREN) {
      const char *name = upper_name(p, t->text, t->len);
      size_t len = t->len;
      advance(p);
      advance(p);
      nlist args = {0};
      int iif = !strcmp(name, "IIF") || !strcmp(name, "IF");
      parse_args(p, &args, MT_RPAREN, !iif);
      expect(p, MT_RPAREN);
      if (iif) {
        if (args.n != 3) {
          fail(p);
          return mk(p, N_NIL);
        }
        node *n = mk(p, N_IIF);
        n->a = args.v[0];
        n->b = args.v[1];
        n->c = args.v[2];
        return grown(p, n);
      }
      node *c = list_node(p, N_CALL, &args);
      c->name = name;
      c->nameLen = len;
      return c;
    }
    if (is_word(p, "NIL")) {
      advance(p);
      return mk(p, N_NIL);
    }
    return parse_name(p);
  }
  default:
    fail(p);
    return mk(p, N_NIL);
  }
}

static node *parse_postfix(parser *p) {
  node *e = parse_primary(p);
  for (;;) {
    if (accept(p, MT_LBRACKET)) { /* a[i], a[i, j] == a[i][j] */
      do {
        node *ix = mk(p, N_INDEX);
        ix->a = e;
        ix->b = parse_expr(p);
        e = grown(p, ix);
      } while (accept(p, MT_COMMA));
      expect(p, MT_RBRACKET);
    } else if (accept(p, MT_COLON)) {
      if (cur(p) != MT_IDENT) {
        fail(p);
        return e;
      }
      node *s = mk(p, N_SEND);
      s->a = e;
      s->name = upper_name(p, p->lx.tok.text, p->lx.tok.len);
      s->nameLen = p->lx.tok.len;
      advance(p);
      if (accept(p, MT_LPAREN)) {
        nlist args = {0};
        parse_args(p, &args, MT_RPAREN, 0);
        expect(p, MT_RPAREN);
        s->flag = 1;
        s->list = args.v;
        s->n = args.n;
      }
      e = grown(p, s);
    } else {
      break;
    }
  }
  while (cur(p) == MT_INC || cur(p) == MT_DEC) {
    node *n = mk(p, N_INCDEC);
    n->op = cur(p) == MT_INC;
    advance(p);
    if (!is_lvalue(e)) fail(p);
    n->a = e;
    e = grown(p, n);
  }
  return e;
}

static node *parse_unary(parser *p) {
  if (!enter(p)) return mk(p, N_NIL);
  node *e;
  mtok k = cur(p);
  if (k == MT_MINUS || k == MT_PLUS || k == MT_TILDE) {
    advance(p);
    e = mk(p, N_UNARY);
    e->op = k == MT_MINUS ? MU_NEG : k == MT_TILDE ? MU_BITNOT : -1; /* -1: unary plus, the value as it is */
    e->a = parse_unary(p);
  } else if (k == MT_INC || k == MT_DEC) {
    advance(p);
    e = mk(p, N_INCDEC);
    e->op = k == MT_INC;
    e->flag = 1;
    e->a = parse_unary(p);
    if (!is_lvalue(e->a)) fail(p);
  } else {
    e = parse_postfix(p);
  }
  --p->depth;
  return grown(p, e);
}

/* The binary operators below .NOT., a level per row from the lowest (the
 * compiler's table). */
static const struct {
  mtok tok;
  int op;
} levels[][6] = {
  {{MT_PIPE, MB_BITOR}},
  {{MT_BITXOR, MB_BITXOR}},
  {{MT_AMP, MB_BITAND}},
  {{MT_EQ, MB_EQ}, {MT_EXACTEQ, MB_EXACTEQ}, {MT_NE, MB_NE}},
  {{MT_LT, MB_LT}, {MT_LE, MB_LE}, {MT_GT, MB_GT}, {MT_GE, MB_GE}, {MT_DOLLAR, MB_IN}},
  {{MT_SHL, MB_SHL}, {MT_SHR, MB_SHR}},
  {{MT_PLUS, MB_ADD}, {MT_MINUS, MB_SUB}},
  {{MT_STAR, MB_MUL}, {MT_SLASH, MB_DIV}, {MT_PERCENT, MB_MOD}},
  {{MT_POWER, MB_POW}},
};
#define LEVELS (sizeof levels / sizeof levels[0])

static node *parse_binary(parser *p, size_t level) {
  if (level == LEVELS) return parse_unary(p);
  node *lhs = parse_binary(p, level + 1);
  for (;;) {
    int op = -1;
    for (size_t k = 0; k < 6 && levels[level][k].tok != MT_END; ++k)
      if (cur(p) == levels[level][k].tok) op = levels[level][k].op;
    if (op < 0) return lhs;
    advance(p);
    node *b = mk(p, N_BINARY);
    b->op = op;
    b->a = lhs;
    b->b = parse_binary(p, level + 1);
    lhs = grown(p, b);
  }
}

static node *parse_not(parser *p) {
  if (cur(p) != MT_NOT) return parse_binary(p, 0);
  if (!enter(p)) return mk(p, N_NIL);
  advance(p);
  node *n = mk(p, N_UNARY);
  n->op = MU_NOT;
  n->a = parse_not(p);
  --p->depth;
  return grown(p, n);
}

static node *parse_and(parser *p) {
  node *lhs = parse_not(p);
  while (accept(p, MT_AND)) {
    node *n = mk(p, N_AND);
    n->a = lhs;
    n->b = parse_not(p);
    lhs = grown(p, n);
  }
  return lhs;
}

static node *parse_or(parser *p) {
  node *lhs = parse_and(p);
  while (accept(p, MT_OR)) {
    node *n = mk(p, N_OR);
    n->a = lhs;
    n->b = parse_and(p);
    lhs = grown(p, n);
  }
  return lhs;
}

static int compound_op(mtok k) {
  switch (k) {
  case MT_PLUSEQ: return MB_ADD;
  case MT_MINUSEQ: return MB_SUB;
  case MT_MULEQ: return MB_MUL;
  case MT_DIVEQ: return MB_DIV;
  case MT_MODEQ: return MB_MOD;
  case MT_POWEQ: return MB_POW;
  case MT_ANDEQ: return MB_BITAND;
  case MT_OREQ: return MB_BITOR;
  case MT_XOREQ: return MB_BITXOR;
  case MT_SHLEQ: return MB_SHL;
  case MT_SHREQ: return MB_SHR;
  default: return -2;
  }
}

static node *parse_assign(parser *p) {
  node *lhs = parse_or(p);
  int op = cur(p) == MT_ASSIGN ? -1 : compound_op(cur(p));
  if (op == -2) return lhs;
  if (!enter(p)) return lhs;
  advance(p);
  if (!is_lvalue(lhs)) fail(p);
  node *a = mk(p, N_ASSIGN);
  a->op = op;
  a->a = lhs;
  a->b = parse_assign(p); /* right associative */
  --p->depth;
  return grown(p, a);
}

static node *parse_expr(parser *p) { return parse_assign(p); }

/* Code generation. */

/* A function being generated: the expression, or a codeblock of it. */
typedef struct fn {
  const node *params;       /* the codeblock's N_LIST of parameters (N_VAR), or NULL */
  uint32_t nparams;
  struct fn *parent;        /* the function making this codeblock, or NULL */
  const char **capName;     /* the variables captured (names of a parameter around it) and where each comes from */
  uint32_t *capFrom;        /* (an MO_BLOCK source) */
  uint32_t ncap, capCap;
  unsigned char *code;
  size_t len, cap;
  xb_item self;             /* the function's array (rooted while generated) */
  uint32_t depth, maxDepth; /* the stack */
} fn;

/* For Type(): names are checked against the work area `area` (the current one, or that of the alias->( expr ) being
 * generated; AREA_UNKNOWN inside one whose alias is an expression, where nothing is checked). */
#define AREA_UNKNOWN UINT32_MAX
typedef struct gen {
  xb_ctx *ctx;
  uint32_t flags;
  uint32_t area;
} gen;

static void bytes(fn *f, const void *p, size_t n) {
  if (f->cap - f->len < n) {
    size_t cap = f->cap ? f->cap : 256;
    while (cap - f->len < n) cap *= 2;
    unsigned char *c = realloc(f->code, cap);
    if (!c) xb_gc_fatal("out of memory");
    f->code = c;
    f->cap = cap;
  }
  memcpy(f->code + f->len, p, n);
  f->len += n;
}
static void word(fn *f, uint32_t w) { bytes(f, &w, 4); }

/* Emits `op`, which pops `pops` items and pushes `pushes`. */
static void emit(fn *f, mop op, uint32_t pops, uint32_t pushes) {
  unsigned char b = (unsigned char)op;
  bytes(f, &b, 1);
  f->depth = f->depth - pops + pushes;
  if (f->depth > f->maxDepth) f->maxDepth = f->depth;
}
static void emit1(fn *f, mop op, uint32_t operand, uint32_t pops, uint32_t pushes) {
  emit(f, op, pops, pushes);
  word(f, operand);
}
/* A jump to be patched: its operand's offset. */
static size_t emit_jump(fn *f, mop op) {
  emit1(f, op, 0, op == MO_JUMP ? 0 : 1, 0);
  return f->len - 4;
}
static void patch(fn *f, size_t at) {
  uint32_t to = (uint32_t)f->len;
  memcpy(f->code + at, &to, 4);
}

/* A new constant of the function (`value` rooted): its index in the
 * function's array. */
static uint32_t add_const(fn *f, const xb_item *value) {
  xb_array *a = f->self.v.p;
  size_t k = a->len;
  xb_array_resize(a, k + 1);
  xb_array_items(a)[k] = *value;
  xb_gc_write_item(a, k);
  return (uint32_t)k;
}
static uint32_t add_string(fn *f, const char *s, size_t len) {
  xb_array *a = f->self.v.p;
  size_t k = a->len;
  xb_array_resize(a, k + 1); /* room first: the string is reachable as soon as it exists */
  xb_set_str(&xb_array_items(a)[k], xb_str_new(s, len));
  xb_gc_write_item(a, k);
  return (uint32_t)k;
}

/* The MO_MV_* operand of the memory variable `name` (upper case): see the top of the file. */
static uint32_t memvar_operand(fn *f, const char *name, size_t len) {
  uint32_t id;
  return xb_memvar_permanent(name, len, &id) ? id : XB_MACRO_NAMED | add_string(f, name, len);
}

/* Whether a name is a parameter of the codeblock `f`, and which one; any
 * other name is a memory variable. */
static int param_of(const fn *f, const char *name, uint32_t *index) {
  for (uint32_t k = 0; f->params && k < f->nparams; ++k)
    if (!strcmp(f->params->list[k]->name, name)) {
      *index = k;
      return 1;
    }
  return 0;
}

/* Whether a name is a parameter of a codeblock around `f` (at any depth), and which of f's captures it is: captured
 * now when it is not yet, and by every codeblock between (a capture of a capture). */
static int capture_of(fn *f, const char *name, uint32_t *index) {
  if (!f->parent) return 0;
  for (uint32_t k = 0; k < f->ncap; ++k)
    if (!strcmp(f->capName[k], name)) {
      *index = k;
      return 1;
    }
  uint32_t from;
  if (!param_of(f->parent, name, &from)) {
    if (!capture_of(f->parent, name, &from)) return 0;
    from |= XB_MACRO_FROM_CAPTURE;
  }
  if (f->ncap == f->capCap) {
    f->capCap = f->capCap ? 2 * f->capCap : 4;
    f->capName = realloc(f->capName, f->capCap * sizeof *f->capName);
    f->capFrom = realloc(f->capFrom, f->capCap * sizeof *f->capFrom);
    if (!f->capName || !f->capFrom) xb_gc_fatal("out of memory");
  }
  f->capName[f->ncap] = name;
  f->capFrom[f->ncap] = from;
  *index = f->ncap++;
  return 1;
}

static void gen_expr(gen *g, fn *f, const node *n);

/* Loads a variable: the codeblock's parameter, or one of a codeblock around it, else a memory variable. */
static void gen_load(gen *g, fn *f, const node *v) {
  if (v->kind == N_ARG) {
    emit1(f, MO_LOCAL_GET, 0, 0, 1);
    return;
  }
  uint32_t index;
  if (!v->flag && param_of(f, v->name, &index)) {
    emit1(f, MO_LOCAL_GET, index, 0, 1);
    return;
  }
  if (!v->flag && capture_of(f, v->name, &index)) {
    emit1(f, MO_CAPTURE_GET, index, 0, 1);
    return;
  }
  uint32_t id = memvar_operand(f, v->name, v->nameLen);
  int exists = xb_memvar_exists_named(g->ctx, v->name, v->nameLen);
  if (v->flag) { /* M->name */
    if (!exists) g->flags |= XB_MACRO_NO_VAR;
    emit1(f, MO_MV_GET, id, 0, 1);
    return;
  }
  if (g->area != AREA_UNKNOWN && !exists) {
    const xb_area *a = xb_area_at(g->ctx, g->area);
    if (!a || xb_area_field_index(a, v->name, v->nameLen) < 0) g->flags |= XB_MACRO_NO_VAR;
  }
  emit1(f, MO_MV_FIELD, id, 0, 1);
}

/* The number of the work area an alias names, 0 for none. */
static uint32_t area_of(gen *g, const char *alias, size_t len) {
  return xb_area_number(xb_area_named(g->ctx, alias, len));
}

/* A field's alias and name operands (with an alias by name, the field must be there now for Type()). */
static void field_operands(gen *g, fn *f, const node *v) {
  if (v->a) {
    word(f, XB_MACRO_STACK_ALIAS);
  } else {
    uint32_t n = v->alias ? area_of(g, v->alias, v->aliasLen) : g->area;
    const xb_area *a = n == AREA_UNKNOWN ? NULL : xb_area_at(g->ctx, n);
    if (n != AREA_UNKNOWN && (!a || xb_area_field_index(a, v->name, v->nameLen) < 0)) g->flags |= XB_MACRO_NO_VAR;
    word(f, v->alias ? add_string(f, v->alias, v->aliasLen) : XB_MACRO_NO_ALIAS);
  }
  word(f, add_string(f, v->name, v->nameLen));
}

/* Assigns to a field whose alias is an expression, evaluated once: after the value of a plain assignment, before
 * the field's value otherwise (genFieldAssign). The alias stays below the value MO_FIELD_SET stores. */
static void gen_field_assign(gen *g, fn *f, const node *target, const node *value, int op, int incdec, int inc,
                             int prefix) {
  if (!incdec && op < 0) {
    gen_expr(g, f, value);
    emit1(f, MO_PICK, 0, 0, 1);
    gen_expr(g, f, target->a);
    emit1(f, MO_INSERT, 1, 1, 1); /* value, alias, value */
  } else {
    gen_expr(g, f, target->a);
    emit1(f, MO_PICK, 0, 0, 1);
    emit(f, MO_FIELD, 1, 1); /* alias, old value */
    field_operands(g, f, target);
    if (incdec && !prefix) {
      emit1(f, MO_INSERT, 1, 1, 1);
      emit1(f, MO_PICK, 1, 0, 1);
      emit1(f, MO_STEP, (uint32_t)inc, 1, 1); /* old value, alias, new value */
    } else {
      if (incdec) {
        emit1(f, MO_STEP, (uint32_t)inc, 1, 1);
      } else {
        gen_expr(g, f, value);
        emit1(f, MO_BINARY, (uint32_t)op, 2, 1);
      }
      emit1(f, MO_PICK, 0, 0, 1);
      emit1(f, MO_INSERT, 2, 1, 1); /* new value, alias, new value */
    }
  }
  emit(f, MO_FIELD_SET, 2, 0);
  field_operands(g, f, target);
}

/* Stores the top item (popped) into a variable. */
static void gen_store(fn *f, const node *v) {
  uint32_t index;
  if (!v->flag && param_of(f, v->name, &index)) {
    emit1(f, MO_LOCAL_SET, index, 1, 0);
    return;
  }
  if (!v->flag && capture_of(f, v->name, &index)) {
    emit1(f, MO_CAPTURE_SET, index, 1, 0);
    return;
  }
  emit1(f, MO_MV_SET, memvar_operand(f, v->name, v->nameLen), 1, 0);
}

static void gen_list(gen *g, fn *f, node *const *list, uint32_t n) {
  for (uint32_t k = 0; k < n; ++k) gen_expr(g, f, list[k]);
}

/* A left side of .AND. or .OR. that is a condition by its form (a comparison, a negation, a logical literal, another
 * .AND. or .OR.), never asked for the operator: the compiler's rule (Generator::logicalForm). */
static int logical_form(const node *n) {
  switch (n->kind) {
  case N_TRUE: case N_FALSE: case N_AND: case N_OR: return 1;
  case N_UNARY: return n->op == MU_NOT;
  case N_BINARY: return n->op >= MB_EQ && n->op <= MB_IN;
  default: return 0;
  }
}

/* A condition: jumps to the returned patch point when it is `when` (the
 * compiler's genCond: lists see through, a literal decides alone; anything
 * else, a .NOT. too, whose class may overload it, is a value that must be
 * logical). Returns SIZE_MAX when it never jumps. */
static size_t gen_cond(gen *g, fn *f, const node *n, int when) {
  switch (n->kind) {
  case N_TRUE:
  case N_FALSE:
    if ((n->kind == N_TRUE) != when) return SIZE_MAX;
    return emit_jump(f, MO_JUMP);
  case N_LIST:
    for (uint32_t k = 0; k + 1 < n->n; ++k) {
      gen_expr(g, f, n->list[k]);
      emit(f, MO_POP, 1, 0);
    }
    return gen_cond(g, f, n->list[n->n - 1], when);
  default: /* .NOT. too: a class may overload it, whose result is then tested */
    break;
  }
  gen_expr(g, f, n);
  return emit_jump(f, when ? MO_JUMP_TRUE : MO_JUMP_FALSE);
}

static void patch_if(fn *f, size_t at) {
  if (at != SIZE_MAX) patch(f, at);
}

/* Assigns to a target, in the compiler's order (genAssign, genIndexAssign,
 * genSendAssign), for N_ASSIGN (`value`, `op` -1 or a compound one) and
 * N_INCDEC. The result is left on the stack. */
static void gen_assign(gen *g, fn *f, const node *target, const node *value, int op, int incdec, int inc,
                       int prefix) {
  int plain = !incdec && op < 0;
  switch (target->kind) {
  case N_FIELD:
    if (target->a) {
      gen_field_assign(g, f, target, value, op, incdec, inc, prefix);
      return;
    }
    if (plain) {
      gen_expr(g, f, value);
    } else {
      gen_expr(g, f, target);
      if (incdec) {
        if (!prefix) emit1(f, MO_PICK, 0, 0, 1);
        emit1(f, MO_STEP, (uint32_t)inc, 1, 1);
      } else {
        gen_expr(g, f, value);
        emit1(f, MO_BINARY, (uint32_t)op, 2, 1);
      }
    }
    if (!incdec || prefix) emit1(f, MO_PICK, 0, 0, 1);
    emit(f, MO_FIELD_SET, 1, 0);
    field_operands(g, f, target);
    return;
  case N_VAR:
    if (plain) {
      gen_expr(g, f, value);
    } else {
      gen_load(g, f, target);
      if (incdec) {
        if (!prefix) emit1(f, MO_PICK, 0, 0, 1);
        emit1(f, MO_STEP, (uint32_t)inc, 1, 1);
      } else {
        gen_expr(g, f, value);
        emit1(f, MO_BINARY, (uint32_t)op, 2, 1);
      }
    }
    if (!incdec || prefix) emit1(f, MO_PICK, 0, 0, 1);
    gen_store(f, target);
    return;
  case N_INDEX:
    if (plain) {
      gen_expr(g, f, value);
      gen_expr(g, f, target->a);
      gen_expr(g, f, target->b);
      emit1(f, MO_PICK, 2, 0, 1);
      emit(f, MO_INDEX_SET, 3, 0);
      return;
    }
    gen_expr(g, f, target->a);
    gen_expr(g, f, target->b);
    emit1(f, MO_PICK, 1, 0, 1);
    emit1(f, MO_PICK, 1, 0, 1);
    emit(f, MO_INDEX, 2, 1);
    if (incdec && !prefix) { /* keeps the old value below base and index */
      emit1(f, MO_INSERT, 2, 1, 1);
      emit1(f, MO_PICK, 2, 0, 1);
      emit1(f, MO_STEP, (uint32_t)inc, 1, 1);
      emit(f, MO_INDEX_SET, 3, 0);
      return;
    }
    if (incdec) {
      emit1(f, MO_STEP, (uint32_t)inc, 1, 1);
    } else {
      gen_expr(g, f, value);
      emit1(f, MO_BINARY, (uint32_t)op, 2, 1);
    }
    emit1(f, MO_INSERT, 2, 1, 1);
    emit1(f, MO_PICK, 2, 0, 1);
    emit(f, MO_INDEX_SET, 3, 0);
    return;
  case N_SEND: {
    char setter[256];
    if (target->nameLen + 2 > sizeof setter) { /* longer than a name the send could find */
      g->flags |= XB_MACRO_SYNTAX;
      return;
    }
    setter[0] = '_';
    memcpy(setter + 1, target->name, target->nameLen + 1);
    uint32_t set = add_string(f, setter, target->nameLen + 1);
    gen_expr(g, f, target->a);
    if (plain) {
      gen_expr(g, f, value);
      emit1(f, MO_SEND, set, 2, 1);
      word(f, 2);
      return;
    }
    emit1(f, MO_PICK, 0, 0, 1);
    emit1(f, MO_SEND, add_string(f, target->name, target->nameLen), 1, 1);
    word(f, 1);
    if (incdec && !prefix) {
      emit1(f, MO_INSERT, 1, 1, 1);
      emit1(f, MO_PICK, 1, 0, 1);
      emit1(f, MO_STEP, (uint32_t)inc, 1, 1);
      emit1(f, MO_SEND, set, 2, 1);
      word(f, 2);
      emit(f, MO_POP, 1, 0);
      return;
    }
    if (incdec) {
      emit1(f, MO_STEP, (uint32_t)inc, 1, 1);
    } else {
      gen_expr(g, f, value);
      emit1(f, MO_BINARY, (uint32_t)op, 2, 1);
    }
    emit1(f, MO_SEND, set, 2, 1);
    word(f, 2);
    return;
  }
  case N_MACRO:
    if (plain) {
      gen_expr(g, f, value);
      gen_expr(g, f, target->a);
      emit1(f, MO_PICK, 1, 0, 1);
      emit1(f, MO_MACRO, 1, 2, 0);
      return;
    }
    gen_expr(g, f, target->a);
    emit1(f, MO_PICK, 0, 0, 1);
    emit1(f, MO_MACRO, 0, 1, 1);
    if (incdec && !prefix) {
      emit1(f, MO_INSERT, 1, 1, 1);
      emit1(f, MO_PICK, 1, 0, 1);
      emit1(f, MO_STEP, (uint32_t)inc, 1, 1);
      emit1(f, MO_MACRO, 1, 2, 0);
      return;
    }
    if (incdec) {
      emit1(f, MO_STEP, (uint32_t)inc, 1, 1);
    } else {
      gen_expr(g, f, value);
      emit1(f, MO_BINARY, (uint32_t)op, 2, 1);
    }
    emit1(f, MO_INSERT, 1, 1, 1);
    emit1(f, MO_PICK, 1, 0, 1);
    emit1(f, MO_MACRO, 1, 2, 0);
    return;
  default:
    g->flags |= XB_MACRO_SYNTAX;
    return;
  }
}

static void fn_init(gen *g, fn *f, const node *params, int block) {
  memset(f, 0, sizeof *f);
  f->params = params;
  f->nparams = params ? params->n : 0;
  xb_set_array(&f->self, xb_array_alloc(block ? 2 : 1)); /* item 1: the code, stored when it is complete */
  xb_gc_root_push(g->ctx, &f->self);
}

/* The function's code becomes item 1 of its array; `*out` takes the array. */
static void fn_finish(gen *g, fn *f, xb_item *out) {
  emit(f, MO_RETURN, 1, 0);
  fn header = {0};
  word(&header, f->nparams);
  word(&header, f->nparams + f->maxDepth + 1); /* + the scratch item */
  bytes(&header, f->code, f->len);
  xb_array *a = f->self.v.p;
  xb_set_str(&xb_array_items(a)[0], xb_str_new((const char *)header.code, header.len));
  xb_gc_write_item(a, 0);
  *out = f->self;
  xb_gc_root_pop(g->ctx, 1);
  free(header.code);
  free(f->code);
}

/* Trees: the bytes of xbrt.h's format, in a buffer (an fn's code). */
static void tree_u(fn *t, uint64_t v) {
  do {
    unsigned char c = (unsigned char)(v & 0x7F);
    v >>= 7;
    if (v) c |= 0x80;
    bytes(t, &c, 1);
  } while (v);
}

static void tree_s(fn *t, int64_t v) { tree_u(t, ((uint64_t)v << 1) ^ (uint64_t)(v >> 63)); }

static void tree_kind(fn *t, unsigned kind) {
  unsigned char c = (unsigned char)kind;
  bytes(t, &c, 1);
}

static void tree_str(fn *t, const char *s, size_t n) {
  tree_u(t, n);
  bytes(t, s, n);
}

static void tree_number(fn *t, const xb_folded *v) {
  if (v->is_int) {
    tree_kind(t, XB_TREE_INT);
    tree_s(t, v->i);
    tree_u(t, v->width);
    return;
  }
  uint64_t bits;
  memcpy(&bits, &v->d, 8);
  tree_kind(t, XB_TREE_DOUBLE);
  for (unsigned k = 0; k < 8; ++k) {
    unsigned char c = (unsigned char)(bits >> (8 * k));
    bytes(t, &c, 1);
  }
  tree_u(t, v->width);
  tree_u(t, v->dec);
}

/* The operators' messages (XB_OPERATOR_*), by MU_* and MB_*. */
static const char *const unary_messages[] = {[MU_NEG] = XB_OPERATOR_NEG, [MU_NOT] = XB_OPERATOR_NOT,
                                             [MU_BITNOT] = XB_OPERATOR_BITNOT};
static const char *const binary_messages[] = {
  [MB_ADD] = XB_OPERATOR_ADD,       [MB_SUB] = XB_OPERATOR_SUB,       [MB_MUL] = XB_OPERATOR_MUL,
  [MB_DIV] = XB_OPERATOR_DIV,       [MB_MOD] = XB_OPERATOR_MOD,       [MB_POW] = XB_OPERATOR_POW,
  [MB_EQ] = XB_OPERATOR_EQ,         [MB_EXACTEQ] = XB_OPERATOR_EXACT_EQ, [MB_NE] = XB_OPERATOR_NE,
  [MB_LT] = XB_OPERATOR_LT,         [MB_LE] = XB_OPERATOR_LE,         [MB_GT] = XB_OPERATOR_GT,
  [MB_GE] = XB_OPERATOR_GE,         [MB_IN] = XB_OPERATOR_IN,         [MB_BITAND] = XB_OPERATOR_BITAND,
  [MB_BITOR] = XB_OPERATOR_BITOR,   [MB_BITXOR] = XB_OPERATOR_BITXOR, [MB_SHL] = XB_OPERATOR_SHL,
  [MB_SHR] = XB_OPERATOR_SHR,
};

static void tree_node(fn *t, fn *f, const node *n);
static int folded_number(const node *n, xb_folded *out);
static int folded_logical(const node *n, int *out);
/* A folded string: its bytes, in `own` when they were made here (fstr_free frees them). */
typedef struct fstr {
  const char *p;
  size_t len;
  char *own;
} fstr;
static int folded_string(const node *n, fstr *out);
static void fstr_free(fstr *s);
static const node *chosen(const node *n);

static void tree_nodes(fn *t, fn *f, node *const *list, uint32_t n) {
  for (uint32_t k = 0; k < n; ++k) tree_node(t, f, list[k]);
}

/* The tree of node `n` of codeblock `f` (its body generated: the variables it captures are known), folded as the
 * compiler folds the same text (opt/Fold): constants of numbers, strings and logicals, what a folded IIF(), .AND.,
 * .OR. or list chooses. */
static void tree_node(fn *t, fn *f, const node *n) {
  if (n->kind == N_UNARY || n->kind == N_BINARY || n->kind == N_CALL || n->kind == N_IIF || n->kind == N_LIST ||
      n->kind == N_AND || n->kind == N_OR) {
    const node *c = chosen(n);
    if (c) {
      tree_node(t, f, c);
      return;
    }
    xb_folded v;
    int l;
    if (folded_number(n, &v)) {
      tree_number(t, &v);
      return;
    }
    if (folded_logical(n, &l)) {
      tree_kind(t, l ? XB_TREE_TRUE : XB_TREE_FALSE);
      return;
    }
    fstr s;
    if (folded_string(n, &s)) {
      tree_kind(t, XB_TREE_STRING);
      tree_str(t, s.p, s.len);
      fstr_free(&s);
      return;
    }
  }
  xb_folded v;
  uint32_t index;
  switch (n->kind) {
  case N_NIL: tree_kind(t, XB_TREE_NIL); return;
  case N_TRUE: tree_kind(t, XB_TREE_TRUE); return;
  case N_FALSE: tree_kind(t, XB_TREE_FALSE); return;
  case N_NUMBER:
    if (n->tok->isUnsigned) {
      tree_kind(t, XB_TREE_UINT);
      tree_u(t, (uint64_t)n->tok->ival);
    } else if (folded_number(n, &v)) {
      tree_number(t, &v);
    } else {
      tree_kind(t, XB_TREE_OTHER);
    }
    return;
  case N_STRING:
    tree_kind(t, XB_TREE_STRING);
    tree_str(t, n->tok->text + 1, n->tok->len - 2);
    return;
  case N_VAR:
    if (!n->flag && param_of(f, n->name, &index)) {
      tree_kind(t, XB_TREE_PARAM);
      tree_u(t, index);
    } else if (!n->flag && capture_of(f, n->name, &index)) {
      tree_kind(t, XB_TREE_CAPTURE);
      tree_u(t, 1 + (uint64_t)index); /* cell 0 holds the function */
      tree_str(t, n->name, n->nameLen);
    } else {
      tree_kind(t, n->flag ? XB_TREE_MEMVAR : XB_TREE_NAME);
      tree_str(t, n->name, n->nameLen);
    }
    return;
  case N_FIELD:
    if (n->a) break;
    tree_kind(t, XB_TREE_FIELD);
    tree_str(t, n->alias ? n->alias : "", n->alias ? n->aliasLen : 0);
    tree_str(t, n->name, n->nameLen);
    return;
  case N_CALL: { /* the function's name as its symbol spells it; one of the runtime's that reads its caller's
                   activation is bound to the block (XB_TREE_CALL_BOUND) */
    const xb_symbol_entry *e = xb_symbol_find(n->name, n->nameLen);
    tree_kind(t, XB_TREE_CALL);
    if (e) tree_str(t, e->ref.name, strlen(e->ref.name));
    else tree_str(t, n->name, n->nameLen);
    tree_u(t, e && e->activation ? XB_TREE_CALL_BOUND : 0);
    tree_u(t, n->n);
    tree_nodes(t, f, n->list, n->n);
    return;
  }
  case N_UNARY:
    if (n->op < 0) { /* unary plus: the value as it is */
      tree_node(t, f, n->a);
      return;
    }
    if (n->op >= (int)(sizeof unary_messages / sizeof *unary_messages) || !unary_messages[n->op]) break;
    tree_kind(t, XB_TREE_UNARY);
    tree_str(t, unary_messages[n->op], strlen(unary_messages[n->op]));
    tree_node(t, f, n->a);
    return;
  case N_BINARY:
  case N_AND:
  case N_OR: {
    const char *op = n->kind == N_AND ? XB_OPERATOR_AND : n->kind == N_OR ? XB_OPERATOR_OR : binary_messages[n->op];
    tree_kind(t, XB_TREE_BINARY);
    tree_str(t, op, strlen(op));
    tree_node(t, f, n->a);
    tree_node(t, f, n->b);
    return;
  }
  case N_IIF:
    tree_kind(t, XB_TREE_IIF);
    tree_node(t, f, n->a);
    tree_node(t, f, n->b);
    tree_node(t, f, n->c);
    return;
  case N_ARRAY:
    tree_kind(t, XB_TREE_ARRAY);
    tree_u(t, n->n);
    tree_nodes(t, f, n->list, n->n);
    return;
  case N_HASH:
    tree_kind(t, XB_TREE_HASH);
    tree_u(t, n->n);
    tree_nodes(t, f, n->list, 2 * n->n);
    return;
  case N_INDEX:
    tree_kind(t, XB_TREE_INDEX);
    tree_node(t, f, n->a);
    tree_node(t, f, n->b);
    return;
  case N_SEND:
    if (!n->flag) {
      tree_kind(t, XB_TREE_MEMBER);
      tree_str(t, n->name, n->nameLen);
      tree_node(t, f, n->a);
      return;
    }
    tree_kind(t, XB_TREE_SEND);
    tree_str(t, n->name, n->nameLen);
    tree_u(t, n->n);
    tree_node(t, f, n->a);
    tree_nodes(t, f, n->list, n->n);
    return;
  default: break;
  }
  tree_kind(t, XB_TREE_OTHER);
}

/* A codeblock of one expression: its tree into item XB_MACRO_TREE_ITEM of its function. */
static void gen_tree(fn *child, const node *n) {
  if (n->n != 1) return;
  fn t = {0};
  tree_u(&t, child->nparams);
  for (uint32_t k = 0; k < child->nparams; ++k) {
    const node *param = child->params->list[k];
    tree_str(&t, param->name, param->nameLen);
  }
  tree_node(&t, child, n->list[0]);
  xb_array *a = child->self.v.p;
  xb_set_str(&xb_array_items(a)[XB_MACRO_TREE_ITEM], xb_str_new((const char *)t.code, t.len));
  xb_gc_write_item(a, XB_MACRO_TREE_ITEM);
  free(t.code);
}

static void gen_block(gen *g, fn *f, const node *n) {
  fn child;
  fn_init(g, &child, n->a, 1);
  child.parent = f;
  for (uint32_t k = 0; k < n->n; ++k) {
    gen_expr(g, &child, n->list[k]);
    if (k + 1 < n->n) emit(&child, MO_POP, 1, 0);
  }
  gen_tree(&child, n);
  xb_item code;
  uint32_t ncap = child.ncap, *from = child.capFrom;
  free(child.capName);
  fn_finish(g, &child, &code);
  xb_gc_root_push(g->ctx, &code);
  uint32_t k = add_const(f, &code);
  xb_gc_root_pop(g->ctx, 1);
  emit1(f, MO_BLOCK, k, 0, 1);
  word(f, ncap);
  for (uint32_t c = 0; c < ncap; ++c) word(f, from[c]);
  free(from);
}

static void gen_call(gen *g, fn *f, const node *n) {
  gen_list(g, f, n->list, n->n);
  const xb_symbol_entry *e = xb_symbol_find(n->name, n->nameLen);
  if (!e) {
    g->flags |= XB_MACRO_NO_FUNC;
    emit1(f, MO_NO_FUNC, add_string(f, n->name, n->nameLen), n->n, 1);
    word(f, n->n);
    return;
  }
  if (!e->reserved) g->flags |= XB_MACRO_UDF;
  emit(f, MO_CALL, n->n, 1);
  bytes(f, &e, sizeof e);
  word(f, n->n);
}

/* Folding, as the compiler folds the same text (opt/Fold: the rules of xbrt.h, xb_fold_*), so that a text gives the
 * same value, width and decimals compiled or in a macro: numbers through the operators, the bit operators and
 * functions, Len(), Asc() and At(); strings through + and -, Chr() and Upper() (xb_upper_folds); logicals through
 * .NOT., .AND., .OR., comparisons and Empty(); an IIF() on a folded condition and a list whose leading values are
 * constants are what they choose. Only folded numbers are emitted as constants: folded strings and logicals matter
 * only to what is folded from them. */
static int folded_number(const node *n, xb_folded *out);
static int folded_logical(const node *n, int *out);

static void fstr_free(fstr *s) {
  free(s->own);
  s->own = NULL;
}

/* A value known when compiling whose evaluation does nothing else (the compiler's isConstant, after folding). */
static const node *chosen(const node *n);
static int constant_node(const node *n) {
  xb_folded v;
  int l;
  fstr s;
  const node *c = chosen(n); /* once: each folding below would choose again, at every level of a nested list */
  if (c) return constant_node(c);
  if (n->kind == N_NIL) return 1;
  if (n->kind == N_ARRAY) {
    for (uint32_t k = 0; k < n->n; ++k)
      if (!constant_node(n->list[k])) return 0;
    return 1;
  }
  if (folded_string(n, &s)) {
    fstr_free(&s);
    return 1;
  }
  return folded_number(n, &v) || folded_logical(n, &l);
}

/* A literal whose evaluation does nothing but make its value (the compiler's `effectless`): a constant, a codeblock,
 * an array or hash literal of such literals. */
static int effectless_node(const node *n) {
  if (n->kind == N_BLOCK) return 1;
  if (n->kind != N_ARRAY && n->kind != N_HASH) return constant_node(n);
  for (uint32_t k = 0; k < n->n; ++k)
    if (!effectless_node(n->list[k])) return 0;
  return 1;
}

/* The last element of a list whose others are constants (evaluated for nothing), or NULL. */
static const node *list_value(const node *n) {
  if (n->kind != N_LIST || n->n == 0) return NULL;
  for (uint32_t k = 0; k + 1 < n->n; ++k)
    if (!constant_node(n->list[k])) return NULL;
  return n->list[n->n - 1];
}

/* What a folded IIF() or .AND./.OR. with a literal on the left gives (the expression it reduces to), or NULL. */
static const node *chosen(const node *n) {
  int c;
  if (n->kind == N_IIF) return folded_logical(n->a, &c) ? (c ? n->b : n->c) : NULL;
  if ((n->kind == N_AND || n->kind == N_OR) && folded_logical(n->a, &c) && c == (n->kind == N_AND)) return n->b;
  return list_value(n);
}

static int bit_op_of(int op, xb_bit_op *out) {
  switch (op) {
  case MB_BITAND: *out = XB_BIT_AND; return 1;
  case MB_BITOR: *out = XB_BIT_OR; return 1;
  case MB_BITXOR: *out = XB_BIT_XOR; return 1;
  case MB_SHL: *out = XB_BIT_SHL; return 1;
  case MB_SHR: *out = XB_BIT_SAR; return 1;
  default: return 0;
  }
}

static int64_t folded_integer(const xb_folded *v) { return v->is_int ? v->i : xb_dbl_to_i64(v->d); }

/* A call of the runtime's function `name` (not a function of the program of that name) with `argc` arguments. */
static int runtime_call(const node *n, const char *name, uint32_t argc) {
  if (n->kind != N_CALL || n->n != argc || strcmp(n->name, name)) return 0;
  const xb_symbol_entry *e = xb_symbol_find(n->name, n->nameLen);
  return e && e->ref.native;
}

static int folded_string(const node *n, fstr *out) {
  fstr a, b;
  xb_folded v;
  const node *c;
  out->own = NULL;
  if (n->kind == N_STRING) {
    out->p = n->tok->text + 1;
    out->len = n->tok->len - 2;
    return 1;
  }
  if (n->kind == N_BINARY && (n->op == MB_ADD || n->op == MB_SUB)) {
    if (!folded_string(n->a, &a)) return 0;
    if (!folded_string(n->b, &b)) {
      fstr_free(&a);
      return 0;
    }
    out->len = a.len + b.len;
    out->own = malloc(out->len + 1);
    if (out->own && n->op == MB_ADD) {
      memcpy(out->own, a.p, a.len);
      memcpy(out->own + a.len, b.p, b.len);
    } else if (out->own) {
      xb_str_minus(out->own, a.p, a.len, b.p, b.len);
    }
    out->p = out->own;
    fstr_free(&a);
    fstr_free(&b);
    return out->own != NULL;
  }
  if (runtime_call(n, "CHR", 1) && folded_number(n->list[0], &v)) {
    out->own = malloc(1);
    if (!out->own) return 0;
    out->own[0] = xb_chr_byte(v.is_int ? v.i : xb_dbl_to_i64(v.d));
    out->p = out->own;
    out->len = 1;
    return 1;
  }
  if (runtime_call(n, "UPPER", 1) && folded_string(n->list[0], &a)) {
    out->own = xb_upper_folds(a.p, a.len) ? malloc(a.len + 1) : NULL;
    for (size_t k = 0; out->own && k < a.len; ++k) out->own[k] = xb_ascii_upper(a.p[k]);
    out->p = out->own;
    out->len = a.len;
    fstr_free(&a);
    return out->own != NULL;
  }
  return (c = chosen(n)) != NULL && folded_string(c, out);
}

/* Len(), Asc(), At() and the bit functions of the runtime on folded arguments. */
static int folded_call(const node *n, xb_folded *out) {
  fstr a, b;
  if (runtime_call(n, "LEN", 1)) {
    if (folded_string(n->list[0], &a)) {
      *out = xb_folded_int((int64_t)a.len, 0);
      fstr_free(&a);
      return 1;
    }
    if (n->list[0]->kind != N_ARRAY || !constant_node(n->list[0])) return 0;
    *out = xb_folded_int((int64_t)n->list[0]->n, 0);
    return 1;
  }
  if (runtime_call(n, "ASC", 1) && folded_string(n->list[0], &a)) {
    *out = xb_folded_int(xb_asc_code(a.p, a.len), 0);
    fstr_free(&a);
    return 1;
  }
  if (runtime_call(n, "AT", 2) && folded_string(n->list[0], &a)) {
    int ok = folded_string(n->list[1], &b);
    if (ok) {
      *out = xb_folded_int((int64_t)xb_bytes_find(a.p, a.len, b.p, b.len, 0), 0);
      fstr_free(&b);
    }
    fstr_free(&a);
    return ok;
  }
  for (uint32_t k = 0; k < XB_BIT_OP_COUNT; ++k) {
    const xb_bit_function *f = xb_bit_function_of((xb_bit_op)k);
    if (!f->name || !runtime_call(n, f->name, f->arity)) continue;
    xb_folded v[2];
    for (uint32_t j = 0; j < f->arity; ++j)
      if (!folded_number(n->list[j], &v[j])) return 0;
    *out = xb_folded_int(xb_bit_apply(f->op, folded_integer(&v[0]), f->arity > 1 ? folded_integer(&v[1]) : 0), 1);
    return 1;
  }
  return 0;
}

static int folded_number(const node *n, xb_folded *out) {
  xb_folded a, b;
  xb_bit_op bit;
  const node *c;
  switch (n->kind) {
  case N_NUMBER:
    if (n->tok->isUnsigned) return 0; /* no folding of unsigned integers: the operators compute them */
    out->is_int = n->tok->isInt;
    out->i = n->tok->ival;
    out->d = n->tok->dval;
    out->width = n->tok->width;
    out->dec = n->tok->isInt ? 0 : n->tok->dec;
    return 1;
  case N_UNARY:
    if (!folded_number(n->a, &a)) return 0;
    if (n->op == MU_NEG) *out = xb_fold_negate(&a, 0);
    else if (n->op == MU_BITNOT) *out = xb_folded_int(xb_bit_apply(XB_BIT_NOT, folded_integer(&a), 0), 1);
    else if (n->op == -1) *out = a;
    else return 0;
    return 1;
  case N_BINARY: {
    if (!folded_number(n->a, &a) || !folded_number(n->b, &b)) return 0;
    if (bit_op_of(n->op, &bit)) {
      *out = xb_folded_int(xb_bit_apply(bit, folded_integer(&a), folded_integer(&b)), 1);
      return 1;
    }
    xb_fold_op op;
    switch (n->op) {
    case MB_ADD: op = XB_FOLD_ADD; break;
    case MB_SUB: op = XB_FOLD_SUB; break;
    case MB_MUL: op = XB_FOLD_MUL; break;
    case MB_DIV: op = XB_FOLD_DIV; break;
    case MB_MOD: op = XB_FOLD_MOD; break;
    case MB_POW: op = XB_FOLD_POW; break;
    default: return 0;
    }
    return xb_fold_numbers(op, &a, &b, 0, out);
  }
  case N_CALL:
    return folded_call(n, out);
  default:
    return (c = chosen(n)) != NULL && folded_number(c, out);
  }
}

static int fold_cmp_of(int op, xb_fold_cmp *out) {
  switch (op) {
  case MB_EQ: case MB_EXACTEQ: *out = XB_FOLD_EQ; return 1;
  case MB_NE: *out = XB_FOLD_NE; return 1;
  case MB_LT: *out = XB_FOLD_LT; return 1;
  case MB_LE: *out = XB_FOLD_LE; return 1;
  case MB_GT: *out = XB_FOLD_GT; return 1;
  case MB_GE: *out = XB_FOLD_GE; return 1;
  default: return 0;
  }
}

/* A constant of a type no class defines operators for (the compiler's `scalar`): NIL, a logical, a number, a
 * string. */
static int scalar_node(const node *n) {
  xb_folded v;
  int l;
  fstr s;
  if (n->kind == N_NIL || folded_number(n, &v) || folded_logical(n, &l)) return 1;
  if (!folded_string(n, &s)) return 0;
  fstr_free(&s);
  return 1;
}

/* Empty() of the runtime on a constant, a codeblock (never empty), an array or hash literal that evaluates nothing
 * else (empty with no element). */
static int folded_empty(const node *n, int *out) {
  xb_folded v;
  fstr s;
  int l;
  if (!runtime_call(n, "EMPTY", 1)) return 0;
  const node *a = n->list[0];
  if (a->kind == N_NIL) {
    *out = 1;
  } else if (a->kind == N_BLOCK) {
    *out = 0;
  } else if (a->kind == N_ARRAY || a->kind == N_HASH) {
    if (!effectless_node(a)) return 0;
    *out = a->n == 0;
  } else if (folded_string(a, &s)) {
    size_t from;
    *out = xb_trim_range(s.p, s.len, XB_TRIM_LEADING, &from) == 0;
    fstr_free(&s);
  } else if (folded_number(a, &v)) {
    *out = v.is_int ? v.i == 0 : v.d == 0.0;
  } else if (folded_logical(a, &l)) {
    *out = !l;
  } else {
    return 0;
  }
  return 1;
}

static int folded_logical(const node *n, int *out) {
  xb_folded x, y;
  int a, b;
  xb_fold_cmp cmp;
  const node *c;
  switch (n->kind) {
  case N_TRUE: *out = 1; return 1;
  case N_FALSE: *out = 0; return 1;
  case N_UNARY:
    if (n->op != MU_NOT || !folded_logical(n->a, &a)) return 0;
    *out = !a;
    return 1;
  case N_AND:
  case N_OR:
    if (!folded_logical(n->a, &a)) return 0;
    if (a != (n->kind == N_AND)) { /* .F. .AND. x, .T. .OR. x */
      *out = a;
      return 1;
    }
    return folded_logical(n->b, out);
  case N_CALL:
    return folded_empty(n, out);
  case N_BINARY: {
    fstr s, t;
    if ((n->a->kind == N_NIL || n->b->kind == N_NIL) && scalar_node(n->a) && scalar_node(n->b)) {
      return fold_cmp_of(n->op, &cmp) && xb_fold_nil(cmp, n->a->kind == N_NIL, n->b->kind == N_NIL, out);
    }
    if (folded_string(n->a, &s)) {
      int ok = folded_string(n->b, &t);
      if (ok) {
        xb_fold_str op = XB_FOLD_STR_EXACT;
        switch (n->op) {
        case MB_EXACTEQ: op = XB_FOLD_STR_EXACT; break;
        case MB_EQ: op = XB_FOLD_STR_EQ; break;
        case MB_NE: op = XB_FOLD_STR_NE; break;
        case MB_IN: op = XB_FOLD_STR_IN; break;
        default: ok = 0; break;
        }
        ok = ok && xb_fold_strings(op, s.p, s.len, t.p, t.len, out);
        fstr_free(&t);
      }
      fstr_free(&s);
      return ok;
    }
    if (!fold_cmp_of(n->op, &cmp)) return 0;
    if (folded_number(n->a, &x) && folded_number(n->b, &y)) {
      *out = xb_fold_compare(cmp, xb_folded_order(&x, &y));
      return 1;
    }
    if (folded_logical(n->a, &a) && folded_logical(n->b, &b)) { /* .F. < .T. */
      *out = xb_fold_compare(cmp, a - b);
      return 1;
    }
    return 0;
  }
  default:
    return (c = chosen(n)) != NULL && folded_logical(c, out);
  }
}

/* A number literal, or an operator on them as its folded value: 1 when it was. */
static int gen_folded(fn *f, const node *n) {
  xb_folded v;
  if (!folded_number(n, &v)) return 0;
  xb_item it;
  if (v.is_int) {
    xb_put(&it, xb_header_word(XB_T_INT, v.width, 0), (uint64_t)v.i);
  } else {
    uint64_t bits;
    memcpy(&bits, &v.d, 8);
    xb_put(&it, xb_header_word(XB_T_DOUBLE, v.width, v.dec == XB_DEC_AT_RUN ? 0 : v.dec), bits);
  }
  emit1(f, MO_CONST, add_const(f, &it), 0, 1);
  if (!v.is_int && v.dec == XB_DEC_AT_RUN) emit1(f, MO_UNARY, MU_DEC_AT_RUN, 1, 1);
  return 1;
}

static void gen_expr(gen *g, fn *f, const node *n) {
  if ((n->kind == N_UNARY || n->kind == N_BINARY || n->kind == N_CALL || n->kind == N_IIF || n->kind == N_LIST ||
       n->kind == N_AND || n->kind == N_OR) &&
      gen_folded(f, n))
    return;
  switch (n->kind) {
  case N_NUMBER:
    if (n->tok->isUnsigned) {
      xb_item it;
      xb_set_uint(&it, (uint64_t)n->tok->ival);
      emit1(f, MO_CONST, add_const(f, &it), 0, 1);
      return;
    }
    gen_folded(f, n);
    return;
  case N_NIL: emit(f, MO_NIL, 0, 1); return;
  case N_TRUE: emit(f, MO_TRUE, 0, 1); return;
  case N_FALSE: emit(f, MO_FALSE, 0, 1); return;
  case N_STRING: emit1(f, MO_CONST, add_string(f, n->tok->text + 1, n->tok->len - 2), 0, 1); return;
  case N_VAR:
  case N_ARG: gen_load(g, f, n); return;
  case N_FIELD:
    if (n->a) gen_expr(g, f, n->a);
    emit(f, MO_FIELD, n->a ? 1 : 0, 1);
    field_operands(g, f, n);
    return;
  case N_AREA: { /* an alias that names no work area leaves NIL, past the body */
    if (n->a) gen_expr(g, f, n->a);
    else emit1(f, MO_CONST, add_string(f, n->alias, n->aliasLen), 0, 1);
    emit1(f, MO_AREA, 0, 1, 1);
    size_t skip = f->len - 4;
    uint32_t outer = g->area;
    g->area = n->a ? AREA_UNKNOWN : area_of(g, n->alias, n->aliasLen);
    gen_expr(g, f, n->b);
    g->area = outer;
    emit(f, MO_AREA_END, 2, 1);
    patch(f, skip);
    return;
  }
  case N_CALL: gen_call(g, f, n); return;
  case N_UNARY:
    gen_expr(g, f, n->a);
    if (n->op >= 0) emit1(f, MO_UNARY, (uint32_t)n->op, 1, 1);
    return;
  case N_BINARY:
    gen_expr(g, f, n->a);
    gen_expr(g, f, n->b);
    emit1(f, MO_BINARY, (uint32_t)n->op, 2, 1);
    return;
  case N_AND:
  case N_OR: { /* the left side decides; the right side's value is the result as it is */
    int isAnd = n->kind == N_AND;
    if (!logical_form(n->a)) { /* an object of a class with the operator receives the right side's value */
      uint32_t message = add_string(f, isAnd ? XB_OPERATOR_AND : XB_OPERATOR_OR,
                                    strlen(isAnd ? XB_OPERATOR_AND : XB_OPERATOR_OR));
      gen_expr(g, f, n->a);
      emit1(f, MO_OPERATOR_JUMP, message, 0, 0);
      size_t object = f->len;
      word(f, 0);
      size_t decided = emit_jump(f, isAnd ? MO_JUMP_FALSE : MO_JUMP_TRUE);
      gen_expr(g, f, n->b);
      size_t end = emit_jump(f, MO_JUMP);
      patch(f, decided);
      f->depth -= 1; /* the other path */
      emit(f, isAnd ? MO_FALSE : MO_TRUE, 0, 1);
      size_t end2 = emit_jump(f, MO_JUMP);
      patch(f, object); /* the object still on the stack (the depth the other path leaves): its argument above it */
      gen_expr(g, f, n->b);
      emit1(f, MO_SEND, message, 2, 1);
      word(f, 2);
      patch(f, end);
      patch(f, end2);
      return;
    }
    size_t decided = gen_cond(g, f, n->a, !isAnd);
    gen_expr(g, f, n->b);
    if (decided == SIZE_MAX) return;
    size_t end = emit_jump(f, MO_JUMP);
    patch(f, decided);
    f->depth -= 1; /* the other path */
    emit(f, isAnd ? MO_FALSE : MO_TRUE, 0, 1);
    patch(f, end);
    return;
  }
  case N_ASSIGN: gen_assign(g, f, n->a, n->b, n->op, 0, 0, 0); return;
  case N_INCDEC: gen_assign(g, f, n->a, NULL, -1, 1, n->op, n->flag); return;
  case N_IIF: {
    size_t otherwise = gen_cond(g, f, n->a, 0);
    gen_expr(g, f, n->b);
    size_t end = emit_jump(f, MO_JUMP);
    patch_if(f, otherwise);
    f->depth -= 1;
    gen_expr(g, f, n->c);
    patch(f, end);
    return;
  }
  case N_REF: {
    const node *t = n->a;
    if (t->kind == N_CALL) { /* @name(): the function's symbol (xb_funcref); a name none has is error 1001 */
      const xb_symbol_entry *e = xb_symbol_find(t->name, t->nameLen);
      if (!e) {
        g->flags |= XB_MACRO_NO_FUNC;
        emit1(f, MO_NO_FUNC, add_string(f, t->name, t->nameLen), 0, 1);
        word(f, 0);
        return;
      }
      xb_item sym;
      xb_set_ptr(&sym, XB_T_SYMBOL, (void *)&e->ref);
      emit1(f, MO_CONST, add_const(f, &sym), 0, 1);
      return;
    }
    if (t->kind == N_INDEX) {
      gen_expr(g, f, t->a);
      gen_expr(g, f, t->b);
      emit(f, MO_REF_INDEX, 2, 1);
      return;
    }
    uint32_t index;
    if (!t->flag && param_of(f, t->name, &index)) {
      emit1(f, MO_LOCAL_REF, index, 0, 1);
      return;
    }
    if (!t->flag && capture_of(f, t->name, &index)) {
      emit1(f, MO_CAPTURE_REF, index, 0, 1);
      return;
    }
    if (!xb_memvar_exists_named(g->ctx, t->name, t->nameLen)) g->flags |= XB_MACRO_NO_VAR;
    emit1(f, MO_MV_REF, memvar_operand(f, t->name, t->nameLen), 0, 1);
    return;
  }
  case N_LIST:
    for (uint32_t k = 0; k < n->n; ++k) {
      gen_expr(g, f, n->list[k]);
      if (k + 1 < n->n) emit(f, MO_POP, 1, 0);
    }
    return;
  case N_ARRAY:
    gen_list(g, f, n->list, n->n);
    emit1(f, MO_ARRAY, n->n, n->n, 1);
    return;
  case N_HASH:
    gen_list(g, f, n->list, 2 * n->n);
    emit1(f, MO_HASH, n->n, 2 * n->n, 1);
    return;
  case N_INDEX:
    gen_expr(g, f, n->a);
    gen_expr(g, f, n->b);
    emit(f, MO_INDEX, 2, 1);
    return;
  case N_BLOCK: gen_block(g, f, n); return;
  case N_SEND: {
    gen_expr(g, f, n->a);
    gen_list(g, f, n->list, n->n);
    emit1(f, MO_SEND, add_string(f, n->name, n->nameLen), n->n + 1, 1);
    word(f, n->n + 1);
    return;
  }
  case N_MACRO:
    gen_expr(g, f, n->a);
    emit1(f, MO_MACRO, 0, 1, 1);
    return;
  }
}

static void free_arena(chunk *c) {
  while (c) {
    chunk *next = c->next;
    free(c);
    c = next;
  }
}

uint32_t xb_macro_compile(xb_ctx *ctx, xb_item *code, const char *text, size_t len, mgoal goal) {
  xb_set_nil(code);
  parser p = {0};
  xb_mlex_init(&p.lx, text, len);
  node *e = cur(&p) == MT_END ? (fail(&p), NULL) : parse_expr(&p);
  if (cur(&p) != MT_END || (goal == MG_ASSIGN && e && !is_lvalue(e)) ||
      (goal == MG_REF && e && !is_ref_target(e)))
    fail(&p);
  if (p.error) {
    free_arena(p.arena);
    return XB_MACRO_SYNTAX;
  }
  gen g = {ctx, e->kind == N_BLOCK ? XB_MACRO_BLOCK : 0u, ctx->env->areaCurrent};
  fn top;
  if (goal == MG_ASSIGN) { /* `target := the function's argument` */
    fn_init(&g, &top, NULL, 0);
    top.nparams = 1;
    node arg = {.kind = N_ARG, .op = -1};
    gen_assign(&g, &top, e, &arg, -1, 0, 0, 0);
  } else if (goal == MG_REF) { /* `@target`, as an argument passed by reference */
    fn_init(&g, &top, NULL, 0);
    node ref = {.kind = N_REF, .op = -1, .a = e};
    gen_expr(&g, &top, &ref);
  } else {
    fn_init(&g, &top, NULL, 0);
    gen_expr(&g, &top, e);
  }
  fn_finish(&g, &top, code);
  free_arena(p.arena);
  if (g.flags & XB_MACRO_SYNTAX) xb_set_nil(code);
  return g.flags;
}

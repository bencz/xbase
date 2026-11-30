/* The terminal drivers (docs/terminal.md#drivers): Stream, the console's text to the standard output as it was
 * written (no screen shows: the screen functions keep the model), and Dump, the screen written as text when the
 * program ends, both taking the keys from the standard input; VT, a terminal's (term/vt.c). */
#include "term/screen.h"

#include "term/console.h"
#include "term/keys.h"
#include "term/mouse.h"
#include "term/objdriver.h"
#include "term/vt.h"

#include "core/codepage.h"
#include "core/grow.h"
#include "core/sync.h"
#include "platform/atomic.h"
#include "xbrt_int.h"

#include "inkey.ch"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int stream_console(const xb_codepage *cp, const char *text, size_t len) {
  (void)cp;
  fwrite(text, 1, len, stdout);
  return 0;
}

static const xb_term_driver kStream = {.name = "STREAM", .console = stream_console, .input = xb_platform_input_read};
static const xb_term_driver kDump = {
    .name = "DUMP", .input = xb_platform_input_read, .end = xb_term_dump, .snapshots = 1, .mouse = 1};
static const xb_term_driver *const kBuiltIn[] = {&kStream, &kDump, &xb_term_vt};

/* The drivers by name, under a word lock: the runtime's, each replaced by one registered under its name, then the
 * others registered; the default one registered, if any; the name //TERM: gave. */
static struct {
  uint32_t lock;
  const xb_term_driver **list;
  size_t len, cap;
  const xb_term_driver *preferred;
  char *chosen;
} registry;

/* The driver in use, with its object when it is written in xBase (whose functions are messages sent with a context,
 * never under a lock): the Stream driver until the terminal opens. Published whole, once (threads a library's INIT
 * procedure started may read it as it opens). */
typedef struct in_use {
  const xb_term_driver *d;
  xb_object_driver *o;
} in_use;
static const in_use kBeforeOpen = {&kStream, NULL};
static in_use opened;
static void *inUse = (void *)&kBeforeOpen;
static int openedOnce, ended;

static const in_use *current(void) { return xb_atomic_loadptr(&inUse, XB_ACQUIRE); }

/* WindowTitle()'s and WindowResizable()'s values, under their word lock. */
static struct {
  uint32_t lock;
  char *title; /* NULL: "" */
  int resizable;
} window;

static void show_title(void *title) {
  xb_output_lock();
  current()->d->title(title);
  xb_output_unlock();
}

/* A title shown by the driver in use (UTF-8, `shown`, which it frees). */
static void title_to_driver(xb_ctx *ctx, char *shown) {
  const in_use *u = current();
  if (u->o) xb_object_title(ctx, u->o, shown);
  else if (u->d->title) xb_blocking_run(show_title, shown);
  free(shown);
}

/* A title as a driver shows it: its characters (`cp`'s) in UTF-8, the control characters (C0, DEL, C1) left out,
 * malloc'ed. */
static char *title_shown(const xb_codepage *cp, const char *title, size_t len) {
  char *out = malloc(4 * len + 1);
  if (!out) xb_gc_fatal("out of memory");
  size_t used = 0;
  for (size_t at = 0, n = 0; at < len; at += n) {
    uint32_t ch = xb_cp_decode(cp, title, len, at, &n);
    if (ch >= 0x20u && (ch < 0x7Fu || ch > 0x9Fu)) used += xb_cp_encode(xb_codepage_utf8(), ch, out + used);
  }
  out[used] = '\0';
  return out;
}

/* A copy of a title, malloc'ed. */
static char *title_copy(const char *title, size_t len) {
  char *copy = malloc(len + 1);
  if (!copy) xb_gc_fatal("out of memory");
  memcpy(copy, title, len);
  copy[len] = '\0';
  return copy;
}

char *xb_term_title(xb_ctx *ctx, const char *title, size_t len) {
  const xb_codepage *cp = xb_codepage_of(ctx);
  xb_word_lock(&window.lock);
  char *was = window.title;
  if (title) window.title = title_copy(title, len);
  else if (was) was = title_copy(was, strlen(was));
  xb_word_unlock(&window.lock);
  if (title) title_to_driver(ctx, title_shown(cp, title, len));
  return was;
}

int xb_term_resizable(int on) {
  xb_word_lock(&window.lock);
  int was = window.resizable;
  if (on >= 0) window.resizable = on;
  xb_word_unlock(&window.lock);
  return was;
}

/* Whether two drivers' names are one, letter case aside. */
static int same_name(const char *a, const char *b) {
  for (; *a && *b; ++a, ++b)
    if (xb_ascii_upper(*a) != xb_ascii_upper(*b)) return 0;
  return !*a && !*b;
}

/* Under the registry's lock: a driver added to the list. */
static void add_locked(const xb_term_driver *d) {
  registry.list = xb_grow_for_one(registry.list, registry.len, &registry.cap, sizeof *registry.list);
  registry.list[registry.len++] = d;
}

/* Under the registry's lock: the runtime's drivers in the list, the first time it is used. */
static void seed_locked(void) {
  if (registry.list) return;
  for (size_t k = 0; k < sizeof kBuiltIn / sizeof kBuiltIn[0]; ++k) add_locked(kBuiltIn[k]);
}

/* Under the registry's lock: the driver of a name (any letter case), NULL for none; `at` its place. */
static const xb_term_driver *find_locked(const char *name, size_t *at) {
  seed_locked();
  for (size_t k = 0; k < registry.len; ++k)
    if (same_name(name, registry.list[k]->name)) {
      if (at) *at = k;
      return registry.list[k];
    }
  return NULL;
}

void xb_term_register(const xb_term_driver *d, int asDefault) {
  xb_word_lock(&registry.lock);
  size_t at;
  const xb_term_driver *was = find_locked(d->name, &at);
  if (was) {
    registry.list[at] = d;
    if (registry.preferred == was) registry.preferred = d; /* the default is the name's driver */
  } else {
    add_locked(d);
  }
  if (asDefault) registry.preferred = d;
  xb_word_unlock(&registry.lock);
}

void xb_term_start(const char *name) {
  xb_word_lock(&registry.lock);
  free(registry.chosen);
  registry.chosen = malloc(strlen(name) + 1);
  if (!registry.chosen) xb_gc_fatal("out of memory");
  memcpy(registry.chosen, name, strlen(name) + 1);
  xb_word_unlock(&registry.lock);
}

/* Opens a driver, a C one's open() or an object's Open() (the object into `*o`); whether it could. */
static int open_driver(xb_ctx *ctx, const xb_term_driver *d, xb_object_driver **o) {
  *o = xb_object_driver_of(d);
  return *o ? xb_object_open(ctx, *o) : !d->open || d->open();
}

void xb_term_open(xb_ctx *ctx) {
  if (openedOnce) return;
  openedOnce = 1;
  xb_word_lock(&registry.lock);
  const xb_term_driver *want = registry.chosen ? find_locked(registry.chosen, NULL) : NULL;
  if (!want) want = registry.preferred ? registry.preferred : find_locked(xb_term_vt.name, NULL);
  const xb_term_driver *fallback = find_locked(kStream.name, NULL);
  xb_word_unlock(&registry.lock);
  opened.d = want;
  if (!open_driver(ctx, want, &opened.o)) { /* the Stream driver, the runtime's own when its replacement refuses too */
    opened.d = fallback;
    if (fallback == want || !open_driver(ctx, fallback, &opened.o)) {
      opened.d = &kStream;
      opened.o = NULL;
    }
  }
  xb_atomic_storeptr(&inUse, &opened, XB_RELEASE);
  xb_word_lock(&window.lock);
  char *title = window.title ? title_copy(window.title, strlen(window.title)) : NULL; /* a title set before */
  xb_word_unlock(&window.lock);
  if (title) title_to_driver(ctx, title_shown(xb_codepage_of(ctx), title, strlen(title)));
  free(title);
}

void xb_term_end(xb_ctx *ctx) {
  if (ended) return;
  ended = 1;
  xb_term_open(ctx); /* the program stopped before it opened: the driver ends as it would (the Dump driver's screen) */
  xb_console_end();
  const in_use *u = current();
  if (u->o) xb_object_end(ctx, u->o);
  else if (u->d->end) u->d->end();
}

void xb_term_screen_locked(const xb_codepage *cp, const char *text, size_t len) {
  const xb_term_driver *d = current()->d;
  if (!d->console || !d->console(cp, text, len)) xb_screen_console(cp, text, len);
  if (d->show) d->show();
}

static void show(void *p) {
  (void)p;
  xb_output_lock();
  current()->d->show();
  xb_output_unlock();
}

/* A driver written in xBase shows the screen when no update is held (DispBegin()). */
static void show_object(xb_ctx *ctx, xb_object_driver *o) {
  if (!xb_screen_hold(0)) xb_object_show(ctx, o);
}

void xb_term_refresh(xb_ctx *ctx) {
  const in_use *u = current();
  if (u->o) show_object(ctx, u->o);
  else if (u->d->show) xb_blocking_run(show, NULL);
}

void xb_term_console_done(xb_ctx *ctx) {
  const in_use *u = current();
  if (u->o) show_object(ctx, u->o);
}

/* The model's new size, the mouse's bounds the whole screen; 0 when it cannot be had. */
static int model_size(int32_t rows, int32_t cols) {
  if (!xb_screen_set_size(rows, cols)) return 0;
  xb_mouse_resized();
  return 1;
}

void xb_term_resized(int32_t rows, int32_t cols) {
  if (model_size(rows, cols)) xb_keys_event(K_RESIZE);
}

int xb_term_set_mode(xb_ctx *ctx, int32_t rows, int32_t cols) {
  const in_use *u = current();
  if (u->o) return xb_object_set_size(ctx, u->o, rows, cols) && model_size(rows, cols);
  return u->d->set_size ? u->d->set_size(rows, cols) : model_size(rows, cols);
}

static void suspend(void *p) {
  xb_output_lock();
  current()->d->suspend(*(const int *)p);
  xb_output_unlock();
}

void xb_term_suspend(xb_ctx *ctx, int suspended) {
  const in_use *u = current();
  if (u->o) xb_object_suspend(ctx, u->o, suspended);
  else if (u->d->suspend) xb_blocking_run(suspend, &suspended);
}

int xb_term_keyboard(void) { return current()->d->keyboard; }

int xb_term_erase(void) {
  const in_use *u = current();
  return u->o ? xb_object_erase(u->o) : u->d->erase ? u->d->erase() : 0x7F;
}

int xb_term_mouse(void) { return current()->d->mouse; }

int xb_term_object(void) { return current()->o != NULL; }

int xb_term_nested(void) { return xb_object_in_input(); }

void xb_term_stream_locked(const xb_codepage *cp, int err, const char *text, size_t len) {
  const xb_term_driver *d = current()->d;
  if (d->stream && d->stream(cp, err, text, len)) return;
  if (err) fflush(stdout); /* the two keep their order on a terminal */
  fwrite(text, 1, len, err ? stderr : stdout);
}

int64_t xb_term_input(xb_ctx *ctx, void *buf, size_t n, int64_t ns) {
  const in_use *u = current();
  if (u->o) return xb_object_input(ctx, u->o, buf, n, ns);
  return u->d->input ? u->d->input(buf, n, ns) : -1;
}

int xb_term_snapshots(void) { return current()->d->snapshots; }

static void write_dump(void *p) {
  const xb_buffer *text = p;
  xb_output_lock();
  fwrite(text->p, 1, text->len, stdout);
  xb_platform_flush(stdout);
  xb_output_unlock();
}

void xb_term_dump(void) {
  xb_buffer text = {0};
  xb_screen_dump(&text);
  xb_blocking_run(write_dump, &text);
  xb_buffer_free(&text);
}

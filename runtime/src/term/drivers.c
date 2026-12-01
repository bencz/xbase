/* The terminal drivers (docs/terminal.md#drivers): the registry by name, the driver in use, and the runtime's own
 * driver, Stream: the console's text to the standard output as it was written (no screen shows: the screen functions
 * keep the model), the keys from the standard input. The others are libraries' (libs/gt: VT, Dump). A driver that
 * starts with the line output (term/lines.c) has it until it takes the whole screen. */
#include "term/screen.h"

#include "term/console.h"
#include "term/keys.h"
#include "term/lines.h"
#include "term/mouse.h"
#include "term/objdriver.h"

#include "core/codepage.h"
#include "core/firstthread.h"
#include "core/grow.h"
#include "core/memvar.h"
#include "core/sched.h"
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
static const xb_term_driver *const kBuiltIn[] = {&kStream};

/* The driver opened when nothing chose another, by name: a terminal's (libs/gt registers it), else the Stream. */
#define DEFAULT_DRIVER "VT"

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
 * never under a lock) and what it said when it opened: the Stream driver until the terminal opens. Published whole,
 * once (threads a library's INIT procedure started may read it as it opens). */
typedef struct in_use {
  const xb_term_driver *d;
  xb_object_driver *o;
  int lines, snapshots;
} in_use;
static const in_use kBeforeOpen = {&kStream, NULL, 0, 0};
static const in_use kStreamInstead = {&kStream, NULL, 0, 0};
static in_use opened;
static void *inUse = (void *)&kBeforeOpen;
static int openedOnce, endedOnce;

/* What the driver in use does now: it took the whole screen (the line output ended); RUN runs; the program ended;
 * text of the standard output went on the screen of a driver written in xBase, which shows it after the output lock
 * (forced). Atomic words: read under the output lock, set by drivers outside it too. */
static uint32_t whole, suspended, ended, streamShown;

static const in_use *current(void) { return xb_atomic_loadptr(&inUse, XB_ACQUIRE); }

static int is(const uint32_t *word) { return xb_atomic_load32(word, XB_ACQUIRE) != 0; }

/* Whether the line output has the terminal. */
static int lines_on(const in_use *u) { return u->lines && !is(&whole) && !is(&ended); }

void xb_term_whole_screen(void) { xb_atomic_store32(&whole, 1, XB_RELEASE); }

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

static void show_resizable(void *on) {
  xb_output_lock();
  current()->d->resizable(*(const int *)on);
  xb_output_unlock();
}

/* WindowResizable()'s value told to the driver in use. */
static void resizable_to_driver(xb_ctx *ctx, int on) {
  const in_use *u = current();
  if (u->o) xb_object_resizable(ctx, u->o, on);
  else if (u->d->resizable) xb_blocking_run(show_resizable, &on);
}

int xb_term_resizable(xb_ctx *ctx, int on) {
  xb_word_lock(&window.lock);
  int was = window.resizable;
  if (on >= 0) window.resizable = on;
  xb_word_unlock(&window.lock);
  if (on >= 0) resizable_to_driver(ctx, on);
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

/* Whether a driver is one of the runtime's own. */
static int is_built_in(const xb_term_driver *d) {
  for (size_t k = 0; k < sizeof kBuiltIn / sizeof kBuiltIn[0]; ++k)
    if (kBuiltIn[k] == d) return 1;
  return 0;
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

int xb_term_register_keeping(const xb_term_driver *d, int asDefault, int keep) {
  xb_word_lock(&registry.lock);
  size_t at;
  const xb_term_driver *was = find_locked(d->name, &at);
  int kept = was && keep && !is_built_in(was);
  if (kept) {
    /* another's driver of the name stays */
  } else if (was) {
    registry.list[at] = d;
    if (registry.preferred == was) registry.preferred = d; /* the default is the name's driver */
  } else {
    add_locked(d);
  }
  if (asDefault && !kept) registry.preferred = d;
  xb_word_unlock(&registry.lock);
  return !kept;
}

void xb_term_register(const xb_term_driver *d, int asDefault) { xb_term_register_keeping(d, asDefault, 0); }

void xb_term_start(const char *name) {
  xb_word_lock(&registry.lock);
  free(registry.chosen);
  registry.chosen = malloc(strlen(name) + 1);
  if (!registry.chosen) xb_gc_fatal("out of memory");
  memcpy(registry.chosen, name, strlen(name) + 1);
  xb_word_unlock(&registry.lock);
}

/* The model's new size, the mouse's bounds the whole screen; 0 when it cannot be had. */
static int model_size(int32_t rows, int32_t cols) {
  if (!xb_screen_set_size(rows, cols)) return 0;
  xb_mouse_resized();
  return 1;
}

/* Opens a driver, a C one's open() or an object's Open() (the object into `*u`), and takes the device's size; whether
 * it could. */
static int open_driver(xb_ctx *ctx, const xb_term_driver *d, in_use *u) {
  *u = (in_use){d, xb_object_driver_of(d), 0, 0};
  int32_t rows, cols;
  if (u->o) {
    if (!xb_object_open(ctx, u->o)) return 0;
    u->snapshots = xb_object_snapshots(u->o);
    if (xb_object_size(ctx, u->o, &rows, &cols)) model_size(rows, cols);
  } else {
    if (d->open && !d->open()) return 0;
    u->snapshots = d->snapshot != NULL;
    if (d->size && d->size(&rows, &cols)) model_size(rows, cols);
  }
  u->lines = d->lines; /* an object's, from its Lines() */
  return 1;
}

/* The environment of the program when the terminal opened (its settings, ErrorBlock()), which a driver's main loop
 * runs in: a root of the collector once taken. */
static xb_item loopEnv;

/* The driver's main loop, on the process's first thread (core/firstthread.c), attached to the collector with a
 * context of its own while it runs, in the program's environment. The program's end leaves it (driverLoop): the
 * driver's End() makes it return. An error nothing handled in it (or its QUIT) ends the program. */
static void main_loop(void) {
  const in_use *u = current();
  if (!u->o) {
    u->d->main_loop();
    return;
  }
  xb_gc_thread_attach((const void *)&u);
  xb_ctx *ctx = xb_ctx_new();
  ctx->driverLoop = 1;
  const char *low, *high;
  if (xb_platform_stack_bounds(&low, &high)) xb_ctx_set_stack(ctx, low, high);
  xb_env_restore(ctx, &loopEnv);
  xb_object_main_loop(ctx, u->o);
  if (xb_pending_get(ctx) & XB_PENDING_QUIT) xb_quit_all(ctx);
  xb_pending_clear(ctx, XB_PENDING_UNWIND);
  xb_memvar_let_go(ctx);
  xb_sched_thread_end();
  xb_ctx_free(ctx);
  xb_gc_thread_detach();
}

static int wants_main_loop(const in_use *u) {
  return u->o ? xb_object_main_thread(u->o) : u->d->main_loop != NULL;
}

void xb_term_open(xb_ctx *ctx) {
  if (openedOnce) return;
  openedOnce = 1;
  xb_word_lock(&registry.lock);
  const xb_term_driver *want = registry.chosen ? find_locked(registry.chosen, NULL) : NULL;
  if (!want) want = registry.preferred ? registry.preferred : find_locked(DEFAULT_DRIVER, NULL);
  const xb_term_driver *fallback = find_locked(kStream.name, NULL);
  if (!want) want = fallback;
  xb_word_unlock(&registry.lock);
  if (!open_driver(ctx, want, &opened)) { /* the Stream driver, the runtime's own when its replacement refuses too */
    if (fallback == want || !open_driver(ctx, fallback, &opened)) opened = (in_use){&kStream, NULL, 0, 0};
  }
  int loop = wants_main_loop(&opened);
  if (loop && opened.o) { /* the program's environment for the loop, taken before it starts */
    xb_gc_add_root(&loopEnv, 1);
    xb_env_capture(ctx, &loopEnv);
  }
  xb_atomic_storeptr(&inUse, &opened, XB_RELEASE);
  if (loop && !xb_first_thread_run(main_loop)) {
    /* the program runs on the process's first thread itself (its own could not start): the Stream driver instead */
    if (opened.o) xb_object_end(ctx, opened.o);
    else if (opened.d->end) opened.d->end();
    xb_atomic_storeptr(&inUse, (void *)&kStreamInstead, XB_RELEASE);
  }
  xb_word_lock(&window.lock);
  char *title = window.title ? title_copy(window.title, strlen(window.title)) : NULL; /* a title set before */
  int resizable = window.resizable;
  xb_word_unlock(&window.lock);
  if (title) title_to_driver(ctx, title_shown(xb_codepage_of(ctx), title, strlen(title)));
  free(title);
  if (resizable) resizable_to_driver(ctx, 1); /* set before; a driver starts with a size the user cannot change */
}

void xb_term_end(xb_ctx *ctx) {
  if (endedOnce) return;
  endedOnce = 1;
  xb_term_open(ctx); /* the program stopped before it opened: the driver ends as it would (the Dump driver's screen) */
  xb_console_end();
  xb_atomic_store32(&ended, 1, XB_RELEASE); /* from now on the streams take what is written: the driver goes */
  const in_use *u = current();
  if (u->o) xb_object_end(ctx, u->o);
  else if (u->d->end) u->d->end();
  xb_lines_end();
}

void xb_term_screen_locked(const xb_codepage *cp, const char *text, size_t len) {
  const in_use *u = current();
  const xb_term_driver *d = u->d;
  if (lines_on(u)) xb_lines_console(cp, text, len);
  else if (!d->console || !d->console(cp, text, len)) xb_screen_console(cp, text, len);
  if (d->show) d->show(0);
}

/* A driver written in xBase shows the screen when no update is held (DispBegin()), unless forced. */
static void show_object(xb_ctx *ctx, xb_object_driver *o, int force) {
  if (force || !xb_screen_hold(0)) xb_object_show(ctx, o, force);
}

static void show(void *p) {
  (void)p;
  xb_output_lock();
  current()->d->show(0);
  xb_output_unlock();
}

void xb_term_refresh(xb_ctx *ctx) {
  const in_use *u = current();
  if (u->o) show_object(ctx, u->o, 0);
  else if (u->d->show) xb_blocking_run(show, NULL);
}

void xb_term_output_done(xb_ctx *ctx, int console) {
  const in_use *u = current();
  if (!u->o) return;
  int forced = xb_atomic_xchg32(&streamShown, 0, XB_ACQ_REL) != 0;
  if (forced || console) show_object(ctx, u->o, forced);
}

void xb_term_resized(int32_t rows, int32_t cols) {
  if (model_size(rows, cols)) xb_keys_event(K_RESIZE);
}

int xb_term_post_key(int32_t code) { return xb_keys_event(code); }

void xb_term_post_mouse(int action, int button, int32_t row, int32_t col) { xb_keys_mouse(action, button, row, col); }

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

void xb_term_suspend(xb_ctx *ctx, int on) {
  const in_use *u = current();
  if (on) xb_atomic_store32(&suspended, 1, XB_RELEASE);
  if (u->o) xb_object_suspend(ctx, u->o, on);
  else if (u->d->suspend) xb_blocking_run(suspend, &on);
  if (!on) xb_atomic_store32(&suspended, 0, XB_RELEASE);
}

int xb_term_keyboard(void) { return current()->d->keyboard; }

int xb_term_erase(void) {
  const in_use *u = current();
  return u->o ? xb_object_erase(u->o) : u->d->erase ? u->d->erase() : 0x7F;
}

int xb_term_has_mouse(void) { return current()->d->mouse; }

int xb_term_object(void) { return current()->o != NULL; }

int xb_term_object_in_use(xb_item *self) {
  const in_use *u = current();
  if (!u->o) return 0;
  xb_object_self(u->o, self);
  return 1;
}

int xb_term_nested(void) { return xb_object_in_input(); }

void xb_term_stream_locked(const xb_codepage *cp, int err, const char *text, size_t len) {
  const in_use *u = current();
  /* a terminal's driver: its line output, else its screen at the cursor, as the console writes (Clipper's go straight
   * to the screen), shown even while updates are held; the standard error when it is that terminal too */
  if (u->lines && !is(&ended) && !is(&suspended) && (!err || xb_platform_tty_stderr())) {
    if (lines_on(u)) {
      xb_lines_stream(cp, err, text, len);
      return;
    }
    xb_screen_console(cp, text, len);
    if (u->o) xb_atomic_store32(&streamShown, 1, XB_RELEASE);
    else if (u->d->show) u->d->show(1);
    return;
  }
  if (u->d->stream && u->d->stream(cp, err, text, len)) return;
  if (err) fflush(stdout); /* the two keep their order on a terminal */
  fwrite(text, 1, len, err ? stderr : stdout);
}

int64_t xb_term_input(xb_ctx *ctx, void *buf, size_t n, int64_t ns) {
  const in_use *u = current();
  if (u->o) return xb_object_input(ctx, u->o, buf, n, ns);
  return u->d->input ? u->d->input(buf, n, ns) : -1;
}

int xb_term_snapshots(void) { return current()->snapshots; }

static void snapshot(void *p) {
  (void)p;
  xb_output_lock();
  current()->d->snapshot();
  xb_output_unlock();
}

void xb_term_snapshot(xb_ctx *ctx) {
  const in_use *u = current();
  if (u->o) xb_object_snapshot(ctx, u->o);
  else if (u->d->snapshot) xb_blocking_run(snapshot, NULL);
}

static void write_dump(void *p) {
  (void)p;
  xb_buffer text = {0};
  xb_screen_dump(&text);
  xb_output_lock();
  fwrite(text.p, 1, text.len, stdout);
  xb_platform_flush(stdout);
  xb_output_unlock();
  xb_buffer_free(&text);
}

void xb_term_dump(void) { xb_blocking_run(write_dump, NULL); }

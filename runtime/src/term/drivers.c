/* The terminal drivers (docs/terminal.md#drivers): Stream, the console's text to the standard output as it was
 * written (no screen shows: the screen functions keep the model), and Dump, the screen written as text when the
 * program ends, both taking the keys from the standard input; VT, a terminal's (term/vt.c). */
#include "term/screen.h"

#include "term/console.h"
#include "term/keys.h"
#include "term/mouse.h"
#include "term/vt.h"

#include "core/codepage.h"
#include "core/sync.h"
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
static const xb_term_driver *const kDrivers[] = {&kStream, &kDump, &xb_term_vt};

static const xb_term_driver *chosen, *driver = &kStream;
static int ended;

/* WindowTitle()'s and WindowResizable()'s values, under their word lock. */
static struct {
  uint32_t lock;
  char *title; /* NULL: "" */
  int resizable;
} window;

static void show_title(void *title) {
  xb_output_lock();
  driver->title(title);
  xb_output_unlock();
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

char *xb_term_title(const xb_codepage *cp, const char *title, size_t len) {
  xb_word_lock(&window.lock);
  char *was = window.title;
  if (title) window.title = title_copy(title, len);
  else if (was) was = title_copy(was, strlen(was));
  xb_word_unlock(&window.lock);
  char *shown = title && driver->title ? title_shown(cp, title, len) : NULL;
  if (shown) {
    xb_blocking_run(show_title, shown);
    free(shown);
  }
  return was;
}

int xb_term_resizable(int on) {
  xb_word_lock(&window.lock);
  int was = window.resizable;
  if (on >= 0) window.resizable = on;
  xb_word_unlock(&window.lock);
  return was;
}

void xb_term_start(const char *name) {
  for (size_t k = 0; k < sizeof kDrivers / sizeof kDrivers[0]; ++k)
    if (xb_name_is(name, strlen(name), kDrivers[k]->name)) chosen = kDrivers[k];
}

void xb_term_open(void) {
  const xb_term_driver *want = chosen ? chosen : &xb_term_vt;
  driver = !want->open || want->open() ? want : &kStream;
}

void xb_term_end(void) {
  if (ended) return;
  ended = 1;
  xb_console_end();
  if (driver->end) driver->end();
}

void xb_term_screen_locked(const xb_codepage *cp, const char *text, size_t len) {
  if (!driver->console || !driver->console(cp, text, len)) xb_screen_console(cp, text, len);
  if (driver->show) driver->show();
}

static void show(void *p) {
  (void)p;
  xb_output_lock();
  driver->show();
  xb_output_unlock();
}

void xb_term_refresh(void) {
  if (driver->show) xb_blocking_run(show, NULL);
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

int xb_term_set_mode(int32_t rows, int32_t cols) {
  return driver->set_size ? driver->set_size(rows, cols) : model_size(rows, cols);
}

static void suspend(void *p) {
  xb_output_lock();
  driver->suspend(*(const int *)p);
  xb_output_unlock();
}

void xb_term_suspend(int suspended) {
  if (driver->suspend) xb_blocking_run(suspend, &suspended);
}

int xb_term_keyboard(void) { return driver->keyboard; }

int xb_term_erase(void) { return driver->erase ? driver->erase() : 0x7F; }

int xb_term_mouse(void) { return driver->mouse; }

void xb_term_stream_locked(const xb_codepage *cp, int err, const char *text, size_t len) {
  if (driver->stream && driver->stream(cp, err, text, len)) return;
  if (err) fflush(stdout); /* the two keep their order on a terminal */
  fwrite(text, 1, len, err ? stderr : stdout);
}

int64_t xb_term_input(void *buf, size_t n, int64_t ns) { return driver->input ? driver->input(buf, n, ns) : -1; }

int xb_term_snapshots(void) { return driver->snapshots; }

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

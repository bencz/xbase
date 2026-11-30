/* The terminal drivers (docs/terminal.md): Stream, the console's text to the standard output as it was written (no
 * screen shows: the screen functions keep the model), and Dump, the screen written as text when the program ends; both
 * take the keys from the standard input. */
#include "term/screen.h"

#include "term/console.h"

#include "core/codepage.h"
#include "core/sync.h"
#include "xbrt_int.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void stream_console(const char *text, size_t len) { fwrite(text, 1, len, stdout); }

static const xb_term_driver kStream = {"STREAM", stream_console, xb_platform_input_read, NULL, 0};
static const xb_term_driver kDump = {"DUMP", NULL, xb_platform_input_read, xb_term_dump, 1};
static const xb_term_driver *const kDrivers[] = {&kStream, &kDump};

static const xb_term_driver *driver = &kStream;
static int ended;

/* WindowTitle()'s and WindowResizable()'s values, under their word lock. */
static struct {
  uint32_t lock;
  char *title; /* NULL: "" */
  int resizable;
} window;

char *xb_term_title(const char *title, size_t len) {
  xb_word_lock(&window.lock);
  char *was = window.title;
  if (title) {
    window.title = malloc(len + 1);
    if (!window.title) xb_gc_fatal("out of memory");
    memcpy(window.title, title, len);
    window.title[len] = '\0';
  } else if (was) {
    size_t n = strlen(was);
    was = malloc(n + 1);
    if (!was) xb_gc_fatal("out of memory");
    memcpy(was, window.title, n + 1);
  }
  xb_word_unlock(&window.lock);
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
    if (xb_name_is(name, strlen(name), kDrivers[k]->name)) driver = kDrivers[k];
}

void xb_term_end(void) {
  if (ended) return;
  ended = 1;
  xb_console_end();
  if (driver->end) driver->end();
}

void xb_term_screen_locked(const xb_codepage *cp, const char *text, size_t len) {
  if (driver->console) driver->console(text, len);
  xb_screen_console(cp, text, len);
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

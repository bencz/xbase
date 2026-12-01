/* Terminal drivers written in xBase (term/objdriver.h, docs/terminal.md#drivers-written-in-xbase). */
#include "term/objdriver.h"

#include "term/screen.h"

#include "xbrt_int.h"

#include "core/grow.h"
#include "core/sync.h"
#include "platform/atomic.h"

#include <stdlib.h>
#include <string.h>

struct xb_object_driver {
  xb_term_driver d; /* its name, its flags read at Open(); its functions are not called: term/drivers.c routes here */
  xb_item self;     /* a root of the collector's */
  int erase, snapshots, mainThread;
};

/* Every driver written in xBase registered, under a word lock. */
static struct {
  uint32_t lock;
  xb_object_driver **list;
  size_t len, cap;
} objects;

/* Show()'s turn: a thread asks by setting `again`, then shows while it holds `showing`, as long as `again` was set
 * (by itself or by a thread that asked meanwhile). Each thread stores one word and then loads the other, which only a
 * sequentially consistent order keeps from both missing the other's store. A Show() that changes the screen itself
 * (on its thread: `inShow`) asks nothing: that change shows at the next Show(). A thread that asks for a forced show
 * sets `forced` before `again`: the next Show() is sent .T. Input() runs on its thread with `inInput` set: a key it
 * asks for comes from what the queue holds, without a wait (term/keys.c). */
static uint32_t showing, again, forced;
static XB_THREAD_LOCAL int inShow, inInput;

/* The bytes Input() gave past those a read took. */
static struct {
  char *p;
  size_t len, at;
} rest;

static int unwinding(xb_ctx *ctx) { return (xb_pending_get(ctx) & XB_PENDING_UNWIND) != 0; }

/* Sends `message` to the driver with `argc` arguments (each rooted from when it was made: no allocation between); the
 * result into `r`, rooted by the caller. */
static void send(xb_ctx *ctx, xb_object_driver *od, const char *message, xb_item *r, uint32_t argc,
                 const xb_item *args) {
  xb_item argv[3];
  argv[0] = od->self;
  for (uint32_t k = 0; k < argc; ++k) argv[k + 1] = args[k];
  for (uint32_t k = 0; k <= argc; ++k) xb_gc_root_push(ctx, &argv[k]);
  xb_set_nil(r);
  xb_op_send(ctx, r, message, argc + 1, argv);
  xb_gc_root_pop(ctx, argc + 1);
}

/* Sends a message whose result is a logical (anything else: `otherwise`). */
static int ask(xb_ctx *ctx, xb_object_driver *od, const char *message, uint32_t argc, const xb_item *args,
               int otherwise) {
  xb_item r;
  xb_set_nil(&r);
  xb_gc_root_push(ctx, &r);
  send(ctx, od, message, &r, argc, args);
  int answer = !unwinding(ctx) && r.type == XB_T_LOGICAL ? r.v.l : otherwise;
  xb_gc_root_pop(ctx, 1);
  return answer;
}

/* Sends a message whose result is not used. */
static void tell(xb_ctx *ctx, xb_object_driver *od, const char *message, uint32_t argc, const xb_item *args) {
  xb_item r;
  xb_set_nil(&r);
  xb_gc_root_push(ctx, &r);
  send(ctx, od, message, &r, argc, args);
  xb_gc_root_pop(ctx, 1);
}

int xb_object_driver_register(const xb_item *self, const char *name, size_t len, int asDefault, int keep) {
  xb_object_driver *od = calloc(1, sizeof *od);
  char *copy = malloc(len + 1);
  if (!od || !copy) xb_gc_fatal("out of memory");
  memcpy(copy, name, len);
  copy[len] = '\0';
  od->d.name = copy;
  od->self = *self;
  od->erase = 0x7F;
  xb_gc_add_root(&od->self, 1);
  xb_word_lock(&objects.lock);
  objects.list = xb_grow_for_one(objects.list, objects.len, &objects.cap, sizeof *objects.list);
  objects.list[objects.len++] = od;
  xb_word_unlock(&objects.lock);
  if (xb_term_register_keeping(&od->d, asDefault, keep)) return 1;
  xb_set_nil(&od->self); /* not registered: no longer kept for the program */
  return 0;
}

xb_object_driver *xb_object_driver_of(const xb_term_driver *d) {
  xb_object_driver *found = NULL;
  xb_word_lock(&objects.lock);
  for (size_t k = 0; k < objects.len && !found; ++k)
    if (&objects.list[k]->d == d) found = objects.list[k];
  xb_word_unlock(&objects.lock);
  return found;
}

/* A positive number below `below` a message returns, else `otherwise`. */
static int64_t ask_number(xb_ctx *ctx, xb_object_driver *od, const char *message, int64_t below, int64_t otherwise) {
  xb_item r;
  xb_set_nil(&r);
  xb_gc_root_push(ctx, &r);
  send(ctx, od, message, &r, 0, NULL);
  int64_t n = otherwise;
  if (!unwinding(ctx) && xb_is_number(&r)) {
    int64_t got = xb_num_to_i64(&r);
    if (got > 0 && got < below) n = got;
  }
  xb_gc_root_pop(ctx, 1);
  return n;
}

void xb_object_self(const xb_object_driver *od, xb_item *self) { *self = od->self; }

int xb_object_open(xb_ctx *ctx, xb_object_driver *od) {
  if (!ask(ctx, od, "OPEN", 0, NULL, 0)) return 0;
  od->d.keyboard = ask(ctx, od, "KEYBOARD", 0, NULL, 0);
  od->d.mouse = ask(ctx, od, "MOUSE", 0, NULL, 0);
  od->d.lines = ask(ctx, od, "LINES", 0, NULL, 0);
  od->snapshots = ask(ctx, od, "SNAPSHOTS", 0, NULL, 0);
  od->mainThread = ask(ctx, od, "MAINTHREAD", 0, NULL, 0);
  od->erase = (int)ask_number(ctx, od, "ERASE", 0x80, 0x7F);
  return 1;
}

int xb_object_size(xb_ctx *ctx, xb_object_driver *od, int32_t *rows, int32_t *cols) {
  xb_item r;
  xb_set_nil(&r);
  xb_gc_root_push(ctx, &r);
  send(ctx, od, "SIZE", &r, 0, NULL);
  int ok = 0;
  if (!unwinding(ctx) && r.type == XB_T_ARRAY && xb_array_length(r.v.p) >= 2) {
    xb_item n[2];
    xb_array_get(r.v.p, 0, &n[0]);
    xb_array_get(r.v.p, 1, &n[1]);
    if (xb_is_number(&n[0]) && xb_is_number(&n[1])) {
      int64_t r64 = xb_num_to_i64(&n[0]), c64 = xb_num_to_i64(&n[1]);
      ok = r64 > 0 && r64 <= INT32_MAX && c64 > 0 && c64 <= INT32_MAX;
      if (ok) {
        *rows = (int32_t)r64;
        *cols = (int32_t)c64;
      }
    }
  }
  xb_gc_root_pop(ctx, 1);
  return ok;
}

int xb_object_snapshots(const xb_object_driver *od) { return od->snapshots; }
int xb_object_main_thread(const xb_object_driver *od) { return od->mainThread; }

void xb_object_show(xb_ctx *ctx, xb_object_driver *od, int force) {
  if (force) xb_atomic_xchg32(&forced, 1, XB_SEQ_CST); /* also from Show() itself: its next one is forced */
  if (inShow) return;
  xb_atomic_xchg32(&again, 1, XB_SEQ_CST);
  while (!xb_atomic_xchg32(&showing, 1, XB_SEQ_CST)) { /* this thread's turn, else the one showing shows again */
    inShow = 1;
    while (xb_atomic_xchg32(&again, 0, XB_SEQ_CST) && !unwinding(ctx)) {
      xb_item f;
      xb_set_logical(&f, xb_atomic_xchg32(&forced, 0, XB_SEQ_CST) != 0);
      tell(ctx, od, "SHOW", 1, &f);
    }
    inShow = 0;
    xb_atomic_xchg32(&showing, 0, XB_SEQ_CST);
    if (unwinding(ctx) || !xb_atomic_load32(&again, XB_SEQ_CST)) break; /* asked after the last look: shown again */
  }
}

int xb_object_in_input(void) { return inInput; }

int64_t xb_object_input(xb_ctx *ctx, xb_object_driver *od, void *buf, size_t n, int64_t ns) {
  if (rest.at == rest.len) {
    xb_item r, wait;
    xb_set_nil(&r);
    xb_gc_root_push(ctx, &r);
    xb_set_int(&wait, ns <= 0 ? 0 : (ns + XB_NS_PER_MS - 1) / XB_NS_PER_MS);
    inInput = 1;
    send(ctx, od, "INPUT", &r, 1, &wait);
    inInput = 0;
    /* NIL: the input has ended; an error raised in it (unwinding) or another value: no bytes this time */
    int ended = !unwinding(ctx) && r.type == XB_T_NIL;
    if (!unwinding(ctx) && r.type == XB_T_STRING && r.v.s->len) {
      char *p = realloc(rest.p, r.v.s->len);
      if (!p) xb_gc_fatal("out of memory");
      memcpy(p, xb_str_data(r.v.s), r.v.s->len);
      rest.p = p;
      rest.len = r.v.s->len;
      rest.at = 0;
    }
    xb_gc_root_pop(ctx, 1);
    if (ended) return -1;
  }
  size_t take = rest.len - rest.at < n ? rest.len - rest.at : n;
  if (take) memcpy(buf, rest.p + rest.at, take);
  rest.at += take;
  return (int64_t)take;
}

int xb_object_erase(const xb_object_driver *od) { return od->erase; }

void xb_object_title(xb_ctx *ctx, xb_object_driver *od, const char *title) {
  xb_item text;
  xb_set_str(&text, xb_str_new(title, strlen(title)));
  tell(ctx, od, "TITLE", 1, &text);
}

int xb_object_set_size(xb_ctx *ctx, xb_object_driver *od, int32_t rows, int32_t cols) {
  xb_item size[2];
  xb_set_int(&size[0], rows);
  xb_set_int(&size[1], cols);
  return ask(ctx, od, "SETSIZE", 2, size, 0);
}

void xb_object_resizable(xb_ctx *ctx, xb_object_driver *od, int on) {
  xb_item l;
  xb_set_logical(&l, on);
  tell(ctx, od, "RESIZABLE", 1, &l);
}

void xb_object_snapshot(xb_ctx *ctx, xb_object_driver *od) { tell(ctx, od, "SNAPSHOT", 0, NULL); }

void xb_object_main_loop(xb_ctx *ctx, xb_object_driver *od) { tell(ctx, od, "MAINLOOP", 0, NULL); }

void xb_object_suspend(xb_ctx *ctx, xb_object_driver *od, int suspended) {
  xb_item on;
  xb_set_logical(&on, suspended);
  tell(ctx, od, "SUSPEND", 1, &on);
}

void xb_object_end(xb_ctx *ctx, xb_object_driver *od) { tell(ctx, od, "END", 0, NULL); }

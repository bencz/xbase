#include "xbrt_int.h"

#include "core/codepage.h"
#include "core/error.h"
#include "core/file.h"
#include "core/shared_file.h"
#include "term/console.h"
#include "term/screen.h"

#include "fileio.ch"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* What one call writes: a new line first or not, then the display forms of the values separated by spaces. The bytes
 * are gathered first (a number's display is a new string, which a collection may move: copied as soon as it is
 * made), then written at once under the output lock (no other thread's output splits them), as a blocking operation
 * (the system may hold it while a pipe is full). */

typedef struct text_write {
  const xb_buffer *text;
  FILE *out;                    /* a standard stream, or NULL: the console (term/console.h) */
  const xb_codepage *codepage; /* the console's: how its text reads */
  const void *flow;             /* the writer's environment: the console's TO FILE file is its flow's */
  int newLine;                  /* the console's new line first */
} text_write;

static void run_write(void *p) {
  const text_write *w = p;
  xb_output_lock();
  if (!w->out) xb_console_write_locked(w->codepage, w->flow, w->newLine, w->text->p, w->text->len);
  else xb_term_stream_locked(w->codepage, w->out == stderr, w->text->p, w->text->len);
  xb_output_unlock();
}

static void write_text(xb_ctx *ctx, FILE *out, int newLine, const xb_buffer *text) {
  if (text->len || newLine) {
    text_write w = {text, out, xb_codepage_of(ctx), ctx->env, newLine};
    xb_blocking_run(run_write, &w);
    xb_term_output_done(ctx, !out);
  }
}

/* `newLine`: the console's only (a standard stream takes the values alone). */
static void write_list(xb_ctx *ctx, FILE *out, int newLine, uint32_t argc, const xb_item *argv) {
  char in_place[XB_TEXT_IN_PLACE];
  xb_buffer text = {in_place, 0, sizeof in_place, 0};
  for (uint32_t k = 0; k < argc; ++k) {
    if (k) xb_buffer_put(&text, " ", 1);
    const xb_str *s = xb_item_display(ctx, &argv[k]);
    xb_buffer_put(&text, xb_str_data(s), s->len);
  }
  write_text(ctx, out, newLine, &text);
  xb_buffer_free(&text);
}

/* __ConsoleWrite( lNewLine, [xValues...] ): a new line when lNewLine is .T., then the display forms of the values
 * (a string as it is, numbers, dates and logicals as QOut() shows them) separated by spaces, to the console
 * (term/console.h): the screen at its cursor and the driver's console (the Stream driver's: the standard output)
 * while SET CONSOLE is on, the alternate file, the TO FILE clause's file. */
void xbf___CONSOLEWRITE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  if (!argc) return;
  write_list(ctx, NULL, argv[0].type == XB_T_LOGICAL && argv[0].v.l, argc - 1, argv + 1);
}

/* __StdWrite( nHandle, [xValues...] ): the display forms of the values separated by spaces, to the standard output
 * (handle 1) or the standard error (handle 2), never to the console; any other handle is ignored. The standard output
 * is flushed before the standard error is written, so the two keep their order on a terminal. */
void xbf___STDWRITE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  if (!argc || !xb_is_number(&argv[0])) return;
  int64_t handle = xb_num_to_i64(&argv[0]);
  if (handle != 1 && handle != 2) return;
  write_list(ctx, handle == 1 ? stdout : stderr, 0, argc - 1, argv + 1);
}

/* __TextSave( cFile, [lPrinter] ) (TEXT TO FILE, and the TO FILE clauses of LIST, DISPLAY and TYPE): the flow's
 * console output also goes to the file cFile (.txt added when it has no extension, made anew), until __TextRestore();
 * one that cannot be made (or that the console writes to) is the error EG_CREATE 2013, which may be retried
 * (term/console.h). With lPrinter (TO PRINTER) and no file, it goes to the printer. Whether it goes there. */
void xbf___TEXTSAVE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  const char *name = argc > 0 && argv[0].type == XB_T_STRING ? xb_item_cstr(&argv[0]) : "";
  if (!name[0] && argc > 1 && argv[1].type == XB_T_LOGICAL && argv[1].v.l) {
    xb_console_to_printer_open(ctx->env);
    xb_set_logical(ret, 1);
    return;
  }
  xb_set_logical(ret, xb_console_to_file_open(ctx, "__TEXTSAVE", name, strlen(name)));
}

/* __Eject() (EJECT): a form feed to the printer; PRow() and PCol() 0. */
void xbf___EJECT(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(ret);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_console_eject();
}

/* PRow(), PCol(): the printer's head, the row and column it printed up to (from 0; the margin counts). */
void xbf_PROW(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  int32_t row = -1, col = -1;
  xb_console_printer_head(&row, &col);
  xb_set_int(ret, row);
}

void xbf_PCOL(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  int32_t row = -1, col = -1;
  xb_console_printer_head(&row, &col);
  xb_set_int(ret, col);
}

/* SetPRC( nRow, nCol ): the printer's head set there, nothing printed (both numbers from 0; else nothing changes). */
void xbf_SETPRC(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(ret);
  if (argc < 2 || !xb_is_number(&argv[0]) || !xb_is_number(&argv[1])) return;
  int64_t r = xb_num_to_i64(&argv[0]), c = xb_num_to_i64(&argv[1]);
  if (r < 0 || c < 0) return;
  int32_t row = xb_clamp_i32(r), col = xb_clamp_i32(c);
  xb_console_printer_head(&row, &col);
}

/* IsPrinter(): whether the system has a default printer to print to (its spooler: platform.h). */
void xbf_ISPRINTER(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ctx);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_set_logical(ret, xb_platform_spool_ready());
}

/* __TextRestore(): the flow's file of __TextSave() closed, its output going to the one before (if any) again. */
void xbf___TEXTRESTORE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  XB_UNUSED(argc);
  XB_UNUSED(argv);
  xb_console_to_file_close(ctx->env);
}

/* The file of __TypeFile()'s cToFile opened, unless it is the file typed (making it would empty it: the error
 * EG_CREATE 2013 with the sharing violation 32, which may be retried). */
static int type_to_file(xb_ctx *ctx, xb_file typed, const char *name) {
  char *path = xb_file_path_with_ext(name, strlen(name), ".txt");
  xb_file_id typedId, destId;
  int32_t err = 0;
  int same = xb_platform_file_id(typed, &typedId, &err) && xb_platform_path_id(path, &destId, &err) &&
             typedId.volume == destId.volume && typedId.index == destId.index;
  int opened = 0;
  for (uint16_t tries = 1; same; ++tries)
    if (xb_error_file(ctx, "__TYPEFILE", EG_CREATE, 2013, path, 32, tries) != 2) break;
  if (!same) opened = xb_console_to_file_open(ctx, "__TYPEFILE", name, strlen(name));
  free(path);
  return opened;
}

/* __TypeFile( cFile, [lPrint], [cToFile] ) (TYPE): a new line, then the file's bytes up to its end (as it was when
 * opened) or a Ctrl-Z, to the console, and also to the printer with lPrint (TO PRINTER) and to the file cToFile (made
 * as __TextSave() makes it) when one is given. A file that cannot be opened is the error EG_OPEN 2011, which may be
 * retried; a read that fails ends the text. When cToFile cannot be made, nothing is typed. */
void xbf___TYPEFILE(xb_ctx *ctx, xb_item *ret, uint32_t argc, xb_item *argv) {
  XB_UNUSED(ret);
  const char *file = argc > 0 && argv[0].type == XB_T_STRING ? xb_item_cstr(&argv[0]) : "";
  xb_file f;
  int opened = 0;
  for (uint16_t tries = 1; !opened; ++tries) {
    int32_t err = 0;
    opened = xb_shared_plain_open(file, FO_READ, &f, &err);
    if (!opened && xb_error_file(ctx, "__TYPEFILE", EG_OPEN, 2011, file, err, tries) != 2) return;
  }
  int32_t err = 0;
  int64_t left = xb_platform_file_seek(f, 0, FS_END, &err); /* what is there now: not what the console adds to it */
  int toFile = 0; /* the file of cToFile opened: the flow's newest, which closes after */
  int typed = left >= 0 && xb_platform_file_seek(f, 0, FS_SET, &err) == 0;
  if (typed && argc > 2 && argv[2].type == XB_T_STRING) typed = toFile = type_to_file(ctx, f, xb_item_cstr(&argv[2]));
  int toPrinter = typed && argc > 1 && argv[1].type == XB_T_LOGICAL && argv[1].v.l;
  if (toPrinter) xb_console_to_printer_open(ctx->env);
  if (typed && !(xb_pending_get(ctx) & XB_PENDING_UNWIND)) {
    char chunk[4096];
    xb_buffer text = {chunk, 0, sizeof chunk, 0};
    int newLine = 1;
    while (left > 0) {
      int64_t got = xb_platform_file_read(f, chunk, left < (int64_t)sizeof chunk ? (size_t)left : sizeof chunk, &err);
      if (got <= 0) break;
      const char *end = memchr(chunk, XB_TEXT_EOF, (size_t)got);
      text.len = end ? (size_t)(end - chunk) : (size_t)got;
      write_text(ctx, NULL, newLine, &text);
      newLine = 0;
      left = end ? 0 : left - got;
    }
    if (newLine) write_text(ctx, NULL, 1, &text);
  }
  if (toPrinter) xb_console_to_file_close(ctx->env);
  if (toFile) xb_console_to_file_close(ctx->env);
  xb_shared_plain_close(f, &err);
}

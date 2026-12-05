/* The console's destinations (docs/terminal.md#the-consoles-destinations): what ? and ?? write goes to the screen
 * while SET CONSOLE is on, to the alternate file while SET ALTERNATE is on and one is open (SET ALTERNATE TO), to the
 * printer while SET PRINTER is on, and to the file of a TO FILE clause (LIST, DISPLAY, TYPE, TEXT) or the printer of
 * a TO PRINTER one, of the flow that writes. The printer also takes @ SAY's output with SET DEVICE TO PRINTER. The
 * settings of the screen, the alternate file and the printer are the program's, one for every thread, as the screen
 * is; everything here runs under the output lock (xb_output_lock), which also keeps each write whole, in a blocking
 * operation (files are written and opened). */
#ifndef XB_TERM_CONSOLE_H
#define XB_TERM_CONSOLE_H

#include <stddef.h>
#include <stdint.h>

struct xb_codepage;
struct xb_ctx;

/* The console's output, under the output lock: a new line first when `newLine`, then `text` (in codepage `cp`), from
 * the flow whose environment is `flow`. The screen takes it as the driver's console and the model (term/screen.h); a
 * file takes the bytes, a new line as the system's (xb_platform_eol). */
void xb_console_write_locked(const struct xb_codepage *cp, const void *flow, int newLine, const char *text, size_t len);

/* SET CONSOLE and SET ALTERNATE: whether the output goes to the screen, to the alternate file, before the call; then
 * `on` (1, 0; -1: unchanged). */
int xb_console_screen(int on);
int xb_console_alternate(int on);

/* SET ALTERNATE TO: the alternate file closed (a Ctrl-Z, XB_TEXT_EOF, written at its end), then `name` (`len` bytes, up
 * to a NUL; .txt added when it has no extension) opened unless it is empty: appended to with `additive` (a Ctrl-Z at
 * its end taken away; made when it does not exist), else made anew. One that cannot be is the error EG_CREATE 2013 of
 * the runtime function `frame`, which may be retried, and whose default leaves none open. Whether one is open. */
int xb_console_alternate_open(struct xb_ctx *ctx, const char *frame, const char *name, size_t len, int additive);
/* The alternate file's path, malloc'ed (NULL: none open). */
char *xb_console_alternate_path(void);

/* SET PRINTER, SET DEVICE TO PRINTER (1; 0 the screen), SET MARGIN: the setting before the call; then the value given
 * (-1: unchanged). */
int xb_console_printer(int on);
int xb_console_device(int toPrinter);
int32_t xb_console_margin(int32_t margin);
/* SET PRINTER TO: the printer's file closed (as written: no end mark), or the default printer's job handed to the
 * spooler; then `name` (.prn added when it has no extension) opened, appended to with `additive`, else made anew,
 * as xb_console_alternate_open opens one (its error EG_CREATE 2014). An empty name, or a device name of DOS's printer
 * (PRN, LPT1 to LPT9, any letter case), leaves the default printer; a file that could not be made leaves none (what is
 * printed is lost until the next SET PRINTER TO), never the default printer in its place. Whether the printer is
 * ready to take output. */
int xb_console_printer_open(struct xb_ctx *ctx, const char *frame, const char *name, size_t len, int additive);
/* The printer's file's path, malloc'ed (NULL: the default printer). */
char *xb_console_printer_path(void);
/* DevPos() and DevOut() with SET DEVICE TO PRINTER: the printer's head moved to the row and column (Clipper's moves:
 * a row before the head's ejects the page; new lines down to it; blanks to the column, the margin added, after a
 * carriage return when the head is past it), the text printed. 0 with SET DEVICE TO SCREEN (nothing done). */
int xb_console_device_pos(int32_t row, int32_t col);
int xb_console_device_out(const struct xb_codepage *cp, const char *text, size_t len);
/* EJECT: a form feed and a carriage return to the printer; the head at row 0, column 0. */
void xb_console_eject(void);
/* PRow(), PCol(), SetPRC(): the printer's head into `*row` and `*col`, after which those that are not -1 set it. */
void xb_console_printer_head(int32_t *row, int32_t *col);

/* A TO FILE clause's file for the context's flow (__TextSave()): `name` (`ext` added when it has no extension; "":
 * none) made anew as SET ALTERNATE TO makes one (a name that is the alternate file's or the flow's TO FILE file's is
 * the error too: making it would empty it), the
 * flow's output going there, and no longer to the flow's TO FILE file before it, until xb_console_to_file_close(),
 * which closes it and gives the one before back. Whether it is open. */
int xb_console_to_file_open(struct xb_ctx *ctx, const char *frame, const char *name, size_t len, const char *ext);
void xb_console_to_file_close(const void *flow);
/* A TO PRINTER clause for the flow (__TextSave() without a file): its output goes to the printer too (once while SET
 * PRINTER is on), beside its newest TO FILE file, until xb_console_to_file_close() closes the clause (the newest of
 * the flow's files and clauses). */
void xb_console_to_printer_open(const void *flow);
/* The end of a flow's environment: the TO FILE files it left open closed. */
void xb_console_flow_end(const void *flow);

/* The identity of the file of `path` is that of a file the console writes to (the alternate file, the printer's, a TO
 * FILE file). */
int xb_console_writes_to(const char *path);

/* The program's end: the console's files closed. */
void xb_console_end(void);

#endif

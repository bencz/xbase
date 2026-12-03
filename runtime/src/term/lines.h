/* The line output (docs/terminal.md#the-line-output): while a terminal's driver that starts so (xb_term_driver's
 * `lines`, TerminalDriver:Lines()) has not taken the whole screen, the console's text goes to the terminal as it is
 * written, as a stream does, and on the model; the standard output's and error's goes to the terminal in order with
 * it. Everything here runs under the output lock (term/drivers.c calls it). */
#ifndef XB_TERM_LINES_H
#define XB_TERM_LINES_H

#include <stddef.h>

struct xb_codepage;

/* The console's text (in codepage `cp`): on the terminal at once, in UTF-8 (a single-byte codepage's characters
 * converted, the control bytes as they are), and on the model; a Chr(8) blanks on the terminal the cells the model's
 * console blanks, which the terminal's own BS would not (it stops at the left edge and blanks nothing). */
void xb_lines_console(const struct xb_codepage *cp, const char *text, size_t len);
/* The standard output's or error's (`err`) text, on the terminal as the console's goes (not on the model): the
 * error's after the output's, as both reach the terminal. */
void xb_lines_stream(const struct xb_codepage *cp, int err, const char *text, size_t len);
/* The program's end: with `on` (the line output in use), the bytes of a character the console's last text ended
 * inside of written in CP437; the line output's buffer freed. */
void xb_lines_end(int on);

#endif

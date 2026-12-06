/* xbpty: the VT driver's tests (docs/testing.md#terminal-tests). Runs a program in a pseudo-terminal, follows a script
 * of keys typed as a terminal sends them, sizes, signals and waits, and replays what the program writes in a small
 * terminal emulator of its own, whose screen the script prints; the output is compared with the test's .out.
 *
 *   xbpty SCRIPT PROGRAM [ARGUMENTS...]
 *
 * The script's lines (a # starts a comment line):
 *   size ROWS COLS   the terminal's size, before the program starts (24 x 80 when not given)
 *   keys TEXT        bytes typed at once: \e Escape, \r, \n, \t, \\, \xHH
 *   expect TEXT      waits (10 s at most) until a row of the screen holds TEXT
 *   settle           waits until the program writes (2 s at most), then until it writes nothing for 200 ms (10 s at
 *                    most)
 *   resize ROWS COLS the terminal's new size (the program gets SIGWINCH); what a terminal shows after a resize is its
 *                    own, so the emulator's screen is filled with "~", which the program is to draw over
 *   background       (before the program starts) starts it outside the terminal's foreground
 *   erase HEX        (before the program starts) the byte the terminal's modes say Backspace sends (VERASE)
 *   signal NAME      TSTP, CONT or TERM to the terminal's foreground process group (the program's)
 *   screen           prints the screen: its size, the cursor, the rows, the colors as Clipper's attributes (as the
 *                    Dump driver's; "b" after a blinking run's), the modes the program set, and any sequence the
 *                    emulator does not know
 *   modes            prints the terminal's input modes (raw or as a shell has them)
 *   echo TEXT        prints the text
 *   end              waits (10 s at most) for the program to end and prints its exit code
 * The program starts at the first line that is not `size` or `background`, in a process group of its own, in a session
 * whose leader (a process of the harness's) waits for it and ends as it ends: a group with a parent in its session, so
 * that SIGTSTP stops it as a shell's job. */
#define _XOPEN_SOURCE 700
#if defined(__APPLE__)
#define _DARWIN_C_SOURCE
#endif

#include <errno.h>
#include <fcntl.h>
#include <locale.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/wait.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>
#include <wchar.h>

#define WAIT_MS 10000
#define QUIET_MS 200
#define FIRST_MS 2000
#define MAX_PARAMS 16

/* A cell: its character and the mark after it, its colors (ANSI's 0 to 15, -1 the terminal's default), blinking. */
typedef struct cell {
  uint32_t ch, mark;
  int fg, bg, blink;
} cell;

static struct {
  int rows, cols, row, col, pendingWrap;
  int top, bottom;                             /* the scrolling region's rows (DECSTBM), from 0, both in it */
  cell *cells;
  int fg, bg, blink;                           /* the SGR in effect */
  int wrap, cursorOn, shape, paste, mouse[4];  /* the modes: ?7, ?25, DECSCUSR, ?2004, ?1000 ?1002 ?1003 ?1006 */
  char title[256], titles[4][256]; /* the title, and xterm's title stack (CSI 22 t pushes, CSI 23 t pops) */
  int titlesLen;
  char unknown[1024];                          /* the sequences not known, as text */
  /* The parser: the state, a UTF-8 character's bytes, a sequence's bytes. */
  int state;
  uint32_t utf8;
  int utf8Left;
  char seq[256];
  size_t seqLen;
} term;

enum { GROUND, ESCAPE, CSI_SEQ, OSC_SEQ, OSC_ESCAPE };

static pid_t child;
static int master = -1, ended, status, background, eraseByte = -1;

static int64_t now_ms(void) {
  struct timespec t;
  clock_gettime(CLOCK_MONOTONIC, &t);
  return (int64_t)t.tv_sec * 1000 + t.tv_nsec / 1000000;
}

static cell *at(int r, int c) { return &term.cells[(size_t)r * (size_t)term.cols + (size_t)c]; }

static cell blank(void) { return (cell){' ', 0, term.fg, term.bg, 0}; }

static void resize_term(int rows, int cols) {
  cell *cells = malloc((size_t)rows * (size_t)cols * sizeof(cell));
  if (!cells) exit(2);
  for (int r = 0; r < rows; ++r)
    for (int c = 0; c < cols; ++c)
      cells[(size_t)r * (size_t)cols + (size_t)c] =
          r < term.rows && c < term.cols ? *at(r, c) : (cell){' ', 0, -1, -1, 0};
  free(term.cells);
  term.cells = cells;
  term.rows = rows;
  term.cols = cols;
  term.top = 0;
  term.bottom = rows - 1;
  if (term.row >= rows) term.row = rows - 1;
  if (term.col >= cols) term.col = cols - 1;
  term.pendingWrap = 0;
}

/* The rows from top to bottom (both kept) moved up by n (down by -n), the rows left blank. */
static void scroll_rows(int top, int bottom, int n) {
  int height = bottom - top + 1, count = n < 0 ? -n : n;
  if (count > height) count = height;
  size_t moved = (size_t)(height - count) * (size_t)term.cols * sizeof(cell);
  if (n > 0) memmove(at(top, 0), at(top + count, 0), moved);
  else memmove(at(top + count, 0), at(top, 0), moved);
  for (int r = n > 0 ? bottom - count + 1 : top; r < (n > 0 ? bottom + 1 : top + count); ++r)
    for (int c = 0; c < term.cols; ++c) *at(r, c) = blank();
}

/* A line feed: at the scrolling region's last row the region scrolls. */
static void line_feed(void) {
  if (term.row == term.bottom) scroll_rows(term.top, term.bottom, 1);
  else if (term.row + 1 < term.rows) ++term.row;
}

static void put_char(uint32_t ch) {
  int width = wcwidth((wchar_t)ch);
  if (width == 0 && ch >= 0x300) { /* a mark: on the character before the cursor */
    int c = term.pendingWrap ? term.col : term.col - 1;
    if (c >= 0 && !at(term.row, c)->mark) at(term.row, c)->mark = ch;
    return;
  }
  if (width < 1) width = 1;
  if (term.pendingWrap && term.wrap) {
    term.col = 0;
    line_feed();
  }
  term.pendingWrap = 0;
  if (term.col + width > term.cols) {
    if (!term.wrap) return;
    term.col = 0;
    line_feed();
  }
  cell x = {ch, 0, term.fg, term.bg, term.blink};
  *at(term.row, term.col) = x;
  if (width == 2) *at(term.row, term.col + 1) = (cell){0, 0, term.fg, term.bg, term.blink};
  term.col += width;
  if (term.col >= term.cols) {
    term.col = term.cols - 1;
    term.pendingWrap = 1;
  }
}

static void note_unknown(const char *kind) {
  size_t used = strlen(term.unknown);
  snprintf(term.unknown + used, sizeof term.unknown - used, "%s %.*s\n", kind, (int)term.seqLen, term.seq);
}

static void erase(int r, int from, int to) {
  for (int c = from; c <= to && c < term.cols; ++c) *at(r, c) = blank();
}

static void sgr(const int *p, int n) {
  if (!n) {
    term.fg = term.bg = -1;
    term.blink = 0;
  }
  for (int k = 0; k < n; ++k) {
    int v = p[k];
    if (v == 0) {
      term.fg = term.bg = -1;
      term.blink = 0;
    } else if (v == 5) {
      term.blink = 1;
    } else if (v == 25) {
      term.blink = 0;
    } else if (v >= 30 && v <= 37) {
      term.fg = v - 30;
    } else if (v == 39) {
      term.fg = -1;
    } else if (v >= 40 && v <= 47) {
      term.bg = v - 40;
    } else if (v == 49) {
      term.bg = -1;
    } else if (v >= 90 && v <= 97) {
      term.fg = v - 90 + 8;
    } else if (v >= 100 && v <= 107) {
      term.bg = v - 100 + 8;
    } else {
      note_unknown("SGR");
      return;
    }
  }
}

static void private_mode(int mode, int on) {
  static const int kMouse[4] = {1000, 1002, 1003, 1006};
  if (mode == 7) term.wrap = on;
  else if (mode == 25) term.cursorOn = on;
  else if (mode == 2004) term.paste = on;
  else {
    for (int k = 0; k < 4; ++k)
      if (mode == kMouse[k]) {
        term.mouse[k] = on;
        return;
      }
    note_unknown("mode");
  }
}

static void csi(void) {
  int p[MAX_PARAMS] = {0}, n = 0;
  char priv = 0, inter = 0, final = term.seq[term.seqLen - 1];
  size_t i = 0;
  if (term.seqLen > 1 && term.seq[0] >= '<' && term.seq[0] <= '?') priv = term.seq[i++];
  for (; i + 1 < term.seqLen; ++i) {
    char c = term.seq[i];
    if (c >= '0' && c <= '9') {
      if (!n) n = 1;
      p[n - 1] = p[n - 1] * 10 + (c - '0');
    } else if (c == ';') {
      if (!n) n = 1;
      if (n < MAX_PARAMS) ++n;
    } else {
      inter = c;
    }
  }
  int a = n > 0 && p[0] ? p[0] : 1, b = n > 1 && p[1] ? p[1] : 1;
  if (priv == '?' && (final == 'h' || final == 'l')) {
    for (int k = 0; k < (n ? n : 1); ++k) private_mode(p[k], final == 'h');
    return;
  }
  if (priv) {
    note_unknown("CSI");
    return;
  }
  if (inter == ' ' && final == 'q') {
    term.shape = n ? p[0] : 0;
    return;
  }
  if (inter) {
    note_unknown("CSI");
    return;
  }
  term.pendingWrap = 0;
  switch (final) {
  case 'H':
  case 'f':
    term.row = a - 1 < term.rows ? a - 1 : term.rows - 1;
    term.col = b - 1 < term.cols ? b - 1 : term.cols - 1;
    break;
  case 'A': term.row = term.row - a < 0 ? 0 : term.row - a; break;
  case 'B': term.row = term.row + a >= term.rows ? term.rows - 1 : term.row + a; break;
  case 'C': term.col = term.col + a >= term.cols ? term.cols - 1 : term.col + a; break;
  case 'D': term.col = term.col - a < 0 ? 0 : term.col - a; break;
  case 'G': term.col = a - 1 < term.cols ? a - 1 : term.cols - 1; break;
  case 'J': {
    int how = n ? p[0] : 0;
    for (int r = 0; r < term.rows; ++r)
      if (how >= 2 || (how == 0 && r > term.row) || (how == 1 && r < term.row)) erase(r, 0, term.cols - 1);
    if (how == 0) erase(term.row, term.col, term.cols - 1);
    if (how == 1) erase(term.row, 0, term.col);
    break;
  }
  case 'K': {
    int how = n ? p[0] : 0;
    erase(term.row, how == 0 ? term.col : 0, how == 1 ? term.col : term.cols - 1);
    break;
  }
  case 'm': sgr(p, n); break;
  case 'M': /* lines deleted at the cursor's row: the region's rows below it move up */
  case 'L': /* lines inserted there: the region's rows from it move down */
    if (term.row >= term.top && term.row <= term.bottom) scroll_rows(term.row, term.bottom, final == 'M' ? a : -a);
    term.col = 0;
    break;
  case 'r': { /* the scrolling region (DECSTBM): its first and last rows, from 1; the cursor home */
    int first = n > 0 && p[0] > 0 ? p[0] : 1, last = n > 1 && p[1] > 0 ? p[1] : term.rows;
    if (last > term.rows) last = term.rows;
    if (first < last) {
      term.top = first - 1;
      term.bottom = last - 1;
      term.row = 0;
      term.col = 0;
    }
    break;
  }
  case 't': /* window operations: the title's stack */
    if (p[0] == 22 && term.titlesLen < 4) memcpy(term.titles[term.titlesLen++], term.title, sizeof term.title);
    else if (p[0] == 23 && term.titlesLen > 0) memcpy(term.title, term.titles[--term.titlesLen], sizeof term.title);
    else note_unknown("CSI");
    break;
  default: note_unknown("CSI"); break;
  }
}

static void osc(void) {
  if (term.seqLen >= 2 && (term.seq[0] == '0' || term.seq[0] == '2') && term.seq[1] == ';')
    snprintf(term.title, sizeof term.title, "%.*s", (int)(term.seqLen - 2), term.seq + 2);
  else note_unknown("OSC");
}

static void feed(unsigned char b) {
  switch (term.state) {
  case ESCAPE:
    term.state = GROUND;
    if (b == '[') {
      term.state = CSI_SEQ;
      term.seqLen = 0;
    } else if (b == ']') {
      term.state = OSC_SEQ;
      term.seqLen = 0;
    } else {
      term.seq[0] = (char)b;
      term.seqLen = 1;
      note_unknown("ESC");
    }
    return;
  case CSI_SEQ:
    if (term.seqLen < sizeof term.seq) term.seq[term.seqLen++] = (char)b;
    if (b >= 0x40 && b <= 0x7E) {
      term.state = GROUND;
      csi();
    }
    return;
  case OSC_SEQ:
    if (b == 0x07) {
      term.state = GROUND;
      osc();
    } else if (b == 0x1B) {
      term.state = OSC_ESCAPE;
    } else if (term.seqLen < sizeof term.seq) {
      term.seq[term.seqLen++] = (char)b;
    }
    return;
  case OSC_ESCAPE:
    term.state = GROUND;
    osc();
    return;
  default: break;
  }
  if (term.utf8Left) {
    if ((b & 0xC0) == 0x80) {
      term.utf8 = term.utf8 << 6 | (b & 0x3Fu);
      if (--term.utf8Left == 0) put_char(term.utf8);
      return;
    }
    term.utf8Left = 0;
    put_char(0xFFFD);
  }
  if (b >= 0xC0) {
    term.utf8Left = b >= 0xF0 ? 3 : b >= 0xE0 ? 2 : 1;
    term.utf8 = b & (b >= 0xF0 ? 0x07u : b >= 0xE0 ? 0x0Fu : 0x1Fu);
    return;
  }
  switch (b) {
  case 0x1B: term.state = ESCAPE; break;
  case '\r':
    term.col = 0;
    term.pendingWrap = 0;
    break;
  case '\n':
    term.pendingWrap = 0;
    line_feed();
    break;
  case '\b':
    if (term.col > 0) --term.col;
    term.pendingWrap = 0;
    break;
  case '\t': term.col = (term.col / 8 + 1) * 8 < term.cols ? (term.col / 8 + 1) * 8 : term.cols - 1; break;
  case 0x07: break;
  default:
    if (b >= 0x20 && b < 0x7F) put_char(b);
    break;
  }
}

/* Reads what the program wrote, up to `ms` (0: what is there); whether bytes came. The program's end is noted. */
static int pump(int ms) {
  struct pollfd in = {master, POLLIN, 0};
  int ready = poll(&in, 1, ms);
  if (ready <= 0) return 0;
  unsigned char buf[4096];
  ssize_t got = read(master, buf, sizeof buf);
  if (got <= 0) {
    if (!ended && waitpid(child, &status, 0) == child) ended = 1;
    return 0;
  }
  for (ssize_t k = 0; k < got; ++k) feed(buf[k]);
  return 1;
}

/* Until the program writes nothing for QUIET_MS; with `first`, after it wrote something (FIRST_MS at most), so that
 * a busy machine's slow answer is waited for. */
static void settle(int first) {
  int64_t until = now_ms() + WAIT_MS;
  if (first) pump(FIRST_MS);
  while (now_ms() < until && pump(QUIET_MS)) {
  }
}

/* A character's UTF-8 bytes into `out`; their count. */
static size_t utf8(uint32_t ch, char out[4]) {
  if (ch < 0x80) {
    out[0] = (char)ch;
    return 1;
  }
  if (ch < 0x800) {
    out[0] = (char)(0xC0 | ch >> 6);
    out[1] = (char)(0x80 | (ch & 0x3F));
    return 2;
  }
  if (ch < 0x10000) {
    out[0] = (char)(0xE0 | ch >> 12);
    out[1] = (char)(0x80 | (ch >> 6 & 0x3F));
    out[2] = (char)(0x80 | (ch & 0x3F));
    return 3;
  }
  out[0] = (char)(0xF0 | ch >> 18);
  out[1] = (char)(0x80 | (ch >> 12 & 0x3F));
  out[2] = (char)(0x80 | (ch >> 6 & 0x3F));
  out[3] = (char)(0x80 | (ch & 0x3F));
  return 4;
}

static void put_utf8(uint32_t ch) {
  char out[4];
  fwrite(out, 1, utf8(ch, out), stdout);
}

/* A row's text, trailing blanks left out, into `out` as UTF-8 (for expect). */
static void row_text(int r, char *out, size_t size) {
  int end = term.cols;
  while (end > 0 && at(r, end - 1)->ch == ' ' && !at(r, end - 1)->mark) --end;
  size_t used = 0;
  for (int c = 0; c < end && used + 8 < size; ++c) {
    if (at(r, c)->ch) used += utf8(at(r, c)->ch, out + used);
    if (at(r, c)->mark) used += utf8(at(r, c)->mark, out + used);
  }
  out[used] = '\0';
}

static int shows(const char *text) {
  char row[4096];
  for (int r = 0; r < term.rows; ++r) {
    row_text(r, row, sizeof row);
    if (strstr(row, text)) return 1;
  }
  return 0;
}

/* A cell's colors as Clipper's attribute: the ANSI colors (red 1, green 2, blue 4) as Clipper's (blue 1, green 2,
 * red 4), the default foreground white, the default background black, blinking 0x80 (and 0x100, so that a run's "b"
 * tells it from a bright background). */
static unsigned attribute(const cell *x) {
  static const unsigned kClipper[8] = {0, 4, 2, 6, 1, 5, 3, 7};
  unsigned fg = x->fg < 0 ? 7u : kClipper[x->fg & 7] | (x->fg & 8 ? 8u : 0u);
  unsigned bg = x->bg < 0 ? 0u : kClipper[x->bg & 7] | (x->bg & 8 ? 8u : 0u);
  return fg | bg << 4 | (x->blink ? 0x180u : 0u);
}

static void print_screen(void) {
  printf("screen %d x %d, cursor %d, %d%s, shape %d\n", term.rows, term.cols, term.row, term.col,
         term.cursorOn ? "" : " hidden", term.shape);
  for (int r = 0; r < term.rows; ++r) {
    int end = term.cols;
    while (end > 0 && at(r, end - 1)->ch == ' ' && !at(r, end - 1)->mark) --end;
    printf("%2d|", r);
    for (int c = 0; c < end; ++c) {
      if (!at(r, c)->ch) continue;
      put_utf8(at(r, c)->ch);
      if (at(r, c)->mark) put_utf8(at(r, c)->mark);
    }
    printf("\n");
  }
  int header = 0;
  for (int r = 0; r < term.rows; ++r) {
    int plain = 1;
    for (int c = 0; c < term.cols && plain; ++c) plain = attribute(at(r, c)) == 0x07;
    if (plain) continue;
    if (!header) printf("colors\n");
    header = 1;
    printf("%2d|", r);
    for (int c = 0; c < term.cols;) {
      int run = c;
      while (run < term.cols && attribute(at(r, run)) == attribute(at(r, c))) ++run;
      unsigned a = attribute(at(r, c));
      printf("%s%02X%s*%d", c ? " " : "", a & 0xFFu, a & 0x100u ? "b" : "", run - c);
      c = run;
    }
    printf("\n");
  }
  printf("modes:%s%s%s%s%s%s title \"%s\"\n", term.wrap ? " wrap" : " nowrap", term.mouse[0] ? " 1000" : "",
         term.mouse[1] ? " 1002" : "", term.mouse[2] ? " 1003" : "", term.mouse[3] ? " 1006" : "",
         term.paste ? " paste" : "", term.title);
  if (term.unknown[0]) printf("unknown:\n%s", term.unknown);
  term.unknown[0] = '\0';
}

static void set_size(int rows, int cols) {
  struct winsize w = {(unsigned short)rows, (unsigned short)cols, 0, 0};
  resize_term(rows, cols);
  for (int r = 0; r < rows; ++r)
    for (int c = 0; c < cols; ++c) *at(r, c) = (cell){'~', 0, -1, -1, 0};
  if (master >= 0) ioctl(master, TIOCSWINSZ, &w);
}

/* The session's leader: makes the program's process group the terminal's foreground (unless `background`), then
 * waits for the program and ends as it ended. */
static void lead(int slave, char **argv) {
  int ready[2];
  if (pipe(ready) != 0) _exit(127);
  pid_t program = fork();
  if (program == 0) {
    setpgid(0, 0);
    char go;
    close(ready[1]);
    if (read(ready[0], &go, 1) != 1) _exit(127);
    close(ready[0]);
    dup2(slave, 0);
    dup2(slave, 1);
    dup2(slave, 2);
    if (slave > 2) close(slave);
    execv(argv[0], argv);
    _exit(127);
  }
  setpgid(program, program);
  if (!background) tcsetpgrp(slave, program);
  close(ready[0]);
  if (write(ready[1], "", 1) != 1) _exit(127);
  close(ready[1]);
  int st;
  while (waitpid(program, &st, 0) < 0 && errno == EINTR) {
  }
  if (WIFEXITED(st)) _exit(WEXITSTATUS(st));
  signal(WTERMSIG(st), SIG_DFL);
  kill(getpid(), WTERMSIG(st));
  _exit(128);
}

static void start(char **argv) {
  master = posix_openpt(O_RDWR | O_NOCTTY);
  if (master < 0 || grantpt(master) != 0 || unlockpt(master) != 0) {
    perror("xbpty: pseudo-terminal");
    exit(2);
  }
  const char *name = ptsname(master);
  struct termios modes;
  if (eraseByte >= 0 && tcgetattr(master, &modes) == 0) {
    modes.c_cc[VERASE] = (cc_t)eraseByte;
    tcsetattr(master, TCSANOW, &modes);
  }
  struct winsize w = {(unsigned short)term.rows, (unsigned short)term.cols, 0, 0};
  child = fork();
  if (child == 0) {
    setsid();
    int slave = open(name, O_RDWR);
    if (slave < 0) _exit(127);
#if defined(TIOCSCTTY)
    ioctl(slave, TIOCSCTTY, 0);
#endif
    ioctl(slave, TIOCSWINSZ, &w);
    close(master);
    lead(slave, argv);
  }
}

/* The script's text with its escapes, into `out`; its length. */
static size_t unescape(const char *s, char *out) {
  size_t n = 0;
  for (; *s; ++s) {
    if (*s != '\\' || !s[1]) {
      out[n++] = *s;
      continue;
    }
    ++s;
    switch (*s) {
    case 'e': out[n++] = 0x1B; break;
    case 'r': out[n++] = '\r'; break;
    case 'n': out[n++] = '\n'; break;
    case 't': out[n++] = '\t'; break;
    case 'x': {
      unsigned v = 0;
      for (int k = 0; k < 2 && s[1]; ++k) {
        char c = *++s;
        v = v * 16 + (unsigned)(c >= 'a' ? c - 'a' + 10 : c >= 'A' ? c - 'A' + 10 : c - '0');
      }
      out[n++] = (char)v;
      break;
    }
    default: out[n++] = *s; break;
    }
  }
  return n;
}

static void finish(void) {
  int64_t until = now_ms() + WAIT_MS;
  while (!ended && now_ms() < until) {
    pump(50);
    if (!ended && waitpid(child, &status, WNOHANG) == child) ended = 1;
  }
  while (pump(0)) {
  }
  if (!ended) {
    kill(child, SIGKILL);
    waitpid(child, &status, 0);
    printf("killed: the program did not end\n");
    return;
  }
  if (WIFEXITED(status)) printf("exit %d\n", WEXITSTATUS(status));
  else printf("signal %d\n", WTERMSIG(status));
}

int main(int argc, char **argv) {
  if (argc < 3) {
    fprintf(stderr, "usage: xbpty SCRIPT PROGRAM [ARGUMENTS...]\n");
    return 2;
  }
  if (!setlocale(LC_CTYPE, "C.UTF-8")) setlocale(LC_CTYPE, "en_US.UTF-8"); /* wcwidth() of UTF-8's characters */
  FILE *script = fopen(argv[1], "r");
  if (!script) {
    perror(argv[1]);
    return 2;
  }
  term.wrap = term.cursorOn = 1;
  term.fg = term.bg = -1;
  resize_term(24, 80);
  char line[4096], text[4096];
  int started = 0, done = 0;
  while (fgets(line, sizeof line, script)) {
    line[strcspn(line, "\r\n")] = '\0';
    if (!line[0] || line[0] == '#') continue;
    char *arg = strchr(line, ' ');
    if (arg) *arg++ = '\0';
    else arg = line + strlen(line);
    int rows, cols;
    if (!strcmp(line, "size") && !started && sscanf(arg, "%d %d", &rows, &cols) == 2) {
      resize_term(rows, cols);
      continue;
    }
    if (!strcmp(line, "erase") && !started) {
      eraseByte = (int)strtol(arg, NULL, 16);
      continue;
    }
    if (!strcmp(line, "background") && !started) {
      background = 1;
      continue;
    }
    if (!started) {
      start(argv + 2);
      started = 1;
    }
    if (!strcmp(line, "keys")) {
      size_t n = unescape(arg, text);
      if (write(master, text, n) != (ssize_t)n) printf("keys not written\n");
    } else if (!strcmp(line, "expect")) {
      int64_t until = now_ms() + WAIT_MS;
      while (!shows(arg) && now_ms() < until && !ended) pump(50);
      if (!shows(arg)) printf("timeout waiting for \"%s\"\n", arg);
    } else if (!strcmp(line, "settle")) {
      settle(1);
    } else if (!strcmp(line, "resize") && sscanf(arg, "%d %d", &rows, &cols) == 2) {
      set_size(rows, cols);
    } else if (!strcmp(line, "signal")) {
      int sig = !strcmp(arg, "TSTP") ? SIGTSTP : !strcmp(arg, "CONT") ? SIGCONT : SIGTERM;
      pid_t group = tcgetpgrp(master);
      if (group > 0) kill(-group, sig);
    } else if (!strcmp(line, "screen")) {
      settle(0);
      print_screen();
    } else if (!strcmp(line, "modes")) {
      struct termios t;
      if (tcgetattr(master, &t) == 0)
        printf("input: %s\n", (t.c_lflag & (ICANON | ECHO)) ? "as a shell has it"
                               : (t.c_lflag & ISIG)    ? "keys as typed, signals on"
                                                        : "raw");
    } else if (!strcmp(line, "echo")) {
      printf("%s\n", arg);
    } else if (!strcmp(line, "end")) {
      finish();
      done = 1;
    } else {
      printf("unknown script line: %s\n", line);
    }
    fflush(stdout);
  }
  fclose(script);
  if (!started) start(argv + 2);
  if (!done) finish();
  return 0;
}

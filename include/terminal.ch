/* terminal.ch - what a terminal driver written in xBase (a class that inherits TerminalDriver) or in C (xbrt.h) uses
 * besides inkey.ch (docs/terminal.md#drivers): where a key it posts came from, the mouse's reports a driver posts, the
 * elements of the screen's frame (TerminalDriver:Frame(), :Changes()), and the devices' modes and events
 * (TerminalDevice, ConsoleDevice).
 *
 * Only #define lines and C comments: the runtime (C) includes this same file, so the values are defined once. */

#ifndef XB_TERMINAL_CH
#define XB_TERMINAL_CH

/* Where a key came from (TerminalDriver:PostKey(), xb_term_post_key, __KeyKind()): Clipper's codes give some named keys
 * and some typed ones the same number (End and Ctrl+F are 6, Home and Ctrl+A 1, Ctrl+Right and Ctrl+B 2, Ctrl+End and
 * Ctrl+W 23), which MemoEdit() tells apart by it */
#define TERM_KEY_NONE      0 /* no key: an event of the mouse, the window's close */
#define TERM_KEY_NAMED     1 /* a named key: a cursor, editing or function key (a terminal's sequence) */
#define TERM_KEY_TYPED     2 /* a typed one: a character, a control key (a terminal's byte), KEYBOARD's codes */

/* A mouse's report (TerminalDriver:PostMouse(), xb_term_post_mouse): what happened */
#define TERM_MOUSE_MOVE    0 /* it moved */
#define TERM_MOUSE_PRESS   1 /* a button was pressed */
#define TERM_MOUSE_RELEASE 2 /* and released */

/* and the button: Clipper's left and right ones make events, the others (the middle one, a wheel) only move it */
#define TERM_MOUSE_LEFT    0
#define TERM_MOUSE_MIDDLE  1
#define TERM_MOUSE_RIGHT   2
#define TERM_MOUSE_OTHER   3

/* A terminal's input (TerminalDevice:Mode()): as it was found; the keys as typed (no echo, no line editing, a carriage
 * return kept), but those that make signals (Ctrl+C) making them; raw (no signal from a key either) */
#define TERM_TTY_FOUND 0
#define TERM_TTY_KEYS  1
#define TERM_TTY_RAW   2

/* What happened to it (TerminalDevice:Events(), bits) */
#define TERM_TTY_RESIZED   1 /* its size changed */
#define TERM_TTY_CONTINUED 2 /* the program continued after it was stopped: the screen is to be shown again */

/* The screen's frame: an array of these elements */
#define TERM_FRAME_ROWS     1  /* its size */
#define TERM_FRAME_COLS     2
#define TERM_FRAME_ROW      3  /* the cursor, which may stand outside the screen */
#define TERM_FRAME_COL      4
#define TERM_FRAME_SHAPE    5  /* the cursor's shape (setcurs.ch's SC_*) */
#define TERM_FRAME_BLINK    6  /* SetBlink(): .T., a background's bright bit blinks */
#define TERM_FRAME_HELD     7  /* DispBegin()'s depth: shown once it is 0 */
#define TERM_FRAME_DIRECT   8  /* .T. once the program wrote on the screen other than through the console */
#define TERM_FRAME_VERSION  9  /* a count of the screen's changes */
#define TERM_FRAME_SCROLLED 10 /* the rows the whole screen scrolled up (down: less) since the start */
#define TERM_FRAME_LEN      10

/* An input event of the Windows console (ConsoleDevice:Read()): an array of these elements, by its kind */
#define TERM_CONSOLE_KEY   1 /* a key pressed, or a character an Alt+keypad entry made */
#define TERM_CONSOLE_MOUSE 2 /* the mouse moved, a button changed, the wheel turned */
#define TERM_CONSOLE_SIZE  3 /* the console's buffer changed size: the window's may have */
#define TERM_EVENT_KIND    1 /* TERM_CONSOLE_* */
#define TERM_EVENT_KEY     2 /* a key's virtual key code (the system's VK_*) */
#define TERM_EVENT_CHAR    3 /* the character it types (a code point), 0: none */
#define TERM_EVENT_STATE   4 /* the modifiers and locks down (the system's control key state bits) */
#define TERM_EVENT_REPEAT  5 /* how many times the key repeated */
#define TERM_EVENT_ROW     6 /* the mouse's cell in the console's window, from 0 */
#define TERM_EVENT_COL     7
#define TERM_EVENT_BUTTONS 8 /* the buttons down (the system's bits; the wheel's turn in the high word) */
#define TERM_EVENT_FLAGS   9 /* what the mouse did (the system's event flags: moved, double click, wheeled) */
#define TERM_EVENT_LEN     9

#endif /* XB_TERMINAL_CH */

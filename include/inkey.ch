/* inkey.ch - the codes Inkey(), NextKey() and LastKey() return, and the event masks of Inkey() and SET EVENTMASK
 * (docs/terminal.md#keys-and-events).
 *
 * Only #define lines and C comments: the runtime (C) includes this same file, so the codes are defined once for xBase
 * code and for the runtime. A key that types a character is that character's byte in the codepage (each byte of it,
 * one key each, in UTF-8); the others are Clipper's codes, and K_RESIZE and K_WINDOW_CLOSE are xbase's own. */

#ifndef XB_INKEY_CH
#define XB_INKEY_CH

/* The cursor's keys */
#define K_UP             5 /* Up, Ctrl+E */
#define K_DOWN          24 /* Down, Ctrl+X */
#define K_LEFT          19 /* Left, Ctrl+S */
#define K_RIGHT          4 /* Right, Ctrl+D */
#define K_HOME           1 /* Home, Ctrl+A */
#define K_END            6 /* End, Ctrl+F */
#define K_PGUP          18 /* PgUp, Ctrl+R */
#define K_PGDN           3 /* PgDn, Ctrl+C */

#define K_CTRL_UP      397
#define K_CTRL_DOWN    401
#define K_CTRL_LEFT     26 /* also Ctrl+Z */
#define K_CTRL_RIGHT     2 /* also Ctrl+B */
#define K_CTRL_HOME     29 /* also Ctrl+] */
#define K_CTRL_END      23 /* also Ctrl+W */
#define K_CTRL_PGUP     31 /* also Ctrl+Hyphen */
#define K_CTRL_PGDN     30 /* also Ctrl+^ */

#define K_ALT_UP       408
#define K_ALT_DOWN     416
#define K_ALT_LEFT     411
#define K_ALT_RIGHT    413
#define K_ALT_HOME     407
#define K_ALT_END      415
#define K_ALT_PGUP     409
#define K_ALT_PGDN     417

/* Other keys */
#define K_ENTER         13 /* Enter, Ctrl+M */
#define K_RETURN        13
#define K_SPACE         32
#define K_ESC           27 /* Esc, Ctrl+[ */

#define K_CTRL_ENTER    10
#define K_CTRL_RETURN   10
#define K_CTRL_RET      10
#define K_CTRL_PRTSCR  379
#define K_CTRL_QUESTION 309

#define K_ALT_ENTER    284
#define K_ALT_RETURN   284
#define K_ALT_EQUALS   387
#define K_ALT_ESC      257

/* The keypad's */
#define KP_ALT_ENTER   422
#define KP_CTRL_5      399
#define KP_CTRL_SLASH  405
#define KP_CTRL_ASTERISK 406
#define KP_CTRL_MINUS  398
#define KP_CTRL_PLUS   400
#define KP_ALT_5         5
#define KP_ALT_SLASH   420
#define KP_ALT_ASTERISK 311
#define KP_ALT_MINUS   330
#define KP_ALT_PLUS    334

/* The editing keys */
#define K_INS           22 /* Ins, Ctrl+V */
#define K_DEL            7 /* Del, Ctrl+G */
#define K_BS             8 /* Backspace, Ctrl+H */
#define K_TAB            9 /* Tab, Ctrl+I */
#define K_SH_TAB       271

#define K_CTRL_INS     402
#define K_CTRL_DEL     403
#define K_CTRL_BS      127
#define K_CTRL_TAB     404

#define K_ALT_INS      418
#define K_ALT_DEL      419
#define K_ALT_BS       270
#define K_ALT_TAB      421

/* Ctrl and a letter */
#define K_CTRL_A         1
#define K_CTRL_B         2
#define K_CTRL_C         3
#define K_CTRL_D         4
#define K_CTRL_E         5
#define K_CTRL_F         6
#define K_CTRL_G         7
#define K_CTRL_H         8
#define K_CTRL_I         9
#define K_CTRL_J        10
#define K_CTRL_K        11
#define K_CTRL_L        12
#define K_CTRL_M        13
#define K_CTRL_N        14
#define K_CTRL_O        15
#define K_CTRL_P        16
#define K_CTRL_Q        17
#define K_CTRL_R        18
#define K_CTRL_S        19
#define K_CTRL_T        20
#define K_CTRL_U        21
#define K_CTRL_V        22
#define K_CTRL_W        23
#define K_CTRL_X        24
#define K_CTRL_Y        25
#define K_CTRL_Z        26

/* Alt and a letter or a digit */
#define K_ALT_A        286
#define K_ALT_B        304
#define K_ALT_C        302
#define K_ALT_D        288
#define K_ALT_E        274
#define K_ALT_F        289
#define K_ALT_G        290
#define K_ALT_H        291
#define K_ALT_I        279
#define K_ALT_J        292
#define K_ALT_K        293
#define K_ALT_L        294
#define K_ALT_M        306
#define K_ALT_N        305
#define K_ALT_O        280
#define K_ALT_P        281
#define K_ALT_Q        272
#define K_ALT_R        275
#define K_ALT_S        287
#define K_ALT_T        276
#define K_ALT_U        278
#define K_ALT_V        303
#define K_ALT_W        273
#define K_ALT_X        301
#define K_ALT_Y        277
#define K_ALT_Z        300
#define K_ALT_1        376
#define K_ALT_2        377
#define K_ALT_3        378
#define K_ALT_4        379
#define K_ALT_5        380
#define K_ALT_6        381
#define K_ALT_7        382
#define K_ALT_8        383
#define K_ALT_9        384
#define K_ALT_0        385

/* The function keys, alone and with Ctrl, Alt or Shift */
#define K_F1            28 /* also Ctrl+Backslash */
#define K_F2            -1
#define K_F3            -2
#define K_F4            -3
#define K_F5            -4
#define K_F6            -5
#define K_F7            -6
#define K_F8            -7
#define K_F9            -8
#define K_F10           -9
#define K_F11          -40
#define K_F12          -41

#define K_CTRL_F1      -20
#define K_CTRL_F2      -21
#define K_CTRL_F3      -22
#define K_CTRL_F4      -23
#define K_CTRL_F5      -24
#define K_CTRL_F6      -25
#define K_CTRL_F7      -26
#define K_CTRL_F8      -27
#define K_CTRL_F9      -28
#define K_CTRL_F10     -29
#define K_CTRL_F11     -44
#define K_CTRL_F12     -45

#define K_ALT_F1       -30
#define K_ALT_F2       -31
#define K_ALT_F3       -32
#define K_ALT_F4       -33
#define K_ALT_F5       -34
#define K_ALT_F6       -35
#define K_ALT_F7       -36
#define K_ALT_F8       -37
#define K_ALT_F9       -38
#define K_ALT_F10      -39
#define K_ALT_F11      -46
#define K_ALT_F12      -47

#define K_SH_F1        -10
#define K_SH_F2        -11
#define K_SH_F3        -12
#define K_SH_F4        -13
#define K_SH_F5        -14
#define K_SH_F6        -15
#define K_SH_F7        -16
#define K_SH_F8        -17
#define K_SH_F9        -18
#define K_SH_F10       -19
#define K_SH_F11       -42
#define K_SH_F12       -43

/* The mouse's events */
#define K_MOUSEMOVE   1001 /* the mouse moved */
#define K_LBUTTONDOWN 1002 /* its left button pressed */
#define K_LBUTTONUP   1003 /* and released */
#define K_RBUTTONDOWN 1004 /* its right button pressed */
#define K_RBUTTONUP   1005 /* and released */
#define K_LDBLCLK     1006 /* its left button double-clicked */
#define K_RDBLCLK     1007 /* its right button double-clicked */

/* The screen changed its size (the terminal's or the window's): MaxRow() and MaxCol() give the new one. It comes with
 * the keys (INKEY_KEYBOARD). */
#define K_RESIZE      1101
/* The user closed the window (a driver with a window posts it): the program ends as QUIT ends it when the queue gives
 * it, unless SetKey() gave it a block (SET KEY), which then runs in the wait states. With the keys (INKEY_KEYBOARD). */
#define K_WINDOW_CLOSE 1102

/* The event masks: which events Inkey() returns (SET EVENTMASK: INKEY_KEYBOARD at the start) */
#define INKEY_MOVE       1 /* the mouse's moves */
#define INKEY_LDOWN      2 /* its left button pressed (or double-clicked) */
#define INKEY_LUP        4 /* and released */
#define INKEY_RDOWN      8 /* its right button pressed (or double-clicked) */
#define INKEY_RUP       16 /* and released */
#define INKEY_KEYBOARD 128 /* the keys, K_RESIZE and K_WINDOW_CLOSE */
#define INKEY_ALL      159

#endif /* XB_INKEY_CH */

// console.ch - what the Console driver's classes share (docs/terminal.md#the-console-driver): the Windows console's
// numbers its input events carry (ConsoleDevice:Read()), and the driver's own.

#ifndef XB_GT_CONSOLE_CH
#define XB_GT_CONSOLE_CH

// The modifiers and locks of a key or a mouse event (the system's control key state bits)
#define CONSOLE_RIGHT_ALT  0x0001
#define CONSOLE_LEFT_ALT   0x0002
#define CONSOLE_RIGHT_CTRL 0x0004
#define CONSOLE_LEFT_CTRL  0x0008
#define CONSOLE_SHIFT      0x0010
#define CONSOLE_ENHANCED   0x0100 // a key of the gray keys (not the keypad's)

// The virtual key codes of the keys with sequences of their own (the system's VK_*)
#define CONSOLE_VK_BACK    0x08
#define CONSOLE_VK_TAB     0x09
#define CONSOLE_VK_CLEAR   0x0C
#define CONSOLE_VK_RETURN  0x0D
#define CONSOLE_VK_ESCAPE  0x1B
#define CONSOLE_VK_PRIOR   0x21
#define CONSOLE_VK_NEXT    0x22
#define CONSOLE_VK_END     0x23
#define CONSOLE_VK_HOME    0x24
#define CONSOLE_VK_LEFT    0x25
#define CONSOLE_VK_UP      0x26
#define CONSOLE_VK_RIGHT   0x27
#define CONSOLE_VK_DOWN    0x28
#define CONSOLE_VK_INSERT  0x2D
#define CONSOLE_VK_DELETE  0x2E
#define CONSOLE_VK_F1      0x70
#define CONSOLE_VK_F12     0x7B

// The mouse's buttons (the low bits of its event's buttons) and what it did (its event's flags)
#define CONSOLE_MOUSE_LEFT   0x0001
#define CONSOLE_MOUSE_RIGHT  0x0002
#define CONSOLE_MOUSE_MIDDLE 0x0004
#define CONSOLE_MOUSE_MOVED  0x0001
#define CONSOLE_MOUSE_WHEEL  0x0004

// What the driver is in: the line output (the console's text as a stream), or the whole window.
#define CONSOLE_LINES 0
#define CONSOLE_FULL  1

#endif

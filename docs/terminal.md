# Terminal

The screen, the keyboard and the mouse: everything a full-screen program uses (`@ SAY`, `CLS`, `Inkey`, `SaveScreen`,
`SetColor`, `Alert`, `AChoice`, `MemoEdit`, `GET`/`READ`, `TBrowse`, the controls and the menus). The screen model, the
keyboard's queue and the decoding of a terminal's keys, the mouse, the console's destinations, the Stream driver, the
registry of drivers written in C or in xBase, `GET` and `READ`, `Alert`, `AChoice`, `@ PROMPT` and `MENU TO`,
`TBrowse`, `dbEdit`, `Browse`, `MemoEdit`, Clipper 5.3's controls and menus, and the screen's, the keyboard's, the
mouse's and the console's functions exist in the runtime (`runtime/src/term/`, `runtime/src/rtl/screen.c`,
`screen.prg`, `keyboard.c`, `keyboard.prg`, `mouse.c`, `console.c`, `console.prg`, `terminal.c`, `terminal.prg`,
`get.prg`, `getsys.prg`, `alert.prg`, `achoice.prg`, `menu.prg`, `tbrowse.prg`, `browse.prg`, `memoedit.prg`,
`controls.prg` and `menubar.prg`), the VT, Console and Dump drivers in the `gt` library (`libs/gt/`, in
xBase); the rest is the plan the work follows, each part marked planned until it is done.

Goals: Clipper's behavior on every platform; programs that adapt to the size of the terminal or window while they run
(`MaxRow()` and `MaxCol()` follow it, and a resize reaches the program as an event); exact text and colors in any
terminal in use today; output that tests can check; no library a program must carry along.

## Layers

1. **The screen model** (portable C, `term/screen.c`): a grid of cells, each a character (a Unicode code point, with its
   width: 1, or 2 for wide characters, whose second cell continues the first; a combining mark that follows it) and a
   color attribute (foreground and background, 16 colors each, as Clipper's); the cursor; the current colors
   (`SetColor`: standard, enhanced, border, background, unselected; `ColorSelect`); the cursor's shape (`SetCursor`);
   the depth of held updates (`DispBegin`, `DispEnd`, `DispCount`: the VT driver shows the screen once it is 0
   again). Every screen function of the language works on the model only, never on a driver: `DevPos`, `DevOut`,
   `DevOutPict`, `DispOut`, `DispOutAt`, `Scroll`, `DispBox`, `SaveScreen`, `RestScreen`, `SetPos`, `Row`, `Col`,
   `MaxRow`, `MaxCol`, `SetMode`, and `?`/`QOut` on the screen (at the cursor, scrolling the screen at its bottom). So
   every driver shows the same thing. The model is one for the program, under a lock of its own held only for an
   operation on it (never across I/O, so a thread waiting for it keeps no collection waiting); the console's writes also
   hold the output lock, so a thread's write reaches the standard output and the model whole and in order. Its rows are
   a ring in storage: a scroll of the whole screen, as the console's past the bottom row, blanks one row and turns the
   ring (200,000 lines of `?` on the Stream driver take about 1.5 times as long as when the console was the standard
   output alone).
2. **Events** (portable C, `term/keys.c`, `term/decode.c`, `term/mouse.c`): one queue of keys (Clipper's `Inkey`
   codes), the device's other events (mouse events with Clipper 5.3's codes and event masks, resizes), the `KEYBOARD`
   command's keys first ([Keys and events](#keys-and-events)); `Inkey`, `NextKey` and `LastKey` read it, the wait
   states run the `SET KEY` blocks; the mouse's state and functions ([The mouse](#the-mouse)).
3. **Drivers** (`term/drivers.c`, `term/lines.c`, `term/objdriver.c`, and the `gt` library): the only code that touches
   the operating system's terminal or window, through the platform layer (`platform.h`: `xb_platform_tty_*`,
   `xb_platform_console_*`, `xb_platform_input_read`). A driver (`xb_term_driver` in `xbrt.h`) opens the device when the
   program starts and tells its size, takes the console's text (a terminal's starts with the runtime's line output: [The
   line output](#the-line-output)), shows the model's changes and the cursor, gives its input with a timeout (bytes,
   which the queue decodes) or posts its events, asks the device for a size and whether the user may change it, gives
   the device back while `RUN` runs, shows a title, may run a main loop on the process's first thread, and ends; each
   function may be absent. A device's new size comes through `xb_term_resized`. Drivers are found by name in a registry
   a library adds to, in C or in xBase ([Drivers written in C](#drivers-written-in-c), [Drivers written in
   xBase](#drivers-written-in-xbase)).
4. **The library in xBase** (`runtime/src/rtl/*.prg`): the `GET` class and `READ` ([GET and READ](#get-and-read)),
   `Alert` ([Alert](#alert)), `AChoice` ([AChoice](#achoice)), `@ PROMPT` and `MENU TO` ([PROMPT and MENU
   TO](#prompt-and-menu-to)), `TBrowse` and `TBColumn` ([TBrowse](#tbrowse)), `dbEdit` ([dbEdit](#dbedit)), `Browse`
   ([Browse](#browse)), `MemoEdit` ([MemoEdit](#memoedit)): written over layers 1 and 2.

## Drivers

| Driver | Where | What |
|---|---|---|
| Stream | everywhere | No screen: the console's output (`?`, `QOut`) goes to standard output as the program wrote it, a stream (pipes, files, servers, tests of plain output). Screen functions keep the model and show nothing. The keys come from the standard input. |
| VT | Linux, macOS, BSD | xbase's own ([The VT driver](#the-vt-driver)): the terminal's keys in raw mode (`termios`) and the ECMA-48/xterm sequences: cursor addressing, 16 colors (`SGR`), cursor shape and visibility, the mouse (`SGR` reports, mode 1006), bracketed paste; keys decoded from xterm's sequences with modifiers (Ctrl, Alt, Shift with arrows, Home, End, PgUp, PgDn, Ins, Del, F1 to F12); the size from the terminal, a new one as `K_RESIZE`. |
| Console | Windows | xbase's own ([The Console driver](#the-console-driver)): the console's own functions, its input records (`ReadConsoleInputW`: keys with their modifiers, the mouse, its buffer's size) and its cells (`WriteConsoleOutputW`: each row's changed cells at once, Clipper's 16 colors as the console's own attributes); the window's size followed, a new one as `K_RESIZE`. |
| Dump | everywhere | For tests: the screen in memory, written as text when the program ends (and by `__ScreenDump()`): `screen <rows> x <cols>, cursor <row>, <col>`, each row's characters after its number and a bar (UTF-8, trailing blanks left out, a control character as its Unicode picture, `␉` for `Chr(9)`), then, after `colors`, each row whose attributes are not all `W/N` (07) as runs of attribute and count (`1F*3 07*77`). The keys come from the standard input (a test's `.in` file) and `KEYBOARD`, the mouse's reports too (`MPresent()` is `.T.`); a form feed (Ctrl+L) in the input is no key but a snapshot: the screen written so when the program comes to it, as it asks for the next key. |
| Window | later, a library | A window of its own (Windows; X11 and Wayland), drawing the cells with a font; resizable, which reaches the program as a resize like a terminal's. |

The Stream driver is the runtime's; the VT, Console and Dump drivers are the `gt` library's, which every program links
([The drivers in the gt library](#the-drivers-in-the-gt-library)); the Window driver, planned, is to be a library of
its own ([Drivers with a window](#drivers-with-a-window-planned)), which registers itself with the terminal layer when a
program links it. The driver is chosen and opened (`xb_term_open`, from `core/module.c`) once the libraries' `INIT`
procedures ran, which register their drivers, and before the program's: the one a Clipper-style runtime switch on the
command line names, which the program does not see (`//TERM:STREAM`, `//TERM:DUMP`, `//TERM:VT`, `//TERM:CONSOLE`; a
name of no driver changes nothing), else the one a library registered as the default, else the platform's terminal's
by its name (`xb_platform_terminal_driver`: `VT` on POSIX systems, `CONSOLE` on Windows; `gt`'s, none without it); the
Stream driver when the one chosen cannot open (the VT driver with no terminal in the foreground or on Windows, the
Console driver without a console or elsewhere) or there is none. Before it opens, a library's `INIT` procedure writes
as the Stream driver does. Never an environment variable.

### Drivers written in C

A driver is a structure of functions, `xb_term_driver` in `xbrt.h` (part of the ABI, `XB_ABI_VERSION`), the runtime's
own as much as a library's: `open` (whether the device could be had), `size` (the device's size then, which the
screen takes), `console` (the console's text, which it may put on the model itself), `show` (the model's changes;
`force`: also while updates are held), `stream` (the standard output's and error's text, which it may show), `input`
(the device's bytes for the keys, with a timeout; -1 for none: its events posted instead), `erase` (Backspace's byte),
`set_size`, `resizable` (`WindowResizable()`, sent once the terminal opened when it was set before, and at each
change), `suspend` (`RUN`), `title`, `snapshot` (a form feed in the input, which is then no key: the Dump driver's),
`main_loop` (run on the process's first thread from when the terminal opened, while the program runs on its own, until
`end` makes it return: a window system's loop, which some systems run there alone; when the program itself runs on
the first thread, its own thread could not start, the Stream driver is used instead), `end`, and whether it starts
with the line output, whether its input is a terminal's keys and whether it has a mouse; a function it does not have
is NULL. `xb_term_register( &driver, lDefault )` registers it for the program (the structure is kept, not
copied), before the terminal opens (from a constructor of its object, or a library's `INIT` procedure: a program's
`INIT` procedure runs after the terminal opened, and a registration then changes nothing): under the name of a driver
there is (letter case aside) it replaces that one (and is the default when that one was), else it is added, and as the
default it is the one used unless `//TERM:` names another. When the driver chosen cannot open, the Stream driver is
opened in its place (a replacement registered under its name, else the runtime's own); a title `WindowTitle()` set
before the terminal opened is shown once it has. A driver reads the model with `xb_screen_read` (its size,
cursor, held updates and a count of its changes; with an `xb_screen_view`, the cells of the rows changed since its last
read, the rows flagged, or every row), `xb_screen_size` and `xb_screen_cursor`, writes the console's text on it with
`xb_screen_console`, tells a new size with `xb_term_resized` (the model, the mouse's bounds, a `K_RESIZE`), posts the
events that come as such with `xb_term_post_key` and `xb_term_post_mouse`, tells it took the whole screen with
`xb_term_whole_screen` ([The line output](#the-line-output)), and reads text with `xb_cp_decode`, `xb_cp_encode` and
`xb_codepage_utf8`. `console`, `show`, `stream`, `resizable`, `suspend`, `title` and `snapshot` run under the output
lock, in a blocking operation: they call no xBase code. The `term_driver` tests register a driver written in C from a
library's `INIT` procedure, as the default and under the Dump driver's name, which tells a size and is told whether
the user may resize it.

### Drivers written in xBase

A library's driver may be a class that inherits `TerminalDriver` (`rtl/terminal.prg`), an object of which its `INIT`
procedure registers: `MyDriver():New( "NAME" ):Register( [lDefault], [lKeep] )` (`.T.` when registered: an object with a
name; `__TermRegister`, `term/objdriver.c`), under a name as a C driver is (one of the runtime's replaced, the default
one used unless `//TERM:` names another; with `lKeep` not one another registered under that name, which stays: the
default library's drivers register so). The runtime sends it a message for each of the driver's functions, from the
thread that needs it and outside every lock, so its methods may do almost anything a function may: `Show()` and
`Input()` may run at once on two threads, so a driver keeps what they share safe; a key asked for inside `Input()` comes
from what the queue holds, without a read or a wait (a wait there would wait for itself); a change of the screen inside
`Show()` shows at the next one. An error raised in `Open()` ends the program before its `INIT` procedures; one raised in
`Input()` is the program's (its `BEGIN SEQUENCE` catches it) and the input goes on.

| Method | When, and what it returns |
|---|---|
| `Open()` | When the terminal opens: whether the device could be had (`.F.`: the Stream driver is used). `Keyboard()`, `Mouse()`, `Lines()`, `Snapshots()`, `MainThread()`, `Erase()` and `Size()` are asked then, once. |
| `Size()` | The device's size when it opens, `{ nRows, nCols }`, which the screen takes (`NIL`: it keeps its own). |
| `Show( lForce )` | After each change of the screen while no update is held (and at `DispEnd()` for what was), one thread at a time (one that asks while another shows has it show again); not for a query (`SetCursor()`, `SetBlink()` without a value). `lForce`: also while updates are held (the standard output's text on the screen, an error's report). `::Changes( [lWhole], [aFrame] )` gives the rows changed since the last call (every row with `lWhole`), each `{ nRow, aChars, cAttrs }`: a cell's character with its mark for each column, in UTF-8 whatever `SET CODEPAGE` says (`""` for a wide character's second half), and a color attribute's byte for each (none while the driver in use is not written in xBase), and into the array `aFrame` the screen's frame they were read with; `::Frame()` gives the frame now: `terminal.ch`'s `TERM_FRAME_*` elements, its size, the cursor and its shape, `SetBlink()`, `DispCount()`, whether the program wrote on it other than through the console, and the counts of its changes and of the rows it scrolled whole. |
| `Input( nMilliseconds )` | When the keyboard's queue reads the device: its bytes (decoded as a terminal's keys with `Keyboard()`, else as a stream's), `""` (or another value that is no string) for none within the time, `NIL` once the input has ended or when the device gives no bytes (its events posted: `::PostKey()`, `::PostMouse()`, `::Resized()`, [Keys and events](#keys-and-events)). |
| `Keyboard()`, `Mouse()`, `Erase()` | Whether its bytes are a terminal's keys, whether it has a mouse (`MPresent()`), the byte Backspace sends. |
| `Lines()` | Whether it starts with the line output ([The line output](#the-line-output)); its `Show()` calls `::WholeScreen()` when it takes the whole screen. |
| `Title( cTitle )` | `WindowTitle()`'s title, in UTF-8 without control characters. |
| `SetSize( nRows, nCols )` | `SetMode()`: whether the device takes the size, which the screen then has. |
| `Resizable( lOn )` | `WindowResizable()`: whether the user may change the device's size (`.F.` until it is sent `.T.`, also when the terminal opens after one set it). |
| `Suspend( lSuspended )` | `RUN`: the device given back while the command runs, and taken again. |
| `Snapshots()`, `Snapshot()` | Whether a form feed in its input is no key but a snapshot, which `Snapshot()` takes when the program comes to it (the Dump driver's, for tests). |
| `MainThread()`, `MainLoop()` | Whether `MainLoop()` runs on the process's first thread (a window system's loop), from when the terminal opened while the program runs on its own thread, until `End()` makes it return: in the program's environment as the terminal opened (its settings, `ErrorBlock()`), the program's end and its threads' `QUIT`s passing it by; an error nothing handles in it (or its `QUIT`) ends the program. |
| `End()` | When the program ends. |

The defaults are a driver with no device: it opens, shows nothing, gives no input (`NIL`) and takes any size. The
console's text reaches such a driver through the screen (`Show()`); what `OutStd()` and `OutErr()` write goes to the
standard output and error (on the screen once a driver with the line output took it whole). `TerminalInUse()` gives the
object of the driver in use (`NIL` for a C driver), for what only it has (a window's font). A driver of a terminal uses
the class `TerminalDevice` (`rtl/terminal.prg`, over the platform's functions): `Open()` (whether the standard input and
output are a terminal the program has in its foreground; until `Close()` a signal that ends the program puts it back as
it was found, and a stop puts it back while the program is stopped), `Mode( nMode, cEnter, cStop, cEnd )` (its input's
mode, `terminal.ch`'s `TERM_TTY_*`, and the bytes written when the program continues after a stop, stops, or ends by a
signal), `Size()`, `Erase()`, `ErrorIsTerminal()`, `Events()` (`TERM_TTY_RESIZED`, `TERM_TTY_CONTINUED`), `Read(
nMilliseconds )` and `Write( cBytes )` (whole, at once). A driver of the Windows console uses the class `ConsoleDevice`
([The Console driver](#the-console-driver)): `Open()`, `Close()`, `Raw()` (Ctrl+C a key), `Suspend()` and `Resume()`
(`RUN`), `Home()` (the screen counted from the window's top left as it is now), `Size()`, `Resize( nRows, nCols )`,
`Read( nMilliseconds )` (its events, `terminal.ch`'s `TERM_CONSOLE_*` and `TERM_EVENT_*`), `Cells( nRow, nCol, aCells,
cAttrs )`, `Cursor( nRow, nCol, nSize )`, `Title( cTitle )` and `Text( cText )`. The `term_object` test registers one as
the default; `term_open_error` raises an error in `Open()`, `term_fallback` refuses in it (the Stream driver's
replacement opened instead), `term_registry` replaces a default by name, `term_events` posts keys, the mouse's reports,
a new size and `K_WINDOW_CLOSE`, `term_lines` starts with the line output, `term_main_loop` runs a main loop on the
first thread, `term_device` uses `TerminalDevice` away from a terminal, `term_console_device` uses `ConsoleDevice` away
from a console, `term_console_keys` reads the keys the decoder makes of `ConsoleKeys`' bytes for console events a driver
of its own makes, `term_keep` registers with and without `lKeep` before `gt` (whose Dump driver gives way), and the
project `uses_myvt` links a library that replaces `gt`'s VT driver after it.

### The line output

A terminal's driver starts with the line output (`term/lines.c`; `lines` in C, `Lines()` in xBase): while the program
writes only through the console, its text goes to the terminal as it is written, as a stream's does (the shell's lines
above it stay), in UTF-8 (a single-byte codepage's characters converted, the control bytes as they are) and on the
model; a `Chr(8)` blanks on the terminal the cells the model's console blanks (its own BS stops at the left edge and
blanks nothing); `OutStd()`'s and `OutErr()`'s text goes there in order with it (the error's after the output's), but
not on the model. Everything runs under the output lock, so the writes of threads stay whole and in order. Once the
driver takes the whole screen (its `show` sees the program wrote on the screen otherwise, and calls
`xb_term_whole_screen`, `::WholeScreen()`), the console's text goes on the model alone, and `OutStd()`'s and
`OutErr()`'s (the error's when it is that terminal too) on the screen at the cursor, as the console writes, shown at
once even while updates are held; while `RUN` runs, and after the program ended, they go to the streams.

### The drivers in the gt library

The VT, Console and Dump drivers are the `gt` library's (`libs/gt/`, [libraries.md](libraries.md#gt)), written in xBase
over what the runtime keeps for every program, with or without a driver of a library: the model, the events and their
decoder, the mouse, the colors, the console's destinations, the registry, the Stream driver (in use before the terminal
opens, when the chosen driver cannot open, and in a program linked without `gt`), the line output, `TerminalDriver`,
`TerminalDevice` and `ConsoleDevice`. The library, by folders: `libs/gt/gt.xbprj`; `libs/gt/gt.prg`, whose `INIT`
procedure registers its drivers by name, none as the default, each giving way to a driver another registered under its
name (`Register( .F., .T. )`), whatever the order of the libraries' `INIT` procedures; `libs/gt/celltext.prg`, what the
drivers share (`CellText`: the pictures DOS showed for the control characters, UTF-8 of a code point); `libs/gt/vt/`,
the VT driver (`VtDriver`, inheriting `TerminalDriver`: the terminal taken and given back, its modes, the input, the
title, `RUN`; its state under a `Mutex`, since `Show()` and `Input()` may run at once), what the terminal shows and the
rows to draw (`VtScreen`), and the sequences (`VtSequences`: cursor moves, `SGR` colors, the cursor's shapes);
`libs/gt/console/`, the Console driver (`ConsoleDriver`, and `ConsoleKeys`, its input events as a terminal's bytes);
`libs/gt/dump/`, the Dump driver (`DumpDriver`, `__ScreenDump()`). Its own tests are in `libs/gt/tests/`. The runtime's
module file names the libraries every program links (`defaults = gt`, [projects.md](projects.md#module-files)): `xbc`
links them into a program (not into a library, nor with `--runtime` or `--no-default-libs`). When nothing chose a
driver, the runtime opens the platform's by name (`VT`, `CONSOLE` on Windows), else the Stream driver; another driver is
used only when it is specified: a library's registered as the default, or `//TERM:`. The `gt` name is the default
library's: a library of that name in a `-L` folder would take its place. A driver written in xBase draws once after a
console write, not after each part of it. A full redraw of a 24 x 80 screen whose every row changed, colors too, takes
about 0.1 ms (4000 of them in 0.39 s, through the pty harness; a VT driver written in C, measured so, took 0.036 ms);
`gt` adds about 0.87 MB to every program (its code at `-O2`; 0.61 MB at `-O0`, 8% slower).

The runtime's primitives that the drivers written in xBase use (`rtl/terminal.c`; declared in `include/rtl.ch`, for
the runtime's and the libraries' xBase code, not for programs):

| Primitive | What it does |
|---|---|
| `__TermRegister( oDriver, cName, lDefault, lKeep )` | registers a driver written in xBase (`term/objdriver.h`; `lKeep` unless another driver has the name): whether it was |
| `__TermFrame()` | the screen's frame (`TerminalDriver:Frame()`) |
| `__TermWholeScreen( oDriver )` | the driver in use took the whole screen (`xb_term_whole_screen`): whether it is the one in use |
| `__TermPostKey( oDriver, nKey, [nKind] )`, `__TermPostMouse( oDriver, nAction, nButton, nRow, nCol )`, `__TermResized( oDriver, nRows, nCols )` | a key (where it came from: `TERM_KEY_*`, a named key by default), a mouse's report (`TERM_MOUSE_*`) or the device's new size, posted by the driver in use (`xb_term_post_key`, `xb_term_post_mouse`, `xb_term_resized`) |
| `__TermCanAsk()`, `__TermQuestion( lTake )` | whether a question on the screen can have an answer, and the lock of the default error handler's question ([runtime.md](runtime.md#errors-and-pending-requests)) |
| `__TtyOpen()`, `__TtyClose()` | the terminal taken (the standard input and output a terminal, the program in its foreground: whether it could be) and given back as it was found |
| `__TtyMode( nMode, cEnter, cStop, cEnd )` | the input's mode (`TERM_TTY_*`) and what is written when the program continues after a stop, when it stops and when a signal ends it (`NIL`: nothing); a blocking operation (the output drains first) |
| `__TtySize()`, `__TtyErase()`, `__TtyErrorIsTerminal()`, `__TtyEvents()` | the terminal's size `{ nRows, nCols }` (`NIL` when it tells none), the byte its Backspace sends, whether the standard error is the terminal too, and what happened since the last call (`TERM_TTY_RESIZED`, `TERM_TTY_CONTINUED`) |
| `__TtyRead( nMilliseconds )`, `__TtyWrite( cBytes )` | the standard input's bytes once some are there, waiting up to the time (`""`: none came; `NIL`: the input ended); bytes written to the terminal at once, whole, under the output lock |
| `__ConsoleOpen()`, `__ConsoleClose()`, `__ConsoleRaw()` | the Windows console taken (the standard input and output both the console), given back as it was found, and its Ctrl+C a key from then on |
| `__ConsoleSuspend()`, `__ConsoleResume()`, `__ConsoleHome()` | the console given back while `RUN`'s command runs and taken again; the screen's cells counted from the window's top left as it is now |
| `__ConsoleSize()`, `__ConsoleResize( nRows, nCols )` | the window's size (`NIL` without a console); the window made that size, whether it is now |
| `__ConsoleRead( nMilliseconds )` | the console's input events, each an array of `TERM_EVENT_*` elements, waiting up to the time (`{ }`: none; `NIL`: the console failed) |
| `__ConsoleCells( nRow, nCol, aCells, cAttrs )`, `__ConsoleCursor( nRow, nCol, nSize )`, `__ConsoleTitle( cTitle )`, `__ConsoleText( cText )` | a row's cells written from a column (each element a cell's text, `""` the second half of a wide character; each byte of `cAttrs` its color), the cursor (its size a percent of the cell, 0 hidden), the window's title, UTF-8 text written as a stream's; under the output lock |

### Drivers with a window (planned)

A driver that draws the cells in a window of its own (Win32, GTK, Cocoa) uses what the interface has for it: its
events posted (`PostKey()`, `PostMouse()`, `Resized()`, `K_WINDOW_CLOSE`), no bytes from `Input()`; `Resizable()` and
`Title()`; `MainThread()` and `MainLoop()` for the window system's loop on the process's first thread (Cocoa's must be
there, GTK's on the thread that started it, a Win32 window's on the thread that made it), its `Show()` only asking
that loop to draw; a palette (Clipper's 16 colors as RGB) and a font, set through the driver's own methods
(`TerminalInUse()`). Its calls to the window system go through the FFI, which then needs callbacks (a window
procedure, a GTK signal, an Objective-C method), so these drivers come after the FFI. They live in a library of their
own, `libs/gtwindow/` (`win32/`, `gtk/`, `cocoa/`, chosen by the project's platform qualifiers with the system
libraries each needs), not in `gt`, which every program links; linking it registers its driver as the default. The
native GUI framework (widgets) is another subsystem ([The native GUI](#the-native-gui-later)).

## Output on the screen

The rules are Clipper's, as the reference implementation keeps them:

- The console (`?`, `??`, `QOut`, `QQOut`) writes at the cursor as a terminal shows a stream: `Chr(13)` goes back to the
  line's start, `Chr(10)` to the next line's, `Chr(8)` one character back (both columns of a wide one) and blanks it in
  the selected color (from a line's start, to the last column of the line before; at the top left it does nothing), as
  Clipper's does (a combining mark right after it goes on no character), `Chr(7)`
  shows nothing, and any other character (control characters too) takes its cell; a line wraps once its last column is
  written, and past the bottom row the screen scrolls up.
- A device's output (`@ SAY`, `DevOut`, `DispOut`, `DispOutAt`) writes on the cursor's row only, every character in its
  cell, never wrapping nor scrolling; what lies past the right edge, or on a row outside the screen, is not shown, and
  the cursor moves past the text however far that is (`Col()` 85 after ten characters from column 75; a wide character
  counts its two columns; at most the largest 32-bit number), as Clipper's (checked against CA-Clipper 5.3:
  `tests/run/screen_edges`). A value shows as `?` shows it, but a logical as `T` or `F`; an array, a codeblock, an
  object or a hash shows nothing. `DispOutAt` leaves the cursor after the text. A write that starts right after the last
  column, where the previous one ended, goes to that row's last columns in Clipper's (an artifact of its DOS screen
  driver); xbase's shows nothing there.
- `SetPos` and `DevPos` take any position, also outside the screen, which `Row()` and `Col()` then give. `Scroll` moves
  a rectangle (within the screen) up, down, left or right, or clears it, and leaves the cursor; `@ <row>, <col>` clears
  the row from the column on, `@ ... CLEAR` to the bottom right, `@ ... CLEAR TO` a rectangle, each leaving the cursor
  at its top left; `CLS` and `CLEAR SCREEN` clear the screen with the cursor at the top left. `SetMode` changes the
  size, keeping the cells that still fit.
- xbase does better than the reference at the edges: text that starts left of the screen shows its visible part (the
  reference shows none of it), and the console's output from a cursor outside the screen starts at the nearest cell
  inside it (the reference loses characters and changes rows). A wide character that does not fit at the right edge is
  not shown, nor one wider than the screen; writing over either half of one, or a clear or a scroll that cuts it,
  blanks its other half. A combining mark goes on the character before it, and nowhere when that one was not shown. A
  UTF-8 character that one console write ends inside of is completed by the next.

### Why xbase's own VT driver and not ncurses

ncurses (6.6 here, with wide characters and extended colors) would do the screen output and decode keys from the
terminfo database. For Clipper programs it falls short where they depend on the terminal most, and it costs every
program a dependency:

- Keys: Clipper programs use Ctrl, Alt and Shift with the cursor keys and function keys (`K_CTRL_LEFT`, `K_ALT_X`,
  `K_SH_F3`, `K_CTRL_PGDN`, ...). ncurses gives the plain keys through terminfo, but the modified ones only as
  extended key names that differ from terminal to terminal, and Alt as an Escape prefix guessed with a delay. Our own
  decoder reads the modifier parameters of the xterm sequences, which every current terminal sends, without delays
  except for a lone Escape.
- Colors: Clipper's attributes are 16 foreground by 16 background colors, which the `SGR` sequences give directly;
  ncurses needs color pairs set up and managed.
- Dependency: every program would link `libncursesw` and need the terminfo database on the machine it runs on; a
  static build needs the static library, which distributions often leave out (as here), and every cross-compiled
  target needs its own copy.
- Testing: with our own driver every byte sent is ours, so tests can check it exactly (below).

The risk of our own driver is a terminal that does not follow the xterm conventions. The ones in use today do: the
Linux console, xterm, VTE terminals (GNOME Terminal and others), Konsole, kitty, Alacritty, WezTerm, foot, iTerm2,
macOS Terminal, tmux, GNU screen, and Windows Terminal (through ConPTY, for programs run under WSL or SSH). Where one
differs, the decoder knows its forms too (the Linux console's F1 to F5, rxvt's Home and End); no setting of the
environment is read.

## The VT driver

`libs/gt/vt/` (`VtDriver`, `VtScreen`, `VtSequences`, in xBase), over the platform's terminal through
`TerminalDevice` (`xb_platform_tty_*` in `platform.h`: `termios`, `TIOCGWINSZ` and the
signals in `platform/posix/platform.c`; Windows has none, its console gets a driver of its own). The terminal is taken
to read UTF-8 and to follow xterm's sequences; the driver sends only what the Linux console has too. A program started
outside the terminal's foreground (`program &`) leaves the terminal alone: it gets the Stream driver.

- **Line mode.** The program starts with the runtime's line output ([The line output](#the-line-output)): the
  console's text goes to the terminal as the program writes it, as the Stream driver's does, at once and in UTF-8, and
  the terminal keeps its own modes; a `Chr(8)` blanks the cells the model's console blanks (one column or both of a
  wide character, at a line's start the last of the line before, and the last column where the terminal's cursor
  waits after writing it), and `OutStd()` and `OutErr()` go to the terminal as the console's text does. A program
  that only writes through the console (`?`, `ACCEPT`, `WAIT`, `LIST`) stays so, as a command-line tool does: its
  lines follow the shell's and stay after it ends.
- **The whole terminal.** The first time the program writes on the screen otherwise (`@ SAY`, `CLS`, `SetPos`,
  `Scroll`, a box, `RestScreen`), the driver takes the whole terminal: a new line for each row moves the shell's lines
  up into the terminal's scrollback, its modes are set (no wrap at the right edge; the mouse's reports of buttons,
  drags and moves in SGR's form; bracketed paste), and from then on it shows the model. After each change of the model
  (none while `DispBegin()` holds the updates) it compares the model with what the terminal shows and sends only what
  changed: the model marks the rows each operation changes, and in each of them the driver sends the cells from the
  first that changed to the last, a run of cells of one attribute after its `SGR`; a scroll of the whole screen (the
  console's past the bottom row, `Scroll()` of the whole screen) as the terminal's own (lines deleted or inserted at
  the top), after which only the rows that came in are drawn. Its state is held by a `Mutex` (`Show()` and `Input()`
  may run at once), and each drawing goes to the terminal whole, under the output lock (`TerminalDevice:Write()`), so
  the outputs of threads never mix; it tells the runtime it took the whole screen (`::WholeScreen()`).
- **The standard output and error.** While the driver has the whole terminal, what `OutStd()` and `OutErr()` write
  (and an error's report, `Cancelled at:`, the runtime's own messages, in UTF-8) goes on the screen at the cursor as
  the console's text does (when the standard error is the terminal too), so the terminal and the model stay one, as on
  DOS, where both wrote on the one screen; it shows at once, with what `DispBegin()` held, and so does the last screen
  when the program ends.
- **No alternate screen.** As a DOS screen did, the terminal keeps the program's last screen when it ends, the cursor
  where the program left it (on a line of its own when it was not at a line's start), and an error's report, written
  on it, stays visible with it. An alternate screen would take both away when the program ends.
- **Characters.** A cell's character as UTF-8, the mark after it; a wide character takes two columns (the cursor is
  placed again after it, should the terminal count it otherwise); the control characters as DOS showed them (CP437's
  pictures: `Chr(1)` U+263A, `Chr(16)` U+25BA, `Chr(30)` U+25B2, `Chr(127)` U+2302), `Chr(0)` a blank, the C1
  controls (U+0080 to U+009F, which a terminal would obey) as U+FFFD.
- **Colors.** Clipper's 16 by 16 as the terminal's 16 ANSI colors (`SGR` 30 to 37 and 90 to 97, 40 to 47 and 100 to
  107; blue and red trade places between the two orders), in the terminal's own palette; a background's `*` with
  `SetBlink( .T. )` as `SGR` 5 (blinking) over the dark color, with `SetBlink( .F. )` as the bright background.
- **The cursor.** At the model's cursor while `SetCursor()` is not 0 and it lies on the screen (one past the last
  column: in the last), hidden otherwise; its shape by DECSCUSR: an underline for `SC_NORMAL`, a block for
  `SC_INSERT`, `SC_SPECIAL1` and `SC_SPECIAL2`.
- **Keys.** From the start the terminal gives the keys as typed (no echo, no line editing, no flow control, a carriage
  return kept), so a key typed before the program reads one is the program's as it was typed, while Ctrl+C still ends
  a program that reads no key; from the first key read the input is raw (no signal from Ctrl+C, Ctrl+Z or Ctrl+\
  either), so Clipper's keys reach the program (Ctrl+C is `K_PGDN`, Ctrl+S `K_LEFT`, Ctrl+Z `K_CTRL_LEFT`), until it
  ends. Backspace is the byte the terminal's modes say it sends (its erase character, DEL by default). In line mode
  the console's text goes out at once, and a prompt shows before the keys are read. The escape sequences are decoded as
  [Keys and events](#keys-and-events) says; Alt+C ends the program (`SetCancel()`).
- **Size.** The model takes the terminal's size when the program starts and each new one (SIGWINCH), with a `K_RESIZE`
  in the queue; the screen is drawn anew after every SIGWINCH (a terminal reflows its lines its own way, even when its
  size comes back to the one it had) ([Size and resizing](#size-and-resizing)). `SetMode()` of another size is `.F.` (a
  terminal keeps its size), of the one it has `.T.`.
- **Title.** `WindowTitle()` as xterm's title (OSC 2), its characters in UTF-8 and the control characters (C0, DEL,
  C1) left out; the terminal's own kept on its title stack and given back at the end (the program's stays while it is
  stopped). `WindowResizable()` changes nothing on a terminal.
- **`RUN`.** While the command runs the terminal is as it was found (the cursor at the model's), and it is taken again
  after it; what the command wrote stays, as on DOS, until the program writes in its rows, which are then drawn whole
  (the command may have scrolled the terminal).

## The Console driver

The Windows console's driver (`libs/gt/console/`), the default on Windows, over the console's own functions
(`ConsoleDevice` in `rtl/terminal.prg`: `__Console*` in `rtl/terminal.c`, `xb_platform_console_*` in
`platform/win32/platform.c`; on other platforms it does not open). The console is taken when both the standard input
and output are it (a redirected program gets the Stream driver): its input reports keys, the mouse and its buffer's
size (quick edit off, Ctrl+C the system's until the program reads a key, a key after), its output reads UTF-8; its
modes, its cursor and its title are given back when the program ends (also through `exit()`).

- As the VT driver, it starts with the line output (the console's text written as the program writes it), and the
  first time the program writes on the screen otherwise it takes the whole window: a new line for each row moves what
  the window shows up into the console's buffer, and from then on the window (its rows and columns, from its top left)
  shows the screen. Each row's changed cells, from the first to the last, are written at once (`WriteConsoleOutputW`):
  a character past U+FFFF as U+FFFD, a combining mark left out, a wide character as its two halves (the console's
  leading and trailing marks), a control character as its DOS picture (`CellText`), Clipper's color attribute as the
  console's (the same bits); with `SetBlink()` on, a background's bright bit shows the dark color, the console having
  no blink. The cursor is where the screen's is, its size as its shape (`SetCursor()`'s normal a quarter of the cell,
  insert and special 2 half, special 1 the whole cell; none: hidden). At the end the window keeps the last screen, the
  cursor on a line of its own.
- Its input: the console's records (`ConsoleDevice:Read()`, terminal.ch's `TERM_CONSOLE_*` and `TERM_EVENT_*`) as the
  bytes a terminal of xterm's kind sends for them (`ConsoleKeys`), which the runtime's decoder makes keys and mouse
  events of, as for the VT driver ([Keys and events](#keys-and-events)): the keys of their own (arrows, Home, End,
  PgUp, PgDn, Ins, Del, F1 to F12) as CSI sequences with the modifiers, Enter, Tab, Escape, Backspace and a character
  typed with Ctrl or Alt as CSI-u (so no Escape alone waits for what follows), a character typed (with Shift, or AltGr:
  Right Alt with Left Ctrl) as its UTF-8 bytes, a key repeated as often as the console says, the mouse's buttons, drags,
  moves and wheel as SGR reports. The window's size is looked at on each read and when the console reports its buffer's
  (a new one: `K_RESIZE`, the screen drawn anew); `SetMode()` asks the console for that window size (and buffer).
- `RUN` gives the console back as it was found while the command runs and takes it again after it, drawing the window
  anew; the title is the window's (`WindowTitle()`), the console's own given back at the end.

## Size and resizing

- `MaxRow()` and `MaxCol()` are the model's size, which follows the device: the VT driver reads it from the terminal
  (`TIOCGWINSZ`) and learns of changes from `SIGWINCH`; the Console driver from the console's window, which it looks at
  on each read of the input and when the console reports its buffer's size; a window from its own.
- On a resize the model keeps the cells that still fit (from the top left), fills the new ones with blanks in the
  standard color, keeps the cursor inside, redraws the whole screen, and puts a resize event in the queue: `Inkey()`
  returns `K_RESIZE` (in `inkey.ch`, so no directive of the program's defines it; 1101, the number programs that
  handle resizes already use), which comes with
  the keys (`INKEY_KEYBOARD`, the mask at the start), so a program waiting with `Inkey( 0 )` learns of it; a wait
  state (`WAIT`, `ACCEPT`) passes over it. A program redraws itself from `MaxRow()` and `MaxCol()`, as in the example
  of a program that adapts to any size of at least 80 by 24 (the DOSUI sample). The VT and Console drivers have a size
  of their own; the Window driver, planned, will too.
- `SetMode( nRows, nCols )` asks the device for a size; terminals that cannot change it say so (`.F.`); the Console
  driver makes the console's window (and its buffer) that size.

## Characters, colors and codepages

- `DispOut` and the other output functions read their strings as `SET CODEPAGE` says, so `"ação"` shows as four
  characters in UTF-8; the frames of `box.ch` are UTF-8 strings ([Frames and saved screens](#frames-and-saved-screens)).
  Under UTF-8 a text that is not UTF-8 (a byte in it starts no character) shows in CP437, all of it, as Clipper
  programs write the frames' characters in bytes (`Chr( 196 )`, `Chr( 179 )`): `@ SAY`, `DevOut`, `DispOut`,
  `DispOutAt`, `DispBox`, `?` and `??` alike (`xb_codepage_shown`); `?` and `??` read it after the character the text
  before ended inside of and up to the one it ends inside of, which the next text finishes (or, when none does, another
  output on the screen or the program's end shows it in CP437). Bytes that happen to be UTF-8 show as UTF-8
  (`Chr( 195 ) + Chr( 179 )` is `ó`, not `├│`).
- Wide characters (CJK, emoji) take two cells, as the terminal shows them; a width table generated from the Unicode
  data, as the codepage data is, tells which.
- Colors are Clipper's: `N B G BG R RB GR W`, `+` bright foreground, `*` bright background (with `SetBlink( .F. )`, as
  on VGA) or blinking, `U` underline, `I` inverse, `X` blank, and numbers; `SetColor()` returns and takes Clipper's
  color strings (see [Colors](#colors)).

## Colors

`SetColor( [cColors] )` returns the pairs in use (five: standard, enhanced, border, background, unselected; by default
`W/N,N/W,N/N,N/N,N/W`; then the program's own) and sets those the string gives, in order, as Clipper 5.3 reads them
(`term/color.c`; checked against CA-Clipper 5.3, `tests/run/screen_colors`, `color_write`, `color_pairs`):

- A pair is read in order, a side at a time, the foreground first, each side a value of three color bits and an 8;
  letters in any case: `B`, `G` and `R` add their bits to the side (blue 1, green 2, red 4), `W` makes its colors
  white, `N` black (its 8 kept); `U` marks the side, its colors as they are (letters keep the mark; a number, `X` and
  `I` take it away): a foreground marked `U` whose colors and the background's are black shows blue (`UN/N` is 1),
  a background marked `U` adds nothing; a number is the side's whole value (its low four bits); `X` makes both sides
  black, their 8 too, and goes on in the background; `I` makes the pair `N/W` and goes on in the background; `/` goes
  on in the background, and once there it makes the background's value the foreground's and goes on in a black
  background; `+` brightens the foreground and `*` makes the background blink, wherever they are; the foreground's 8
  brightens it too, the background's 8 is only written back; blanks and other characters count for nothing, and a pair
  of nothing else keeps the one there was. `SetColor()` writes each pair back as Clipper 5.3's: the foreground's colors
  (`RB` as `BR`, `I` and numbers as the colors they give; `U` for a side marked so), `*` when one was given, `+` when
  it is bright, `/`, the background's colors, and `*` when the background's 8 is set (`W+*/B` as `W*+/B`, `8/8` as
  `N+/N*`, `UG/N` as `U/N`); a Get's `colorSpec` writes its pairs so.
- An empty pair (`,G/R`) keeps the one there was; the unselected pair follows an enhanced one given without it; an
  empty string gives the five defaults. Pairs after the fifth are the program's own, up to 32 (more count for
  nothing), as Clipper 5.3's: once given they stay in use, and `SetColor()` returns them all, also after a shorter
  string or an empty one; pairs never given are `N/N`.
- `ColorSelect( n )` (0 to 31) picks the pair the output writes in, the console's too, and that `Scroll`, `@ ... CLEAR`,
  `CLS` and the console's scrolling blank with; `SetColor( cColors )` picks the standard pair again. The `COLOR` clause
  of `@ SAY`, and the color argument of `DevOut`, `DispOut` and `DispOutAt`, write as if the colors were set to the
  string for the output and set back after it: in its first pair (the standard one when it gives none, the default when
  the string is empty), the standard pair selected after it. `SET COLOR TO <spec>` and `SET COLOUR TO` take the text as
  written (a `&` macro in it substituted when the program runs); `SET COLOR TO` alone gives the defaults.
- `SetBlink( [lBlink] )` tells (and sets) whether `*` blinks or brightens the background: the attribute stays the
  same (the VT driver shows it so). `IsColor()` is `.T.`; `IsDefColor()` tells whether the pairs are the defaults.
  `color.ch` names the pairs' numbers for `ColorSelect()` (`CLR_STANDARD` ... `CLR_UNSELECTED`).
- Clipper 5.3's helpers over a color string's text (`rtl/screen.prg`), which take it as written, blanks included:
  `GetPairPos( cColor, nPair )` and `GetPairLen()` give where pair `nPair` (the text between commas, from 1; 0 counts
  as 1) starts and how long it is (0 when there is no such pair), `GetClrPair()` gives it (`""`), `SetClrPair( cColor,
  nPair, cPair )` gives `cColor` with `cPair` in its place (`""` when there is no such pair), `GetClrFore()` and
  `GetClrBack()` the text before and after the first `/` (`""` without one); `_GetNumCol( cColor )` gives the number of
  the first pair's foreground when it is written as one of the names `B`, `G`, `BG`, `R`, `RB`, `GR`, `W`, `N+`, `B+`,
  `G+`, `BG+`, `R+`, `RB+`, `GR+`, `W+` (in any case, nothing else in it), else 0.

## Frames and saved screens

- `DispBox( nTop, nLeft, nBottom, nRight, [cnFrame], [cColor] )` draws a frame on the part of the rectangle within the
  screen, its corners in any order (one that is no number: no frame): `cnFrame` is a string of its characters (top left,
  top, top right, right, bottom right, bottom, bottom left, left, then one that fills the inside), read in the codepage
  up to a `Chr(0)` (under UTF-8, a string that is not UTF-8 in CP437, as all output reads it), marks of no width left
  out, a missing character the one before it (the inside only filled by a ninth), an empty string blanking the whole
  box; the number 2 is the double frame and any other (or none) the single one. A frame of one row is its top character,
  of one column its right one. The cursor stays at the frame's first given corner plus one row and one column. `@ ...
  BOX`, `@ ... TO` and `@ ... TO ... DOUBLE` draw with it; `box.ch` names the four frames of Clipper's (`B_SINGLE`,
  `B_DOUBLE`, `B_SINGLE_DOUBLE`, `B_DOUBLE_SINGLE`) in UTF-8, the default codepage (under another, `DispBox` with 1 and
  2 draws the single and the double frames).
- `SaveScreen( [nTop], [nLeft], [nBottom], [nRight] )` gives the rectangle (the whole screen by default; its corners
  sorted and brought within the screen) as Clipper's string of it: two bytes a cell, row by row, its character (in a
  single-byte codepage that one's byte, in UTF-8 CP437's, `?` when it has none) and its attribute, so that a program
  may change the attribute bytes (a shadow) as Clipper programs do. What those bytes cannot give back (a wide
  character's halves, other code points, a combining mark), which the reference loses, follows the cells as records
  (the cell, the byte saved for it, its code point, mark and half), each byte of theirs in a character byte with a 0 in
  the attribute byte after it, so that a shadow leaves them whole, and closed by their count and a hash.
  `RestScreen( [nTop], [nLeft], [nBottom], [nRight], cScreen )` puts the string back on the rectangle's cells, row by
  row, bytes past its end as zeros (`Chr(0)` in `N/N`), then the records, when they are whole, whose cells' character
  bytes are as saved (a character byte the program changed keeps its character) and whose characters are valid for
  their halves; the cursor stays. `SAVE SCREEN TO` and `RESTORE SCREEN FROM` save and restore the whole screen through
  a variable; `SAVE SCREEN` keeps the screen and the cursor in one place of the program's, which `RESTORE SCREEN`
  brings back once.
- `SetCursor( [nShape] )` gives the cursor's shape (`setcurs.ch`: 0 none, 1 normal, 2 insert, 3 and 4 special) and
  sets it (any other number: normal); `SET CURSOR ON|OFF` sets normal or none. `SetPosBS()` moves the cursor a column
  to the right (past the edge too). `_IsGraphic()` is `.F.` (no graphic video mode); `NoSnow( [lOn] )` gives its
  setting before the call and sets it with a logical, which changes nothing else (no screen has a CGA adapter's snow).
- `DevOutPict( xValue, cPicture, [cColor] )` shows `Transform( xValue, cPicture )` as `DevOut` does; `@ ... SAY ...
  PICTURE` uses it, its `PICTURE` and `COLOR` clauses in any order.

## Keys and events

The keyboard's queue (`term/keys.c`) is the program's, as the screen is: every thread takes keys from it and puts
them in. Its codes are `inkey.ch`'s, Clipper's: a key that types a character is the character's byte in the codepage,
the others (cursor and function keys, Alt and Ctrl with letters) Clipper's numbers, the mouse's events 1001 to 1007, and
`K_RESIZE` and `K_WINDOW_CLOSE` xbase's own. The rules were checked against CA-Clipper 5.3:

- `KEYBOARD <c>` (`__Keyboard( [xKeys] )`) drops the keys waiting and puts the string's bytes first in line, as many as
  it has (`SET TYPEAHEAD` does not limit them); xbase's own, where Clipper takes strings only: a number puts that code
  (so a program can put `K_F2`), an array its strings and numbers in order. `CLEAR TYPEAHEAD` drops the keys waiting.
  Both drop a terminal's keys typed ahead that the program has not read yet too (read without waiting, then dropped).
  A 0 is no key: a look that does not wait (`NextKey()`, `Inkey()`) drops it and sees 0, a wait passes over it.
- The device's input is read while the program asks for a key (nothing reads it in between; `MLeftDown()` and
  `MRightDown()` read a terminal's too). In UTF-8 each byte of a character is a key, one after the other (`Chr()` of
  each gives the character back, as in Clipper's codepages); in a single-byte codepage a UTF-8 character is its byte
  there (no key when it has none), and a byte of no UTF-8 character is itself (and so are the bytes of one the input
  ends inside of, or that 50 ms leave unfinished); a 0 byte is no key. The Stream and Dump drivers read the standard
  input (keys from a pipe or a file, as the tests give them), the VT driver the terminal's; once the input has ended,
  only a `KEYBOARD` (another thread's) brings keys. A program that reads the standard input itself (`FRead( 0, ... )`)
  may miss the bytes the queue read already.
- The bytes are decoded (`term/decode.c`) as a terminal sends its keys. From a terminal (the VT driver's) a carriage
  return is Enter and a line feed Ctrl+Enter, Backspace's byte (the terminal's erase character, DEL or BS) is `K_BS`
  and the other of DEL and BS `K_CTRL_BS`, Escape with a key at once is Alt with that key (as terminals send Alt), and
  two Escapes are two (Alt+Escape, sent alike, is not told apart); from a stream (a pipe, a
  file) the end of a line (a carriage return, a line feed, or both) is `K_ENTER` and Escape followed by a byte is both
  keys. The escape sequences make keys from either: the cursor and editing keys and F1 to F12 in their CSI and SS3
  forms (VT220's numbers, xterm's letters, rxvt's Home and End, the Linux console's F1 to F5), with a modifier
  parameter (Alt, and Meta as Alt, before Ctrl before Shift: Clipper's code for each); keys named by their code (CSI
  u, xterm's `CSI 27 ; m ; code ~`): Alt with a letter, a digit, `=`, Enter, Tab, Backspace or Escape, Ctrl with a
  letter, Enter or Tab, a character past ASCII as its UTF-8 bytes; Shift+Tab (`CSI Z`); bracketed paste as text (its
  line ends as Enter, an Escape in it dropped, its end waited for however long it takes); the mouse's reports
  ([The mouse](#the-mouse)). A sequence of no key is dropped whole (one longer than 48 bytes too); a control byte or
  DEL inside one cuts it short and is a key itself (an Escape the start of the next). The start of a sequence waits 50
  ms for the rest, counted from when the program read it: a lone Escape is `K_ESC` after it.
- A device whose events come as such, not as bytes (a window's), posts them from any thread: a key's code and where it
  came from (`xb_term_post_key`, `TerminalDriver:PostKey( nKey, [nKind] )`, below), a mouse's report
  (`xb_term_post_mouse`, `:PostMouse()`: moved, pressed or released, which button, at which cell, `terminal.ch`'s
  `TERM_MOUSE_*`), from which the queue makes Clipper's events as from a terminal's reports, and a new size
  (`xb_term_resized`, `:Resized()`: `K_RESIZE`). Such a driver gives no bytes (its input `NIL`, -1 in C), and a wait for
  a key waits for what it posts. 0 is no event, and only the driver in use posts (another object's posts are refused,
  `.F.`).
- Where a key came from (`__KeyKind()`, the last key taken; `terminal.ch`'s `TERM_KEY_*`): a sequence named it
  (`TERM_KEY_NAMED`: a cursor, editing or function key), or a byte typed it (`TERM_KEY_TYPED`: a character, a control
  key; a `KEYBOARD`'s codes count so); a driver says which when it posts a key (named by default); the mouse's events
  and the window's close are no key (`TERM_KEY_NONE`). Clipper's codes give End and Ctrl+F the same number (6), Home
  and Ctrl+A (1), Ctrl+Right and Ctrl+B (2), Ctrl+End and Ctrl+W (23): `MemoEdit` tells them apart by it, as Clipper's
  tells them apart by the keyboard's scan codes.
- `K_WINDOW_CLOSE` (xbase's own, 1102, with the keys): the user closed the window. It waits apart from the device's
  buffer (neither a full buffer nor `CLEAR TYPEAHEAD` or `KEYBOARD` loses it), after the `KEYBOARD`'s keys and before
  the device's; when the program comes to it (`Inkey()`, `NextKey()`, a wait state) it ends the program as `QUIT`
  does (the `EXIT` procedures run, the exit code stays), unless `SetKey()` gave it a block: then it is a key as any
  other, which a wait state runs the block of. A `KEYBOARD`'s 1102 is a key.
- `SET TYPEAHEAD TO <n>` (`Set( _SET_TYPEAHEAD )`): the size of the device's buffer, 50 at the start: 0, or 50 to 4096
  (a number below 50 brought up to it, one above 4096 down, as Clipper keeps them); setting it drops the keys waiting.
  With 0 a byte is read only when a key is asked for (with room for the events one byte can make). The device's bytes
  past the buffer wait in the system's (an event that finds it full, a resize, a mouse's, is lost).
  `SetTypeahead( [nSize] )` is `Set( _SET_TYPEAHEAD, [nSize] )` (Clipper's keeps a number above 4096 as given).
- `FKLabel( nFunction )` gives dBASE's name of a function key, `"F"` and its number for 1 to 40 (`""` for another
  value; Clipper's fails for one that is no number), `FKMax()` 40. `Tone( nFrequency, [nDuration] )` makes the
  program wait `nDuration` ticks of 1/18.2 seconds (at least one), as long as Clipper's tone lasts, and makes no sound.
- `Inkey( [nSeconds], [nMask] )` takes the next event and keeps it for `LastKey()`, waiting up to `nSeconds` (in
  fractions too) for one; 0 or a negative number waits until one comes, no number not at all; it returns 0 when none
  came, or when a `QUIT` (another thread's) came first. `NextKey( [nMask] )` gives the next event without taking it
  (the device read without waiting); `LastKey()` the last one taken. The event mask (`INKEY_MOVE`, `INKEY_LDOWN`,
  `INKEY_LUP`, `INKEY_RDOWN`, `INKEY_RUP`, `INKEY_KEYBOARD`, `INKEY_ALL`; when none is given, `SET EVENTMASK TO <n>`'s,
  `INKEY_KEYBOARD` at the start) says which of the device's events count: `Inkey()` drops those of other kinds before
  the one it takes, `NextKey()` leaves them (the queue is one for every thread: a thread's `Inkey()` with a mask drops
  the events another's would take); the `KEYBOARD`'s keys count whatever the mask. One thread at a time reads the
  device, for 50 ms at most, while the others wait on the queue: a `KEYBOARD` wakes those at once, and the reader sees
  it when its read ends. A `QUIT` ends every wait, the reader's at the end of its read.
- The wait states (`WAIT`, `ACCEPT`, `INPUT`, `MemoEdit`, `AChoice`, `READ` through `GetApplyKey()`, and `dbEdit` and
  `Browse` for a key that comes while they wait: [dbEdit](#dbedit)) run the block of a key that has one: `WAIT`,
  `ACCEPT`, `INPUT`, `MENU TO`, `AChoice`, `MemoEdit`, `dbEdit` and `Browse` through `__WaitStateKey()`, with the name
  and the line of the wait state's caller (`ProcName()`, `ProcLine()`) and the variable the wait state assigns (the
  menu's in a `MENU TO`, `""` for the others, even within a `READ`; a `READ` gives `ReadVar()`, the active `GET`'s), and
  the wait goes on (`dbEdit` and `Browse` show themselves again first, as `__WaitStateKey()` comes back with 0 once the
  block ran when its lOnce is true); `Inkey()` runs none. `SetKey( nKey, [bAction] )` returns the key's block before the
  call and sets the block or `NIL` given (another value changes nothing); `SET KEY <n> TO <proc>` sets a block that
  calls the procedure, `SET KEY <n> TO` takes it away. While the program never set F1's, F1 runs a function `Help()` the
  program has, as in Clipper. `SET FUNCTION <n> TO <c>` (1 to 10 the keys F1 to F10, 11 to 20 with Shift, 21 to 30 with
  Ctrl, 31 to 40 with Alt) sets a block that puts `<c>` in the queue as `KEYBOARD` does.
- `SetCancel( [lCancel] )` (`Set( _SET_CANCEL )`, the program's): while it is `.T.` (at the start) the device's Alt+C
  ends the program when the program comes to it in the queue (`Inkey()`, `NextKey()`, a wait state, a mask that passes
  over it), unless `SetKey()` gave Alt+C a block: the line `Cancelled at: NAME (line)` after a blank one on the
  standard error, NAME and line those of the function that asked for the key, and exit code 1, as Clipper's. A
  `KEYBOARD`'s Alt+C is a key. The device is read only while the program asks for keys: a program that computes sees
  Alt+C when it asks for one (Clipper's sees it at any time).
- `WAIT [<prompt>] [TO <var>]` shows a new line and the prompt (by default the language's "Press any key to
  continue...", `LANG_WAIT`), then takes a key, function keys passed over, and gives the character it types, shown
  (a UTF-8 character whole), or `Chr( 0 )` for another key. `ACCEPT [<prompt>] TO <var>` shows a new line and the
  prompt, then the text typed, each character shown, until Enter, which takes the cursor back to the line's start;
  Backspace or Left takes back the last character (in UTF-8 the whole of it, with the combining marks after it; its
  echo is one `Chr(8)`), other keys do nothing; the text has no
  limit (Clipper's is 255 characters). `INPUT [<prompt>] TO <var>` runs the text `ACCEPT` took as a macro, unless it
  is empty (`__AcceptStr()` gives it).

## The mouse

The mouse's events come in the keyboard's queue with Clipper 5.3's codes (`K_MOUSEMOVE`, `K_LBUTTONDOWN`,
`K_LBUTTONUP`, `K_RBUTTONDOWN`, `K_RBUTTONUP`, `K_LDBLCLK`, `K_RDBLCLK`), which count only for an event mask that has
them (`INKEY_KEYBOARD` alone at the start: [Keys and events](#keys-and-events)). They are decoded from the terminal's
reports (SGR's, which the VT driver asks for; X10's are understood too, a release that names no button releasing the
one down), from any driver's input, so tests give them to the Dump driver. The state is the program's
(`term/mouse.c`); the rules were checked against CA-Clipper 5.3:

- A move right after another in the queue is one move, at the last cell. A second press of a button in the same cell,
  less than `MDblClk()` milliseconds (168 at the start, as Clipper's) after the first, is `K_LDBLCLK` or `K_RDBLCLK`,
  and a third a press again; the time is when the program read the reports (a terminal tells no other), so two
  presses that waited unread while the program was busy count as close together. The middle button, the wheel and the
  buttons past the fifth make no event (the mouse moves to their cell); the middle button's state is kept for the
  reference's `MMiddleDown()`.
- `MRow()` and `MCol()`: the cell of the mouse event `Inkey()` or `NextKey()` returned last, or of the report read after
  it, within the bounds. `MLeftDown()`, `MRightDown()` and `MMiddleDown()`: whether the button is down, as the last
  report read says; they read a terminal first, without waiting, all it has (the events past the typeahead lost, as keys
  typed past it are), so a loop over them follows a drag (and `MRow()` and `MCol()` with it) whatever is typed
  meanwhile. A stream (a pipe, a file) is not read ahead so, which would pass the events the program took.
- `MPresent()`: whether the driver has a mouse (the VT driver; the Dump driver, whose input may hold reports).
- `MSetPos( nRow, nCol )` sets the cell `MRow()` and `MCol()` give, within the bounds (NIL). `MSetBounds( [nTop],
  [nLeft], [nBottom], [nRight] )` keeps the mouse in a part of the screen (NIL): the position is brought within it,
  and so is every report; a top below the bottom or a left past the right changes nothing; with none given, the whole
  screen. A new size of the screen makes the bounds the whole screen again.
- `MSetCursor( [lVisible] )` gives whether the pointer is shown (`.F.` at the start) and sets it when a logical is
  given. `MShow( [nShape] | [nCol, nRow, [lPixels]] )` and `MHide()` (`llibg.ch`'s in Clipper 5.3) show and hide it:
  `MShow()` returns the shape before the call (`LLM_CURSOR_ARROW`, -1, at the start; -1 to -9 set one) and takes a
  position in cells (in pixels, with `lPixels`, it is not used); `MHide()` returns NIL. A terminal shows its own
  pointer: the visibility and the shape are kept for the program.
- `MDblClk( [nMilliseconds] )` returns the double-click time after the call: a number sets it (a negative one 0, a
  fraction cut), another value changes nothing. `MSaveState()` returns the position, the visibility and the bounds as
  a string (`XBMOUSE` and the numbers), which `MRestState( cState )` puts back (NIL); a string it did not make changes
  nothing.
- xbase does better than Clipper 5.3 where its mouse goes wrong: a negative position is 0 (Clipper's wraps to the
  last cell), a fraction is cut (Clipper's gives 0), the bounds not given are 0, 0, `MaxRow()` and `MaxCol()` as
  Clipper's documentation says (Clipper's leaves out a call that gives some of them), the bounds stay within the
  screen (Clipper's lets the mouse past it), and a string `MRestState()` does not know is passed over (Clipper's
  halts).

## The console's destinations

What the console commands write (`?`, `??`, `QOut`, `QQOut`, the wait states' prompts and echo, `LIST`, `DISPLAY`,
`TYPE`, `TEXT`) goes to the destinations `term/console.c` keeps, under the output lock, so a write reaches each of them
whole and in order. The rules are Clipper's, checked against CA-Clipper 5.3:

- The screen (the driver's console and the model), while `SET CONSOLE` is on (`Set( _SET_CONSOLE )`, on at the start,
  the program's: one for every thread). Off, the console's output, and so the prompts and the echo of `WAIT`, `ACCEPT`
  and `INPUT`, does not show and does not move the cursor. `@ ... SAY`, `DevOut` and the other device and screen
  functions show whatever it is. The Stream driver writes the bytes as the program wrote them (`ACCEPT`'s Backspace as
  the one `Chr(8)` Clipper writes, which a terminal shows as a step back).
- The alternate file, the program's, while `SET ALTERNATE` is on (`Set( _SET_ALTERNATE )`) and one is open:
  `SET ALTERNATE TO <file> [ADDITIVE]` (`Set( _SET_ALTFILE, cFile, [lAdditive] )`, which returns the path of the file
  open before, `""` for none) closes the one open and opens the file, `.txt` added to a name without an extension (in
  `SET DEFAULT`'s directory when the name has none, as every file of the console: [runtime.md](runtime.md#files)): made
  anew, or with `ADDITIVE` appended to (made when it is not there). `SET ALTERNATE TO` and `CLOSE ALTERNATE` close it,
  and so does the program's end. A file that cannot be made is the error `Create error` (`EG_CREATE`, 2013, with its
  path), which may be retried, and after which none is open.
- The file of a `TO FILE` clause of `LIST`, `DISPLAY`, `REPORT FORM`, `LABEL FORM` and `TEXT TO FILE`
  (`__TextSave( cFile, , [cExt] )`, closed by `__TextRestore()`; the commands with `TO PRINTER` too open both through
  `__TextOutputs( cFile, lPrinter, [cExt] )` and close them through `__TextOutputsEnd()`, `rtl/console.prg`), made
  anew, with Clipper's extension added to a name without one: `.txt` for `LIST` and `DISPLAY`, `.prn` for `REPORT
  FORM`, `LABEL FORM` and `TEXT TO FILE` (`cExt`). It takes what the command shows, as Clipper's does whether `SET
  CONSOLE` is on or off and beside the alternate and printer files. It is the flow's own, so tasks and threads that
  list at once each write to their file; one opened inside another's command (a `LIST ... TO FILE` in a function
  another `LIST ... TO FILE` calls) takes the flow's output until it closes, then the first one takes it again; one a
  flow leaves open closes when the flow ends. A file the console writes to (the alternate file, a `TO FILE` file) is
  not made anew, which would empty it: that is the `Create error` too, with the sharing violation (32). When the file
  cannot be made the command shows nothing. `TYPE`'s `TO FILE` is not such a file: as in Clipper's `std.ch`, it is a
  `COPY FILE` of the file typed after the typing (the file's bytes as they are, no extension added; its own name is
  `COPY FILE`'s `Create error`, 5). `COPY FILE` (so this clause too) never makes anew a file the console writes to:
  the `Create error` with the sharing violation (32), where Clipper writes over the file under the console.
- A file takes the bytes as the program wrote them, the console's new line as the system's (`xb_platform_eol`: LF,
  CR LF on Windows), and a Ctrl-Z, the end mark of text files, when it is closed (`ADDITIVE` writes over the one that
  ends a file); `@ ... SAY` and `OutStd` never reach it. A write the file does not take is lost, as the screen's would
  be.

`TYPE <file> [TO PRINTER] [TO FILE <file2>]` (`__TypeFile( cFile, lPrint )`, then `COPY FILE <file> TO <file2>`)
writes a new line, then the file's bytes up to its end as it is when opened (so typing the alternate file ends) or a
Ctrl-Z, to the console; a read that fails ends the text. A file that cannot be opened is the error `Open error`
(`EG_OPEN`, 2011), which may be retried. `TEXT TO FILE <file>` writes its lines to the console and to the file, each
after a new line, then the Ctrl-Z that ends the file. `LIST` and `DISPLAY`: [rdd.md](rdd.md#list-and-display).

## The printer

The printer is one more destination of `term/console.c`, the program's (one for every thread), with Clipper's rules,
checked byte for byte against CA-Clipper 5.3 (`tests/run/printer`):

- `SET PRINTER TO <file> [ADDITIVE]` (`Set( _SET_PRINTFILE, cFile, [lAdditive] )`, which returns the path of the file
  open before, `""` for none) closes the printer's file (as written: no Ctrl-Z) or hands the default printer's job to
  the spooler, then opens the file, `.prn` added to a name without an extension: made anew, or with `ADDITIVE`
  appended to. One that cannot be made is the `Create error` (2014, as Clipper's), after which there is no printer
  until the next `SET PRINTER TO`: what is printed is lost, never sent to the default printer in its place (Clipper's
  goes back to it). `SET PRINTER TO` and a device name of DOS's printer (`PRN`, `LPT1` to `LPT9`, any letter case)
  leave the default printer: the system's, through its spooler (`xb_platform_spool_*`), as written (no filter): on
  POSIX systems the job's bytes kept in a temporary file, then handed to `lp -o raw` when it ends; on Windows the
  default printer, RAW data, through the spooler's functions loaded when first used (from `System32` alone). Its job
  opens at its first byte and ends at the next `SET PRINTER TO` or the program's end, after which nothing prints; a job
  that cannot open loses what is printed until then. `IsPrinter()` tells whether the system has a default printer
  (`lpstat -d` names one; on Windows, its default printer). The tests print to files only.
- `SET PRINTER ON` (`Set( _SET_PRINTER )`): the console's output (`?`, `??`, the commands that show text) goes to the
  printer too. A new line is CR LF whatever the system (a printer's), then `SET MARGIN TO <n>`'s blanks (`Set(
  _SET_MARGIN )`, 0 at the start).
- `SET DEVICE TO PRINTER` (`Set( _SET_DEVICE, "PRINTER" )`, which gives `"PRINTER"` or `"SCREEN"`; Clipper's gives
  back the string set): `@ SAY` (`DevPos`, `DevOut`, `DevOutPict`) prints instead
  of showing; `DispOut` and the other screen functions still show. `DevPos( nRow, nCol )` moves the head: a row before
  the head's ejects the page; CR LF down to the row; then blanks to the column (the margin added), after a CR when the
  head is past it.
- `EJECT` (`__Eject()`) writes a form feed and a CR. `PRow()` and `PCol()` tell where the head is (the margin counts),
  `SetPRC( nRow, nCol )` sets it without printing; `SET PRINTER TO` keeps it, as Clipper does. A row or column below 0
  is 0 (Clipper's wrap to 65535, and print as many new lines), and a move, `SetPRC()` and `SET MARGIN` stop at 65535
  (`tests/run/printer_limits`).
- `TO PRINTER` (`LIST`, `DISPLAY`, `REPORT FORM`, `LABEL FORM`, `TYPE`, `TEXT TO PRINTER`: `__TextSave( , .T. )`)
  prints the command's output, the flow's own as a `TO FILE` file is, beside such a file when the command has both, and
  once when `SET PRINTER` is on.

## GET and READ

`@ ... GET`, `READ` and the GET system are written in xBase, as Clipper's are (`rtl/get.prg`: the `Get` class and
`GetNew()`; `rtl/getsys.prg`: `ReadModal()` and the functions over it), and behave as Clipper's: each rule below was
checked against CA-Clipper 5.3, key by key (`tests/run/get_*.prg`).

- `@ <row>, <col> [SAY ...] GET <var>`, with any of `PICTURE`, `VALID`, `WHEN`, `RANGE <lo>, <hi>`, `COLOR`, `MESSAGE`
  and `SEND`, adds a Get object to `GetList` (a `LOCAL GetList`, or the `PUBLIC` one the runtime makes when the program
  starts, as Clipper predefines it) and shows the variable's value. The Get reads and assigns the variable through a
  block, whatever the variable is (local, static, memory variable, field, `alias->field`, `o:var`); an array's element
  through the array and its subscripts as they are when the GET is made (`Get:subscript`; a comma list, or up to three
  bracketed ones). With `SET DELIMITERS ON` the delimiters show around it. `RANGE` is a `VALID` (`RangeCheck()`),
  `COLOR` the Get's `colorDisp()`.
- `READ` is `ReadModal( GetList )`, then `GetList := {}`; `READ SAVE` keeps the list; `CLEAR GETS` (`ReadKill( .T. )`
  and an empty list) ends the READ that runs; `CLEAR` is `CLEAR SCREEN` and `CLEAR GETS`; `CLEAR ALL` closes the tables,
  the format and the alternate file and releases the memory variables and the GETs. `SET FORMAT TO <proc>` gives READ a
  procedure to run first (`ReadFormat()`; `SET FORMAT TO` and `CLOSE FORMAT` take it away).
- The editing buffer is laid out by the picture's functions (`@!`, `@A`, `@R`, `@K`, `@E`, `@S<n>`, and those of
  `Transform()` for numbers) and template (`A N X 9 # L Y ! $ *` take characters, the others stand where they are and
  the cursor passes them), the characters of a string past the template kept. It is a list of characters, so a UTF-8
  character is one position. A number: the first character typed clears the buffer (`Get:clear`, as `@K` does for any
  type), digits go in from the left, `.` (`,` with `@E`) lays the number out again and goes to its decimals, and the
  value is what `Val()` reads in the buffer (as wide as it). A date: a buffer that is no date keeps the GET until it is
  one or Esc. A logical: `T`, `F`, `Y` or `N` (`Y` alone with a `Y` template).
- The keys (`GetApplyKey()`): Left, Right, Ctrl+Left and Ctrl+Right (words), Home, End in the GET; Up or Shift+Tab,
  Down, Tab or Enter to another GET (past the last one Enter ends the READ, Up and Down end it with `ReadExit()`, else
  the cursor stays); PgUp, PgDn and Ctrl+W end it with the GET kept; Esc (with `SET ESCAPE ON`) gives the variable its
  value back and ends it; Ctrl+Home goes to the first GET; Ins toggles `ReadInsert()`; Backspace, Del, Ctrl+T (to the
  next word), Ctrl+Y (to the end), Ctrl+Backspace (the word before), Ctrl+U (the value back); a character goes in,
  inserted or over the one there, and after the last position the GET is left, but with `SET CONFIRM ON` (`SET BELL ON`
  rings). A `SET KEY` block runs instead (`GetDoSetKey()`): the buffer assigned first and laid out again after, the
  block given the READ's caller, its line and `ReadVar()`.
- `WHEN` (`GetPreValidate()`): a GET whose condition is `.F.` is passed over in the direction of the last move. `VALID`
  (`GetPostValidate()`): a changed buffer is assigned (`Updated()` is then `.T.`), the block is given the Get, and the
  cursor stays in the GET while it returns `.F.`; the buffer then comes from the variable again, the cursor at its start
  (a number cleared by the next character).
- Colors: a Get's `colorSpec` is made from `SetColor()` when the Get is (the unselected pair, the enhanced one, the
  standard one, and the background one, or with the default colors the standard one bright, for `@ ... GET`): the
  first pair shows it outside the READ, the second with the focus; with `SET INTENSITY OFF` the standard pair shows
  both. It holds four pairs, as Clipper's: each written back as `SetColor()` writes it, a pair not given or that gives
  no color the first (a first that gives none `N/N`), pairs past the fourth dropped; a value that is no string changes
  nothing (`tests/run/get_colorspec`).
- The scoreboard, with `SET SCOREBOARD ON`, on the first row: `Ins` at column 60 while READ is in insert mode (blanks
  there when a READ starts, as Clipper writes them), and from column 64 until the next key the message of a date that is
  no date or of a value out of `RANGE` (the language's texts). Clipper's leaves parts of its messages on the screen;
  xbase's clears them.
- `READ`'s state (the active Get, `ReadKill()`, `Updated()`, ...) is the program's, as Clipper's is: one `READ` runs
  at a time in a program (an inner one, in a `SET KEY` block, a `WHEN` or a `VALID`, keeps the outer one's aside), and
  the `PUBLIC GetList` is the program's too; threads that edit at once each declare a `LOCAL GetList` and take turns.
- After `READ` the cursor stands at the start of the screen's last row but one, as Clipper leaves it. `ReadVar()` is the
  active Get's name in upper case with its subscripts (`AARR[2][1]`) (after the `READ`, what it was before it),
  `GetActive()` the active Get; `ReadKill()`, `ReadUpdated()`, `ReadExit()` (`Set( _SET_EXIT )`) and `ReadInsert()`
  (`Set( _SET_INSERT )`) as Clipper's. `ReadKey()` gives dBASE's code of the key that ended it, from `LastKey()`: Up 4,
  Down 5, PgUp 6, PgDn 7, Esc 12, Ctrl+W 14, Enter or a character typed past the end 15, Ctrl+PgUp 34, Ctrl+PgDn 35
  (256 more when `Updated()`), another key 0.
- `CAPTION` gives a GET a caption (`Get:caption`, `capRow`, `capCol`), shown by `Get:display()` before the GET (in
  `colorSpec`'s third pair, its accelerator in the fourth; `GetNew()`'s colors are the unselected, enhanced, standard
  and background pairs of `SetColor()`, `@ ... GET`'s the standard pair bright as the fourth while the colors are the
  defaults). As Clipper's `std.ch`, it ends left of the GET by the length of the caption as written, quotes too
  (`__CapLength( #<cap> )`), and a GET without one has `capRow` its row and `capCol` one column right of it.
  `Get:hitTest( nRow, nCol )` gives `HTCLIENT` on the GET's text, `HTCAPTION` on its caption, its control's answer for
  a GET of a control.
- `ReadModal( aGetList, [nPos], [oMenu], [nMsgRow], [nMsgLeft], [nMsgRight], [cMsgColor] )` (`READ [SAVE] [MENU <menu>]
  [MSG AT <row>, <left>, <right> [MSG COLOR <color>]]`): with the message row (its row and both columns numbers), each
  GET's `message` (its control's) shows there, centered, in `cMsgColor`'s first pair, and the screen there comes back
  at the end. Readers are given the Get, the list, the menu and the message row (`GetReader()`, `GetApplyKey()`
  take them after their own arguments; a `reader` block gets six of them, as `std.ch`'s blocks pass). In every reader
  a key first runs its `SET KEY` block; Alt with a letter or a digit that is another GET's caption's accelerator (its
  control's caption; the GETs after the one read first, round) leaves the GET for it (`GE_SHORTCUT`) when that GET's
  WHEN lets it be edited (evaluated then, and again when it is entered, as Clipper's); else the menu's accelerators
  run `MenuModal()` from that item and its shortcuts run their item. A left click on the menu's bar runs the menu; on
  the GET read, in a text GET, moves the cursor to that column; on another GET that may be edited, leaves for it
  (`GE_MOUSEHIT`), the reader of a control or a browse acting on the place clicked.
- The reference's `Accelerator( aGetList, nKey, [aMsg] )` and `HitTest( aGetList, nRow, nCol, [aMsg] )` (Clipper
  5.3's `READ` keeps them to itself, so `REQUEST` of either does not link there): the position of the GET of the list
  an Alt key's accelerator, or a left click at the screen position, sends the `READ` to by the rules above (the
  accelerator from the GET read, `GetActive()`, round, never to that GET itself; the first GET clicked; that GET's WHEN
  evaluated, which must let it be edited); 0 for none, for a key that is no accelerator, a position that is not two
  numbers and a list that is no array of GETs. Neither moves the `READ` (`aMsg`, the reference's message row, is not
  needed: `tests/run/get_jumps.prg`).
- The reference's `ReadStats( nItem, [xNew] )` (`rtl/getsys.prg`): the state of the `READ` that runs by the reference's
  numbers (`NIL` outside one): 1 `Updated()`, 2 `SET FORMAT`'s block, 3 `ReadKill()`, 4 and 5 whether the moves came
  past the first and the last GET, 6 the last move's direction (`GE_UP`, `GE_DOWN`), 7 the last GET read, 8 the active
  Get, 9 `ReadVar()`, 10 and 11 the function and line `READ` was called from, 12 the GET an accelerator or a click sends
  it to (0: none) and 13 where the click was on it, 14 the position of the GET read now, 15 the screen under the message
  row; 16 and 17, the reference's menu id and saved cursor, are `NIL`. `xNew` sets items 1 to 5, 10 and 11 when it has
  their type (3 ends the `READ` as `ReadKill( .T. )`); the reference's sets any item to any value, so that a `READ`
  could be sent to a GET that is not there. `ShowGetMsg( [oGet], [aMsg] )` shows the message of `oGet` (the active GET)
  on the message row of `aMsg` (`{ lShown, nRow, nLeft, nRight, cColor }`; the `READ`'s), and `EraseGetMsg( [oGet],
  [aMsg] )` gives that row back as it was under the `READ`'s messages, both leaving the cursor where it is and doing
  nothing outside a `READ`; `ShowMsg()` is `.F.`, as the reference's.
- Planned: the quick Home and End (pressed twice in a row).

### The GETs of controls

`@ <row>, <col> GET <var> CHECKBOX`, `@ <top>, <left>, <bottom>, <right> GET <var> LISTBOX <items> [DROPDOWN]
[SCROLLBAR]`, `@ <row>, <col> GET <var> PUSHBUTTON`, `@ <top>, <left>, <bottom>, <right> GET <var> RADIOGROUP
<buttons>` (with Clipper 5.3's clauses: `VALID`, `WHEN`, `CAPTION`, `MESSAGE`, `COLOR`, `FOCUS`, `STATE`, `STYLE`,
`SEND` to the Get, `GUISEND` to its control, and the bitmaps, sizes and offsets of a graphic mode, kept) add a Get that
is not shown (`__GetControl()`), its `control` made by `_CheckBox_()`, `_ListBox_()`, `_PushButt_()` or `_RadioGrp_()`
at the position (the control selects the variable's value, then takes the clauses, as Clipper's: they show when it
shows; a list's items are texts or arrays of a text and a datum, its caption ends two columns left of it, `SCROLLBAR`
puts a scroll bar on its right side; a radio group's `STYLE` is not used, as Clipper's) and shown, and the reader
`GUIReader()`. `@ <top>, <left>, <bottom>, <right> GET <var> TBROWSE <browse>` puts the browse in the rectangle
(`configure()`) as the GET's control, read by `TBReader()`. The rules were checked against CA-Clipper 5.3, screen by
screen (`tests/pty/read_controls`, `read_dropdown`, `read_browse`; `tests/run/get_controls`).

- `GUIReader()`: unless the WHEN fails (`GUIPreValidate( oGet, oControl )`: the control shown again after it), the
  control selects the variable's value and takes the focus (a click that chose the GET acts on it: the item clicked
  selected, the box checked, the button pressed, the list opened or scrolled), its keys go to `GUIApplyKey()` until it
  is left, and it is left only when it passes its VALID (`GUIPostValidate()`: the control's buffer goes to the variable
  when it differs, `Updated()` then `.T.`; after the block the control selects the variable's value again); then the
  variable takes the control's buffer (Esc gives nothing back), the control loses the focus, a drop-down list closes.
- Every reader applies a key the same way first: its `SET KEY` block, another GET's accelerator, the menu's keys; and
  ends with the same keys that leave the GET and the same clicks. A control's own keys and clicks are its class's
  part: `KeyInRead( nKey )` (whether it took the key), `ClickInRead( nHit )` (where a click was on it, its
  `hitTest()`; at the start of its GET's READ too, the click that chose the GET), `ReadEnded()`.
- `GUIApplyKey()`: a radio group's Up and Down select the button before or after (round), its buttons' accelerators
  select them; a check box's Space checks it or not; a push button's Space and Enter press it (Enter stays in the
  GET); a list's Up and Down select the item before or after, Space opens a drop-down list, a character selects the
  next item whose text starts with it (in any case, round). Then Up, Shift+Tab, Down, Tab, Enter, PgUp, PgDn, Ctrl+W,
  Ctrl+Home and Esc (with `SET ESCAPE ON`) leave the GET as in a text GET; a click on the control acts there (an item,
  a button, the box: selected or pressed; the drop-down button opens the list, the scroll bar scrolls it), elsewhere
  as above; a drop-down list open closes after a click that did not open or scroll it.
- `TBReader()`: unless the WHEN fails, the browse highlights its cell (the cursor hidden; a click that chose the GET
  moves to the cell clicked) and is stabilized while no key waits; each key goes to the browse's `applyKey()`:
  `TBR_EXIT` leaves the GET as Esc does, a key with no block goes to `TBApplyKey()` (Tab, Shift+Tab, Enter, Esc,
  Ctrl+W leave the GET; a click outside the browse, as above); it is left only when it passes its VALID.
- xbase cannot see a key's release: a push button pressed with Space (`select( K_SPACE )`) takes the repeats of the
  key waiting and goes on, where Clipper's waits for the key to be released (under a terminal, for the next key, which
  it takes).

## Controls

Clipper 5.3's controls in text mode (`rtl/controls.prg`, in xBase; `button.ch`) have Clipper's public API, their
instance variables and methods as Clipper's exposes them, and `ClassName()` gives Clipper's names (`CHECKBOX`,
`PUSHBUTTON`, `RADIOBUTTN`, `RADIOGROUP`, `LISTBOX`, `SCROLLBAR`; the classes are `CheckBoxControl` and the others, as
the functions of Clipper's names make the objects). Each rule was checked against CA-Clipper 5.3, screen by screen and
value by value (`tests/run/controls`, `controls_xbase`, `control_colors`).

- `CheckBox( nRow, nCol, [cCaption] )`, `PushButton( nRow, nCol, [cCaption] )`, `RadioButto( nRow, nCol, [cCaption] )`
  (`RadioButton()`, the name in full), `RadioGroup( nTop, nLeft, nBottom, nRight )`, `ListBox( nTop, nLeft, nBottom,
  nRight, [lDropDown] )` and `ScrollBar( nStart, nEnd, nOffset, [bSBlock], [nOrient] )` give `NIL` without their
  numbers (a scroll bar's orientation `SCROLL_VERTICAL` or `SCROLL_HORIZONTAL`). An instance variable given a value of
  the wrong type is the class's argument error (`CHECKBOX/1001` ...), the value kept; `NIL` for a string keeps it;
  `colorSpec` takes exactly the class's pairs (a drop-down list's eight, another list's seven); `buffer`, `hasFocus`,
  `typeOut`, `itemCount`, `value`, `textValue` are not assigned. A caption's first `&` marks the character after it as
  the accelerator (an `&` at the end shows).
- `setFocus()` hides the cursor (keeping its shape), shows the control and evaluates `fBlock`; `killFocus()` evaluates
  `fBlock`, shows it and gives the cursor's shape back; `sBlock` is evaluated after a change of the state, once it
  shows. `display()` leaves the cursor where it was.
- A check box shows `style`'s delimiters (`[√ ]` by default) in the caption's color, its mark in the first pair (the
  second with the focus), the caption four columns right (`capCol`) in the third pair, its accelerator in the fourth;
  `select( [lState] )` checks it or not (another value toggles it). `hitTest()`: `HTCLIENT` on the box, `HTCAPTION` on
  the caption's text.
- A push button shows its caption between `style`'s two delimiters (`<>`), in a box with eight characters, alone with
  none; in the first pair, the second with the focus, the third while pressed, the accelerator in the fourth;
  `select( [nKey] )` with the focus shows it pressed, evaluates `sBlock` and shows it released. `hitTest()` gives
  `HTCLIENT` on it (its box too).
- A radio button shows `(* )` in the first and second pairs (unselected and selected) or the third and fourth with the
  focus, its caption in the fifth, the accelerator in the sixth (the seventh with the focus); `select()` changes the
  state without showing it; `isAccel( nKey )` tells whether a key (or a string's first character) types the
  accelerator; `hitTest()` gives `HTCLIENT` on the button and its caption. A radio group draws its box (`coldBox`,
  `hotBox` with the focus; the inside as it is) in the first pair, its caption on the top side two columns right of its
  left in the second (the accelerator in the third), then its buttons; its `sBlock` is not evaluated (Clipper's has
  none). `select( xValue )` selects a
  button by its position or a string the first button whose caption shows it; `buffer` takes the type of the first
  value selected (a position, or the caption shown; a string that selects none is the buffer), `value` the position,
  `textValue` the caption shown. `nextItem()` and `prevItem()` go round (nothing while none is selected); `getAccel()`;
  `setColor()` and `setStyle()` set every button's; `insItem()` returns the button; `hitTest()` gives the box's sides
  and corners, the button there, `HTCLIENT` elsewhere inside.
- A list box draws its box (`coldBox`, `hotBox` with the focus) filled in the fifth pair, its items from `topItem` (the
  first and second pairs: an item and the selected one; the third and fourth with the focus), its scroll bar
  (`vScroll`), then its caption one column left of `capCol` (the sixth pair, the accelerator in the seventh), as
  Clipper's. A drop-down list shows the selected item on its top row (the second pair, the fourth with the focus while
  the list is closed) and its button (`style`, `▼`, in the eighth); `open()` shows the list under it (the screen there
  kept) and `close()` puts the screen back. `select()` as a radio group's, matching a string with an item's datum (its
  text when it has none), and moves `topItem` as little as shows the item; a string that selects none makes the
  selection 0; it returns the position. `nextItem()` and `prevItem()` stop at the ends; `findText( cText, [nPos],
  [lCase], [lExact] )` searches round from `nPos`; `scroll()` moves `topItem` by an item or the rows shown;
  `addItem()`, `insItem()`, `delItem()` (the last item selected and taken out selects the one before), `getData()`,
  `getItem()`, `getText()`, `setData()`, `setItem()`, `setText()`. The scroll bar's `total` is the items' count and its
  `current` stands among the first items it can show as `topItem` among those that can be the first one. A drop-down
  list starts with seven pairs while `SetColor()` is not the default (its button then in the standard pair), as
  Clipper's. `hitTest()`:
  the scroll bar's codes, the drop-down button (`HTDROPBUTTON`; while the list is open the top row's ends are `HTLEFT`
  and `HTRIGHT`, as Clipper's), the box's sides and corners, the item of the row (`topItem`'s row first).
- A scroll bar shows its arrows and thumb (`style`: `↑░▓↓`, `←░▓→`) in the second pair, the area between in the first;
  `display()` returns `.T.` (`.F.`, showing nothing, with less than two cells between the arrows); `update()` moves the
  thumb when it moved (whether it did); `thumbPos` is 1 plus `current - 1` times `barLength - 1` over `total -
  barLength`, rounded (1 when the items fit); `hitTest()` gives `HTSCROLLUNITDEC`, `HTSCROLLUNITINC`,
  `HTSCROLLTHUMBDRAG`, `HTSCROLLBLOCKDEC`, `HTSCROLLBLOCKINC`.
- Colors: each control starts with its defaults, the functions' below over empty pairs (a list's with `SetColor()`'s
  defaults are a drop-down list's eight, as Clipper's); a scroll bar's are `SetColor()`'s unselected and enhanced pairs.
  `ButtnDefCo( cColor )`, `CheckDefCo()`, `ComboDefCo()`, `ListBDefCo()`, `MenuDefCol()`, `RadGrDefCo()` and
  `RadItDefCo()` apply a kind's defaults to `cColor`: Clipper 5.3's own pairs while `SetColor()` is the default, else
  pairs of `SetColor()` by number. `ApplyDefau( cColor, [xDefault1], ... )` gives `cColor` with a default for each of
  its first pairs (a number names a pair of `SetColor()`, a string is the pair): a pair with a `/` takes the default's
  side where it has none, another pair is the default; `""` when `cColor` has fewer pairs than defaults.
- Where xbase does better: a list takes data of any type and `setData()` changes it (Clipper's drops an item whose
  datum is a number and never changes one); `scroll()` works without a scroll bar; after `delItem()` a list's scroll
  bar's `total` stays the items' count (Clipper's makes it the count less the rows shown); a radio group shows a button
  inserted (Clipper's fails); styles of other lengths show (a push button's box from eight characters, its delimiters
  from two; Clipper's hangs); `ApplyDefau()` leaves a pair whose default names no pair of `SetColor()` or is no string,
  and returns `cColor` when it is no string (Clipper's fails).

## Menus

Clipper 5.3's menus (`rtl/menubar.prg`, in xBase): `MenuItem()`, `PopUp()` and `TopBar()` (classes `MenuItemControl`,
`PopUpMenu`, `TopBarMenu`; `ClassName()` `MENUITEM`, `POPUPMENU`, `TOPBARMENU`), `MenuModal()` and `IsShortcut()`, as
Clipper's; each rule was checked against CA-Clipper 5.3, screen by screen (`tests/run/menus`, the menus of
`tests/pty/read_controls` and `read_browse`).

- `MenuItem( cCaption, xData, [nShortcut], [cMessage], [nId] )`: its block, or the `PopUpMenu` it opens; `NIL` without
  them; `MENU_SEPARATOR` as the caption makes a separator (no data, not enabled); `checked`, `enabled`, `style` (the
  check mark and the submenu's mark, `√►`), `isPopUp()`. A shortcut is not shown.
- A top bar shows its row from `left` to `right` in the first pair, each item as its caption between blanks from the
  left, the selected one in the second, accelerators in the third (the fourth selected), a disabled item in the fifth;
  `display()` puts each submenu under its item. `hitTest()` gives the item there (the row past the items is
  `HTNOWHERE`); `getAccel()` takes Alt with the letter.
- A pop-up menu shows its box in `border`'s first eight characters (the sixth pair), each item on its row (a separator
  in `border`'s last three), the check mark's column before the caption and the submenu's mark at the end; `width` is
  the widest caption, a column more for one with a submenu, and the two marks'. Its corners come from its parent (a
  submenu beside its item), else the ones given, the others from them, else centered, when it opens. `open()` keeps
  the screen under it, `close()` (its selected item's submenu first) puts it back and selects none; `getAccel()` takes
  the letter itself, `getShortct()` the shortcut; `getFirst()`, `getLast()`, `getNext()`, `getPrev()` the items that
  can be selected (enabled, not separators); `hitTest()` the box's sides and corners, the item of the row
  (`HTSEPARATOR` on a separator).
- `IsShortcut( oMenu, nKey, [@nId] )`: the first item of the menu or of a submenu within it whose shortcut is the key
  is selected and its block run (given the item); `nId` takes its id. The reference's `IsQuick()` is the same but
  looks only into enabled submenus.
- `MenuModal( oTopBar, nSelection, [nMsgRow], [nMsgLeft], [nMsgRight], [cMsgColor] )` runs the menu until an item is
  chosen: its submenus close, the top bar shows with its item, the block runs (given the item), and the item's id is
  returned. It starts at item `nSelection` (its submenu open with the first item selected); with 0 it waits for a top
  bar's accelerator, a shortcut (its item run at once) or a click on the bar, other keys passed over. Up and Down move
  in a submenu (round), Left and Right to the item before or after in the bar (round, its submenu opened), Enter opens
  the submenu or chooses the item, Esc closes the last submenu (on the bar it does nothing: an item must be chosen), an
  accelerator of the open menu selects its item (choosing it, or opening its submenu), a top bar's accelerator from a
  submenu goes to that item, a shortcut runs its item; the mouse selects as it is pressed or dragged and chooses as it
  is released. The selected item's message shows centered on the message row in `cMsgColor` (the screen there comes back
  at the end); `SET KEY` blocks run once it started; the cursor is hidden meanwhile and stays where it was. Where xbase
  does better: an item past the bar's or one disabled gives 0 at once (Clipper's fails on the first); a disabled item is
  never run, by an accelerator, the mouse or a shortcut (`IsShortcut()` too), where Clipper's runs it.

## Alert

`Alert( cMessage, [aOptions], [cColor] )` (`rtl/alert.prg`, in xBase) shows a message in a box in the middle of the
screen and options to choose from, as Clipper's does; each rule below was checked against CA-Clipper 5.3, screen by
screen (`tests/run/alert.prg`).

- The message's lines are the parts between its `;`s. Widths count screen columns (`__ScreenCells()`: a wide character
  takes two, as everywhere in the dialogs and `TBrowse`). A line wider than 57 columns is cut at its last blank within
  them, the blank kept at the end of the first part. The box's inside is as wide as the longest line and 6 more for a
  one-line message, 2 more for one of several lines, at most 58 columns, and at least as wide as the options' row: two
  blanks, then each option with a blank on either side and two blanks after it. The lines are centered with the odd
  blank on the left, the options' row with it on the right, one row under a blank row after the lines; the box is
  centered on the screen, with the odd row below and the odd column on the right. On a screen narrower than 60 columns
  the inside is at most `MaxCol() - 1` columns, and the lines are cut at one less.
- The options are `aOptions`'s strings (other elements are left out), by default `Ok`. The first one is selected. Enter
  or Space chooses the selected one; Left and Shift+Tab, Right and Tab select the one before or after (round); a key
  that types an option's first character, in any case, chooses the first such option; Esc gives 0. The result is the
  option's position in `aOptions`. A message that is no string, or is empty, shows nothing and gives NIL.
- The box shows in `W+/R`, the selected option in `W+/B`; with `cColor`, the box in its first pair and the selected
  option in that pair turned over (`__ColorInverse()`: the background's color as the foreground, the foreground's,
  not bright, as the background), as Clipper does (its second pair is not used).
- The cursor is hidden while the box shows; the screen under the box, the cursor's place and its shape come back
  after it. The keys typed before `Alert` are dropped (`__KeyboardTyped()`: the `KEYBOARD`'s, and a terminal's, read
  or not), as Clipper drops them; a stream's input (a pipe, a file) is not, as it holds the answers given ahead.
  `SET KEY` blocks do not run.
- Where Clipper fails, xbase shows the box whole: every option (Clipper's four at most, and none when they are
  wider than its box), on as many rows as they take (an option wider than the screen cut); the message's lines that fit
  the screen with a row left for the options, and the options that fit the rows left (the others left out); a word
  wider than the box cut at 57 characters; the box as high as its lines (Clipper's
  is a row higher for a line of exactly 57 characters, and loses the blank row above the options when a line of a
  message of several lines is cut).
- The default error handler asks its question (Quit, Retry, Default) with `Alert()` when a user can answer
  (`__TermCanAsk()`: the driver's input is a terminal's keys, as the VT and Console drivers' is, and has not ended,
  outside the driver's own `Input()`), one flow at a time
  ([runtime.md](runtime.md#errors-and-pending-requests)).

## AChoice

`AChoice( nTop, nLeft, nBottom, nRight, acItems, [xSelectable], [cUserFunction], [nInitial], [nWindowRow] )`
(`rtl/achoice.prg`, in xBase; `achoice.ch`) shows a menu of an array's strings in a window and gives the position of
the one chosen, as Clipper's does; each rule below was checked against CA-Clipper 5.3, screen by screen
(`tests/run/achoice.prg`, `achoice_udf.prg`).

- The items are `acItems`' strings up to the first that is empty or no string; with none, the window's first row is
  blanked and the result is 0. Each shows on a row of the window, cut or blanked to its width (screen columns,
  `__ScreenPad()`); the rows past the last item keep what they showed. An item can be chosen unless `xSelectable` says
  otherwise: an array's element `.F.`, or a string whose macro gives `.F.` (an empty string, and an element past the
  array's end, can be chosen); a logical for all of them. Those that can be chosen show in the standard color, the
  others in the unselected one, the current item in the enhanced one. The cursor is hidden while the menu runs and
  stands at the start of the current item's row; its shape comes back after it.
- The first current item is `nInitial` when it can be chosen, on the window's row `nWindowRow` (from 0; the first when
  it is no row of the window), as near it as leaves no blank row at the bottom; past the last item that can be chosen,
  that one, the window as near its first row as that allows; else (none given, 0, an item that cannot be chosen) the
  first that can be, the window from the first item when that shows it, else with it on the last row.
- The keys move among the items that can be chosen, the window moving as little as shows the current one: Up, Down;
  Home and Ctrl+PgUp, End and Ctrl+PgDn to the first and the last; Ctrl+Home and Ctrl+End to the first and the last in
  the window; PgUp and PgDn move the window by its rows less one (as far as the items allow) and the current item with
  it, an item that cannot be chosen giving the next that can in the same direction with the window moving along, else
  the one before with the window as it is; when the window cannot move, to its first (last) row's item that can be
  chosen. A move past the last item that can be chosen brings the items after it into the window (the current one then
  on its first row, as far as they allow), past the first those before it (the current one on its last row); when the
  window shows them already and the item is the only one, the other way. A key that types a character goes to the next
  item round whose first character is it, in any case. Enter gives the current item's position; Esc, Left and Right
  give 0. The current item is shown again in its own color at the end, the cursor after it.
- With a user function (a function's name), the keys other than Up, Down, PgUp, PgDn, Ctrl+Home, Ctrl+End, Ctrl+PgUp and
  Ctrl+PgDn go to it (`AC_EXCEPT`), as do a move past the first or the last item that can be chosen (`AC_HITTOP`,
  `AC_HITBOTTOM`, after the window moved) and, when no key waits after a move or an `AC_GOTO`, the idle state
  (`AC_IDLE`; not at the start, not after `AC_CONT` or `AC_REDRAW`). It is called with the mode, the current item and
  its row in the window (from 0), the item not highlighted and the cursor at its row's start, and gives back what to do:
  `AC_ABORT` (0, also anything that is no number) gives 0, `AC_SELECT` the current item, `AC_GOTO` goes to the next item
  the last key types, `AC_REDRAW` counts the items again (an array the function changed, shrunk or grown: the current
  item brought within them; one that cannot be chosen now gives the next that can, else the one before, the window
  moving as little as it shows it) and shows the window again (its rows past the items blank), another number goes
  on; the current item is highlighted again. With no item that can be chosen, at the start or after `AC_REDRAW`, the
  items are shown in the unselected color, the function is called once with `AC_NOITEM` (the current item and its
  row, the cursor after the last item shown) and the result is 0. A menu the function ends otherwise leaves the
  cursor at the current row's start; without a function, a menu with no item that can be chosen shows them all in the
  unselected color and gives 0 at once.
- It is a wait state: a `SET KEY` block runs with the name and the line of `AChoice()`'s caller and `""` (the window is
  not shown again after it).

## PROMPT and MENU TO

`@ <row>, <col> PROMPT <prompt> [MESSAGE <msg>]` and `MENU TO <var>` (`rtl/menu.prg`, in xBase: `__AtPrompt()` and
`__MenuTo()`) make a menu as Clipper's do; each rule below was checked against CA-Clipper 5.3, screen by screen
(`tests/run/menu_to.prg`).

- `@ PROMPT` shows the prompt in the standard color, the cursor after it, and keeps it with its message for the next
  `MENU TO`, which takes the prompts kept (the program's, as Clipper's are) and starts a new list.
- `MENU TO` selects first the prompt the variable's value names: the first when it is no number, is below 1 or the
  variable does not exist (the assignment then makes it a `PRIVATE`), the last when it is past the last. It shows the
  selected prompt in the enhanced color (the standard one with `SET INTENSITY OFF`, the cursor then at its start and
  left as it is; hidden otherwise) and its message on `SET MESSAGE`'s row (none with `SET MESSAGE TO` or row 0),
  centered with `CENTER` (column `Int( ( MaxCol() - __ScreenCells( cMessage ) ) / 2 )`), else at column 0, cut at the
  screen's edge; the menu's message before is blanked.
- Up and Left, Down and Right select the prompt before or after (round with `SET WRAP ON`, else they stop at the ends),
  Home and End the first and the last. Enter, PgUp and PgDn choose the selected prompt; a key that types the first
  character of a prompt past its leading blanks, in any case, chooses the first such prompt; Esc gives 0. With no
  prompt kept, `MENU TO` gives 0 at once.
- It is a wait state: the variable holds the selected prompt's number while it waits, and a `SET KEY` block runs
  with the caller's name and line and the variable's name in upper case, which `ReadVar()` gives too (`__MenuVar()`).
  After the block the prompt the variable names is selected: Clipper's way, but a number out of range is brought
  within the prompts (Clipper takes 0, and Enter then gives 0) and another value keeps the selected one (Clipper's
  fails). A block may make a menu of its own (its prompts are apart from the outer menu's, which goes on after it).
- After it, the prompt chosen stays in the enhanced color and its message stays; the cursor stands at the start of the
  screen's last row but one, as after `READ`. `ReadVar()` gives back the name it gave before the menu (an active
  `GET`'s within a `READ`), or keeps the menu's when it gave `""`, as Clipper's does.

## TBrowse

`TBrowse` and `TBColumn` (`rtl/tbrowse.prg`, in xBase: the classes, `TBrowseNew()`, `TBrowseDB()`, `TBColumnNew()`,
`TBMouse()`; `tbrowse.ch`, and `button.ch`'s codes of `hitTest()`) browse table-oriented data as Clipper's do; each
rule below was checked against CA-Clipper 5.3, screen by screen and value by value (`tests/run/tbrowse.prg`,
`tbrowse_rules.prg`, and `tbfuncs.prg` for the functions over a browse).

- A browse's rows come from its blocks: `goTopBlock` and `goBottomBlock` move the data source to its first and last
  row, `skipBlock` by the rows it is given and gives the rows it moved. `TBrowseNew()`'s do nothing; `TBrowseDB()`'s are
  `DBGoTop()`, `DBGoBottom()` and a skip that stops at the first and the last record, of the work area selected when
  they run. A browse starts at the data source's row where it stands (no `goTop()`).
- The layout: the headings (lines split at `;`, as many rows as the most lines, each heading at the bottom of them),
  the heading separator row (when the browse's `headSep` or a column's is given), the data rows (`rowCount`), the
  footing separator row, the footings (at the top of their rows); inside the `border` (eight characters, as `DispBox`
  takes them) when one is given. A column is as wide as its `width`, else as the widest of its heading's and footing's
  lines and its value's text when it was added (or at `configure()`). The columns shown stand in the middle of the
  browse; with `freeze`, the frozen ones from its left edge and the others, after the separator of the first, in the
  middle of the room left. A column's separator (its `colSep`, else the browse's, `" "` by default) stands on its left,
  on the data rows only. On a separator row each column shown has the part from its column separator (the first column
  from the left edge) up to the next column's (the last one to the right edge), filled with the last character of its
  separator (its own `headSep` or `footSep`, else the browse's; blank with neither), the separator's string written
  from the column separator (`headSep := "═╤═"` with `colSep := "│"` gives `═╤═` from the `│`).
- A cell shows its value's text (by the column's `picture`, else as `?` shows it: a logical `T` or `F`, NIL nothing),
  cut to the column's width (from the left: a number's leading blanks first); a number on the right of the column, a
  logical in the middle, the others on the left; the rest of the cell, and rows past the data (their separators
  shown), blank.
- Colors: `colorSpec` (`SetColor()` when the browse is made); the margins, the separators and the blanks in its first
  pair; a heading in its column's `defColor[3]` pair (the first when there is none: `defColor` is `{ 1, 2 }`), a footing
  in `defColor[4]`, a cell's text in the first of the two pairs `colorBlock` gives for its value (it gives none by
  default: `defColor`), or `colorRect()` gave its cell (until `refreshAll()`, or `refreshCurrent()` on its row:
  `colorRect()` shows the cells of the rows shown in it at once, the browse as stable as it was); the current cell in
  the second.
- `stabilize()` does a step and gives `.T.` once the browse is stable: every row shown, the data source at the cursor's
  row, the current cell highlighted (`autoLite`) and the cursor at the start of its text (where a call on a stable
  browse puts it back); `forceStable()` runs them all (on a stable browse it does nothing). The moves asked add up until
  then: within the rows that hold data the cursor moves; past them the rows scroll by as many as asked, but no further
  than the data beyond the edge, the cursor's row kept; when there is none, the cursor goes to the last (first) row that
  holds data, and when it is there already, `hitBottom` (`hitTop`) is set (any other move method, even one that moves
  nothing, `deHilite()`, `refreshAll()`, `refreshCurrent()` and `invalidate()` clear them; assigning `rowPos` or
  `colPos` and `hilite()` keep them). `pageDown()` and `pageUp()` ask `rowCount` rows; `goTop()` and `goBottom()` move
  the data source and put the cursor on the first row, or the last that holds data.
- `refreshAll()` takes the data source to the top row at once (the rows from the record there; the cursor keeps its
  row, also when fewer records come before the data source than rows above it, and is brought within the data),
  `refreshCurrent()` the cursor's row, `invalidate()` shows everything again with no data
  fetched; `rowPos` and `colPos` move the cursor; `left()`, `right()`, `home()`, `end()`, `panLeft()`, `panRight()`,
  `panHome()`, `panEnd()` move among the columns, bringing the cursor's column into view.
- `addColumn()`, `insColumn()`, `delColumn()`, `setColumn()`, `getColumn()`, `colWidth()` (0 for a column it does not
  have), `colCount`, `leftVisible` and `rightVisible` (when every column is frozen: the column after the last, and the
  last), `hilite()`, `deHilite()`; `setKey()` and `applyKey()` (`TApplyKey( nKey, oBrowse )` too; the keys' blocks of
  Clipper's table, Esc `TBR_EXIT`, a left click `TBMouse()`, 0 the block of the keys with none; `TBR_EXCEPTION` for a
  key with no block), `hitTest()` (the border's parts, a heading, a separator row, a footing, a column separator, a
  cell: `mRowPos` and `mColPos`), `setStyle()` (a dictionary of logicals: `.F.` for the five predefined styles of a
  browse, the three of a column; NIL past it, up to 4096).
- A rectangle too small for all its parts keeps a data row, then, as the rows left allow, the heading separator, the
  footing separator, the headings' first lines and the footings, as Clipper's. `freeze` takes as many columns as there
  are at most, and only when they fit the browse (else it keeps its value). `setKey( nKey, bBlock )` gives the block
  set (with NIL, the one taken away). A pan shows the columns one further and brings the cursor among them.
- Where xbase differs: widths count screen columns (`__ScreenCells()`, a wide character two), where Clipper counted
  bytes; a `colPos` or `rowPos` out of range is brought within the columns or the rows that hold data, and the cursor
  goes there (Clipper's keeps the number and moves nothing); `hitTest()` gives `HTNOWHERE` in the blank margins around
  the columns (Clipper's `HTCELL`); when the data grew under the browse, the rows past its old end are fetched again
  before the cursor moves down (Clipper's leaves the cursor where it was).
- Clipper 5.3's functions over a browse (`rtl/browse.prg`; `browsys.ch` names the elements of their arrays), as
  Clipper's: `TBCreate( xOwner, nTop, nLeft, nBottom, nRight, [cColorSpec], [cBorder], [lAppend], [lUpdate] )` makes a
  browse of a table (`xOwner` its alias) or of an array, which highlights nothing of its own, with `"─"` under its
  headings and `"│"` between its columns, and keeps the screen under it for `TBClose()` (`TBR_SAVESCREEN`, Clipper's
  string: the four corners as characters, then the screen); with `lUpdate` a key with no block of its own edits the cell
  (`TBEditCell()`: a record added in the browse's table, never for an array; `TBEditCell()` called by the program adds
  it in the work area selected). `TBAddCol()` and `TBInsCol()` add a column from an array of its settings (`TBC_*`;
  `NIL` keeps the column's own; a table's field, read and written, or the array's row); `TBDelCol()`, `TBDisplay()`
  (shown again and stable), `TBSBlock()`, `TBFBlock()`, `TBBBlock()` (the blocks that go to the first row, filter the
  records, go to the last row), `TBGoTop()`, `TBGoBot()`, `TBSkip()` (the filter's records, the one past the end while
  rows are added), `TBModal( oBrowse )` (the keys given to the browse until `TBR_EXIT`, rows added at the last row of a
  browse that may add them; the key that ended it) and `TBEditCell( oBrowse, nKey )` (a `GET` of the current cell, given
  the character typed first; Enter, given first, ends it at once as in Clipper's). Where Clipper's fail, xbase's work:
  `TBInsCol()` inserts the column at its position (Clipper's adds it at the end), a browse of an array starts at its
  first row and `TBSkip()` gives the rows skipped (Clipper's has no row and gives `NIL`, so that its browse of an array
  fails); `TBAddCol()` and `TBInsCol()` take a column's array of any length (Clipper's fails when it has no
  `TBC_HEADING` element).
- `TBrowseDB()`'s skip, `Browse()`'s and `TBSkip()`'s are `__dbSkipRows( nRows, [bShown], [lPastEnd], [bLast] )`: the
  work area's records skipped one at a time, each a row when the navigation shows it (`__dbShown()`, the record is not
  the blank one after the last, `SET DELETED` and the filter let it show) and `bShown` (`TBFBlock()`'s) does too; a
  record `bShown` hides ends the rows as the table's end does; with `lPastEnd` (a browse adding records) the record
  past the end is one more row, and from there `bLast` goes to the last row first. It stops short at an end, undoing
  the step that found no row, and gives the records skipped.
- `@ ... GET ... TBROWSE`, its reader and keys (`TBReader()`, `TBApplyKey()`): [The GETs of
  controls](#the-gets-of-controls).

## dbEdit

`dbEdit( [nTop], [nLeft], [nBottom], [nRight], [acColumns], [cUserFunction], [xPictures], [xHeadings], [xHeadSeps],
[xColSeps], [xFootSeps], [xFootings] )` (`rtl/browse.prg`, in xBase; `dbedit.ch`) browses the work area's records
with a `TBrowseDB()`, as Clipper's does; each rule below was checked against CA-Clipper 5.3, screen by screen and call
by call (`tests/run/dbedit.prg`).

- The window is the rectangle given (the screen's edge for a corner that is no number, out of the screen or before the
  other; for a top or left corner past the screen Clipper's fails, `TBROWSE/1001`); the browse starts at the current
  record (the last one from the end of the table). The columns are `acColumns`' expressions up to the first that is
  empty or no string (every field without an array), headed by the expression
  (`alias->field` on two lines) or the heading given; with a picture, a cell is the text the picture makes (so it stands
  on the left); a memo's cells are `  <Memo>  `. An array of headings, pictures, separators or footings gives them
  column by column (an element that is no string gives none), a string to every column; the separators are by default
  `═╤═` under the headings, ` │ ` between the columns, none above the footings. The current cell is highlighted while
  `dbEdit()` waits for a key; the cursor is hidden meanwhile. The result is `.T.` (`.F.` with no table in use, where
  Clipper's fails, or when no column is valid).
- The keys of `TBrowse`'s table move (Up, Down, Left, Right, Home, End, PgUp, PgDn, Ctrl+Left, Ctrl+Right, Ctrl+Home,
  Ctrl+End, Ctrl+PgUp, Ctrl+PgDn, a left click); without a user function Enter and Esc end it and other keys do nothing.
  With one, every other key goes to it (`DE_EXCEPT`), and it is called once no key waits after anything else (at the
  start too), in the mode the browse is in: `DE_EMPTY` (no record under the cursor: an empty table, or every record
  hidden), `DE_HITBOTTOM`, `DE_HITTOP`, else `DE_IDLE`. It is given the mode and the current column, the browse stable,
  the cursor in the cell and the table off its end (on the record before; with every record hidden the table stays at
  its end, `Eof()` false), and gives back `DE_ABORT` (the end, the table where the function left it), `DE_CONT` (also
  a value that is no number), or `DE_REFRESH`; after `DE_REFRESH`, or when it moved the record, the rows are read again
  from the record (from the next one shown when `SET DELETED` or the filter hides it or the table is at its end, or the
  last one), the cursor on it, and the function is called idle again before `dbEdit()` waits; else the current row is
  read again.
- Keys typed ahead are taken while the browse is shown, a row at a time, and go to the moves or the user function
  without `SET KEY`; a key that comes while `dbEdit()` waits runs its `SET KEY` block (with the name and the line of
  `dbEdit()`'s caller and `""`), after which the function is called idle again, unless the last call was for a
  key.
- `dbEdit()`, `Browse()` and `TBModal()` are one driver in `rtl/browse.prg` run over a session (an array of `S_*`
  elements): the browse, and the blocks that make each what it is: the key taken while the browse is shown (`dbEdit()`
  looks at the keyboard before each step, `Browse()` and `TBModal()` after it), what is done before a key is waited for
  (`dbEdit()`'s idle call, `Browse()`'s adding row and status, `TBModal()`'s start of the adding), how the key is
  waited for, and a table of what each key does. `dbEdit()` and `Browse()` wait through `__WaitStateKey()` with `lOnce`
  true: after a `SET KEY` block it gives 0 instead of waiting on, and the session starts over (the browse shown again,
  `dbEdit()`'s function called idle) before the next wait; the block gets the name and the line of the call of
  `dbEdit()` or `Browse()`, taken when it starts. `TBModal()` waits with `Inkey( 0 )`. The user functions of
  `dbEdit()`, `AChoice()` and `MemoEdit()` are called through the block `__UserFunction( cName, nArgs )` makes of the
  function's name (`NIL` for no name).

## Browse

`Browse( [nTop], [nLeft], [nBottom], [nRight] )` (`rtl/browse.prg`, in xBase) shows and edits the work area's records
in a frame, as Clipper's does (checked against CA-Clipper 5.3, screen by screen: `tests/pty/browse.prg`,
`browse_adding.prg`, `browse_hidden.prg`, the keys typed one at a time).

- Without the four corners the window is rows 1 to `MaxRow()` of the screen. The frame is `╒═╕│╛═╘│`, with `╞` and `╡`
  on its fourth row; its second row is the status: `Record` and the record's number of the table's count, `<bof>`
  after a move past the first record, `<Deleted>`; `<none>` for an empty table, `<new>` with no record under the
  cursor (the record being added, or every record hidden: `RecNo()` past `LastRec()`, whatever `Eof()` says). The
  browse inside has a column for each field, headed by its name, `" ═"` under the headings, from the current record (the
  first after the end of the table). The screen under the window comes back at the end; the result is `.T.` (`.F.` with
  no table in use).
- The keys of `TBrowse`'s table move; Enter edits the cell with a `GET` of a copy of its value (insert mode with Ins,
  the scoreboard off, Up and Down leaving it), assigned when it changed (a record the controlling order's `FOR`
  condition no longer holds for sends the table to its first record), after which Enter or a character typed past its
  end goes right, PgDn and PgUp down and up (nothing while adding); a character starts the edit with itself; Del deletes
  the record, or recalls it (with no record under the cursor Del does nothing and Enter is a Down); a click or a double
  click moves to the cell; Esc ends it. A move down from the last record (an empty table at the start) adds a new one,
  its row in the enhanced color, written once a cell is assigned; Up, PgUp, Ctrl+PgUp and Ctrl+PgDn leave the adding
  (the rows read again in the order's sequence, the cursor on the record; one the filter hides is not passed over as
  `dbEdit()` does, and the cursor goes up to the first row), Ins changes the insert mode and the cursor meanwhile. A
  key that comes while it waits runs its `SET KEY` block.

## MemoEdit

`MemoEdit( [cString], [nTop], [nLeft], [nBottom], [nRight], [lEditMode], [cUserFunction], [nLineLength], [nTabSize],
[nTextBufferRow], [nTextBufferColumn], [nWindowRow], [nWindowColumn] )` (`rtl/memoedit.prg`, in xBase; `memoedit.ch`)
edits a text in a window of the screen (the whole screen by default) as Clipper's does; each rule below was checked
against CA-Clipper 5.3, screen by screen and text by text (`tests/run/memoedit.prg`, `memoedit_udf.prg`).

- The text is a list of lines: its paragraphs (between hard returns, CR LF; its soft returns, `Chr( 141 )` and LF,
  dropped, but a 141 that ends a UTF-8 character) cut where they pass the line length (by default `nRight - nLeft`, a
  column less than the window; 0 cuts nothing) as `MemoLine()` cuts them with word wrap, the cut lines ended by soft
  returns. Columns count screen columns: tabs stay in the text and take the columns to the next stop (`nTabSize`, 4 by
  default), a wide character two. The lines show in the standard color, from the window's first row; the window does
  not save the screen under it.
- Ctrl+W ends the editing and gives the lines back, each ended by its return (soft returns where lines were cut, also
  where the text was cut when it was loaded); Esc gives `cString` back, after `Abort Edit? (Y/N)` on the scoreboard
  (row 0, column 60, with `SET SCOREBOARD ON`) when the text changed: the language's yes ends, another key goes on.
  The cursor stays where the editing left it.
- Editing: a character goes in at the cursor, inserted or over the one there as `ReadInsert()` (`Set( _SET_INSERT )`,
  the program's, kept from one call to the next) says, with blanks up to the cursor when it stands past the line's end
  (the cursor may, up to the line length: Right, Down and Up keep its column; End goes to the line's end or the line
  length); Ins and Ctrl+V toggle it, `<insert>` showing on the scoreboard. A line that passes the line length is cut at
  its last blank and its rest goes to the start of the next line when a soft return ends it (which is cut in turn), else
  to a new line, after a soft return. Enter splits the line at the cursor in insert mode, else goes to the next line's
  start (a new line after the last); Backspace deletes the character before the cursor (nothing at a line's start); Del
  the character at it, and at the line's end joins the next line and cuts the paragraph again (the cursor stays on its
  character, as after Ctrl+B); Ctrl+Y deletes the line (the last one is emptied); Ctrl+T the rest of the word; Ctrl+B
  cuts the paragraph again from the cursor's line; Tab inserts blanks to the next stop, or in overstrike mode moves
  there.
- Moves: Up, Down, Left, Right (Ctrl+E, Ctrl+X, Ctrl+S, Ctrl+D; Left stops at a line's start), Ctrl+Left and
  Ctrl+Right (Ctrl+A, Ctrl+F) by words, Home and End in the line, Ctrl+Home and Ctrl+End to the window's first row's
  start and last row's end, PgUp and PgDn by the window's rows less one, Ctrl+PgUp and Ctrl+PgDn to the text's start
  and end. Clipper's codes give End and Ctrl+F the same number (Home and Ctrl+A, Ctrl+Right and Ctrl+B, Ctrl+End and
  Ctrl+W too): `MemoEdit` tells them apart by where the key came from (`__KeyKind()`: a terminal's sequence names End,
  a byte types Ctrl+F; a `KEYBOARD`'s code is typed), as Clipper's tells them by the keyboard's scan codes.
- With `lEditMode` `.F.` the text is browsed: Up and Down move it (the cursor's row kept), nothing changes it, and Esc
  and Ctrl+W give `cString` back.
- The user function, a function's name, is called with the mode, the cursor's line (from 1) and column (from 0):
  `ME_INIT` before the editing until it gives 0 (`ME_TOGGLEWRAP`, `ME_TOGGLESCROLL` set the modes; with word wrap turned
  off then, the text's paragraphs are not cut), `ME_IDLE` when no key waits, `ME_UNKEY` (`ME_UNKEYX` once the text
  changed) for a key `MemoEdit` leaves to it: Ctrl+Y, Ctrl+T, Ctrl+B, Ins, Ctrl+W, Esc and the keys it has no action
  for. It gives back `ME_DEFAULT` (the key's own action), a control key's code (that key's action), `ME_IGNORE`,
  `ME_DATA` (the key as text), `ME_WORDRIGHT`, `ME_BOTTOMRIGHT`. A `cUserFunction` `.F.` shows the text and gives it
  back at once, the cursor after the window's last row. `MemoEdit` is a wait state: `SET KEY` blocks run.

## Restoring the terminal

The VT driver puts the terminal back as it found it (its input's modes; the wrap at the right edge, the mouse's
reports, bracketed paste, the colors, the cursor's shape and visibility, the title) when the program ends in any way:
at its end (`QUIT`, the last line, an error that ends it), through `exit()` (a fatal error), and on a signal that ends
it (SIGHUP, SIGINT, SIGQUIT, SIGTERM, SIGILL, SIGABRT, SIGFPE, SIGSEGV, SIGBUS: the platform's handler writes the
bytes that put the modes back, a CAN first to end a sequence the program's output was in the middle of, and restores
the input's, then the signal's own action follows; from the background too). SIGTSTP (Ctrl+Z before the program reads
a key, another process's after it, when Ctrl+Z is a key) gives it back while the program is stopped and takes it
again when it continues in the terminal's foreground, the screen drawn anew (continued in the background, as `kill %1`
or `bg` does, it waits for `fg`, whose SIGCONT takes it), as SIGCONT draws it anew; `RUN` gives it back while its
command runs. A signal is handled so only
where the program found its default action: one the shell made ignored stays ignored, and a debugger's or a
sanitizer's handler stays; the dispositions found are put back at the end. The input's modes are set (and put back)
with SIGTTOU held off, so no change of them ever stops the program.

## Tests

- The Dump driver checks the model: what `@ SAY`, `Scroll`, `DispBox`, `SaveScreen`/`RestScreen`, colors and `?` leave
  on the screen, with keys from `KEYBOARD`.
- The decoding of keys and of the mouse's reports is checked through the Stream and Dump drivers' input
  (`keyboard_sequences`, `mouse_events`, `mouse_functions`, `set_cancel`).
- The VT driver (`gt`'s, as every program links it) is checked through a pseudo-terminal (`tests/pty`,
  [testing.md](testing.md#terminal-tests)): a harness (`xbpty`, C) runs a program in a pty, types keys as a terminal
  sends them, changes the pty's size (which sends `SIGWINCH`) and sends signals, and replays the program's output in a
  small terminal emulator of its own whose screen, colors and modes the test compares; the DOSUI sample is used there as
  in a terminal.
- The Console driver's translation of the console's events is checked on every platform (`libs/gt/tests/console_keys`:
  events made by the test, the bytes compared). Its device is checked by hand: a Windows build of a program run by
  `xbpty` under Wine, whose console in a terminal draws itself with xterm's sequences (the DOSUI sample's pty script
  gives the VT driver's screens until its resizes, which Wine's console does not follow).

## Order of the work

1. Done: the model, the Stream and Dump drivers (the Dump driver in `gt`), and the screen functions and commands
   (`@ SAY` with `PICTURE` and `COLOR`, `@ CLEAR`, `CLS`, `@ BOX`, `@ TO`, `SAVE SCREEN`, `RESTORE SCREEN`,
   `SET COLOR`, `SET CURSOR`, `?` on the screen), the colors, `box.ch` and `setcurs.ch`.
2. Done: the keyboard's queue, `Inkey`, `NextKey`, `LastKey`, `KEYBOARD`, `SetKey`, `SET KEY`, `SET FUNCTION`,
   `SET TYPEAHEAD`, `SET EVENTMASK`, `WAIT`, `ACCEPT`, `INPUT`, `inkey.ch` and `K_RESIZE`; the console's destinations
   (`SET CONSOLE`, `SET ALTERNATE`, `TO FILE`), `LIST`, `DISPLAY`, `TYPE` and `TEXT TO FILE`; the printer
   ([The printer](#the-printer)).
3. Done: the VT driver and its pty tests, the terminal's escape sequences as keys, the mouse and its functions,
   resizes, `SetCancel()`; the drivers' registry, their interface in C and in xBase (with what a window's needs), and
   the VT and Dump drivers in xBase in the `gt` library every program links.
4. Done: the Console driver, in `gt`.
5. Done: `GET`/`READ` ([GET and READ](#get-and-read)), `Alert` ([Alert](#alert)), `AChoice` ([AChoice](#achoice)),
   `dbEdit` ([dbEdit](#dbedit)), `Browse` ([Browse](#browse)), `@ PROMPT` and `MENU TO`
   ([PROMPT and MENU TO](#prompt-and-menu-to)), `TBrowse` ([TBrowse](#tbrowse)), `MemoEdit` ([MemoEdit](#memoedit)),
   the controls and their GETs ([Controls](#controls), [The GETs of controls](#the-gets-of-controls)), the menus
   ([Menus](#menus)).
6. Planned: the Window driver and the native GUI as libraries (the libraries' mechanism is done:
   [projects.md](projects.md)).

## Settings without a Clipper form

What Clipper has no form for is a function of xbase's own, the program's (one for every thread), returning the
setting before the call, with a `SET` command over it in `std.ch`: `WindowTitle( [cTitle] )` the title of the window
or the terminal (`""` at the start; `SET WINDOW TITLE TO <c>`), `WindowResizable( [lOn] )` whether the user may change
its size (`.F.` at the start; `SET WINDOW RESIZABLE ON | OFF | (<x>)`). A driver that has no such thing keeps the
value and does nothing with it, as the Stream and Dump drivers do (the VT driver shows the title as xterm's:
[The VT driver](#the-vt-driver)). Planned: `WindowFont( [cName], [nSize] )`, for the Window driver.

## The native GUI (later)

A framework of native windows, dialogs and controls for xBase programs (event-driven, not a grid of cells) is a separate
subsystem, with its own design document before any code: one small C interface implemented natively on each platform
(Win32 on Windows, Cocoa on macOS, GTK 4 on Linux), and xBase classes and commands over it, all libraries in `libs/`. It
shares this layer's event queue model and its rule that the operating system is reached only through a backend.

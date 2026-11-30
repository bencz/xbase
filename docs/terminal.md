# Terminal

The screen, the keyboard and the mouse: everything a full-screen program uses (`@ SAY`, `CLS`, `Inkey`, `SaveScreen`,
`SetColor`, `Alert`, `AChoice`, `MemoEdit`, `GET`/`READ`, `TBrowse`). The screen model, the keyboard's queue, the
console's destinations, the Stream and Dump drivers and the screen's, the keyboard's and the console's functions exist
(`runtime/src/term/`, `runtime/src/rtl/screen.c`, `screen.prg`, `keyboard.c`, `keyboard.prg` and `console.c`); the rest
is the plan the work follows, each part marked planned until it is done.

Goals: Clipper's behavior on every platform; programs that adapt to the size of the terminal or window while they run
(`MaxRow()` and `MaxCol()` follow it, and a resize reaches the program as an event); exact text and colors in any
terminal in use today; output that tests can check; no library a program must carry along.

## Layers

1. **The screen model** (portable C, `term/screen.c`): a grid of cells, each a character (a Unicode code point, with its
   width: 1, or 2 for wide characters, whose second cell continues the first; a combining mark that follows it) and a
   color attribute (foreground and background, 16 colors each, as Clipper's); the cursor; the current colors
   (`SetColor`: standard, enhanced, border, background, unselected; `ColorSelect`); the cursor's shape (`SetCursor`);
   the depth of held updates (`DispBegin`, `DispEnd`, `DispCount`: a terminal driver, planned, shows the screen once it
   is 0 again). Every screen function of the language works on the model only, never on a driver: `DevPos`, `DevOut`,
   `DevOutPict`, `DispOut`, `DispOutAt`, `Scroll`, `DispBox`, `SaveScreen`, `RestScreen`, `SetPos`, `Row`, `Col`,
   `MaxRow`, `MaxCol`, `SetMode`, and `?`/`QOut` on the screen (at the cursor, scrolling the screen at its bottom). So
   every driver shows the same thing. The model is one for the program, under a lock of its own held only for an
   operation on it (never across I/O, so a thread waiting for it keeps no collection waiting); the console's writes also
   hold the output lock, so a thread's write reaches the standard output and the model whole and in order. Its rows are
   a ring in storage: a scroll of the whole screen, as the console's past the bottom row, blanks one row and turns the
   ring (200,000 lines of `?` on the Stream driver take about 1.5 times as long as when the console was the standard
   output alone).
2. **Events** (portable C, `term/keys.c`): one queue of keys (Clipper's `Inkey` codes), the device's other events
   (mouse events with Clipper 5.3's codes and event masks, resizes), the `KEYBOARD` command's keys first
   ([Keys and events](#keys-and-events)); `Inkey`, `NextKey` and `LastKey` read it, the wait states run the `SET KEY`
   blocks. The mouse's functions (`MRow`, `MCol`, `MPresent` and the others) are planned with the VT driver, the
   first that has a mouse.
3. **Drivers** (`term/drivers.c`): the only code that touches the operating system's terminal or window. A driver opens
   and closes the device, tells its size, shows the cells that changed and the cursor, and gives its input with a
   timeout (bytes, which the queue decodes, and events).
   The interface is small, so drivers are easy to add.
4. **The library in xBase** (`runtime/src/rtl/*.prg`): the `GET` class and `READ` (done:
   [GET and READ](#get-and-read)); planned: `Alert`, `AChoice`, `MemoEdit`, `TBrowse` and `TBColumn`, `dbEdit`, menus:
   written over layers 1 and 2.

## Drivers

| Driver | Where | What |
|---|---|---|
| Stream | everywhere | No screen: the console's output (`?`, `QOut`) goes to standard output as the program wrote it, a stream (pipes, files, servers, tests of plain output). Screen functions keep the model and show nothing. The keys come from the standard input. |
| VT | Linux, macOS, BSD | Planned. xbase's own: the terminal in raw mode (`termios`) and the ECMA-48/xterm sequences: cursor addressing, 16 colors (`SGR`), the alternate screen, cursor shape and visibility, mouse (`SGR` mode 1006), bracketed paste; keys decoded from xterm's sequences with modifiers (Ctrl, Alt, Shift with arrows, Home, End, PgUp, PgDn, Ins, Del, F1 to F12). |
| Console | Windows | Planned. The console API: input records (`ReadConsoleInputW`: keys with their modifiers, mouse, buffer resize events) and cell output. |
| Dump | everywhere | For tests: the screen in memory, written as text when the program ends (and by `__ScreenDump()`): `screen <rows> x <cols>, cursor <row>, <col>`, each row's characters after its number and a bar (UTF-8, trailing blanks left out, a control character as its Unicode picture, `␉` for `Chr(9)`), then, after `colors`, each row whose attributes are not all `W/N` (07) as runs of attribute and count (`1F*3 07*77`). The keys come from the standard input (a test's `.in` file) and `KEYBOARD`; a form feed (Ctrl+L) in the input is no key but a snapshot: the screen written so when the program comes to it, as it asks for the next key. |
| Window | later, a library | A window of its own (Windows; X11 and Wayland), drawing the cells with a font; resizable, which reaches the program as a resize like a terminal's. |

The Stream, VT, Console and Dump drivers are (or will be) part of the runtime (they need nothing outside the C library);
the Window driver is a library in `libs/` ([architecture.md](architecture.md#libraries-written-in-xbase)), which
registers itself with the terminal layer when a program links it. The driver is chosen when the program starts: the VT
or Console driver when standard input and output are a terminal, the Stream driver otherwise (until those exist, the
Stream driver always); a Clipper-style runtime switch on the command line, which the program does not see, chooses
another (`//TERM:STREAM`, `//TERM:DUMP`; planned `//TERM:VT`, `//TERM:CONSOLE`; a name of no driver changes nothing).
Never an environment variable.

## Output on the screen

The rules are Clipper's, as the reference implementation keeps them:

- The console (`?`, `??`, `QOut`, `QQOut`) writes at the cursor as a terminal shows a stream: `Chr(13)` goes back to the
  line's start, `Chr(10)` to the next line's, `Chr(8)` one character back (both columns of a wide one) and blanks it in
  the selected color (from a line's start, to the last column of the line before; at the top left it does nothing), as
  Clipper's does (a combining mark right after it goes on no character), `Chr(7)`
  shows nothing, and any other character (control characters too) takes its cell; a line wraps once its last column is
  written, and past the bottom row the screen scrolls up.
- A device's output (`@ SAY`, `DevOut`, `DispOut`, `DispOutAt`) writes on the cursor's row only, every character in its
  cell; what lies past the right edge, or on a row outside the screen, is not shown, and the cursor moves past the text
  up to the column after the last. A value shows as `?` shows it, but a logical as `T` or `F`; an array, a codeblock,
  an object or a hash shows nothing. `DispOutAt` leaves the cursor after the text.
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
differs (the Linux console has fewer keys and no mouse), a small table chosen by `TERM` covers it; a reader of the
compiled terminfo entry can be added later if a terminal ever needs it.

## Size and resizing

- `MaxRow()` and `MaxCol()` are the model's size, which follows the device: the VT driver reads it from the terminal
  (`TIOCGWINSZ`) and learns of changes from `SIGWINCH`; the Console driver from the console's resize events; a
  window from its own.
- On a resize the model keeps the cells that still fit (from the top left), fills the new ones with blanks in the
  standard color, keeps the cursor inside, redraws the whole screen, and puts a resize event in the queue: `Inkey()`
  returns `K_RESIZE` (in `inkey.ch`, so no directive of the program's defines it; 1101, the number programs that
  handle resizes already use), which comes with
  the keys (`INKEY_KEYBOARD`, the mask at the start), so a program waiting with `Inkey( 0 )` learns of it; a wait
  state (`WAIT`, `ACCEPT`) passes over it. A program redraws itself from `MaxRow()` and `MaxCol()`, as in the example
  of a program that adapts to any size of at least 80 by 24. The drivers that have a size of their own (VT, Console,
  Window), which put it in the queue, are planned.
- `SetMode( nRows, nCols )` asks the device for a size; terminals that cannot change it say so (`.F.`).

## Characters, colors and codepages

- `DispOut` and the other output functions read their strings as `SET CODEPAGE` says, so `"ação"` shows as four
  characters in UTF-8; the frames of `box.ch` are UTF-8 strings ([Frames and saved screens](#frames-and-saved-screens)).
- Wide characters (CJK, emoji) take two cells, as the terminal shows them; a width table generated from the Unicode
  data, as the codepage data is, tells which.
- Colors are Clipper's: `N B G BG R RB GR W`, `+` bright foreground, `*` bright background (with `SetBlink( .F. )`, as
  on VGA) or blinking, `U` underline, `I` inverse, `X` blank, and numbers; `SetColor()` returns and takes Clipper's
  color strings (see [Colors](#colors)).

## Colors

`SetColor( [cColors] )` returns the five pairs (standard, enhanced, border, background, unselected; by default
`W/N,N/W,N/N,N/N,N/W`) and sets those the string gives, in order, as the reference reads them (`term/color.c`):

- A pair is read in order over one attribute, a side at a time, the foreground first; letters in any case: `B`, `G`
  and `R` add their bits to the side (blue 1, green 2, red 4), `W` makes it white, `N` black; `U` makes it blue,
  written `U` again; a number gives the side its low three bits, and its 8 a bright foreground or a blinking
  background; `X` makes both sides black; `I` makes the pair `N/W` and goes on in the background; `/` goes on in the
  background, and once there it makes the background's colors the foreground's and goes on in a black background; `+`
  brightens the foreground and `*` makes the background blink, wherever they are; blanks and other characters count
  for nothing, and a pair of nothing else keeps the one there was. `SetColor()` writes each pair back its own way
  (`RB` as `BR`, `I` and numbers as the colors they give).
- An empty pair (`,G/R`) keeps the one there was; the unselected pair follows an enhanced one given without it; an
  empty string gives the defaults. Pairs after the fifth count for nothing (Clipper's five; the reference keeps more),
  and a side written `U` and then another letter is written as its color (the reference keeps writing `U`).
- `ColorSelect( n )` (0 to 4) picks the pair the output writes in, the console's too, and that `Scroll`, `@ ... CLEAR`,
  `CLS` and the console's scrolling blank with; `SetColor( cColors )` picks the standard pair again. The `COLOR` clause
  of `@ SAY`, and the color argument of `DevOut`, `DispOut` and `DispOutAt`, write as if the colors were set to the
  string for the output and set back after it: in its first pair (the standard one when it gives none, the default when
  the string is empty), the standard pair selected after it. `SET COLOR TO <spec>` and `SET COLOUR TO` take the text as
  written (a `&` macro in it substituted when the program runs); `SET COLOR TO` alone gives the defaults.
- `SetBlink( [lBlink] )` tells (and sets) whether `*` blinks or brightens the background: the attribute stays the
  same (a terminal driver, planned, shows it so). `IsColor()` is `.T.`.

## Frames and saved screens

- `DispBox( nTop, nLeft, nBottom, nRight, [cnFrame], [cColor] )` draws a frame on the part of the rectangle within the
  screen, its corners in any order (one that is no number: no frame): `cnFrame` is a string of its characters (top
  left, top, top right, right, bottom right, bottom, bottom left, left, then one that fills the inside), read in the
  codepage up to a `Chr(0)` (under UTF-8, a string that is not UTF-8 in CP437, as Clipper's frames are written in
  bytes), marks of no width left out, a missing character the one before it (the inside only filled by a ninth), an
  empty string blanking the whole box; the number 2 is the double frame and any other (or none) the single one. A
  frame of one row is its top character, of one column its right one. The cursor stays at the frame's first given
  corner plus one row and one column. `@ ... BOX`, `@ ... TO` and `@ ... TO ... DOUBLE` draw with it; `box.ch` names
  the four frames of Clipper's (`B_SINGLE`, `B_DOUBLE`, `B_SINGLE_DOUBLE`, `B_DOUBLE_SINGLE`) in UTF-8, the default
  codepage (under another, `DispBox` with 1 and 2 draws the single and the double frames).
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
  sets it (any other number: normal); `SET CURSOR ON|OFF` sets normal or none.
- `DevOutPict( xValue, cPicture, [cColor] )` shows `Transform( xValue, cPicture )` as `DevOut` does; `@ ... SAY ...
  PICTURE` uses it, its `PICTURE` and `COLOR` clauses in any order.

## Keys and events

The keyboard's queue (`term/keys.c`) is the program's, as the screen is: every thread takes keys from it and puts
them in. Its codes are `inkey.ch`'s, Clipper's: a key that types a character is the character's byte in the codepage,
the others (cursor and function keys, Alt and Ctrl with letters) Clipper's numbers, the mouse's events 1001 to 1007, and
`K_RESIZE` xbase's own. The rules were checked against CA-Clipper 5.3:

- `KEYBOARD <c>` (`__Keyboard( [xKeys] )`) drops the keys waiting and puts the string's bytes first in line, as many as
  it has (`SET TYPEAHEAD` does not limit them); xbase's own, where Clipper takes strings only: a number puts that code
  (so a program can put `K_F2`), an array its strings and numbers in order. `CLEAR TYPEAHEAD` drops the keys waiting.
  A 0 is no key: a look that does not wait (`NextKey()`, `Inkey()`) drops it and sees 0, a wait passes over it.
- The device's input is read while the program asks for a key (nothing reads it in between). Its bytes are keys as a
  terminal sends them: the end of a line (a carriage return, a line feed, or both) is `K_ENTER`; in UTF-8 each byte of
  a character is a key, one after the other (`Chr()` of each gives the character back, as in Clipper's codepages); in
  a single-byte codepage a UTF-8 character is its byte there (no key when it has none), and a byte of no UTF-8
  character is itself (and so are the bytes of one the input ends inside of, or that a whole read of 50 ms leaves
  unfinished); a 0 byte is no key. Escape sequences (the cursor and function keys of a terminal) are the VT
  driver's, planned. The Stream and Dump drivers read the standard input (keys from a pipe or a file, as the tests give
  them); once it has ended, only a `KEYBOARD` (another thread's) brings keys. A program that reads the standard input
  itself (`FRead( 0, ... )`) may miss the bytes the queue read already.
- `SET TYPEAHEAD TO <n>` (`Set( _SET_TYPEAHEAD )`): the size of the device's buffer, 50 at the start: 0, or 50 to
  4096 (a number below 50 brought up to it, one above 4096 down, as Clipper keeps them); setting it drops the keys
  waiting. With 0 a byte is read only when a key is asked for. The device's bytes past the buffer wait in the system's
  (an event that finds it full, a resize, a mouse's, is lost).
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
- The wait states (`WAIT`, `ACCEPT`, `INPUT`, and `READ` through `GetApplyKey()`; planned: `MemoEdit`, `AChoice`,
  `dbEdit`, `MENU TO`) run the block of a key that has one: `WAIT`, `ACCEPT` and `INPUT` through `__WaitStateKey()`,
  with the name and the line of the wait state's caller (`ProcName()`, `ProcLine()`) and `ReadVar()` (the active `GET`'s
  variable, `""` outside a `READ`), and the wait goes on; `Inkey()` runs none. `SetKey( nKey, [bAction] )` returns the
  key's block before the call and sets the block or `NIL` given (another value changes nothing); `SET KEY <n> TO <proc>`
  sets a block that calls the procedure, `SET KEY <n> TO` takes it away. While the program never set F1's, F1 runs a
  function `Help()` the program has, as in Clipper. `SET FUNCTION <n> TO <c>` (1 to 10 the keys F1 to F10, 11 to 20 with
  Shift, 21 to 30 with Ctrl, 31 to 40 with Alt) sets a block that puts `<c>` in the queue as `KEYBOARD` does.
- `WAIT [<prompt>] [TO <var>]` shows a new line and the prompt (by default the language's "Press any key to
  continue...", `LANG_WAIT`), then takes a key, function keys passed over, and gives the character it types, shown
  (a UTF-8 character whole), or `Chr( 0 )` for another key. `ACCEPT [<prompt>] TO <var>` shows a new line and the
  prompt, then the text typed, each character shown, until Enter, which takes the cursor back to the line's start;
  Backspace or Left takes back the last character (in UTF-8 the whole of it, with the combining marks after it; its
  echo is one `Chr(8)`), other keys do nothing; the text has no
  limit (Clipper's is 255 characters). `INPUT [<prompt>] TO <var>` runs the text `ACCEPT` took as a macro, unless it
  is empty (`__AcceptStr()` gives it).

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
  open before, `""` for none) closes the one open and opens the file, `.txt` added to a name without an extension: made
  anew, or with `ADDITIVE` appended to (made when it is not there). `SET ALTERNATE TO` and `CLOSE ALTERNATE` close it,
  and so does the program's end. A file that cannot be made is the error `Create error` (`EG_CREATE`, 2013, with its
  path), which may be retried, and after which none is open.
- The file of a `TO FILE` clause (`LIST`, `DISPLAY`, `TYPE`, `TEXT TO FILE`: `__TextSave( cFile )`, closed by
  `__TextRestore()`), made anew, `.txt` added as above: the flow's own, so tasks and threads that list at once each
  write to their file; one opened inside another's command (a `TYPE ... TO FILE` in a function a `LIST ... TO FILE`
  calls) takes the flow's output until it closes, then the first one takes it again; one a flow leaves open closes
  when the flow ends. A file the console writes to (the alternate file, a `TO FILE` file) is not made anew, which would
  empty it: that is the `Create error` too, with the sharing violation (32). When the file cannot be made the command
  shows nothing. Clipper's `TEXT TO FILE` leaves the file empty and its `TYPE ... TO FILE` copies nothing; xbase's
  write what the console shows.
- A file takes the bytes as the program wrote them, the console's new line as the system's (`xb_platform_eol`: LF,
  CR LF on Windows), and a Ctrl-Z, the end mark of text files, when it is closed (`ADDITIVE` writes over the one that
  ends a file); `@ ... SAY` and `OutStd` never reach it. A write the file does not take is lost, as the screen's would
  be.

`TYPE <file> [TO FILE <file2>]` (`__TypeFile`) writes a new line, then the file's bytes up to its end as it is when
opened (so typing the alternate file ends) or a Ctrl-Z, to the console; a read that fails ends the text. A file that
cannot be opened is the error `Open error` (`EG_OPEN`, 2011), which may be retried; a `<file2>` that is the file typed
is the `Create error` with the sharing violation (32), which would empty it. `TEXT TO FILE <file>` writes its lines to
the console and to the file. `LIST` and `DISPLAY`: [rdd.md](rdd.md#list-and-display).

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
  standard one and it bright): the first pair shows it outside the READ, the second with the focus; with
  `SET INTENSITY OFF` the standard pair shows both.
- The scoreboard, with `SET SCOREBOARD ON`, on the first row: `Ins` at column 60 while READ is in insert mode (blanks
  there when a READ starts, as Clipper writes them), and from column 64 until the next key the message of a date that is
  no date or of a value out of `RANGE` (the language's texts). Clipper's leaves parts of its messages on the screen;
  xbase's clears them.
- `READ`'s state (the active Get, `ReadKill()`, `Updated()`, ...) is the program's, as Clipper's is: one `READ` runs
  at a time in a program (an inner one, in a `SET KEY` block, a `WHEN` or a `VALID`, keeps the outer one's aside), and
  the `PUBLIC GetList` is the program's too; threads that edit at once each declare a `LOCAL GetList` and take turns.
- After `READ` the cursor stands at the start of the screen's last row but one, as Clipper leaves it. `ReadVar()` is the
  active Get's name in upper case with its subscripts (`AARR[2][1]`), `GetActive()` the active Get; `ReadKill()`,
  `ReadUpdated()`, `ReadExit()` (`Set( _SET_EXIT )`) and `ReadInsert()` (`Set( _SET_INSERT )`) as Clipper's.
- Planned: the GUI GETs (`CHECKBOX`, `LISTBOX`, `PUSHBUTTON`, `RADIOGROUP`, `TBROWSE`) and `CAPTION`, `READ`'s `MENU`
  and `MSG` clauses and the messages they show, the quick Home and End (pressed twice in a row).

## Restoring the terminal

The VT driver puts the terminal back as it found it (mode, alternate screen, cursor, mouse reporting) when the program
ends in any way (`QUIT`, an unrecoverable error, a fatal error, a signal that ends it), and around `Ctrl+Z`
(`SIGTSTP`/`SIGCONT`) and `RUN` of an external command.

## Tests

- The Dump driver checks the model: what `@ SAY`, `Scroll`, `DispBox`, `SaveScreen`/`RestScreen`, colors and `?` leave
  on the screen, with keys from `KEYBOARD`.
- The VT driver is checked through a pseudo-terminal: a test harness (C, part of the tests) runs a program in a pty,
  types keys as a terminal sends them, changes the pty's size (which sends `SIGWINCH`), and replays the program's
  output in a small terminal emulator of its own to compare the screen it shows. The Console driver gets the same
  through ConPTY on Windows.

## Order of the work

1. Done: the model, the Stream and Dump drivers, and the screen functions and commands (`@ SAY` with `PICTURE` and
   `COLOR`, `@ CLEAR`, `CLS`, `@ BOX`, `@ TO`, `SAVE SCREEN`, `RESTORE SCREEN`, `SET COLOR`, `SET CURSOR`, `?` on the
   screen), the colors, `box.ch` and `setcurs.ch`.
2. Done: the keyboard's queue, `Inkey`, `NextKey`, `LastKey`, `KEYBOARD`, `SetKey`, `SET KEY`, `SET FUNCTION`,
   `SET TYPEAHEAD`, `SET EVENTMASK`, `WAIT`, `ACCEPT`, `INPUT`, `inkey.ch` and `K_RESIZE`; the console's destinations
   (`SET CONSOLE`, `SET ALTERNATE`, `TO FILE`), `LIST`, `DISPLAY`, `TYPE` and `TEXT TO FILE`. Planned, at a time the
   owner chooses: the printer (`SET PRINTER`, `SET DEVICE TO PRINTER`, `SET MARGIN`, `EJECT`, `PRow`, `PCol`,
   `SetPRC`, `IsPrinter`, the `TO PRINTER` clauses), whose destination where no printer device exists is to be
   decided.
3. The VT driver and its pty tests, with the terminal's escape sequences as keys, the mouse and its functions, and
   resizes.
4. The Console driver.
5. Done: `GET`/`READ` ([GET and READ](#get-and-read)). Planned: `Alert`, `AChoice`, `MemoEdit`, `TBrowse`, `dbEdit`,
   menus, in xBase.
6. The Window driver and the native GUI as libraries (the libraries' mechanism is done: [projects.md](projects.md)).

## Settings without a Clipper form

What Clipper has no form for is a function of xbase's own, the program's (one for every thread), returning the
setting before the call, with a `SET` command over it in `std.ch`: `WindowTitle( [cTitle] )` the title of the window
or the terminal (`""` at the start; `SET WINDOW TITLE TO <c>`), `WindowResizable( [lOn] )` whether the user may change
its size (`.F.` at the start; `SET WINDOW RESIZABLE ON | OFF | (<x>)`). A driver that has no such thing keeps the
value and does nothing with it, as the Stream and Dump drivers do (the VT driver, planned, sends the title as the xterm
title sequence). Planned: `WindowFont( [cName], [nSize] )`, for the Window driver.

## The native GUI (later)

A framework of native windows, dialogs and controls for xBase programs (event-driven, not a grid of cells) is a separate
subsystem, with its own design document before any code: one small C interface implemented natively on each platform
(Win32 on Windows, Cocoa on macOS, GTK 4 on Linux), and xBase classes and commands over it, all libraries in `libs/`. It
shares this layer's event queue model and its rule that the operating system is reached only through a backend.

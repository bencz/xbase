// TerminalDriver: the base class of a terminal driver written in xBase (docs/terminal.md#drivers-written-in-xbase). A
// library's class inherits it, overrides the methods its device needs, and registers an object of it by name from an
// INIT procedure (oDriver:Register( [lDefault], [lKeep] )), before the terminal opens; the runtime then sends the
// object a message for each of the driver's functions, from the thread that needs it, outside every lock. The
// defaults are a driver with no device: it opens, shows nothing, gives no input, and takes any size.

CLASS TerminalDriver
   EXPORTED:
   VAR cName INIT ""
   METHOD New( cName ) CONSTRUCTOR
   METHOD Name()
   METHOD Register( lDefault, lKeep )
   METHOD Frame()
   METHOD Changes( lWhole, aFrame )
   METHOD WholeScreen()
   METHOD PostKey( nKey, nKind )
   METHOD PostMouse( nAction, nButton, nRow, nCol )
   METHOD Resized( nRows, nCols )
   METHOD Open()
   METHOD Size()
   METHOD Show( lForce )
   METHOD Input( nMilliseconds )
   METHOD Keyboard()
   METHOD Mouse()
   METHOD Lines()
   METHOD Erase()
   METHOD Title( cTitle )
   METHOD SetSize( nRows, nCols )
   METHOD Resizable( lOn )
   METHOD Suspend( lSuspended )
   METHOD Snapshots()
   METHOD Snapshot()
   METHOD MainThread()
   METHOD MainLoop()
   METHOD End()
ENDCLASS

METHOD New( cName ) CLASS TerminalDriver
   ::cName := IIf( ValType( cName ) $ "CM", cName, "" )
RETURN Self

// The name //TERM: chooses the driver by (letter case aside); one the runtime's has replaces that driver.
METHOD Name() CLASS TerminalDriver
RETURN ::cName

// Registers the driver for the program, the one used unless //TERM: names another when lDefault is .T.; with lKeep
// unless another's driver has the name already (the default library's drivers give way so); whether it was (a driver
// with no name is not). It must come before the terminal opens: from a library's INIT procedure.
METHOD Register( lDefault, lKeep ) CLASS TerminalDriver
RETURN __TermRegister( Self, ::Name(), lDefault == .T., lKeep == .T. )

// The screen's frame (terminal.ch's TERM_FRAME_*): its size, the cursor and its shape, SetBlink(), DispCount(),
// whether the program wrote on it other than through the console, the counts of its changes and of its scrolls.
METHOD Frame() CLASS TerminalDriver
RETURN __TermFrame()

// The rows of the screen that changed since the last call (lWhole: every row), for Show(): an array of { nRow,
// aChars, cAttrs }, aChars a cell's character (with the mark after it, in UTF-8 whatever SET CODEPAGE says) for each
// column ("" for the second half of a wide character), cAttrs a color attribute's byte for each column; none while
// the driver in use is not written in xBase. aFrame, an array, gets the frame the rows were read with (Frame()).
METHOD Changes( lWhole, aFrame ) CLASS TerminalDriver
RETURN __ScreenChanged( lWhole == .T., aFrame )

// A driver that started with the line output (Lines()) took the whole screen: the console's text no longer goes to
// the terminal as a stream, the standard output's goes on the screen. Whether it is the driver in use (another's
// word changes nothing).
METHOD WholeScreen() CLASS TerminalDriver
RETURN __TermWholeScreen( Self )

// A device's events that come as such (a window's), from any thread: a key's or another event's Inkey() code
// (K_WINDOW_CLOSE when the user closes the window), a mouse's report (terminal.ch's TERM_MOUSE_* action and button,
// at a cell), a new size of the device (the screen takes it, and a K_RESIZE comes); whether they were such, from the
// driver in use.
METHOD PostKey( nKey, nKind ) CLASS TerminalDriver
RETURN __TermPostKey( Self, nKey, nKind )

METHOD PostMouse( nAction, nButton, nRow, nCol ) CLASS TerminalDriver
RETURN __TermPostMouse( Self, nAction, nButton, nRow, nCol )

METHOD Resized( nRows, nCols ) CLASS TerminalDriver
RETURN __TermResized( Self, nRows, nCols )

// Whether the device could be had (.F.: the program uses the Stream driver).
METHOD Open() CLASS TerminalDriver
RETURN .T.

// The device's size when it opens, { nRows, nCols }, which the screen takes (NIL: the screen keeps its own).
METHOD Size() CLASS TerminalDriver
RETURN NIL

// Shows the screen's changes (Changes()); the runtime sends it after each change while nothing holds the updates
// (DispBegin()), and at DispEnd() for what was held, one thread at a time (Input() may run on another meanwhile); a
// change Show() itself makes shows at the next one. lForce: also while updates are held (the standard output's text
// put on the screen).
METHOD Show( lForce ) CLASS TerminalDriver
RETURN NIL

// The device's bytes for the keys, as a terminal sends them (Keyboard()) or as a stream gives them, waiting up to
// nMilliseconds (0: not at all): "" when none came, NIL when the device gives none (its input has ended, or its events
// come through PostKey() and PostMouse()). A key asked for in it (Inkey()) comes from the queue alone, without a wait;
// Show() may run on another thread meanwhile.
METHOD Input( nMilliseconds ) CLASS TerminalDriver
RETURN NIL

// Whether Input()'s bytes are a terminal's keys (Escape and a key Alt with it; Erase() is Backspace).
METHOD Keyboard() CLASS TerminalDriver
RETURN .F.

// Whether the device has a mouse (MPresent()).
METHOD Mouse() CLASS TerminalDriver
RETURN .F.

// Whether the driver starts with the line output: the console's text and the standard output's go to the terminal as
// a stream, until it takes the whole screen (WholeScreen()).
METHOD Lines() CLASS TerminalDriver
RETURN .F.

// The byte Backspace sends (DEL, 127).
METHOD Erase() CLASS TerminalDriver
RETURN 127

// Shows WindowTitle()'s title (UTF-8, no control character).
METHOD Title( cTitle ) CLASS TerminalDriver
RETURN NIL

// SetMode(): whether the device takes the size (the screen then has it).
METHOD SetSize( nRows, nCols ) CLASS TerminalDriver
RETURN .T.

// WindowResizable(): whether the user may change the device's size (.F. until it is sent .T.).
METHOD Resizable( lOn ) CLASS TerminalDriver
RETURN NIL

// RUN: the device given back while another program runs (.T.), and taken again (.F.).
METHOD Suspend( lSuspended ) CLASS TerminalDriver
RETURN NIL

// Whether a form feed in Input()'s bytes is no key but a snapshot: Snapshot() is sent when the program comes to it
// (the Dump driver's, for tests).
METHOD Snapshots() CLASS TerminalDriver
RETURN .F.

METHOD Snapshot() CLASS TerminalDriver
RETURN NIL

// Whether the driver runs MainLoop() on the process's first thread (a window system's loop, which some systems run
// there alone): from when the terminal opened, while the program runs on its own thread, until End() makes it return.
METHOD MainThread() CLASS TerminalDriver
RETURN .F.

METHOD MainLoop() CLASS TerminalDriver
RETURN NIL

// The program ends.
METHOD End() CLASS TerminalDriver
RETURN NIL

// TerminalDevice: the terminal the program runs in (both its standard input and output), for a terminal driver
// written in xBase (docs/terminal.md#drivers-written-in-xbase). One for the program; its methods are the platform's.

CLASS TerminalDevice
   EXPORTED:
   METHOD Open()
   METHOD Close()
   METHOD Mode( nMode, cEnter, cStop, cEnd )
   METHOD Size()
   METHOD Erase()
   METHOD ErrorIsTerminal()
   METHOD Events()
   METHOD Read( nMilliseconds )
   METHOD Write( cBytes )
ENDCLASS

// Takes the terminal: whether it could (both the standard input and output are a terminal the platform can use, the
// program in its foreground). Until Close(), a signal that ends the program puts it back as it was found, a stop
// (Ctrl+Z) puts it back while the program is stopped and takes it again, and Events() tells of a new size.
METHOD Open() CLASS TerminalDevice
RETURN __TtyOpen()

METHOD Close() CLASS TerminalDevice
RETURN __TtyClose()

// The input's mode (terminal.ch's TERM_TTY_*), and the bytes written when the program continues after a stop
// (cEnter), when it stops (cStop) and when a signal ends it (cEnd); NIL: none.
METHOD Mode( nMode, cEnter, cStop, cEnd ) CLASS TerminalDevice
RETURN __TtyMode( nMode, cEnter, cStop, cEnd )

// Its size, { nRows, nCols }, NIL when it tells none.
METHOD Size() CLASS TerminalDevice
RETURN __TtySize()

// The byte its Backspace sends.
METHOD Erase() CLASS TerminalDevice
RETURN __TtyErase()

// Whether the standard error is the terminal too.
METHOD ErrorIsTerminal() CLASS TerminalDevice
RETURN __TtyErrorIsTerminal()

// What happened since the last call (terminal.ch's TERM_TTY_RESIZED, TERM_TTY_CONTINUED: bits); each wakes Read().
METHOD Events() CLASS TerminalDevice
RETURN __TtyEvents()

// Its bytes once some are there, waiting up to nMilliseconds (0: not at all): "" when none came, NIL when the input
// has ended.
METHOD Read( nMilliseconds ) CLASS TerminalDevice
RETURN __TtyRead( nMilliseconds )

// Writes cBytes to it at once, whole.
METHOD Write( cBytes ) CLASS TerminalDevice
RETURN __TtyWrite( cBytes )

// ConsoleDevice: the Windows console, for a terminal driver written in xBase (the gt library's Console driver); on
// other platforms Open() fails. The screen's rows and columns are counted from home: the console's cell where the
// window's top left was at the last Home() (Open()'s), whatever the window shows of the console since.
CLASS ConsoleDevice
   EXPORTED:
   METHOD Open()
   METHOD Close()
   METHOD Raw()
   METHOD Suspend()
   METHOD Resume()
   METHOD Home()
   METHOD Size()
   METHOD Resize( nRows, nCols )
   METHOD Read( nMilliseconds )
   METHOD Cells( nRow, nCol, aCells, cAttrs )
   METHOD Cursor( nRow, nCol, nSize )
   METHOD Title( cTitle )
   METHOD Text( cText )
ENDCLASS

// Takes the console: whether it could (the standard input and output both the console). Its input then reports keys,
// the mouse and the size of its buffer, Ctrl+C still the system's (until Raw()), and its output reads UTF-8 and
// xterm's sequences (where the console has them); Close() and the program's end in any way give its modes, codepage,
// cursor and title back as they were found.
METHOD Open() CLASS ConsoleDevice
RETURN __ConsoleOpen()

METHOD Close() CLASS ConsoleDevice
RETURN __ConsoleClose()

// Ctrl+C a key like the others.
METHOD Raw() CLASS ConsoleDevice
RETURN __ConsoleRaw()

// The console given back as it was found while RUN's command runs (Read() then finds nothing), taken again as the
// program had it (its modes, its title).
METHOD Suspend() CLASS ConsoleDevice
RETURN __ConsoleSuspend()

METHOD Resume() CLASS ConsoleDevice
RETURN __ConsoleResume()

// The screen's cells counted from the window's top left as it is now.
METHOD Home() CLASS ConsoleDevice
RETURN __ConsoleHome()

// The window's size, { nRows, nCols }, NIL without a console.
METHOD Size() CLASS ConsoleDevice
RETURN __ConsoleSize()

// The window (and its buffer when smaller) made that size: whether it is now (else nothing changed).
METHOD Resize( nRows, nCols ) CLASS ConsoleDevice
RETURN __ConsoleResize( nRows, nCols )

// Its input events once some are there, waiting up to nMilliseconds (0: not at all): each an array of terminal.ch's
// TERM_EVENT_* elements, by kind (TERM_CONSOLE_*), the mouse's cell counted from home; { } when none came (or the
// console is given back), NIL when the console fails.
METHOD Read( nMilliseconds ) CLASS ConsoleDevice
RETURN __ConsoleRead( nMilliseconds )

// Cells of row nRow from column nCol: each element of aCells a cell's text ("" the second half of the wide character
// before it), each byte of cAttrs its color attribute (Clipper's and the console's alike).
METHOD Cells( nRow, nCol, aCells, cAttrs ) CLASS ConsoleDevice
RETURN __ConsoleCells( nRow, nCol, aCells, cAttrs )

// The cursor at a cell, its size a percent of the cell (0: hidden).
METHOD Cursor( nRow, nCol, nSize ) CLASS ConsoleDevice
RETURN __ConsoleCursor( nRow, nCol, nSize )

// The window's title.
METHOD Title( cTitle ) CLASS ConsoleDevice
RETURN __ConsoleTitle( cTitle )

// Text written at the console's cursor as a stream's (new lines scroll it), whole.
METHOD Text( cText ) CLASS ConsoleDevice
RETURN __ConsoleText( cText )

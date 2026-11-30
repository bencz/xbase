// TerminalDriver: the base class of a terminal driver written in xBase (docs/terminal.md#drivers-written-in-xbase). A
// library's class inherits it, overrides the methods its device needs, and registers an object of it by name from an
// INIT procedure (oDriver:Register( [lDefault] )), before the terminal opens; the runtime then sends the object a
// message for each of the driver's functions, from the thread that needs it, outside every lock. The defaults are a
// driver with no device: it opens, shows nothing, gives no input, and takes any size.

CLASS TerminalDriver
   EXPORTED:
   VAR cName INIT ""
   METHOD New( cName ) CONSTRUCTOR
   METHOD Name()
   METHOD Register( lDefault )
   METHOD Changes( lWhole )
   METHOD Open()
   METHOD Show()
   METHOD Input( nMilliseconds )
   METHOD Keyboard()
   METHOD Mouse()
   METHOD Erase()
   METHOD Title( cTitle )
   METHOD SetSize( nRows, nCols )
   METHOD Suspend( lSuspended )
   METHOD End()
ENDCLASS

METHOD New( cName ) CLASS TerminalDriver
   ::cName := IIf( ValType( cName ) == "C", cName, "" )
RETURN Self

// The name //TERM: chooses the driver by (letter case aside); one the runtime's has replaces that driver.
METHOD Name() CLASS TerminalDriver
RETURN ::cName

// Registers the driver for the program, the one used unless //TERM: names another when lDefault is .T.; whether it was
// (a driver with no name is not). It must come before the terminal opens: from a library's INIT procedure.
METHOD Register( lDefault ) CLASS TerminalDriver
RETURN __TermRegister( Self, ::Name(), lDefault == .T. )

// The rows of the screen that changed since the last call (lWhole: every row), for Show(): an array of { nRow,
// aChars, cAttrs }, aChars a cell's character (with the mark after it, in UTF-8 whatever SET CODEPAGE says) for each
// column ("" for the second half of a wide character), cAttrs a color attribute's byte for each column; none while
// the driver in use is not written in xBase. MaxRow(), MaxCol(), Row(), Col(), SetCursor(),
// SetBlink() and DispCount() tell the rest.
METHOD Changes( lWhole ) CLASS TerminalDriver
RETURN __ScreenChanged( lWhole == .T. )

// Whether the device could be had (.F.: the program uses the Stream driver).
METHOD Open() CLASS TerminalDriver
RETURN .T.

// Shows the screen's changes (Changes()); the runtime sends it after each change while nothing holds the updates
// (DispBegin()), and at DispEnd() for what was held, one thread at a time (Input() may run on another meanwhile); a
// change Show() itself makes shows at the next one.
METHOD Show() CLASS TerminalDriver
RETURN NIL

// The device's bytes for the keys, as a terminal sends them (Keyboard()) or as a stream gives them, waiting up to
// nMilliseconds (0: not at all): "" when none came, NIL when the input has ended. A key asked for in it (Inkey())
// comes from the queue alone, without a wait; Show() may run on another thread meanwhile.
METHOD Input( nMilliseconds ) CLASS TerminalDriver
RETURN NIL

// Whether Input()'s bytes are a terminal's keys (Escape and a key Alt with it; Erase() is Backspace).
METHOD Keyboard() CLASS TerminalDriver
RETURN .F.

// Whether the device has a mouse (MPresent()).
METHOD Mouse() CLASS TerminalDriver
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

// RUN: the device given back while another program runs (.T.), and taken again (.F.).
METHOD Suspend( lSuspended ) CLASS TerminalDriver
RETURN NIL

// The program ends.
METHOD End() CLASS TerminalDriver
RETURN NIL

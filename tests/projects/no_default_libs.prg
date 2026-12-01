// A program linked without gt (no_default_libs.xbprj): its drivers' classes are not there, and the runtime's Stream
// driver writes the console's text.
PROCEDURE Main()
   ? "VtDriver", Type( "VtDriver()" ), "in use", TerminalInUse()
RETURN

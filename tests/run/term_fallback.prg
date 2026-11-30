// A default driver that refuses to open (term_fallback.rt): the Stream driver is used in its place, here a driver
// written in xBase registered under its name, which is opened (its Open() sent) before it is used.
PROCEDURE Main()
   SetPos( 2, 3 )
RETURN

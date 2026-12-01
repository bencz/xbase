// ConsoleDevice where there is no Windows console (another platform, or the standard input and output not the
// console): it does not open, tells no size and reads nothing (NIL: no console to read).
PROCEDURE Main()
   LOCAL o := ConsoleDevice()

   ? o:Open(), o:Size(), o:Read( 0 ), o:Resize( 25, 80 )
   o:Cells( 0, 0, { "a" }, Chr( 7 ) )
   o:Cursor( 0, 0, 25 )
   o:Text( "nothing" )
   o:Suspend()
   o:Resume()
   o:Home()
   o:Close()
   ? "done"
RETURN

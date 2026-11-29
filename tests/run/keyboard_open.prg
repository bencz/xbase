// A QUIT from another thread ends the wait of the thread that reads the keyboard while its input stays open (the
// standard input is a pipe that ends seconds later: keyboard_open.open), and the EXIT procedure runs at once.
STATIC s_nStart

PROCEDURE Main()
   s_nStart := Seconds()
   ThreadStart( {|| Inkey( 0.3 ), __Quit() } )
   Inkey( 0 )
   OutStd( "not reached", Chr( 10 ) )
RETURN

EXIT PROCEDURE Ended()
   OutStd( "ended in time:", Seconds() - s_nStart < 2, Chr( 10 ) )
RETURN

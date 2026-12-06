// REPORT FORM and LABEL FORM on the screen, checked against CA-Clipper 5.3 screen by screen: a report written to the
// console (PLAIN: no date), one with NOCONSOLE that leaves the screen as it is, and LABEL FORM ... SAMPLE's rows and
// question on the screen, answered yes, then no, before the labels.
PROCEDURE Main()
   LOCAL h
   SET PRINTER TO fs_safe.txt
   dbCreate( "fs_t", { { "NAME", "C", 10, 0 }, { "QTY", "N", 4, 0 } } )
   USE fs_t NEW EXCLUSIVE
   AddRec( "Alice", 3 )
   AddRec( "Bob", 1 )
   AddRec( "Carol", 7 )
   h := FCreate( "fs_r.frm" )
   FWrite( h, I2Bin( 2 ) + I2Bin( 20 ) + PadR( I2Bin( 7 ) + I2Bin( 5 ) + I2Bin( 5 ) + I2Bin( 4 ) + I2Bin( 4 ), 110, ;
              Chr( 0 ) ) + PadR( I2Bin( 0 ) + I2Bin( 7 ) + I2Bin( 12 ) + I2Bin( 17 ) + I2Bin( 21 ), 110, Chr( 0 ) ) + ;
              PadR( "Screen" + Chr( 0 ) + "NAME" + Chr( 0 ) + "Name" + Chr( 0 ) + "QTY" + Chr( 0 ) + "Qty" + Chr( 0 ), ;
                    1440, Chr( 0 ) ) + ;
              PadR( Replicate( Chr( 0 ), 12 ) + I2Bin( 10 ) + Replicate( Chr( 0 ), 3 ) + "N" + I2Bin( 0 ) + ;
                    I2Bin( 1 ) + I2Bin( 2 ) + I2Bin( 5 ) + Replicate( Chr( 0 ), 3 ) + "Y" + I2Bin( 0 ) + I2Bin( 3 ) + ;
                    I2Bin( 4 ), 300, Chr( 0 ) ) + ;
              I2Bin( 0 ) + Replicate( I2Bin( 65535 ), 4 ) + I2Bin( 40 ) + I2Bin( 58 ) + I2Bin( 2 ) + I2Bin( 0 ) + ;
              I2Bin( 2 ) + "NNN" + Chr( 0 ) + I2Bin( 2 ) )
   FClose( h )
   h := FCreate( "fs_l.lbl" )
   FWrite( h, Chr( 2 ) + Space( 60 ) + I2Bin( 2 ) + I2Bin( 8 ) + I2Bin( 1 ) + I2Bin( 1 ) + I2Bin( 2 ) + I2Bin( 2 ) + ;
              PadR( "NAME", 60 ) + PadR( "QTY", 60 ) + Space( 14 * 60 ) + Chr( 2 ) )
   FClose( h )
   CLS
   @ 0, 0 SAY "top line"
   SetPos( 2, 0 )
   REPORT FORM fs_r PLAIN
   QOut( "after report" )
   Inkey( 0 )
   CLS
   @ 0, 0 SAY "top line"
   REPORT FORM fs_r NOCONSOLE TO FILE fs_out
   QQOut( "noconsole done" )
   Inkey( 0 )
   CLS
   @ 0, 0 SAY "top line"
   SetPos( 2, 0 )
   GO TOP
   LABEL FORM fs_l SAMPLE
   QOut( "labels done" )
   Inkey( 0 )
   CLOSE ALL
   SET PRINTER TO
   FErase( "fs_t.dbf" )
   FErase( "fs_r.frm" )
   FErase( "fs_l.lbl" )
   FErase( "fs_out.prn" )
   FErase( "fs_safe.txt" )
RETURN

STATIC PROCEDURE AddRec( cName, nQty )
   APPEND BLANK
   REPLACE NAME WITH cName, QTY WITH nQty
RETURN

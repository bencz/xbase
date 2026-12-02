// The printer's limits, xbase's rules (docs/terminal.md#the-printer): a row or column below 0 is 0 (Clipper's wrap to
// 65535 and print 65534 new lines), the head, the margin and SetPRC() stop at 65535; a SET PRINTER TO whose file cannot
// be made is Create error 2014 (as Clipper's) and leaves no printer, never the default one in its place (nothing is
// printed after it here). The printer is a file; the files start with "printer_limits" and are deleted at the end.
PROCEDURE Main()
   LOCAL oError
   SET PRINTER TO printer_limits
   SET DEVICE TO PRINTER
   @ 1, 0 SAY "a"
   DevPos( -1, 0 )
   DevPos( -1, 0 )
   DevOut( "b" )
   DevPos( 2, -3 )
   DevOut( "c" )
   SET DEVICE TO SCREEN
   ? "neg", PRow(), PCol()
   SetPRC( 10 ^ 30, 70000 )
   ? "setprc", PRow(), PCol()
   SetPRC( -1, 5 )
   ? "setprc neg", PRow(), PCol()
   SET MARGIN TO 10 ^ 12
   ? "margin", Set( 25 )
   SET MARGIN TO
   SetPRC( 0, 65530 )
   SET DEVICE TO PRINTER
   DevOut( "0123456789" )
   SET DEVICE TO SCREEN
   ? "col", PCol()
   SET PRINTER TO
   ? StrTran( StrTran( StrTran( MemoRead( "printer_limits.prn" ), Chr( 13 ), "<CR>" ), Chr( 10 ), "<LF>" ), Chr( 12 ), ;
              "<FF>" ) == "<CR><LF>a<FF><CR>b<CR><LF><CR><LF>c0123456789"
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      SET PRINTER TO printer_limits_none/x
   RECOVER USING oError
      ? oError:genCode, oError:subCode, oError:description, oError:filename
   END SEQUENCE
   ? "[" + Set( 24 ) + "]"
   SET PRINTER TO
   FErase( "printer_limits.prn" )
RETURN

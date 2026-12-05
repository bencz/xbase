// The DOS file and directory functions and commands, checked against Clipper 5.3: MakeDir(), DirRemove() and the DOS
// codes they give, DosError() (the osCode of the last error raised, 16 bits), FSetDevMod() on a file, the drives
// (none but on Windows: docs/runtime.md#files), NetName(), COPY FILE and its errors, and DIR's two listings (today's
// date shown as <today>). Deliberate differences: a table of SET DEFAULT's directory shows its records and date
// (Clipper shows 0 and no date there); xbase writes the year of a table's date as the year less 1900 (Clipper as two
// digits). Clipper's DosError( n ) does not always give the value DosError() gave just before (xbase's does): not
// tested.
// The files start with "fdo_" and are deleted at the end.
#define SEP "/"
#define NL  Chr( 10 )

PROCEDURE Main()
   LOCAL nHandle, nTries, cWhere, xResult, cToday, bError := ErrorBlock()

   OutStd( "-- MakeDir and DirRemove", NL )
   MemoWrit( "fdo_file.txt", "x" )
   OutStd( MakeDir( "fdo_d1" ), MakeDir( "fdo_d1" ), MakeDir( "fdo_file.txt" ), ;
      MakeDir( "fdo_none" + SEP + "sub" ), MakeDir( "fdo_d1" + SEP ), NL )
   MemoWrit( "fdo_d1" + SEP + "in.txt", "x" )
   OutStd( DirRemove( "fdo_d1" ), DirRemove( "fdo_file.txt" ), DirRemove( "fdo_none" ), ;
      DirRemove( "fdo_none" + SEP + "sub" ), NL )
   FErase( "fdo_d1" + SEP + "in.txt" )
   OutStd( DirRemove( "fdo_d1" ), DirRemove( "fdo_d1" ), NL )
   OutStd( MakeDir(), MakeDir( 1 ), DirRemove(), DirRemove( .T. ), NL )

   OutStd( "-- DosError", NL )
   OutStd( DosError(), NL )
   DosError( 5 )
   OutStd( DosError(), NL )
   FOpen( "fdo_none.txt" )
   OutStd( FError(), NL )
   OutStd( Try( {|| dbUseArea( .T., , "fdo_none" ) } ), DosError(), NL )
   OutStd( Try( {|| Val( "1" ) + "a" } ), DosError(), NL )
   DosError( 7 )
   OutStd( DosError( "A" ), DosError( NIL ), DosError(), NL )
   OutStd( DosError( -3 ), DosError(), DosError( 70000 ), DosError(), DosError( 2.7 ), DosError(), NL )
   DosError( 0 )

   OutStd( "-- FSetDevMod", NL )
   nHandle := FCreate( "fdo_dev.txt" )
   OutStd( FSetDevMod( nHandle, 1 ), FSetDevMod( nHandle, 2 ), FSetDevMod( nHandle, 0 ), FSetDevMod( nHandle ), NL )
   FClose( nHandle )

   OutStd( "-- drives and the network", NL )
   OutStd( IsDisk( "" ), IsDisk(), IsDisk( 3 ), IsDisk( "1" ), DiskChange( "" ), DiskChange(), DiskChange( 3 ), NL )
   OutStd( Len( DiskName() ) <= 1, Empty( DiskName() ) .OR. ( IsDisk( DiskName() ) .AND. ;
      IsDisk( Lower( DiskName() ) + ":" ) .AND. DiskChange( DiskName() ) ), ValType( NetName() ), NL )

   OutStd( "-- COPY FILE", NL )
   MemoWrit( "fdo_src.txt", "hello" )
   MemoWrit( "fdo_cp.txt", "old contents" )
   OutStd( Try( {|| CopyFile( "fdo_src.txt", "fdo_cp.txt" ) } ), MemoRead( "fdo_cp.txt" ), NL )
   OutStd( Try( {|| CopyFile( "fdo_src.txt", "fdo_none" + SEP + "x.txt" ) } ), NL )
   OutStd( Try( {|| CopyFile( "fdo_none.txt", "fdo_cp.txt" ) } ), DosError(), NL )
   OutStd( Try( {|| CopyFile( "fdo_none" + SEP + "x.txt", "fdo_cp.txt" ) } ), NL )
   OutStd( Try( {|| CopyFile( "fdo_src.txt", "fdo_src.txt" ) } ), MemoRead( "fdo_src.txt" ), NL )
   OutStd( Try( {|| CopyFile( 1, "fdo_cp.txt" ) } ), Try( {|| CopyFile( "fdo_src.txt" ) } ), NL )
   nTries := 0
   ErrorBlock( {|| cWhere := ProcName( 1 ), ++nTries < 3 } )
   COPY FILE fdo_none.txt TO fdo_cp.txt
   OutStd( nTries, cWhere, NL )
   ErrorBlock( {|| .F. } )
   xResult := CopyFile( "fdo_none.txt", "fdo_cp.txt" )
   ErrorBlock( bError )
   OutStd( xResult, NL )

   OutStd( "-- DIR", NL )
   dbCreate( "fdo_tab", { { "F", "C", 5, 0 } } )
   USE fdo_tab
   APPEND BLANK
   APPEND BLANK
   USE
   MakeDir( "fdo_d2" )
   COPY FILE fdo_tab.dbf TO ( "fdo_d2" + SEP + "fdo_tab.dbf" )
   MakeDir( "fdo_d3" )
   MemoWrit( "fdo_d3" + SEP + "fdo_x", Replicate( "x", 1234 ) )
   MemoWrit( "fdo_d3" + SEP + "fdo_y.a", "abc" )
   SET CENTURY ON
   cToday := DToC( Date() )
   SET CENTURY OFF
   SET ALTERNATE TO fdo_dir
   SET ALTERNATE ON
   SET CONSOLE OFF
   DIR
   FErase( "fdo_tab.dbf" )
   MemoWrit( "fdo_s.dbf", "hello" )
   DIR
   FErase( "fdo_s.dbf" )
   MemoWrit( "fdo_f.dbf", Chr( 3 ) + Chr( 99 ) + Chr( 12 ) + Chr( 31 ) + L2Bin( 7 ) + Space( 24 ) )
   DIR
   FErase( "fdo_f.dbf" )
   DIR
   SET DEFAULT TO fdo_d2
   DIR
   DIR *.dbf
   SET DEFAULT TO
   DIR ( "fdo_d3" + SEP + "fdo_x" )
   DIR ( "fdo_d3" + SEP + "*.a" )
   DIR fdo_none*.*
   SET CENTURY ON
   DIR ( "fdo_d3" + SEP + "fdo_x" )
   SET CENTURY OFF
   SET CONSOLE ON
   SET ALTERNATE OFF
   SET ALTERNATE TO
   OutStd( StrTran( StrTran( StrTran( Lower( MemoRead( "fdo_dir.txt" ) ), Chr( 13 ), "" ), cToday, "<today>" ), ;
      DToC( Date() ), "<today>" ) )
   OutStd( NL )

   Cleanup()
RETURN

STATIC PROCEDURE Cleanup()
   LOCAL aDirs := { "fdo_d2" + SEP, "fdo_d3" + SEP, "" }, aFiles, i, j
   FOR i := 1 TO Len( aDirs )
      aFiles := Directory( aDirs[ i ] + "fdo_*.*" )
      FOR j := 1 TO Len( aFiles )
         FErase( aDirs[ i ] + aFiles[ j ][ 1 ] )
      NEXT
   NEXT
   DirRemove( "fdo_d2" )
   DirRemove( "fdo_d3" )
RETURN

STATIC FUNCTION CopyFile( cFrom, cTo )
RETURN __CopyFile( cFrom, cTo )

// The value of bBlock, or the error it raised: its codes, file name, operation, description, whether it can be
// retried or defaulted, and its arguments' count.
STATIC FUNCTION Try( bBlock )
   LOCAL xResult, oError, bOld := ErrorBlock( {| e | Break( e ) } )
   BEGIN SEQUENCE
      xResult := Eval( bBlock )
   RECOVER USING oError
      xResult := "error " + LTrim( Str( oError:genCode ) ) + " " + LTrim( Str( oError:subCode ) ) + " " + ;
         LTrim( Str( oError:osCode ) ) + " [" + Lower( StrTran( oError:filename, "\", "/" ) ) + "] [" + ;
         oError:operation + "] " + oError:description + IIF( oError:canRetry, " R", "" ) + ;
         IIF( oError:canDefault, " D", "" ) + " " + LTrim( Str( Len( IIF( ValType( oError:args ) == "A", ;
         oError:args, {} ) ) ) )
   END SEQUENCE
   ErrorBlock( bOld )
RETURN xResult

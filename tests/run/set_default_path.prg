// SET DEFAULT and SET PATH (docs/runtime.md#files), checked against Clipper 5.3: a name without a directory is made
// in SET DEFAULT's directory (tables, orders, copies, .mem, alternate and printer files, COPY FILE's target) and looked
// for there, then in SET PATH's (USE, SET INDEX, APPEND FROM, RESTORE, TYPE, COPY FILE's source, File()); the
// low-level functions, MemoRead(), MemoWrit(), Directory(), ERASE and RENAME take names as given. Names are shown in
// lower case with "/" between directories (Clipper's are upper case, with "\"). Deliberate difference: blanks around
// a directory of either setting are not part of it (Clipper ends the setting at its first blank). The files are under
// sdp_def and sdp_pth or start with "sdp_", and are deleted at the end.
#define SEP "/"
#define NL  Chr( 10 )
MEMVAR sdpvar

PROCEDURE Main()
   PUBLIC sdpvar := "none"
   Setup()

   SET DEFAULT TO sdp_def
   SET PATH TO sdp_pth
   OutStd( "settings", Set( _SET_DEFAULT ), Set( _SET_PATH ), Show( DefPath() ), NL )
   OutStd( "file", File( "sdp_ta.dbf" ), File( "sdp_tb.dbf" ), File( "sdp_tc.dbf" ), File( "sdp_xa.txt" ), ;
      File( "sdp_xc.txt" ), File( "sub" + SEP + "sdp_td.dbf" ), NL )
   OutStd( "file masks", File( "sdp_x?.txt" ), File( "sdp_xb*.txt" ), File( "sdp_xc*.txt" ), NL )
   OutStd( "cases", File( "sdp_xu.txt" ), Try( {|| dbUseArea( .T., , "SDP_TB" ), FieldGet( 1 ) } ), NL )
   CLOSE ALL
   SET DEFAULT TO SDP_DEF
   OutStd( File( "SDP_TA.DBF" ), File( "sdp_xu.txt" ), Show( DefPath() ), NL )
   SET DEFAULT TO sdp_def
   OutStd( "fopen", Opens( "sdp_xa.txt" ), Opens( "sdp_xb.txt" ), Opens( "sdp_xc.txt" ), NL )
   OutStd( "memoread", Len( MemoRead( "sdp_xa.txt" ) ), Len( MemoRead( "sdp_xb.txt" ) ), ;
      Len( MemoRead( "sdp_xc.txt" ) ), NL )
   OutStd( "directory", Len( Directory( "sdp_x*.txt" ) ), NL )
   OutStd( "use default", Try( {|| dbUseArea( .T., , "sdp_ta" ), FieldGet( 1 ) + FieldGet( 2 ) } ), NL )
   OutStd( "use path", Try( {|| dbUseArea( .T., , "sdp_tb" ), FieldGet( 1 ) } ), NL )
   OutStd( "use current", Try( {|| dbUseArea( .T., , "sdp_tc" ), FieldGet( 1 ) } ), NL )
   OutStd( "use its own", Try( {|| dbUseArea( .T., , "sub" + SEP + "sdp_td" ), FieldGet( 1 ) } ), NL )
   OutStd( "use none", Try( {|| dbUseArea( .T., , "sdp_none" ), FieldGet( 1 ) } ), NL )
   CLOSE ALL
   OutStd( "index default", Try( {|| dbUseArea( .T., , "sdp_ta" ), dbSetIndex( "sdp_ia" ), IndexKey( 1 ) } ), NL )
   OutStd( "index path", Try( {|| dbUseArea( .T., , "sdp_tb" ), dbSetIndex( "sdp_ib" ), IndexKey( 1 ) } ), NL )
   CLOSE ALL
   OutStd( "append", Try( {|| dbUseArea( .T., , "sdp_ta" ), AppendFrom( "sdp_tb" ), LastRec() } ), NL )
   CLOSE ALL
   OutStd( "restore default", Try( {|| Restore( "sdp_ma" ) } ), NL )
   OutStd( "restore path", Try( {|| Restore( "sdp_mb" ) } ), NL )
   OutStd( "restore current", Try( {|| Restore( "sdp_mc" ) } ), NL )
   OutStd( "type current", Try( {|| TypeFile( "sdp_xc.txt" ) } ), NL )
   OutStd( "copy file path", Try( {|| CopyFile( "sdp_xb.txt", "sdp_n1.txt" ) } ), NL )
   OutStd( "copy file current", Try( {|| CopyFile( "sdp_xc.txt", "sdp_n2.txt" ) } ), NL )

   OutStd( "-- made", NL )
   sdpvar := "saved"
   SAVE ALL LIKE sdpvar TO sdp_n3
   SET ALTERNATE TO sdp_n4
   SET ALTERNATE TO
   SET PRINTER TO sdp_n5
   SET PRINTER TO
   USE sdp_tb
   INDEX ON FieldGet( 1 ) TO sdp_n6
   COPY TO sdp_n7
   USE
   dbCreate( "sdp_n8", { { "F", "C", 5, 0 } } )
   FClose( FCreate( "sdp_n9.txt" ) )
   MemoWrit( "sdp_na.txt", "x" )
   SET DEFAULT TO
   SET PATH TO
   OutStd( "current", Names( "" ), NL )
   OutStd( "default", Names( "sdp_def" + SEP ), NL )
   OutStd( "path", Names( "sdp_pth" + SEP ), NL )

   OutStd( "-- erase and rename", NL )
   SET DEFAULT TO sdp_def
   OutStd( FRename( "sdp_xa.txt", "sdp_xz.txt" ), FErase( "sdp_xa.txt" ), FError(), NL )
   RENAME sdp_xc.txt TO sdp_xd.txt
   OutStd( File( "sdp_xd.txt" ), Len( Directory( "sdp_xc.txt" ) ), Len( Directory( "sdp_xd.txt" ) ), NL )
   DELETE FILE sdp_xd.txt
   ERASE sdp_mc.mem
   OutStd( Len( Directory( "sdp_xd.txt" ) ), Len( Directory( "sdp_mc.mem" ) ), NL )

   OutStd( "-- the settings' texts", NL )
   SET PATH TO sdp_none, sdp_pth
   OutStd( Set( _SET_PATH ), File( "sdp_xb.txt" ), NL )
   SET PATH TO sdp_none;sdp_pth
   OutStd( Set( _SET_PATH ), File( "sdp_xb.txt" ), NL )
   Set( _SET_PATH, "sdp_none,,sdp_pth" + SEP )
   OutStd( Show( Set( _SET_PATH ) ), File( "sdp_xb.txt" ), NL )
   Set( _SET_PATH, "sdp_none;sdp_pth" )
   OutStd( Set( _SET_PATH ), File( "sdp_xb.txt" ), NL )
   Set( _SET_PATH, 5 )
   OutStd( Set( _SET_PATH ), NL )
   Set( _SET_PATH, " sdp_none ; sdp_pth " )
   OutStd( Set( _SET_PATH ), File( "sdp_xb.txt" ), NL )
   Set( _SET_DEFAULT, "sdp_def" + SEP )
   OutStd( Show( Set( _SET_DEFAULT ) ), Show( DefPath() ), File( "sdp_ta.dbf" ), NL )
   Set( _SET_DEFAULT, .T. )
   OutStd( Show( Set( _SET_DEFAULT ) ), NL )
   Set( _SET_DEFAULT, "  sdp_def  " )
   OutStd( "[" + Set( _SET_DEFAULT ) + "]", Show( DefPath() ), File( "sdp_ta.dbf" ), NL )
   SET DEFAULT TO
   SET PATH TO
   OutStd( "[" + Set( _SET_DEFAULT ) + "]", "[" + DefPath() + "]", "[" + Set( _SET_PATH ) + "]", NL )

   Cleanup()
RETURN

STATIC PROCEDURE Setup()
   MakeDir( "sdp_def" )
   MakeDir( "sdp_pth" )
   MakeDir( "sdp_def" + SEP + "sub" )
   dbCreate( "sdp_def" + SEP + "sdp_ta", { { "F", "C", 5, 0 }, { "M", "M", 10, 0 } } )
   USE ( "sdp_def" + SEP + "sdp_ta" )
   APPEND BLANK
   REPLACE FIELD->F WITH "inA", FIELD->M WITH "memoA"
   INDEX ON FIELD->F TO ( "sdp_def" + SEP + "sdp_ia" )
   USE
   dbCreate( "sdp_pth" + SEP + "sdp_tb", { { "F", "C", 5, 0 } } )
   USE ( "sdp_pth" + SEP + "sdp_tb" )
   APPEND BLANK
   REPLACE FIELD->F WITH "inB"
   INDEX ON FIELD->F TO ( "sdp_pth" + SEP + "sdp_ib" )
   USE
   dbCreate( "sdp_tc", { { "F", "C", 5, 0 } } )
   dbCreate( "sdp_def" + SEP + "sub" + SEP + "sdp_td", { { "F", "C", 5, 0 } } )
   MemoWrit( "sdp_def" + SEP + "sdp_xa.txt", "textA" )
   MemoWrit( "sdp_pth" + SEP + "sdp_xb.txt", "textB" )
   MemoWrit( "sdp_pth" + SEP + "SDP_XU.TXT", "up" )
   MemoWrit( "sdp_xc.txt", "textC" )
   sdpvar := "memA"
   SAVE ALL LIKE sdpvar TO ( "sdp_def" + SEP + "sdp_ma" )
   sdpvar := "memB"
   SAVE ALL LIKE sdpvar TO ( "sdp_pth" + SEP + "sdp_mb" )
   sdpvar := "memC"
   SAVE ALL LIKE sdpvar TO sdp_mc
   sdpvar := "none"
RETURN

STATIC PROCEDURE Cleanup()
   LOCAL aDirs := { "sdp_def" + SEP + "sub" + SEP, "sdp_def" + SEP, "sdp_pth" + SEP, "" }, aFiles, i, j
   FOR i := 1 TO Len( aDirs )
      aFiles := Directory( aDirs[ i ] + "sdp_*.*" )
      FOR j := 1 TO Len( aFiles )
         FErase( aDirs[ i ] + aFiles[ j ][ 1 ] )
      NEXT
   NEXT
   DirRemove( "sdp_def" + SEP + "sub" )
   DirRemove( "sdp_def" )
   DirRemove( "sdp_pth" )
RETURN

// A path in lower case with "/" between directories.
STATIC FUNCTION Show( cPath )
RETURN Lower( StrTran( cPath, "\", "/" ) )

STATIC FUNCTION Opens( cFile )
   LOCAL nHandle := FOpen( cFile )
   FClose( nHandle )
RETURN nHandle >= 0

// The value of bBlock, or the error it raised: its file name, osCode and subCode.
STATIC FUNCTION Try( bBlock )
   LOCAL xResult, oError, bOld := ErrorBlock( {| e | Break( e ) } )
   BEGIN SEQUENCE
      xResult := Eval( bBlock )
   RECOVER USING oError
      xResult := "error " + Show( oError:filename ) + " " + LTrim( Str( oError:osCode ) ) + " " + ;
         LTrim( Str( oError:subCode ) )
   END SEQUENCE
   ErrorBlock( bOld )
RETURN xResult

STATIC FUNCTION Restore( cFile )
   RESTORE FROM ( cFile ) ADDITIVE
RETURN sdpvar

STATIC FUNCTION AppendFrom( cFile )
   APPEND FROM ( cFile )
RETURN NIL

STATIC FUNCTION TypeFile( cFile )
   TYPE ( cFile )
RETURN "typed"

STATIC FUNCTION CopyFile( cFrom, cTo )
   COPY FILE ( cFrom ) TO ( cTo )
RETURN "copied"

// The names of the files "sdp_n*" in cDir, sorted.
STATIC FUNCTION Names( cDir )
   LOCAL aFiles := Directory( cDir + "sdp_n*.*" ), aNames := {}, cText := "", i
   FOR i := 1 TO Len( aFiles )
      AAdd( aNames, Lower( aFiles[ i ][ 1 ] ) )
   NEXT
   ASort( aNames )
   FOR i := 1 TO Len( aNames )
      cText += " " + aNames[ i ]
   NEXT
RETURN cText

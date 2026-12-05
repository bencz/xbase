// SET DEFAULT, SET PATH and SET DATE FORMAT, the settings' texts (docs/runtime.md#threads-and-synchronization), as a
// thread, a task and an ASYNC function inherit them: their values at the start, kept apart from the caller's changes
// after it and the flow's own changes kept from the caller. Each flow finds a table through the settings it inherited.
// The files are under sdf_def and sdf_pth, deleted at the end.
#include "set.ch"
#define SEP "/"

PROCEDURE Main()
   LOCAL oGo := TaskCompletionSource(), oAsync, oTask
   MakeDir( "sdf_def" )
   MakeDir( "sdf_pth" )
   dbCreate( "sdf_pth" + SEP + "sdf_t", { { "F", "C", 5, 0 } } )
   SET DEFAULT TO sdf_def
   SET PATH TO sdf_pth
   SET DATE FORMAT TO "yyyy-mm-dd"
   ? "thread:", ThreadStart( {|| Seen( "thread" ) } ):Join()
   ? "task:", TaskRun( {|| Seen( "task" ) } ):Result
   oAsync := Waits( oGo )
   oTask := TaskRun( {|| oGo:Task:Wait(), Seen( "late task" ) } )
   SET DEFAULT TO sdf_other
   SET PATH TO
   SET DATE FORMAT TO "dd/mm/yyyy"
   oGo:SetResult( .T. )
   ? "async:", oAsync:Result
   ? "task waiting:", oTask:Result
   ? "caller:", Settings(), File( "sdf_t.dbf" )
   Databases()
   SET DEFAULT TO
   SET PATH TO
   FErase( "sdf_pth" + SEP + "sdf_t.dbf" )
   DirRemove( "sdf_def" )
   DirRemove( "sdf_pth" )
RETURN

// A DbfDatabase of no directory names its tables as given: made in SET DEFAULT's directory, found there or in SET
// PATH's, its list SET DEFAULT's; one of a directory, and a name with its own, keep theirs.
STATIC PROCEDURE Databases()
   LOCAL oDb := Database():Open( "DBF", "" )
   SET DEFAULT TO sdf_def
   SET PATH TO sdf_pth
   oDb:Create( "sdf_new", { { "F", "C", 5, 0 } } )
   ? "database:", Len( Directory( "sdf_def" + SEP + "sdf_new.dbf" ) ), oDb:Exists( "sdf_new" ), oDb:Exists( "sdf_t" ), ;
      oDb:Table( "sdf_t" ):Count(), Len( oDb:Tables() ), oDb:Tables()[ 1 ]
   ? "own directory:", Database():Open( "DBF", "sdf_pth" ):Exists( "sdf_t" ), ;
      oDb:Exists( "sdf_pth" + SEP + "sdf_t" ), oDb:Exists( "sdf_def" + SEP + "sdf_t" )
   ? "dropped:", oDb:Drop( "sdf_new" ), Len( Directory( "sdf_def" + SEP + "sdf_new.dbf" ) )
RETURN

ASYNC FUNCTION Waits( oGo )
   AWAIT oGo:Task
RETURN Seen( "async" )

// The settings the flow sees and whether it finds the table, then its own changes (which its caller never sees).
STATIC FUNCTION Seen( cWho )
   LOCAL cSeen := Settings() + " " + IIF( File( "sdf_t.dbf" ), "found", "not found" )
   SET DEFAULT TO ( cWho )
   SET PATH TO ( cWho )
   SET DATE FORMAT TO "mm.dd.yyyy"
RETURN cSeen

STATIC FUNCTION Settings()
RETURN StrTran( DefPath(), "\", "/" ) + " " + Set( _SET_PATH ) + " " + Set( _SET_DATEFORMAT )

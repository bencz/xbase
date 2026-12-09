// The reference's SET FILECASE, SET DIRCASE and SET DIRSEPARATOR (docs/runtime.md#files): Set() gives their numbers
// (0 MIXED, 1 LOWER, 2 UPPER) and the separator, takes the names in any case or the numbers, and another value is
// BASE/2020. Names given to the low-level functions, Directory(), MakeDir(), File(), MemoRead() and to the tables and
// files SET DEFAULT places take the case set for their last part (its extension too, one added included) and for
// their directories, and the separator set stands for the system's ("\" as DOS programs write it). Checked against the
// reference; where its file system tells cases apart the reference does not find FNSUB as fnsub, which xbase does as
// it finds any name (as Directory()'s masks match names apart from case).
#include "set.ch"

FIELD F

PROCEDURE Main()
   LOCAL h, bOld, oErr
   Clean()
   ? "defaults", Set( _SET_FILECASE ), Set( _SET_DIRCASE ), Set( _SET_DIRSEPARATOR ) $ "/\", ;
      Len( Set( _SET_DIRSEPARATOR ) )
   ? "set", Set( _SET_FILECASE, "lower" ), Set( _SET_FILECASE ), Set( _SET_FILECASE, 2 ), Set( _SET_FILECASE ), ;
      Set( _SET_FILECASE, "Mixed" ), Set( _SET_FILECASE )
   bOld := ErrorBlock( {| e | Break( e ) } )
   BEGIN SEQUENCE
      Set( _SET_DIRCASE, "SIDEWAYS" )
   RECOVER USING oErr
      ?? " error", oErr:genCode, oErr:subCode, Set( _SET_DIRCASE )
   END SEQUENCE
   BEGIN SEQUENCE
      Set( _SET_DIRCASE, 7 )
   RECOVER USING oErr
      ?? " error", oErr:subCode, Set( _SET_DIRCASE )
   END SEQUENCE
   ErrorBlock( bOld )
   ? "separator kept", Set( _SET_DIRSEPARATOR, "" ) == Set( _SET_DIRSEPARATOR ), ;
      Set( _SET_DIRSEPARATOR, 5 ) == Set( _SET_DIRSEPARATOR )
   SET FILECASE LOWER
   h := FCreate( "FnSets_One.TXT" )
   FWrite( h, "one" )
   FClose( h )
   ? "lower", Names( "fnsets_*" ), File( "FNSETS_ONE.TXT" ), MemoRead( "FNSETS_one.txt" )
   dbCreate( "FnSets_Tab", { { "F", "M", 10, 0 } } )
   USE FNSETS_TAB
   APPEND BLANK
   REPLACE F WITH "memo"
   USE
   ? "table", Names( "fnsets_t*" )
   SET FILECASE UPPER
   SET DIRCASE LOWER
   ? "makedir", MakeDir( "FnSub" ), Names( "fnsub" )
   SET DIRSEPARATOR "\"
   h := FCreate( "FnSub\two.txt" )
   FClose( h )
   ? "separator", Set( _SET_DIRSEPARATOR ), Names( "fnsub/*.txt" ), File( "FnSub\TWO.TXT" )
   SET FILECASE MIXED
   SET DIRCASE MIXED
   SET DEFAULT TO FNSUB
   dbCreate( "Three", { { "F", "C", 1, 0 } } )
   SET DEFAULT TO
   ? "default", Names( "fnsub/*.dbf" )
   SET FILECASE UPPER
   ? "erase", FErase( "FNSUB\two.txt" ), FErase( "fnsub\three.dbf" ), FErase( "fnsets_one.txt" ), ;
      Names( "fnsub/*.*" )
   ? "dirremove", DirRemove( "FNSUB" ), Names( "fnsub" )
   SET DIRSEPARATOR TO "/"
   SET FILECASE MIXED
   ? "back", Set( _SET_FILECASE ), Set( _SET_DIRCASE ), Set( _SET_DIRSEPARATOR )
   Clean()
   RETURN

STATIC FUNCTION Names( cMask )
   LOCAL a := {}, c := ""
   AEval( Directory( cMask, "D" ), {| e | iif( e[ 1 ] == "." .OR. e[ 1 ] == "..", NIL, AAdd( a, e[ 1 ] ) ) } )
   ASort( a )
   AEval( a, {| x | c += x + " " } )
   RETURN "[" + RTrim( c ) + "]"

STATIC PROCEDURE Clean()
   AEval( Directory( "fnsub/*.*" ), {| e | FErase( "fnsub/" + e[ 1 ] ) } )
   DirRemove( "fnsub" )
   AEval( Directory( "fnsets_*.*" ), {| e | FErase( e[ 1 ] ) } )
   RETURN

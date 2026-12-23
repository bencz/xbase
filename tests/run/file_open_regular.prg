// FOpenRegular( cFile, [cRoot], [lLinked] ): a regular file opened for reading, checked through its handle (a
// directory, a device, a pipe without a writer: -1 and 5, at once); beneath cRoot, a path of plain names reached
// without a symbolic link (one inside the root or leading out of it alike: 5; on Windows junctions too, and a short
// 8.3 name), "." and ".." and empty names refused, a file with a second name (a hard link) refused unless lLinked; a
// folder its user may search but not list (0711) on the way or as the root (Linux); the same table file opened many
// times while it is in USE, its handles not piling up, and a link or a second name of that file still refused though
// a handle of it is kept; a dangling link refused as any link; a name that is not a string, a root or lLinked of
// another type are BASE/2021.
#include "fileio.ch"

PROCEDURE Main()
   LOCAL oEx
   MakeDir( "fr_root" )
   MakeDir( "fr_root/sub" )
   Make( "fr_root/a.txt", "alpha" )
   Make( "fr_root/sub/b.txt", "beta" )
   Make( "fr_out.txt", "secret" )
   Make( "fr_plain", "plain" )

   ? "without a root"
   Show( "a file", "fr_root/a.txt" )
   Show( "found apart from case", "FR_ROOT/A.TXT" )
   Show( "a directory", "fr_root" )
   Show( "missing", "fr_none.txt" )
   Show( "a missing folder", "fr_none/a.txt" )
#ifdef __PLATFORM__WINDOWS
   Show( "a device", "NUL" )
   ? "a pipe without a writer", -1, 5 // Windows has no named pipes among its files
   ? "a pipe beneath a root", -1, 5
#else
   Show( "a device", "/dev/null" )
   RUN mkfifo fr_fifo
   Show( "a pipe without a writer", "fr_fifo" )
   Show( "a pipe beneath a root", "fr_fifo", "." )
   FErase( "fr_fifo" )
#endif

   ? "beneath a root"
   Show( "a file", "a.txt", "fr_root" )
   Show( "in a folder", "sub/b.txt", "fr_root" )
   Show( "the root with a separator", "sub/b.txt", "fr_root/" )
   Show( "a directory", "sub", "fr_root" )
   Show( "..", "sub/../a.txt", "fr_root" )
   Show( ".. first", "../fr_out.txt", "fr_root" )
   Show( ".", "./a.txt", "fr_root" )
   Show( "an empty name", "sub//b.txt", "fr_root" )
   Show( "a leading /", "/a.txt", "fr_root" )
   Show( "a trailing /", "sub/", "fr_root" )
   Show( "empty", "", "fr_root" )
   Show( "missing", "none.txt", "fr_root" )
   Show( "a missing folder", "none/b.txt", "fr_root" )
   Show( "a file as a folder", "a.txt/b.txt", "fr_root" )
   Show( "a missing root", "a.txt", "fr_none" )
   Show( "a file as the root", "a.txt", "fr_plain" )

   ? "links"
   Links()
   ? "hard links"
   HardLinks()
   ? "a folder that cannot be listed"
   Searched()
   ? "a table in use"
   InUse()

   ? "arguments"
   TRY
      FOpenRegular( 1 )
   CATCH oEx
      ? "a number:", oEx:subSystem, oEx:subCode
   END
   TRY
      FOpenRegular( "a.txt", 5 )
   CATCH oEx
      ? "a number as the root:", oEx:subSystem, oEx:subCode
   END
   TRY
      FOpenRegular( "a.txt", "fr_root", 1 )
   CATCH oEx
      ? "a number as lLinked:", oEx:subSystem, oEx:subCode
   END
   Show( "a NUL", "a" + Chr( 0 ) + ".txt", "fr_root" )
   Show( "NIL as the root", "fr_root/a.txt", NIL )

   FErase( "fr_root/sub/b.txt" )
   FErase( "fr_root/a.txt" )
   FErase( "fr_out.txt" )
   FErase( "fr_plain" )
   DirRemove( "fr_root/sub" )
   DirRemove( "fr_root" )
RETURN

// Links made at run time: a symbolic one leading out of the root to a file, one to the root's parent, one inside it to
// a folder, one to a file beside it. On POSIX systems they are always made. On Windows the folders' are junctions,
// which any account makes, and the files' symbolic links, made only where the account may (else their lines expected
// are shown, with nothing to refuse); a short 8.3 name is refused too where the volume makes them.
STATIC PROCEDURE Links()
   LOCAL lFiles := .T.
#ifdef __PLATFORM__WINDOWS
   LOCAL cHere := DiskName() + ":\" + CurDir()
   RUN mklink fr_root\out.txt ..\fr_out.txt > NUL 2>&1
   RUN ( "mklink /J fr_root\up " + cHere + " > NUL 2>&1" )
   RUN ( "mklink /J fr_root\inner " + cHere + "\fr_root\sub > NUL 2>&1" )
   RUN mklink fr_root\same.txt a.txt > NUL 2>&1
   RUN mklink fr_root\dangling.txt nothing.txt > NUL 2>&1
   lFiles := Len( Directory( "fr_root\out.txt", "HSD" ) ) > 0
#else
   RUN ln -s ../fr_out.txt fr_root/out.txt
   RUN ln -s .. fr_root/up
   RUN ln -s sub fr_root/inner
   RUN ln -s a.txt fr_root/same.txt
   RUN ln -s nothing.txt fr_root/dangling.txt
#endif
   Linked( lFiles, "a link out of the root to a file", "out.txt", "fr_root", { -1, 5 } )
   Show( "a link to the root's parent", "up/fr_out.txt", "fr_root" )
   Show( "a link to a folder inside", "inner/b.txt", "fr_root" )
   Linked( lFiles, "a link to a file beside it", "same.txt", "fr_root", { -1, 5 } )
   Linked( lFiles, "followed without a root", "fr_root/out.txt", NIL, { "secret", 0 } )
   Linked( lFiles, "a dangling link", "dangling.txt", "fr_root", { -1, 5 } )
   Make( "fr_root/longername.txt", "long" )
   IF File( "fr_root/LONGER~1.TXT" ) // the volume made a short name: it reaches the file, but is not its name
      Show( "a short name", "LONGER~1.TXT", "fr_root" )
   ELSE
      ? "a short name", -1, 5
   ENDIF
   FErase( "fr_root/longername.txt" )
#ifdef __PLATFORM__WINDOWS
   RUN rmdir fr_root\up fr_root\inner > NUL 2>&1
   RUN del fr_root\out.txt fr_root\same.txt fr_root\dangling.txt > NUL 2>&1
#else
   RUN rm fr_root/out.txt fr_root/up fr_root/inner fr_root/same.txt fr_root/dangling.txt
#endif
RETURN

// A case whose link may not be made (Windows' symbolic links to files): its line expected, aShown, then.
STATIC PROCEDURE Linked( lMade, cLabel, cFile, cRoot, aShown )
   IF ! lMade
      ? cLabel, aShown[ 1 ], aShown[ 2 ]
   ELSEIF cRoot == NIL
      Show( cLabel, cFile )
   ELSE
      Show( cLabel, cFile, cRoot )
   ENDIF
RETURN

// A second name of a file (a hard link, which needs no privilege on Windows either): refused beneath a root unless
// lLinked, as the name may be outside it; served without a root.
STATIC PROCEDURE HardLinks()
#ifdef __PLATFORM__WINDOWS
   RUN mklink /H fr_root\hard.txt fr_out.txt > NUL 2>&1
#else
   RUN ln fr_out.txt fr_root/hard.txt
#endif
   Show( "beneath a root", "hard.txt", "fr_root" )
   Show( "beneath a root, allowed", "hard.txt", "fr_root", .T. )
   Show( "beneath a root, .F.", "hard.txt", "fr_root", .F. )
   Show( "without a root", "fr_root/hard.txt" )
   FErase( "fr_root/hard.txt" )
   Show( "one name again", "fr_out.txt", "." )
RETURN

// A folder whose user may go through it but not list it (0711): searched only, it serves on the way and as the root.
// POSIX systems only (Windows has no such mode: its lines expected are shown).
STATIC PROCEDURE Searched()
   MakeDir( "fr_root/locked" )
   Make( "fr_root/locked/c.txt", "gamma" )
#ifndef __PLATFORM__LINUX
   ? "on the way", "gamma", 0
   ? "as the root", "gamma", 0
#else
   RUN chmod 711 fr_root/locked
   Show( "on the way", "locked/c.txt", "fr_root" )
   Show( "as the root", "c.txt", "fr_root/locked" )
   RUN chmod 755 fr_root/locked
#endif
   FErase( "fr_root/locked/c.txt" )
   DirRemove( "fr_root/locked" )
RETURN

// A table in USE opened by FOpenRegular() again and again (a server sending it): each handle closed is kept while the
// table is open (POSIX: closing it would drop the table's locks), and the next opening takes it again, so they do not
// pile up past what the system allows a process. The descriptors are counted on Linux only (elsewhere both counts are
// 0, the line the same). A symbolic link or a second name of that file is refused all the same: the kept handle is
// taken only for the file the names reach without a link.
STATIC PROCEDURE InUse()
   LOCAL i, nHandle, nFailed := 0, nBefore, nAfter, lFiles := .T.
   dbCreate( "fr_root/t.dbf", { { "NAME", "C", 10, 0 } } )
   USE fr_root/t.dbf SHARED NEW
   nBefore := Len( Directory( "/proc/self/fd/*", "HSD" ) )
   FOR i := 1 TO 3000
      IF ( nHandle := FOpenRegular( "t.dbf", "fr_root" ) ) < 0
         nFailed++
      ELSE
         FClose( nHandle )
      ENDIF
   NEXT
   nAfter := Len( Directory( "/proc/self/fd/*", "HSD" ) )
   ? "openings that failed:", nFailed, "descriptors grew past 10:", nAfter > nBefore + 10
#ifdef __PLATFORM__WINDOWS
   RUN mklink fr_root\tlink.dbf t.dbf > NUL 2>&1
   RUN mklink /H fr_root\thard.dbf fr_root\t.dbf > NUL 2>&1
   lFiles := Len( Directory( "fr_root\tlink.dbf", "HSD" ) ) > 0
#else
   RUN ln -s t.dbf fr_root/tlink.dbf
   RUN ln fr_root/t.dbf fr_root/thard.dbf
#endif
   Linked( lFiles, "  a link to it", "tlink.dbf", "fr_root", { -1, 5 } )
   Show( "  a second name of it", "thard.dbf", "fr_root" )
   Show( "  its first name, now one of two", "t.dbf", "fr_root" )
   Kept( "  a second name, allowed", "thard.dbf" )
   CLOSE
   FErase( "fr_root/tlink.dbf" )
   FErase( "fr_root/thard.dbf" )
   FErase( "fr_root/t.dbf" )
RETURN

// An opening of a table's file allowed its second name: it opens (FError() 0), the table's bytes are not shown.
STATIC PROCEDURE Kept( cLabel, cFile )
   LOCAL nHandle := FOpenRegular( cFile, "fr_root", .T. )
   ? cLabel, nHandle >= 0, FError()
   FClose( nHandle )
RETURN

// The outcome of an opening: the file's first bytes and FError() when it opened, -1 and FError() when not.
STATIC PROCEDURE Show( cLabel, cFile, cRoot, lLinked )
   LOCAL nHandle := IIF( PCount() < 3, FOpenRegular( cFile ), FOpenRegular( cFile, cRoot, lLinked ) )
   LOCAL nError := FError()
   LOCAL cBuffer := Space( 32 ), nRead
   IF nHandle < 0
      ? cLabel, nHandle, nError
      RETURN
   ENDIF
   nRead := FRead( nHandle, @cBuffer, Len( cBuffer ) )
   ? cLabel, Left( cBuffer, nRead ), nError
   FClose( nHandle )
RETURN

STATIC PROCEDURE Make( cFile, cText )
   LOCAL nHandle := FCreate( cFile )
   FWrite( nHandle, cText )
   FClose( nHandle )
RETURN

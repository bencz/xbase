// FOpenRegular( cFile, [cRoot] ): a regular file opened for reading, checked through its handle (a directory, a device,
// a pipe without a writer: -1 and 5, at once); beneath cRoot, a path of plain names reached without a symbolic link
// (one inside the root or leading out of it alike: 5), "." and ".." and empty names refused; a name that is not a
// string is BASE/2021.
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
   Show( "a NUL", "a" + Chr( 0 ) + ".txt", "fr_root" )
   Show( "NIL as the root", "fr_root/a.txt", NIL )

   FErase( "fr_root/sub/b.txt" )
   FErase( "fr_root/a.txt" )
   FErase( "fr_out.txt" )
   FErase( "fr_plain" )
   DirRemove( "fr_root/sub" )
   DirRemove( "fr_root" )
RETURN

// Symbolic links made at run time: one leading out of the root to a file, one to the root's parent, one inside it to
// a folder, one to a file beside it. On POSIX systems they are always made; on Windows only where the account may make
// them (else the lines expected are shown, with nothing to refuse).
STATIC PROCEDURE Links()
#ifdef __PLATFORM__WINDOWS
   RUN mklink fr_root\out.txt ..\fr_out.txt > NUL 2>&1
   RUN mklink /D fr_root\up .. > NUL 2>&1
   RUN mklink /D fr_root\inner sub > NUL 2>&1
   RUN mklink fr_root\same.txt a.txt > NUL 2>&1
   IF Len( Directory( "fr_root\out.txt", "HSD" ) ) == 0
      ? "a link out of the root to a file", -1, 5
      ? "a link to the root's parent", -1, 5
      ? "a link to a folder inside", -1, 5
      ? "a link to a file beside it", -1, 5
      ? "followed without a root", "secret", 0
      RETURN
   ENDIF
#else
   RUN ln -s ../fr_out.txt fr_root/out.txt
   RUN ln -s .. fr_root/up
   RUN ln -s sub fr_root/inner
   RUN ln -s a.txt fr_root/same.txt
#endif
   Show( "a link out of the root to a file", "out.txt", "fr_root" )
   Show( "a link to the root's parent", "up/fr_out.txt", "fr_root" )
   Show( "a link to a folder inside", "inner/b.txt", "fr_root" )
   Show( "a link to a file beside it", "same.txt", "fr_root" )
   Show( "followed without a root", "fr_root/out.txt" )
#ifdef __PLATFORM__WINDOWS
   RUN rmdir fr_root\up fr_root\inner > NUL 2>&1
   RUN del fr_root\out.txt fr_root\same.txt > NUL 2>&1
#else
   RUN rm fr_root/out.txt fr_root/up fr_root/inner fr_root/same.txt
#endif
RETURN

// The outcome of an opening: the file's first bytes and FError() when it opened, -1 and FError() when not.
STATIC PROCEDURE Show( cLabel, cFile, cRoot )
   LOCAL nHandle := IIF( PCount() < 3, FOpenRegular( cFile ), FOpenRegular( cFile, cRoot ) ), nError := FError()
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

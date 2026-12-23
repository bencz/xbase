// What a handler returns (docs/libraries.md#results): a string (text/plain), NIL (the response as the handler made
// it), an HttpResult (Results' methods make them), or any other value, written as JSON. An object that answers
// ExecuteAsync( oCtx ) is a result of its own: it writes the response itself.
#include "directry.ch"
#include "fileio.ch"
#include "xbws.ch"

STATIC s_oUtil
STATIC s_oJson
STATIC s_aDevices // the device names of Windows, upper case

INIT PROCEDURE HttpResultsInit()
   LOCAL cBase, i
   s_oUtil := HttpUtility()
   s_oJson := HttpJson()
   s_aDevices := { "CON", "PRN", "AUX", "NUL", "CONIN$", "CONOUT$" }
   FOR EACH cBase IN { "COM", "LPT" }
      FOR i := 0 TO 9
         AAdd( s_aDevices, cBase + Str( i, 1 ) )
      NEXT
      AAdd( s_aDevices, cBase + Chr( 0xC2 ) + Chr( 0xB9 ) ) // the superscripts 1, 2 and 3 in UTF-8
      AAdd( s_aDevices, cBase + Chr( 0xC2 ) + Chr( 0xB2 ) )
      AAdd( s_aDevices, cBase + Chr( 0xC2 ) + Chr( 0xB3 ) )
   NEXT
RETURN

// The results' makers: Results():Ok( ... ), Results():NotFound(), ...
CLASS Results
   EXPORTED:
   // 200 with a body: a string as text, NIL as none, another value as JSON.
   METHOD Ok( xBody ) INLINE HttpResult():New( 200, xBody )
   METHOD Json( xValue, nStatus ) INLINE HttpResult():New( IIF( nStatus == NIL, 200, nStatus ), xValue, JSON_TYPE, .T. )
   METHOD Text( cText, cContentType, nStatus ) INLINE ;
      HttpResult():New( IIF( nStatus == NIL, 200, nStatus ), cText, ;
                        IIF( cContentType == NIL, TEXT_TYPE, cContentType ) )
   // Bytes as they are (application/octet-stream by default).
   METHOD Bytes( cData, cContentType ) INLINE ;
      HttpResult():New( 200, cData, IIF( cContentType == NIL, "application/octet-stream", cContentType ) )
   METHOD Created( cLocation, xBody ) INLINE HttpResult():New( 201, xBody ):WithHeader( "Location", cLocation )
   METHOD Accepted( xBody ) INLINE HttpResult():New( 202, xBody )
   METHOD NoContent() INLINE HttpResult():New( 204 )
   METHOD BadRequest( xBody ) INLINE HttpResult():New( 400, xBody )
   METHOD Unauthorized( xBody ) INLINE HttpResult():New( 401, xBody )
   METHOD Forbidden( xBody ) INLINE HttpResult():New( 403, xBody )
   METHOD NotFound( xBody ) INLINE HttpResult():New( 404, xBody )
   METHOD Conflict( xBody ) INLINE HttpResult():New( 409, xBody )
   METHOD UnprocessableEntity( xBody ) INLINE HttpResult():New( 422, xBody )
   // Any status; without a body, the status's reason as text for an error (400 and above), none otherwise.
   METHOD Status( nStatus, xBody ) INLINE HttpResult():New( nStatus, ;
      IIF( xBody == NIL .AND. nStatus >= 400, s_oUtil:Reason( nStatus ), xBody ) )
   // 302 (301 when lPermanent; 307 and 308 when lPreserveMethod: the client sends the same method and body again).
   METHOD Redirect( cUrl, lPermanent, lPreserveMethod ) INLINE HttpResult():New( ;
      IIF( lPreserveMethod == .T., IIF( lPermanent == .T., 308, 307 ), IIF( lPermanent == .T., 301, 302 ) ) ;
      ):WithHeader( "Location", cUrl )
   // A file's bytes (its media type by its extension unless given; with cDownloadName, Content-Disposition:
   // attachment); 404 when it is no regular file (a directory, a device, a pipe; a path with NUL), checked on the
   // handle opened (FOpenRegular()), or cannot be opened. cPath is used as it is (a link followed): a path from the
   // request goes through FileIn().
   METHOD File( cPath, cContentType, cDownloadName ) INLINE FileResult():New( cPath, cContentType, cDownloadName )
   // The file cRelative (a path from the request: "/" or "\" between its folders) beneath the folder cRoot, never
   // outside it: 404 for a path that starts with "/" or "\", or with a segment that is "..", holds a control (NUL
   // too) or one of :*?"<>| , ends with "." or a blank, or is a Windows device name (CON, PRN, AUX, NUL, COM0 to
   // COM9, LPT0 to LPT9, the superscript digits too, CONIN$, CONOUT$, with any extension), on every system; empty
   // and "." segments are skipped. A segment starting with "." (.env, .git) and a hidden or system entry on the way
   // are refused too unless hOptions[ "Hidden" ] is .T. Each segment is reached from the one before without a
   // symbolic link (FOpenRegular() with cRoot): a link inside cRoot is not followed, whether it leads out or stays
   // inside; a file with other names (hard links, which may be outside cRoot) is refused unless hOptions[
   // "HardLinks" ] is .T. hOptions other than a hash or NIL, a key other than those two (spelled so) or a value
   // that is not logical is the handler's error (HTTP/0: a 500).
   METHOD FileIn( cRoot, cRelative, cContentType, cDownloadName, hOptions )
   // A body written as it is made: each string an enumerable gives (an array, a generator, an asynchronous generator,
   // a Channel), sent as it comes.
   METHOD Stream( xSource, cContentType ) INLINE StreamResult():New( xSource, cContentType )
ENDCLASS

// A status, fields and a body.
CLASS HttpResult
   EXPORTED:
   // A body that is a string is text (TEXT_TYPE unless cContentType), NIL none, another value JSON; lJson: JSON
   // whatever the body (a string as a JSON string).
   METHOD New( nStatus, xBody, cContentType, lJson )
   METHOD WithHeader( cName, cValue ) INLINE AAdd( ::aHeaders, { cName, cValue } ), Self
   METHOD StatusCode() INLINE ::nStatus
   METHOD Body() INLINE ::xBody
   ASYNC METHOD ExecuteAsync( oCtx )
   HIDDEN:
   VAR nStatus
   VAR xBody
   VAR cContentType
   VAR lJson
   VAR aHeaders INIT {}
ENDCLASS

METHOD New( nStatus, xBody, cContentType, lJson ) CLASS HttpResult
   ::nStatus := nStatus
   ::xBody := xBody
   ::cContentType := cContentType
   ::lJson := lJson == .T.
RETURN Self

ASYNC METHOD ExecuteAsync( oCtx ) CLASS HttpResult
   LOCAL oResp := oCtx:Response(), a
   oResp:StatusCode := ::nStatus
   FOR EACH a IN ::aHeaders
      oResp:SetHeader( a[ 1 ], a[ 2 ] )
   NEXT
   IF ::lJson .OR. ! ( ::xBody == NIL .OR. ValType( ::xBody ) == "C" )
      oResp:ContentType( IIF( ::cContentType == NIL, JSON_TYPE, ::cContentType ) )
      oResp:Write( s_oJson:Encode( ::xBody ) )
   ELSEIF ::xBody != NIL
      oResp:ContentType( IIF( ::cContentType == NIL, TEXT_TYPE, ::cContentType ) )
      oResp:Write( ::xBody )
   ENDIF
RETURN NIL

// A file sent in blocks of FILE_BLOCK bytes with its Content-Length (none for a HEAD request).
CLASS FileResult
   EXPORTED:
   METHOD New( cPath, cContentType, cDownloadName, cRoot, lHidden, lHardLinks )
   ASYNC METHOD ExecuteAsync( oCtx )
   HIDDEN:
   VAR cPath
   VAR cContentType
   VAR cDownloadName
   VAR cRoot          // FileIn()'s folder, cPath beneath it; NIL for File()
   VAR lHidden INIT .F.
   VAR lHardLinks INIT .F.
ENDCLASS

METHOD New( cPath, cContentType, cDownloadName, cRoot, lHidden, lHardLinks ) CLASS FileResult
   ::cPath := cPath
   ::cContentType := cContentType
   ::cDownloadName := cDownloadName
   ::cRoot := cRoot
   ::lHidden := lHidden == .T.
   ::lHardLinks := lHardLinks == .T.
RETURN Self

ASYNC METHOD ExecuteAsync( oCtx ) CLASS FileResult
   LOCAL oResp := oCtx:Response(), nHandle := -1, nSize, cBlock, nRead
   IF ::cDownloadName != NIL .AND. ValType( ::cDownloadName ) != "C"
      s_oUtil:Fail( 0, "a download name that is no string", "FILERESULT:EXECUTEASYNC" )
   ENDIF
   IF ValType( ::cPath ) != "C" .OR. ::cRoot != NIL .AND. ! ::lHidden .AND. ! IsShown( ::cRoot, ::cPath ) .OR. ;
      ( nHandle := FOpenRegular( ::cPath, ::cRoot, ::lHardLinks ) ) < 0
      oResp:StatusCode := 404
      oResp:ContentType( TEXT_TYPE )
      oResp:Write( s_oUtil:Reason( 404 ) )
      RETURN NIL
   ENDIF
   TRY // the handle is closed whatever ends the response (a field that cannot be written, a send's error)
      nSize := FSeek( nHandle, 0, FS_END )
      FSeek( nHandle, 0, FS_SET )
      oResp:StatusCode := 200
      oResp:ContentType( IIF( ::cContentType == NIL, s_oUtil:MediaType( ::cPath ), ::cContentType ) )
      IF ::cDownloadName != NIL
         oResp:SetHeader( "Content-Disposition", Disposition( ::cDownloadName ) )
      ENDIF
      oResp:SetHeader( "Content-Length", LTrim( Str( nSize ) ) )
      IF ! ( oCtx:Request():Method() == "HEAD" .OR. nSize == 0 ) .AND. ( AWAIT oResp:StartAsync() )
         DO WHILE nSize > 0
            cBlock := Space( Min( nSize, FILE_BLOCK ) )
            IF ( nRead := FRead( nHandle, @cBlock, Len( cBlock ) ) ) <= 0
               EXIT // the file shrank: the response ends short, and the transport closes the connection
            ENDIF
            nSize -= nRead
            IF ( AWAIT oResp:WriteAsync( Left( cBlock, nRead ) ) ) < 0
               EXIT
            ENDIF
         ENDDO
      ENDIF
   FINALLY
      FClose( nHandle )
   END
RETURN NIL

// A body streamed: the head goes out at once, then each string as the source gives it.
CLASS StreamResult
   EXPORTED:
   METHOD New( xSource, cContentType )
   ASYNC METHOD ExecuteAsync( oCtx )
   HIDDEN:
   VAR xSource
   VAR cContentType
ENDCLASS

METHOD New( xSource, cContentType ) CLASS StreamResult
   ::xSource := xSource
   ::cContentType := IIF( cContentType == NIL, TEXT_TYPE, cContentType )
RETURN Self

ASYNC METHOD ExecuteAsync( oCtx ) CLASS StreamResult
   LOCAL oResp := oCtx:Response(), cPart
   oResp:ContentType( ::cContentType )
   IF ! ( AWAIT oResp:StartAsync() )
      RETURN NIL
   ENDIF
   AWAIT FOR EACH cPart IN ::xSource
      IF ValType( cPart ) == "C" .AND. ! cPart == "" .AND. ( AWAIT oResp:WriteAsync( cPart ) ) < 0
         EXIT // the client went away
      ENDIF
   NEXT
RETURN NIL

// FileIn()'s path beneath cRoot: its segments joined by "/" (FOpenRegular()'s form); NIL (no file) for a path
// FileIn() refuses.
STATIC FUNCTION FileBeneath( cRoot, cRelative, lHidden )
   LOCAL cPath := "", cSegment
   IF ValType( cRoot ) != "C" .OR. cRoot == "" .OR. ValType( cRelative ) != "C" .OR. ;
      ! cRelative == "" .AND. Left( cRelative, 1 ) $ "/\"
      RETURN NIL
   ENDIF
   FOR EACH cSegment IN StrTran( cRelative, "\", "/" ):Split( "/" )
      IF cSegment == "" .OR. cSegment == "."
         LOOP
      ELSEIF cSegment == ".." .OR. ! IsPlainName( cSegment ) .OR. ! lHidden .AND. Left( cSegment, 1 ) == "."
         RETURN NIL
      ENDIF
      cPath += IIF( cPath == "", "", "/" ) + cSegment
   NEXT
RETURN IIF( cPath == "", NIL, cPath )

// A name every system takes as itself: no control, none of the characters Windows refuses in a name (:*?"<>|), no
// "." or blank at its end (Windows drops them, reaching another name), and no device name of Windows, with any
// extension (the part before the first ".", blanks after it aside).
STATIC FUNCTION IsPlainName( cName )
   LOCAL i, n, cBase
   FOR i := 1 TO Len( cName )
      n := Asc( SubStr( cName, i, 1 ) )
      IF n < 32 .OR. n == 127 .OR. Chr( n ) $ ':*?"<>|'
         RETURN .F.
      ENDIF
   NEXT
   IF Right( cName, 1 ) $ ". "
      RETURN .F.
   ENDIF
   cBase := Upper( RTrim( IIF( "." $ cName, Left( cName, At( ".", cName ) - 1 ), cName ) ) )
RETURN AScan( s_aDevices, {| c | c == cBase } ) == 0

// Whether no entry on the way to cPath beneath cRoot, the file's own included, is hidden or system (Directory()'s H
// and S: the file system's on Windows, a name starting with "." on POSIX systems).
STATIC FUNCTION IsShown( cRoot, cPath )
   LOCAL cAt := cRoot, cSegment, aRow
   FOR EACH cSegment IN cPath:Split( "/" )
      cAt += IIF( Right( cAt, 1 ) $ "/\", "", "/" ) + cSegment
      FOR EACH aRow IN Directory( cAt, "HSD" )
         IF "H" $ aRow[ F_ATTR ] .OR. "S" $ aRow[ F_ATTR ]
            RETURN .F.
         ENDIF
      NEXT
   NEXT
RETURN .T.

// Content-Disposition of a download (RFC 6266): filename= the name in quotes, its bytes past 126, '"' and "\" as "_"
// (a fallback for clients that read no other), then filename*= the name's UTF-8 bytes percent-encoded.
STATIC FUNCTION Disposition( cName )
   LOCAL cAscii := "", i, n
   FOR i := 1 TO Len( cName )
      n := Asc( SubStr( cName, i, 1 ) )
      cAscii += IIF( n < 32 .OR. n > 126 .OR. n == 34 .OR. n == 92, "_", Chr( n ) )
   NEXT
RETURN 'attachment; filename="' + cAscii + '"; filename*=UTF-8' + "''" + s_oUtil:UrlEncode( cName )

METHOD FileIn( cRoot, cRelative, cContentType, cDownloadName, hOptions ) CLASS Results
   LOCAL aSet := FileOptions( hOptions )
RETURN FileResult():New( FileBeneath( cRoot, cRelative, aSet[ 1 ] ), cContentType, cDownloadName, cRoot, aSet[ 1 ], ;
                         aSet[ 2 ] )

// FileIn()'s options: { lHidden, lHardLinks }, .F. unless given .T.; anything else than its keys (in their letter
// case, as the tls library's contexts take theirs) with logical values is an error.
STATIC FUNCTION FileOptions( hOptions )
   LOCAL aKnown := { "Hidden", "HardLinks" }, aSet := { .F., .F. }, xKey, xValue, nAt
   IF hOptions != NIL .AND. ValType( hOptions ) != "H"
      s_oUtil:Fail( 0, "FileIn()'s options are no hash", "RESULTS:FILEIN" )
      RETURN aSet
   ENDIF
   FOR EACH xKey => xValue IN IIF( hOptions == NIL, { => }, hOptions )
      nAt := IIF( ValType( xKey ) == "C", AScan( aKnown, {| c | c == xKey } ), 0 )
      IF nAt > 0 .AND. ValType( xValue ) == "L"
         aSet[ nAt ] := xValue
      ELSE
         s_oUtil:Fail( 0, "FileIn()'s option " + IIF( ValType( xKey ) == "C", xKey, "of type " + ValType( xKey ) ) + ;
                       IIF( nAt > 0, " takes .T. or .F.", " is unknown (Hidden, HardLinks)" ), "RESULTS:FILEIN" )
      ENDIF
   NEXT
RETURN aSet

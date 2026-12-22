// What a handler returns (docs/libraries.md#results): a string (text/plain), NIL (the response as the handler made
// it), an HttpResult (Results' methods make them), or any other value, written as JSON. An object that answers
// ExecuteAsync( oCtx ) is a result of its own: it writes the response itself.
#include "fileio.ch"
#include "xbws.ch"

STATIC s_oUtil
STATIC s_oJson

INIT PROCEDURE HttpResultsInit()
   s_oUtil := HttpUtility()
   s_oJson := HttpJson()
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
   // attachment); 404 when it cannot be opened.
   METHOD File( cPath, cContentType, cDownloadName ) INLINE FileResult():New( cPath, cContentType, cDownloadName )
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
   METHOD New( cPath, cContentType, cDownloadName )
   ASYNC METHOD ExecuteAsync( oCtx )
   HIDDEN:
   VAR cPath
   VAR cContentType
   VAR cDownloadName
ENDCLASS

METHOD New( cPath, cContentType, cDownloadName ) CLASS FileResult
   ::cPath := cPath
   ::cContentType := cContentType
   ::cDownloadName := cDownloadName
RETURN Self

ASYNC METHOD ExecuteAsync( oCtx ) CLASS FileResult
   LOCAL oResp := oCtx:Response(), nHandle, nSize, cBlock, nRead
   IF ( nHandle := FOpen( ::cPath, FO_READ + FO_SHARED ) ) < 0
      oResp:StatusCode := 404
      oResp:ContentType( TEXT_TYPE )
      oResp:Write( s_oUtil:Reason( 404 ) )
      RETURN NIL
   ENDIF
   nSize := FSeek( nHandle, 0, FS_END )
   FSeek( nHandle, 0, FS_SET )
   oResp:StatusCode := 200
   oResp:ContentType( IIF( ::cContentType == NIL, s_oUtil:MediaType( ::cPath ), ::cContentType ) )
   IF ::cDownloadName != NIL
      // the name between quotes: without quotes, CR, LF or NUL of its own
      oResp:SetHeader( "Content-Disposition", 'attachment; filename="' + StrTran( StrTran( StrTran( StrTran( ;
                       ::cDownloadName, '"', "" ), Chr( 13 ), "" ), Chr( 10 ), "" ), Chr( 0 ), "" ) + '"' )
   ENDIF
   oResp:SetHeader( "Content-Length", LTrim( Str( nSize ) ) )
   IF oCtx:Request():Method() == "HEAD" .OR. nSize == 0
      FClose( nHandle )
      RETURN NIL
   ENDIF
   IF ! ( AWAIT oResp:StartAsync() )
      FClose( nHandle )
      RETURN NIL
   ENDIF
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
   FClose( nHandle )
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

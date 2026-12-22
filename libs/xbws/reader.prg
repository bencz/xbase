// Reading HTTP/1.x from a stream (docs/libraries.md#xbws), the server's and the client's: HttpReader keeps the bytes
// received and not used yet and finds a message's head in them; HttpBody reads a body as the message frames it
// (Content-Length, chunked, up to the stream's end). Only the stream contract is used: ReceiveAsync( nMax, oToken ),
// a task of the bytes, "" at the stream's end, NIL after an error.
#include "xbws.ch"

#define BODY_NONE     0
#define BODY_LENGTH   1
#define BODY_CHUNKED  2
#define BODY_TO_END   3

#define CHUNK_LINE_MOST  1024 // a chunk's size line, with its extensions

STATIC s_oUtil

INIT PROCEDURE HttpReaderInit()
   s_oUtil := HttpUtility()
RETURN

CLASS HttpReader
   EXPORTED:
   METHOD New( oStream, cBuffered )
   // Receives more bytes into the buffer: .T., .F. at the stream's end, NIL after an error or a cancellation
   // (TimedOut() then .T.).
   ASYNC METHOD FillAsync( oToken )
   // The next head (the lines before the empty line, without it; empty lines before it skipped): a string; a status
   // for a head past the limits (414: a first line longer than nMaxLine, 431: a head longer than nMaxHead); NIL when
   // the stream ended or failed first.
   ASYNC METHOD ReadHeadAsync( nMaxLine, nMaxHead, oToken )
   // The next line without its CRLF; NIL when the stream ended or failed first, or the line passes nMax bytes.
   ASYNC METHOD ReadLineAsync( nMax, oToken )
   // Up to nMax bytes of the buffer, taken from it.
   METHOD Take( nMax )
   // The bytes of the buffer, all taken (a connection handed to another protocol).
   METHOD TakeAll()
   // Bytes received elsewhere, put after the buffer's.
   METHOD Push( cData ) INLINE ::cBuf += cData, NIL
   METHOD Pending() INLINE Len( ::cBuf )
   METHOD TimedOut() INLINE ::lTimedOut
   // The fields of a head's lines from nFirst: { aHeaders, hFirst } (each { cName, cValue } in order; the first
   // value of each name, its letter case aside); a status: 400 for a line that is no field, 431 past nMaxCount fields.
   METHOD ParseFields( aLines, nFirst, nMaxCount )
   HIDDEN:
   VAR oStream
   VAR cBuf INIT ""
   VAR lTimedOut INIT .F.
ENDCLASS

METHOD New( oStream, cBuffered ) CLASS HttpReader
   ::oStream := oStream
   IF ValType( cBuffered ) == "C"
      ::cBuf := cBuffered
   ENDIF
RETURN Self

ASYNC METHOD FillAsync( oToken ) CLASS HttpReader
   LOCAL cData, oErr
   TRY
      cData := AWAIT ::oStream:ReceiveAsync( RECEIVE_CHUNK, oToken )
   CATCH oErr
      ::lTimedOut := .T. // the token's cancellation: a time limit, the server stopping
      RETURN NIL
   END
   IF cData == NIL
      RETURN NIL
   ELSEIF cData == ""
      RETURN .F.
   ENDIF
   ::cBuf += cData
RETURN .T.

ASYNC METHOD ReadHeadAsync( nMaxLine, nMaxHead, oToken ) CLASS HttpReader
   LOCAL nAt, nFrom := 1, nLine, cHead, lGot
   DO WHILE .T.
      DO WHILE Left( ::cBuf, 2 ) == CRLF
         ::cBuf := SubStr( ::cBuf, 3 )
      ENDDO
      IF nFrom <= 1
         nAt := At( CRLF2, ::cBuf )
      ELSEIF ( nAt := At( CRLF2, SubStr( ::cBuf, nFrom ) ) ) > 0
         nAt += nFrom - 1
      ENDIF
      nLine := At( CRLF, ::cBuf )
      IF nLine - 1 > nMaxLine .OR. nLine == 0 .AND. Len( ::cBuf ) > nMaxLine
         RETURN 414
      ENDIF
      IF nAt > 0
         EXIT
      ENDIF
      IF Len( ::cBuf ) > nMaxHead
         RETURN 431
      ENDIF
      nFrom := Max( 1, Len( ::cBuf ) - 2 )
      IF ( lGot := AWAIT ::FillAsync( oToken ) ) != .T.
         RETURN NIL
      ENDIF
   ENDDO
   IF nAt - 1 > nMaxHead
      RETURN 431
   ENDIF
   cHead := Left( ::cBuf, nAt - 1 )
   ::cBuf := SubStr( ::cBuf, nAt + 4 )
RETURN cHead

ASYNC METHOD ReadLineAsync( nMax, oToken ) CLASS HttpReader
   LOCAL nAt, cLine, lGot
   DO WHILE ( nAt := At( CRLF, ::cBuf ) ) == 0
      IF Len( ::cBuf ) > nMax + 1 // the line and the CR of its end
         RETURN NIL
      ENDIF
      IF ( lGot := AWAIT ::FillAsync( oToken ) ) != .T.
         RETURN NIL
      ENDIF
   ENDDO
   IF nAt - 1 > nMax
      RETURN NIL
   ENDIF
   cLine := Left( ::cBuf, nAt - 1 )
   ::cBuf := SubStr( ::cBuf, nAt + 2 )
RETURN cLine

METHOD Take( nMax ) CLASS HttpReader
   LOCAL cOut
   IF nMax >= Len( ::cBuf )
      cOut := ::cBuf
      ::cBuf := ""
   ELSE
      cOut := Left( ::cBuf, nMax )
      ::cBuf := SubStr( ::cBuf, nMax + 1 )
   ENDIF
RETURN cOut

METHOD TakeAll() CLASS HttpReader
   LOCAL cOut := ::cBuf
   ::cBuf := ""
RETURN cOut

// A field is a name (a token) and a colon, then its value between optional blanks and tabs. A line that starts with a
// blank (an obsolete folded line), or holds a lone CR or LF or a NUL, is no field.
METHOD ParseFields( aLines, nFirst, nMaxCount ) CLASS HttpReader
   LOCAL aHeaders := {}, hFirst := { => }, i, cLine, nColon, cName
   HCaseMatch( hFirst, .F. )
   IF Len( aLines ) - nFirst + 1 > nMaxCount
      RETURN 431
   ENDIF
   FOR i := nFirst TO Len( aLines )
      cLine := aLines[ i ]
      nColon := At( ":", cLine )
      IF nColon <= 1 .OR. ! s_oUtil:IsFieldValue( cLine )
         RETURN 400
      ENDIF
      cName := Left( cLine, nColon - 1 )
      IF ! s_oUtil:IsToken( cName )
         RETURN 400
      ENDIF
      AAdd( aHeaders, { cName, TrimWhite( SubStr( cLine, nColon + 1 ) ) } )
      IF ! cName $ hFirst
         hFirst[ cName ] := ATail( aHeaders )[ 2 ]
      ENDIF
   NEXT
RETURN { aHeaders, hFirst }

// A message's body as its head frames it, read from an HttpReader: ReadAsync() gives its bytes as they come,
// ReadAllAsync() all of them. A body that breaks its framing (a chunk's size that is no number, a missing CRLF) or ends
// before its length ends the reading: NIL, Failure() 400 (408 when the time limit passed).
CLASS HttpBody
   EXPORTED:
   // nMode: BODY_NONE, BODY_LENGTH (nLength bytes), BODY_CHUNKED, BODY_TO_END (the stream's end).
   METHOD New( oReader, nMode, nLength )
   // A body framed by a head's fields (the aHeaders of ParseFields): NIL for fields that contradict each other
   // (Transfer-Encoding with Content-Length, different lengths), a request's coding that does not end in chunked, a
   // length that is no number: the signs of request smuggling and response splitting. A response's (lResponse) goes
   // up to the stream's end when neither field frames it.
   METHOD FromFields( oReader, aHeaders, lResponse )
   // The most bytes of a chunked body's trailer fields: Self.
   METHOD LimitTrailers( nMost ) INLINE ::nTrailerMost := nMost, Self
   // The next bytes of the body (up to nMax): "" at its end, NIL after an error (Failure()).
   ASYNC METHOD ReadAsync( nMax, oToken )
   // The whole body (the rest of it), NIL after an error or past nMost bytes (Failure() 413).
   ASYNC METHOD ReadAllAsync( nMost, oToken )
   METHOD IsDone() INLINE ::lDone
   METHOD Failure() INLINE ::nFailure
   METHOD Length() INLINE IIF( ::nMode == BODY_LENGTH, ::nLength, -1 )
   METHOD IsEmpty() INLINE ::nMode == BODY_NONE .OR. ::nMode == BODY_LENGTH .AND. ::nLength == 0
   METHOD IsChunked() INLINE ::nMode == BODY_CHUNKED
   HIDDEN:
   VAR oReader
   VAR nMode
   VAR nLength INIT 0
   VAR nLeft INIT 0      // bytes left of the body (BODY_LENGTH) or of the chunk (BODY_CHUNKED; -1: a size line next)
   VAR lDone INIT .F.
   VAR nFailure INIT 0
   VAR nTrailerMost INIT DEFAULT_MAX_HEADER_SIZE
   METHOD Fail( nStatus )
   ASYNC METHOD NextChunkAsync( oToken )
ENDCLASS

METHOD New( oReader, nMode, nLength ) CLASS HttpBody
   ::oReader := oReader
   ::nMode := nMode
   IF nMode == BODY_LENGTH
      ::nLength := nLength
      ::nLeft := nLength
      ::lDone := nLength == 0
   ELSEIF nMode == BODY_CHUNKED
      ::nLeft := -1
   ELSEIF nMode == BODY_NONE
      ::lDone := .T.
   ENDIF
RETURN Self

// Transfer-Encoding with Content-Length is refused (the two framings could be read otherwise by another server on
// the way); a request's Transfer-Encoding must end with chunked, a response's that does not is read up to the
// stream's end; Content-Length given more than once must give one number.
METHOD FromFields( oReader, aHeaders, lResponse ) CLASS HttpBody
   LOCAL a, cLength, cCoding, nLength
   FOR EACH a IN aHeaders
      IF Lower( a[ 1 ] ) == "content-length"
         IF cLength != NIL .AND. ! cLength == a[ 2 ]
            RETURN NIL
         ENDIF
         cLength := a[ 2 ]
      ELSEIF Lower( a[ 1 ] ) == "transfer-encoding"
         cCoding := IIF( cCoding == NIL, "", cCoding + "," ) + a[ 2 ]
      ENDIF
   NEXT
   IF cCoding != NIL
      IF cLength != NIL
         RETURN NIL
      ELSEIF ATail( s_oUtil:Tokens( cCoding ) ) == "chunked"
         RETURN ::New( oReader, BODY_CHUNKED )
      ENDIF
      RETURN IIF( lResponse, ::New( oReader, BODY_TO_END ), NIL )
   ENDIF
   IF cLength != NIL
      IF ! cLength == LTrim( Str( nLength := Val( cLength ), 20, 0 ) ) .OR. nLength < 0
         RETURN NIL
      ENDIF
      RETURN ::New( oReader, BODY_LENGTH, nLength )
   ENDIF
RETURN ::New( oReader, IIF( lResponse, BODY_TO_END, BODY_NONE ) )

ASYNC METHOD ReadAsync( nMax, oToken ) CLASS HttpBody
   LOCAL cOut, lGot
   IF ::lDone
      RETURN ""
   ELSEIF ::nFailure != 0
      RETURN NIL
   ENDIF
   IF ValType( nMax ) != "N" .OR. nMax < 1
      nMax := RECEIVE_CHUNK
   ENDIF
   IF ::nMode == BODY_CHUNKED .AND. ::nLeft <= 0
      IF ( lGot := AWAIT ::NextChunkAsync( oToken ) ) != .T.
         RETURN IIF( lGot == NIL, NIL, "" )
      ENDIF
   ENDIF
   IF ::oReader:Pending() == 0
      lGot := AWAIT ::oReader:FillAsync( oToken )
      IF lGot == .F. .AND. ::nMode == BODY_TO_END
         ::lDone := .T.
         RETURN ""
      ELSEIF lGot != .T.
         RETURN ::Fail( IIF( ::oReader:TimedOut(), 408, 400 ) )
      ENDIF
   ENDIF
   IF ::nMode == BODY_TO_END
      RETURN ::oReader:Take( nMax )
   ENDIF
   cOut := ::oReader:Take( Min( nMax, ::nLeft ) )
   ::nLeft -= Len( cOut )
   IF ::nLeft == 0 .AND. ::nMode == BODY_LENGTH
      ::lDone := .T.
   ENDIF
RETURN cOut

// The CRLF after a chunk's data, then the next size line; at the last chunk (size 0) the trailer fields, skipped up to
// the empty line: .T. with a chunk's bytes to read, .F. at the body's end, NIL after an error.
ASYNC METHOD NextChunkAsync( oToken ) CLASS HttpBody
   LOCAL cLine, nSize, nAt, nTrailer := 0
   IF ::nLeft == 0
      cLine := AWAIT ::oReader:ReadLineAsync( 0, oToken )
      IF cLine == NIL .OR. ! cLine == ""
         RETURN ::Fail( IIF( cLine == NIL .AND. ::oReader:TimedOut(), 408, 400 ) )
      ENDIF
   ENDIF
   cLine := AWAIT ::oReader:ReadLineAsync( CHUNK_LINE_MOST, oToken )
   IF cLine == NIL
      RETURN ::Fail( IIF( ::oReader:TimedOut(), 408, 400 ) )
   ENDIF
   IF ( nAt := At( ";", cLine ) ) > 0
      cLine := Left( cLine, nAt - 1 )
   ENDIF
   IF ( nSize := s_oUtil:HexValue( AllTrim( cLine ) ) ) == NIL
      RETURN ::Fail( 400 )
   ENDIF
   IF nSize > 0
      ::nLeft := nSize
      RETURN .T.
   ENDIF
   DO WHILE .T.
      cLine := AWAIT ::oReader:ReadLineAsync( CHUNK_LINE_MOST, oToken )
      IF cLine == NIL .OR. ( nTrailer += Len( cLine ) ) > ::nTrailerMost
         RETURN ::Fail( IIF( cLine == NIL .AND. ::oReader:TimedOut(), 408, 400 ) )
      ENDIF
      IF cLine == ""
         EXIT
      ENDIF
   ENDDO
   ::lDone := .T.
RETURN .F.

ASYNC METHOD ReadAllAsync( nMost, oToken ) CLASS HttpBody
   LOCAL xAll
   IF ::nMode == BODY_LENGTH .AND. ::nLength > nMost
      RETURN ::Fail( 413 )
   ENDIF
   IF ValType( xAll := AWAIT s_oUtil:ReadAllAsync( Self, nMost, oToken ) ) == "N"
      RETURN ::Fail( xAll )
   ENDIF
RETURN xAll

METHOD Fail( nStatus ) CLASS HttpBody
   ::nFailure := nStatus
   ::lDone := .F.
RETURN NIL

// A field's value without the spaces and tabs around it (those inside stay).
STATIC FUNCTION TrimWhite( cValue )
   LOCAL nFirst := 1, nLast := Len( cValue )
   DO WHILE nFirst <= nLast .AND. SubStr( cValue, nFirst, 1 ) $ " " + Chr( 9 )
      nFirst++
   ENDDO
   DO WHILE nLast >= nFirst .AND. SubStr( cValue, nLast, 1 ) $ " " + Chr( 9 )
      nLast--
   ENDDO
RETURN SubStr( cValue, nFirst, nLast - nFirst + 1 )

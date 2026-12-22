// A small JSON API with the xbws library (docs/libraries.md#xbws): a list of tasks to do, kept in memory.
//
//   webapi [url]       serves on url (default http://127.0.0.1:8080) until stopped (Ctrl+C)
//   webapi --self-test serves on a port the system picks, calls every route with HttpClient, and stops
//
//   GET    /api/todos            the tasks (?done=true or ?done=false: those only)
//   GET    /api/todos/{id}       one task, 404 when there is none
//   POST   /api/todos            a new task from { "title": "..." }: 201 with its Location, 400 without a title
//   PUT    /api/todos/{id}       changes its title and done
//   DELETE /api/todos/{id}       removes it: 204
//   GET    /health               "ok"

PROCEDURE Main( cArg )
   LOCAL oApp := WebApplication():New(), oApi, oStore := TodoStore():New()
   oApp:Use( {| oCtx, oNext | Timed( oCtx, oNext ) } )
   oApp:Get( "/health", {|| "ok" } )
   oApi := oApp:Group( "/api/todos" )
   oApi:Get( "/", {| oCtx | oStore:List( oCtx:Request():Query( "done" ) ) } )
   oApi:Get( "/{id:int}", {| oCtx | OrNotFound( oStore:Find( oCtx:Route( "id" ) ) ) } )
   oApi:Post( "/", {| oCtx | Create( oStore, oCtx ) } )
   oApi:Put( "/{id:int}", {| oCtx | OrNotFound( oStore:Change( oCtx:Route( "id" ), oCtx:Request():Json() ) ) } )
   oApi:Delete( "/{id:int}", {| oCtx | IIF( oStore:Remove( oCtx:Route( "id" ) ), Results():NoContent(), ;
                                            Results():NotFound() ) } )
   IF cArg == "--self-test"
      SelfTest( oApp )
   ELSE
      IF ! oApp:Start( IIF( Empty( cArg ), "http://127.0.0.1:8080", cArg ) )
         ? oApp:ErrorText()
         ErrorLevel( 1 )
         RETURN
      ENDIF
      ? "listening on " + oApp:Addresses()[ 1 ][ 1 ] + "://" + oApp:Addresses()[ 1 ][ 2 ] + ":" + ;
        LTrim( Str( oApp:Port() ) )
      oApp:Run()
   ENDIF
RETURN

// Middleware: how long the rest of the chain took, in a field of the response.
STATIC ASYNC FUNCTION Timed( oCtx, oNext )
   LOCAL nStart := ElapsedMs(), xResult := AWAIT oNext:Invoke( oCtx )
   oCtx:Response():SetHeader( "X-Elapsed-Ms", LTrim( Str( ElapsedMs() - nStart ) ) )
RETURN xResult

STATIC FUNCTION OrNotFound( hTodo )
RETURN IIF( hTodo == NIL, Results():NotFound( { "error" => "no such task" } ), hTodo )

STATIC FUNCTION Create( oStore, oCtx )
   LOCAL hIn := oCtx:Request():Json(), hTodo
   IF ValType( hIn ) != "H" .OR. ValType( HGetDef( hIn, "title", NIL ) ) != "C" .OR. Empty( hIn[ "title" ] )
      RETURN Results():BadRequest( { "error" => "a task has a title" } )
   ENDIF
   hTodo := oStore:Add( hIn[ "title" ] )
RETURN Results():Created( "/api/todos/" + LTrim( Str( hTodo[ "id" ] ) ), hTodo )

// The tasks, behind a lock: requests run on several workers at once.
CLASS TodoStore
   EXPORTED:
   METHOD New() INLINE ::oLock := Mutex(), Self
   METHOD List( cDone )
   METHOD Find( nId )
   METHOD Add( cTitle )
   METHOD Change( nId, hIn )
   METHOD Remove( nId )
   HIDDEN:
   VAR aTodos INIT {}
   VAR nLast INIT 0
   VAR oLock
   METHOD At( nId ) INLINE AScan( ::aTodos, {| h | h[ "id" ] == nId } )
ENDCLASS

METHOD List( cDone ) CLASS TodoStore
   LOCAL aOut := {}, hTodo
   SYNCHRONIZED ::oLock
      FOR EACH hTodo IN ::aTodos
         IF cDone == NIL .OR. hTodo[ "done" ] == ( Lower( cDone ) == "true" )
            AAdd( aOut, HClone( hTodo ) )
         ENDIF
      NEXT
   END
RETURN aOut

METHOD Find( nId ) CLASS TodoStore
   LOCAL hTodo, n
   SYNCHRONIZED ::oLock
      IF ( n := ::At( nId ) ) > 0
         hTodo := HClone( ::aTodos[ n ] )
      ENDIF
   END
RETURN hTodo

METHOD Add( cTitle ) CLASS TodoStore
   LOCAL hTodo
   SYNCHRONIZED ::oLock
      hTodo := { "id" => ++::nLast, "title" => cTitle, "done" => .F. }
      AAdd( ::aTodos, hTodo )
      hTodo := HClone( hTodo )
   END
RETURN hTodo

METHOD Change( nId, hIn ) CLASS TodoStore
   LOCAL hTodo, n
   SYNCHRONIZED ::oLock
      IF ( n := ::At( nId ) ) > 0 .AND. ValType( hIn ) == "H"
         IF ValType( HGetDef( hIn, "title", NIL ) ) == "C"
            ::aTodos[ n ][ "title" ] := hIn[ "title" ]
         ENDIF
         IF ValType( HGetDef( hIn, "done", NIL ) ) == "L"
            ::aTodos[ n ][ "done" ] := hIn[ "done" ]
         ENDIF
         hTodo := HClone( ::aTodos[ n ] )
      ENDIF
   END
RETURN hTodo

METHOD Remove( nId ) CLASS TodoStore
   LOCAL n, lDone := .F.
   SYNCHRONIZED ::oLock
      IF ( n := ::At( nId ) ) > 0
         ADel( ::aTodos, n )
         ASize( ::aTodos, Len( ::aTodos ) - 1 )
         lDone := .T.
      ENDIF
   END
RETURN lDone

STATIC PROCEDURE SelfTest( oApp )
   LOCAL oClient := HttpClient():New(), cApi
   IF ! oApp:Start( "http://127.0.0.1:0" )
      ? oApp:ErrorText()
      ErrorLevel( 1 )
      RETURN
   ENDIF
   cApi := "http://127.0.0.1:" + LTrim( Str( oApp:Port() ) ) + "/api/todos"
   Show( "GET /health", oClient:Get( StrTran( cApi, "/api/todos", "/health" ) ) )
   Show( "POST milk", oClient:Post( cApi, { "title" => "buy milk" } ) )
   Show( "POST bread", oClient:Post( cApi, { "title" => "bake bread" } ) )
   Show( "POST no title", oClient:Post( cApi, { "name" => "x" } ) )
   Show( "POST not JSON", oClient:Post( cApi, "{oops", "application/json" ) )
   Show( "GET all", oClient:Get( cApi ) )
   Show( "PUT 1 done", oClient:Put( cApi + "/1", { "done" => .T. } ) )
   Show( "GET done", oClient:Get( cApi + "?done=true" ) )
   Show( "GET open", oClient:Get( cApi + "?done=false" ) )
   Show( "GET 2", oClient:Get( cApi + "/2" ) )
   Show( "DELETE 2", oClient:Delete( cApi + "/2" ) )
   Show( "GET 2 again", oClient:Get( cApi + "/2" ) )
   Show( "GET abc", oClient:Get( cApi + "/abc" ) )
   Show( "PATCH 1", oClient:Send( HttpRequestMessage():New( "PATCH", cApi + "/1", { "done" => .F. } ) ) )
   oClient:Close()
   ? "stopped:", oApp:Stop( 2000 )
RETURN

STATIC PROCEDURE Show( cWhat, oResp )
   ? PadR( cWhat, 14 ), oResp:StatusCode(), oResp:Body(), ;
     IIF( oResp:Header( "Location" ) == NIL, "", "Location: " + oResp:Header( "Location" ) ), ;
     IIF( oResp:Header( "Allow" ) == NIL, "", "Allow: " + oResp:Header( "Allow" ) ), ;
     IIF( oResp:Header( "X-Elapsed-Ms" ) == NIL, "(no timing)", "" )
RETURN

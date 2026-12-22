// The web server's routes, middleware, handlers and results (docs/libraries.md#xbws): a server and HttpClient in one
// program over loopback (the port the system picks). Routes with parameters and their constraints, optional ones,
// defaults, catch-alls, groups and their middleware, 404 and 405 with Allow, HEAD by GET's route; the middleware's
// order and a middleware that answers itself; every kind of result; what a handler reads of the request (the query,
// fields, cookies, a form, JSON); a handler's error (500, the error's text only in development), the HTTP error a
// handler raises (its status); handlers that are ASYNC functions, function references, blocks and methods of objects;
// patterns that cannot be mapped.
#include "error.ch"

STATIC s_aLog := {}

PROCEDURE Main()
   LOCAL oApp := WebApplication():New(), oApi, oAdmin, oClient, cBase, oErr, aErrors := {}, oFile

   oApp:OnError( {| oError, oCtx | AAdd( aErrors, oError:description + " in " + oCtx:Request():Path() ) } )
   oApp:Use( {| oCtx, oNext | AAdd( s_aLog, "outer in" ), Outer( oCtx, oNext ) } )
   oApp:Use( @Inner() )
   oApp:Use( Gate():New() )
   oApp:Get( "/", {|| "home" } )
   oApp:Get( "/users/{id:int}", {| oCtx | "user " + LTrim( Str( oCtx:Route( "id" ) ) ) + " " + ;
                                          ValType( oCtx:Route( "id" ) ) } )
   oApp:Get( "/users/{name}", {| oCtx | "user named " + oCtx:Route( "name" ) } )
   oApp:Get( "/users/me", {|| "me" } )
   oApp:Delete( "/users/{id:int:min(1)}", {| oCtx | Results():NoContent() } )
   oApp:Get( "/price/{n:double}", {| oCtx | oCtx:Route( "n" ) * 2 } )
   oApp:Get( "/flag/{b:bool}", {| oCtx | { "b" => oCtx:Route( "b" ) } } )
   oApp:Get( "/code/{c:alpha:length(3)}", {| oCtx | "code " + oCtx:Route( "c" ) } )
   oApp:Get( "/range/{n:range(1,10)}", {| oCtx | "in range" } )
   oApp:Get( "/range/{n:int}", {| oCtx | "out of range" } )
   oApp:Get( "/id/{g:guid}", {| oCtx | "guid " + oCtx:Route( "g" ) } )
   oApp:Get( "/page/{n:int=1}", {| oCtx | "page " + LTrim( Str( oCtx:Route( "n" ) ) ) } )
   oApp:Get( "/opt/{a}/{b?}", {| oCtx | "opt " + oCtx:Route( "a" ) + " " + oCtx:Route( "b", "(none)" ) } )
   oApp:Get( "/files/{*path}", {| oCtx | "file [" + oCtx:Route( "path" ) + "]" } )
   oApp:Map( "PUT,PATCH", "/things/{id}", {| oCtx | oCtx:Request():Method() + " thing " + oCtx:Route( "id" ) } )
   oApp:Map( "", "/any", {| oCtx | "any " + oCtx:Request():Method() } )
   oApp:Get( "/async/{n:int}", @Slow() )
   oApp:Get( "/ref", @Plain() )
   oApp:Get( "/method", { Greeter():New( "hi" ), "Greet" } )
   oApp:Get( "/per-request", { {|| Greeter():New( "made" ) }, "Greet" } )
   oApp:Get( "/escaped/{x}", {| oCtx | "x=" + oCtx:Route( "x" ) + " path=" + oCtx:Request():Path() } )

   oApi := oApp:Group( "/api" )
   oApi:Use( {| oCtx, oNext | AAdd( s_aLog, "api" ), oCtx:Response():SetHeader( "X-Api", "1" ), oNext:Invoke( oCtx ) } )
   oApi:Get( "/items", {|| { { "id" => 1, "name" => "pen" }, { "id" => 2, "name" => "ink" } } } )
   oApi:Post( "/items", @CreateItem() )
   oAdmin := oApi:Group( "/admin/" )
   oAdmin:Use( {| oCtx, oNext | AAdd( s_aLog, "admin" ), ;
                IIF( oCtx:Request():Header( "X-Key" ) == "secret", oNext:Invoke( oCtx ), Results():Unauthorized() ) } )
   oAdmin:Get( "/", {|| "admin home" } )
   oAdmin:Get( "/stats", {|| Results():Json( { "up" => .T. } ) } )

   oApp:Get( "/r/ok", {|| Results():Ok( { 1, 2, 3 } ) } )
   oApp:Get( "/r/oktext", {|| Results():Ok( "fine" ) } )
   oApp:Get( "/r/json", {|| Results():Json( "a string", 202 ) } )
   oApp:Get( "/r/text", {|| Results():Text( "<b>x</b>", "text/html; charset=utf-8" ) } )
   oApp:Get( "/r/bytes", {|| Results():Bytes( Chr( 0 ) + Chr( 255 ) ) } )
   oApp:Get( "/r/created", {|| Results():Created( "/items/9", { "id" => 9 } ) } )
   oApp:Get( "/r/nocontent", {|| Results():NoContent() } )
   oApp:Get( "/r/notfound", {|| Results():NotFound() } )
   oApp:Get( "/r/badrequest", {|| Results():BadRequest( { "error" => "name missing" } ) } )
   oApp:Get( "/r/status", {|| Results():Status( 418 ) } )
   oApp:Get( "/r/redirect", {|| Results():Redirect( "/r/oktext" ) } )
   oApp:Get( "/r/permanent", {|| Results():Redirect( "/r/oktext", .T., .T. ) } )
   oApp:Get( "/r/file", {|| Results():File( "xbws_routing.txt" ) } )
   oApp:Get( "/r/download", {|| Results():File( "xbws_routing.txt", NIL, "notes.txt" ) } )
   oApp:Get( "/r/missing", {|| Results():File( "no such file.txt" ) } )
   oApp:Get( "/r/stream", {|| Results():Stream( { "one ", "two ", "three" } ) } )
   oApp:Get( "/r/generator", {|| Results():Stream( Lines( 3 ) ) } )
   oApp:Get( "/r/nil", @Manual() )
   oApp:Get( "/r/number", {|| 42 } )
   oApp:Get( "/r/object", {|| Greeter():New( "as json" ) } )

   oApp:Get( "/q", {| oCtx | QueryText( oCtx ) } )
   oApp:Get( "/h", {| oCtx | oCtx:Request():Header( "x-custom" ) + "|" + ;
                             IIF( oCtx:Request():Header( "X-None" ) == NIL, "nil", "?" ) } )
   oApp:Get( "/cookies", @Cookies() )
   oApp:Post( "/form", {| oCtx | oCtx:Request():FormValue( "name", "-" ) + "/" + ;
                                 oCtx:Request():FormValue( "city", "-" ) + "/" + ;
                                 oCtx:Request():FormValue( "none", "-" ) + "/" + ;
                                 LTrim( Str( Len( oCtx:Request():Form() ) ) ) } )
   oApp:Post( "/json", {| oCtx | oCtx:Request():Json() } )
   oApp:Post( "/len", {| oCtx | LTrim( Str( oCtx:Request():ContentLength() ) ) } )
   oApp:Get( "/fail", {|| 1 / "x" } )
   oApp:Get( "/fail/async", @FailLater() )
   oApp:Get( "/teapot", {|| HttpUtility():Fail( 418, "short and stout" ) } )
   oApp:Get( "/items/{id}", {| oCtx | oCtx:Items()[ "seen" ] } )
   oApp:Get( "/peer", {| oCtx | oCtx:Request():RemoteAddress()[ 1 ] + " " + ;
                                ValType( oCtx:Request():RemoteAddress()[ 2 ] ) + " " + oCtx:Request():Scheme() + " " + ;
                                Left( oCtx:Request():Host(), 10 ) + " " + oCtx:Request():Version() } )
   MoreRoutes( oApp )

   ? "start", oApp:Start( "http://127.0.0.1:0" ), oApp:Port() > 0, Len( oApp:Addresses() ), oApp:Addresses()[ 1 ][ 1 ]
   cBase := "http://127.0.0.1:" + LTrim( Str( oApp:Port() ) )
   oClient := HttpClient():New()
   oClient:MaxRedirects := 0

   ? "-- routes"
   Show( oClient, cBase, "GET", "/" )
   Show( oClient, cBase, "GET", "/users/42" )
   Show( oClient, cBase, "GET", "/users/-7" )
   Show( oClient, cBase, "GET", "/users/bob" )
   Show( oClient, cBase, "GET", "/users/me" )
   Show( oClient, cBase, "GET", "/USERS/ME" )
   Show( oClient, cBase, "GET", "/users/42/" )
   Show( oClient, cBase, "GET", "/users/1234567890123456789" )
   Show( oClient, cBase, "DELETE", "/users/5" )
   Show( oClient, cBase, "DELETE", "/users/0" )
   Show( oClient, cBase, "DELETE", "/users/bob" )
   Show( oClient, cBase, "POST", "/users/5" )
   Show( oClient, cBase, "GET", "/price/2.5" )
   Show( oClient, cBase, "GET", "/price/2." )
   Show( oClient, cBase, "GET", "/flag/TRUE" )
   Show( oClient, cBase, "GET", "/flag/yes" )
   Show( oClient, cBase, "GET", "/code/abc" )
   Show( oClient, cBase, "GET", "/code/ab1" )
   Show( oClient, cBase, "GET", "/code/abcd" )
   Show( oClient, cBase, "GET", "/range/10" )
   Show( oClient, cBase, "GET", "/range/11" )
   Show( oClient, cBase, "GET", "/range/0" )
   Show( oClient, cBase, "GET", "/id/0f8fad5b-d9cb-469f-a165-70867728950e" )
   Show( oClient, cBase, "GET", "/id/0f8fad5b-d9cb-469f-a165-70867728950" )
   Show( oClient, cBase, "GET", "/id/0F8FAD5B-D9CB-469F-A165-70867728950E" )
   Show( oClient, cBase, "GET", "/id/0f8fad5b-d9cb-469f-a165-7086772895-e" )
   Show( oClient, cBase, "GET", "/id/0f8fad5b-d9cb-469f-a165-70867728950g" )
   Show( oClient, cBase, "GET", "/page" )
   Show( oClient, cBase, "GET", "/page/3" )
   Show( oClient, cBase, "GET", "/page/x" )
   Show( oClient, cBase, "GET", "/opt/a" )
   Show( oClient, cBase, "GET", "/opt/a/b" )
   Show( oClient, cBase, "GET", "/opt" )
   Show( oClient, cBase, "GET", "/files" )
   Show( oClient, cBase, "GET", "/files/a/b/c.txt" )
   Show( oClient, cBase, "PUT", "/things/7" )
   Show( oClient, cBase, "PATCH", "/things/7" )
   Show( oClient, cBase, "GET", "/things/7" )
   Show( oClient, cBase, "OPTIONS", "/any" )
   Show( oClient, cBase, "GET", "/nowhere" )
   Show( oClient, cBase, "HEAD", "/" )
   Show( oClient, cBase, "GET", "/async/5" )
   Show( oClient, cBase, "GET", "/ref" )
   Show( oClient, cBase, "GET", "/method" )
   Show( oClient, cBase, "GET", "/per-request" )
   Show( oClient, cBase, "GET", "/escaped/a%2Fb%20c" )
   Show( oClient, cBase, "GET", "/escaped/bad%zz" )

   ? "-- groups and middleware"
   s_aLog := {}
   Show( oClient, cBase, "GET", "/api/items" )
   ? "  log", LogText()
   s_aLog := {}
   Show( oClient, cBase, "POST", "/api/items", { "name" => "cap" } )
   Show( oClient, cBase, "GET", "/api/admin" )
   ? "  log", LogText()
   s_aLog := {}
   Show( oClient, cBase, "GET", "/api/admin/stats", NIL, { "X-Key", "secret" } )
   ? "  log", LogText()
   s_aLog := {}
   Show( oClient, cBase, "GET", "/blocked" )
   ? "  log", LogText()
   Show( oClient, cBase, "GET", "/items/1" )
   Show( oClient, cBase, "GET", "/peer" )

   ? "-- results"
   Show( oClient, cBase, "GET", "/r/ok" )
   Show( oClient, cBase, "GET", "/r/oktext" )
   Show( oClient, cBase, "GET", "/r/json" )
   Show( oClient, cBase, "GET", "/r/text" )
   Show( oClient, cBase, "GET", "/r/bytes" )
   Show( oClient, cBase, "GET", "/r/created" )
   Show( oClient, cBase, "GET", "/r/nocontent" )
   Show( oClient, cBase, "GET", "/r/notfound" )
   Show( oClient, cBase, "GET", "/r/badrequest" )
   Show( oClient, cBase, "GET", "/r/status" )
   Show( oClient, cBase, "GET", "/r/redirect" )
   Show( oClient, cBase, "GET", "/r/permanent" )
   MemoWrit( "xbws_routing.txt", "line one" + Chr( 10 ) + Replicate( "0123456789", 10000 ) + Chr( 10 ) )
   Show( oClient, cBase, "GET", "/r/file" )
   Show( oClient, cBase, "HEAD", "/r/file" )
   Show( oClient, cBase, "GET", "/r/download" )
   Show( oClient, cBase, "GET", "/r/missing" )
   FErase( "xbws_routing.txt" )
   Show( oClient, cBase, "GET", "/r/stream" )
   Show( oClient, cBase, "GET", "/r/generator" )
   Show( oClient, cBase, "GET", "/r/nil" )
   Show( oClient, cBase, "GET", "/r/number" )
   Show( oClient, cBase, "GET", "/r/object" )
   Show( oClient, cBase, "GET", "/r/accepted" )
   Show( oClient, cBase, "GET", "/r/forbidden" )
   Show( oClient, cBase, "GET", "/r/conflict" )
   Show( oClient, cBase, "GET", "/r/unprocessable" )
   Show( oClient, cBase, "PATCH", "/patched/4" )
   Show( oClient, cBase, "GET", "/meta/x/y" )

   ? "-- the request"
   Show( oClient, cBase, "GET", "/q?a=1&b=x%20y&a=2&c&d=&e=a+b&bad=%zz" )
   Show( oClient, cBase, "GET", "/q" )
   Show( oClient, cBase, "GET", "/h", NIL, { "X-Custom", "  padded value  " } )
   Show( oClient, cBase, "GET", "/cookies", NIL, { "Cookie", "sid=abc; theme=dark ;empty=; bare" } )
   Show( oClient, cBase, "POST", "/form", "name=Ana+Lu&city=S%C3%A3o%20Paulo", ;
         { "Content-Type", "application/x-www-form-urlencoded" } )
   Show( oClient, cBase, "POST", "/form", "name=x", { "Content-Type", "text/plain" } )
   Show( oClient, cBase, "POST", "/json", '{"a":[1,2,{"b":null}],"c":"d"}', { "Content-Type", "application/json" } )
   Show( oClient, cBase, "POST", "/json", '{"a":', { "Content-Type", "application/json" } )
   Show( oClient, cBase, "POST", "/len", "" )
   Show( oClient, cBase, "POST", "/len", Replicate( "x", 100000 ) )

   ? "-- errors"
   Show( oClient, cBase, "GET", "/fail" )
   Show( oClient, cBase, "GET", "/fail/async" )
   oApp:Options():Development := .T.
   Show( oClient, cBase, "GET", "/fail" )
   oApp:Options():Development := .F.
   Show( oClient, cBase, "GET", "/teapot" )
   AEval( aErrors, {| c | QOut( "  reported", c ) } )

   ? "-- patterns that cannot be mapped"
   FOR EACH cBase IN { "users", "/a/{b", "/a/x{b}", "/a/{b?}/c", "/a/{*b}/c", "/a/{b:nope}", "/a/{b:min}", ;
                       "/a/{b:int=x}", "/a/{:int}", "/" }
      TRY
         oApp:Get( cBase, {|| "" } )
         ? "  mapped", cBase
      CATCH oErr
         ? "  refused", cBase, oErr:subSystem, oErr:description
      END
   NEXT
   TRY
      oApp:Get( "/x", "not a handler" )
   CATCH oErr
      ? "  refused handler", oErr:description
   END
   ? "stop", oApp:Stop( 2000 ), oApp:Connections()
RETURN

STATIC FUNCTION Outer( oCtx, oNext )
   oCtx:Items()[ "seen" ] := "outer saw it"
RETURN oNext:Invoke( oCtx )

STATIC ASYNC FUNCTION Inner( oCtx, oNext )
   LOCAL xResult
   AAdd( s_aLog, "inner in" )
   xResult := AWAIT oNext:Invoke( oCtx )
   AAdd( s_aLog, "inner out" )
   oCtx:Response():SetHeader( "X-Inner", "done" )
RETURN xResult

STATIC ASYNC FUNCTION Slow( oCtx )
   AWAIT TaskDelay( 20 )
RETURN "slow " + LTrim( Str( oCtx:Route( "n" ) * 2 ) )

FUNCTION Plain( oCtx )
RETURN "plain " + oCtx:Request():Method()

STATIC ASYNC FUNCTION CreateItem( oCtx )
   LOCAL hItem := oCtx:Request():Json()
   AWAIT TaskYield()
RETURN Results():Created( "/api/items/3", { "id" => 3, "name" => hItem[ "name" ] } )

// The other results, PATCH, and what an endpoint carries (its name, metadata, handler) with the route values.
STATIC PROCEDURE MoreRoutes( oApp )
   oApp:Get( "/r/accepted", {|| Results():Accepted( { "queued" => .T. } ) } )
   oApp:Get( "/r/forbidden", {|| Results():Forbidden() } )
   oApp:Get( "/r/conflict", {|| Results():Conflict( "taken" ) } )
   oApp:Get( "/r/unprocessable", {|| Results():UnprocessableEntity( { "field" => "age" } ) } )
   oApp:Patch( "/patched/{id:int}", {| oCtx | "patched " + LTrim( Str( oCtx:Route( "id" ) ) ) } )
   oApp:Get( "/meta/{a}/{b}", @Meta() ):WithName( "meta" ):WithMetadata( "role", "reader" )
RETURN

STATIC FUNCTION Meta( oCtx )
   LOCAL oEnd := oCtx:Endpoint(), hValues := oCtx:RouteValues()
RETURN oEnd:Name() + " " + oEnd:Metadata( "role" ) + " " + IIF( oEnd:Metadata( "none" ) == NIL, "-", "?" ) + " " + ;
       ValType( oEnd:Handler() ) + " " + LTrim( Str( Len( hValues ) ) ) + " " + ;
       hValues[ "a" ] + hValues[ "b" ] + " " + ;
       IIF( oCtx:App():StoppingToken():IsCancellationRequested, "stopping", "running" )

STATIC FUNCTION Manual( oCtx )
   oCtx:Response():StatusCode := 299
   oCtx:Response():SetHeader( "X-Made", "by hand" )
   oCtx:Response():ContentType( "text/plain" )
   oCtx:Response():Write( "written " ):Write( "twice" )
RETURN NIL

STATIC FUNCTION Cookies( oCtx )
   LOCAL oReq := oCtx:Request(), oResp := oCtx:Response()
   oResp:SetCookie( "seen", "1", { "MaxAge" => 60, "HttpOnly" => .T., "SameSite" => "Lax" } )
   oResp:DeleteCookie( "old" )
RETURN oReq:Cookie( "sid" ) + "," + oReq:Cookie( "theme" ) + "," + oReq:Cookie( "empty" ) + "," + ;
       oReq:Cookie( "bare", "(none)" ) + "," + LTrim( Str( Len( oReq:Cookies() ) ) )

STATIC FUNCTION QueryText( oCtx )
   LOCAL oReq := oCtx:Request(), cOut := "[" + oReq:QueryString() + "]", cName
   FOR EACH cName IN HKeys( oReq:QueryAll() )
      cOut += " " + cName + "=" + ArrayText( oReq:QueryValues( cName ) )
   NEXT
RETURN cOut + " a:" + oReq:Query( "a", "-" ) + " z:" + oReq:Query( "z", "-" )

STATIC ASYNC FUNCTION FailLater( oCtx )
   AWAIT TaskDelay( 5 )
RETURN oCtx:Nothing()

STATIC ASYNC FUNCTION Lines( n )
   LOCAL i
   FOR i := 1 TO n
      AWAIT TaskDelay( 5 )
      YIELD "line " + LTrim( Str( i ) ) + ";"
   NEXT
RETURN

// The status, the fields a test looks at and the body of a request's response; HttpClient's error when it fails.
STATIC PROCEDURE Show( oClient, cBase, cMethod, cPath, xBody, aHeader )
   LOCAL oReq := HttpRequestMessage():New( cMethod, cBase + cPath, xBody ), oResp, cName, cText, oErr
   IF aHeader != NIL
      oReq:SetHeader( aHeader[ 1 ], aHeader[ 2 ] )
   ENDIF
   TRY
      oResp := oClient:Send( oReq )
   CATCH oErr
      ? " ", cMethod, cPath, "failed:", oErr:description
      RETURN
   END
   cText := "  " + cMethod + " " + cPath + " -> " + LTrim( Str( oResp:StatusCode() ) ) + " " + oResp:Reason()
   FOR EACH cName IN { "Content-Type", "Content-Length", "Transfer-Encoding", "Location", "Allow", "X-Api", ;
                       "X-Inner", "X-Made", "Content-Disposition" }
      IF oResp:Header( cName ) != NIL
         cText += " | " + cName + ": " + oResp:Header( cName )
      ENDIF
   NEXT
   AEval( oResp:Cookies(), {| c | cText += " | Set-Cookie: " + c } )
   ? cText
   IF Len( oResp:Body() ) > 200
      ? "    body of", LTrim( Str( Len( oResp:Body() ) ) ), "bytes:", Left( oResp:Body(), 9 ), "...", ;
        Right( oResp:Body(), 11 )
   ELSE
      ? "    [" + Printable( oResp:Body() ) + "]"
   ENDIF
RETURN

STATIC FUNCTION Printable( c )
   LOCAL cOut := "", i, n
   FOR i := 1 TO Len( c )
      n := Asc( SubStr( c, i, 1 ) )
      cOut += IIF( n < 32 .OR. n > 126, "\x" + HttpUtility():Hex( n ), Chr( n ) )
   NEXT
RETURN cOut

STATIC FUNCTION ArrayText( a )
   LOCAL c := "{", i
   FOR i := 1 TO Len( a )
      c += IIF( i == 1, "", "," ) + a[ i ]
   NEXT
RETURN c + "}"

STATIC FUNCTION LogText()
RETURN ArrayText( s_aLog )

// A middleware object: requests for /blocked are answered here, the others go on.
CLASS Gate
   METHOD New() INLINE Self
   METHOD Invoke( oCtx, oNext )
ENDCLASS

METHOD Invoke( oCtx, oNext ) CLASS Gate
   AAdd( s_aLog, "gate" )
   IF oCtx:Request():Path() == "/blocked"
      RETURN Results():Status( 403, "blocked by the gate" )
   ENDIF
RETURN oNext:Invoke( oCtx )

CLASS Greeter
   VAR Word
   METHOD New( cWord ) INLINE ::Word := cWord, Self
   METHOD Greet( oCtx ) INLINE ::Word + " from " + oCtx:Request():Path()
ENDCLASS

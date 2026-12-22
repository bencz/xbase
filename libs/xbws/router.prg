// The routes of a WebApplication (docs/libraries.md#routing): a tree of the patterns' segments, walked for a request's
// path once per request. At each segment a literal (its letter case aside) goes before a parameter with constraints,
// which goes before one without, which goes before a catch-all; a branch that leads to no route for the request's
// method gives way to the next (backtracking), and the methods of the routes whose patterns matched make a 405's Allow.
// An endpoint's handler is a block, a function reference, or { xTarget, cMethod } (a method of an object, or of the
// object a block makes for each request): the way endpoints of classes (controllers) register.
#include "xbws.ch"

// A parameter of an endpoint's pattern
#define P_DEPTH       1 // the segment it takes (from 1)
#define P_NAME        2
#define P_CONSTRAINTS 3 // { { cName, aArgs, cArgsText }, ... }
#define P_DEFAULT     4 // its value when the path ends before it (NIL: none)
#define P_OPTIONAL    5 // optional, or with a default: the path may end before it
#define P_CATCHALL    6 // the rest of the path, its segments joined with "/"

// A child of a node by a parameter: the text of its constraints (its key), the constraints, the node
#define C_KEY         1
#define C_CONSTRAINTS 2
#define C_NODE        3

STATIC s_oUtil
STATIC s_oCheck

INIT PROCEDURE RouterInit()
   s_oUtil := HttpUtility()
   s_oCheck := RouteConstraints()
RETURN

CLASS Router
   EXPORTED:
   METHOD New()
   // An endpoint for the methods cMethods ("GET", "GET,HEAD", "" or "*": any) and the pattern cPattern; the HTTP
   // subsystem's error 0 for a pattern that is not one, or a route of the same pattern and method mapped already.
   METHOD Add( cMethods, cPattern, xHandler, oGroup )
   // The route of a request: { oEndpoint, hValues } when one matched, { NIL, aAllow } when routes matched its path
   // but none its method, NIL when none matched; 400 for a path whose escapes are wrong.
   METHOD Match( cMethod, cPath )
   METHOD Endpoints() INLINE ::aEndpoints
   HIDDEN:
   VAR oRoot
   VAR aEndpoints INIT {}
   METHOD Walk( oNode, aSegs, nAt, aVals, cMethod, aAllow )
   METHOD CatchAll( oNode, aSegs, nAt, aVals, cMethod, aAllow )
   METHOD Child( oNode, aSegment )
   METHOD Answer( aNodes, oEndpoint )
ENDCLASS

METHOD New() CLASS Router
   ::oRoot := RouteNode():New()
RETURN Self

METHOD Add( cMethods, cPattern, xHandler, oGroup ) CLASS Router
   LOCAL oEndpoint := RouteEndpoint():New( cMethods, cPattern, xHandler, oGroup ), aNodes := { ::oRoot }, aSegment
   FOR EACH aSegment IN oEndpoint:Segments()
      AAdd( aNodes, ::Child( ATail( aNodes ), aSegment ) )
   NEXT
   ::Answer( aNodes, oEndpoint )
   AAdd( ::aEndpoints, oEndpoint )
RETURN oEndpoint

// The nodes the endpoint answers at: its own, and those before the segments the path may leave out (an optional
// tail, a catch-all).
METHOD Answer( aNodes, oEndpoint ) CLASS Router
   LOCAL i, cMethod, aParam
   FOR i := Len( aNodes ) TO 1 STEP -1
      FOR EACH cMethod IN oEndpoint:MethodList()
         IF ! aNodes[ i ]:SetEndpoint( cMethod, oEndpoint )
            oEndpoint:Refuse( "the route " + cMethod + " " + oEndpoint:Pattern() + " is mapped already" )
         ENDIF
      NEXT
      IF i == 1 .OR. ( aParam := oEndpoint:Segments()[ i - 1 ][ 2 ] ) == NIL .OR. ;
         ! ( aParam[ P_OPTIONAL ] .OR. aParam[ P_CATCHALL ] )
         EXIT
      ENDIF
   NEXT
RETURN NIL

// The child of a node for a segment ({ cLiteral, aParam }): a literal's, or a parameter's by the text of its
// constraints (routes that differ only in the names of their parameters share it).
METHOD Child( oNode, aSegment ) CLASS Router
   LOCAL aParam := aSegment[ 2 ], cKey := "", a, oChild
   IF aParam == NIL
      RETURN oNode:Literal( aSegment[ 1 ] )
   ENDIF
   FOR EACH a IN aParam[ P_CONSTRAINTS ]
      cKey += ":" + a[ 1 ] + IIF( Empty( a[ 2 ] ), "", "(" + a[ 3 ] + ")" )
   NEXT
   IF ( oChild := oNode:ParamChild( cKey, aParam[ P_CATCHALL ] ) ) == NIL
      oChild := RouteNode():New()
      oNode:AddParamChild( { cKey, aParam[ P_CONSTRAINTS ], oChild }, aParam[ P_CATCHALL ] )
   ENDIF
RETURN oChild

METHOD Match( cMethod, cPath ) CLASS Router
   LOCAL aSegs := cPath:Split( "/" ), aVals, aAllow := {}, i, oEndpoint
   // the path starts with "/" (its first piece empty); a trailing "/" is the path without it
   ADel( aSegs, 1 )
   ASize( aSegs, Len( aSegs ) - 1 )
   IF Len( aSegs ) > 0 .AND. ATail( aSegs ) == ""
      ASize( aSegs, Len( aSegs ) - 1 )
   ENDIF
   FOR i := 1 TO Len( aSegs )
      IF ( aSegs[ i ] := s_oUtil:UrlDecode( aSegs[ i ], .F. ) ) == NIL
         RETURN 400
      ENDIF
   NEXT
   aVals := Array( Len( aSegs ) + 1 )
   IF ( oEndpoint := ::Walk( ::oRoot, aSegs, 1, aVals, cMethod, aAllow ) ) != NIL
      RETURN { oEndpoint, oEndpoint:Values( aVals, Len( aSegs ) ) }
   ENDIF
RETURN IIF( Empty( aAllow ), NIL, { NIL, aAllow } )

METHOD Walk( oNode, aSegs, nAt, aVals, cMethod, aAllow ) CLASS Router
   LOCAL oFound, oChild, a, xValue
   IF nAt > Len( aSegs )
      IF ( oFound := oNode:Endpoint( cMethod, aAllow ) ) != NIL
         RETURN oFound
      ENDIF
   ELSE
      IF ( oChild := oNode:FindLiteral( aSegs[ nAt ] ) ) != NIL .AND. ;
         ( oFound := ::Walk( oChild, aSegs, nAt + 1, aVals, cMethod, aAllow ) ) != NIL
         RETURN oFound
      ENDIF
      FOR EACH a IN oNode:Params()
         IF ( xValue := s_oCheck:Check( a[ C_CONSTRAINTS ], aSegs[ nAt ] ) ) != NIL
            aVals[ nAt ] := xValue
            IF ( oFound := ::Walk( a[ C_NODE ], aSegs, nAt + 1, aVals, cMethod, aAllow ) ) != NIL
               RETURN oFound
            ENDIF
         ENDIF
      NEXT
   ENDIF
RETURN IIF( Empty( oNode:CatchAlls() ), NIL, ::CatchAll( oNode, aSegs, nAt, aVals, cMethod, aAllow ) )

// A catch-all child takes the rest of the path, its segments joined with "/" ("" when none is left).
METHOD CatchAll( oNode, aSegs, nAt, aVals, cMethod, aAllow ) CLASS Router
   LOCAL cRest := "", i, a, xValue, oFound
   FOR i := nAt TO Len( aSegs )
      cRest += IIF( i == nAt, "", "/" ) + aSegs[ i ]
   NEXT
   FOR EACH a IN oNode:CatchAlls()
      IF ( xValue := s_oCheck:Check( a[ C_CONSTRAINTS ], cRest ) ) != NIL .AND. ;
         ( oFound := a[ C_NODE ]:Endpoint( cMethod, aAllow ) ) != NIL
         aVals[ nAt ] := xValue
         RETURN oFound
      ENDIF
   NEXT
RETURN NIL

// A node of the routes' tree: its children by literal segment and by parameter, and its endpoints by method.
CLASS RouteNode
   EXPORTED:
   METHOD New()
   METHOD Literal( cText )
   METHOD FindLiteral( cText ) INLINE IIF( ::hLiterals == NIL, NIL, HGetDef( ::hLiterals, cText, NIL ) )
   METHOD Params() INLINE ::aParams
   METHOD CatchAlls() INLINE ::aCatchAlls
   METHOD ParamChild( cKey, lCatchAll )
   METHOD AddParamChild( aChild, lCatchAll )
   // .F. when the method has an endpoint already.
   METHOD SetEndpoint( cMethod, oEndpoint )
   // The endpoint of a method (HEAD's is GET's when it has none of its own; "*" any method's); without one the
   // node's methods are added to aAllow.
   METHOD Endpoint( cMethod, aAllow )
   HIDDEN:
   VAR hLiterals
   VAR aParams INIT {}
   VAR aCatchAlls INIT {}
   VAR hEndpoints
   METHOD AddAllowed( aAllow )
ENDCLASS

METHOD New() CLASS RouteNode
RETURN Self

METHOD Literal( cText ) CLASS RouteNode
   IF ::hLiterals == NIL
      ::hLiterals := { => }
      HCaseMatch( ::hLiterals, .F. )
   ENDIF
   IF ! cText $ ::hLiterals
      ::hLiterals[ cText ] := RouteNode():New()
   ENDIF
RETURN ::hLiterals[ cText ]

METHOD ParamChild( cKey, lCatchAll ) CLASS RouteNode
   LOCAL a
   FOR EACH a IN IIF( lCatchAll, ::aCatchAlls, ::aParams )
      IF a[ C_KEY ] == cKey
         RETURN a[ C_NODE ]
      ENDIF
   NEXT
RETURN NIL

// Parameters with constraints go before those without, each kind in the order they were mapped.
METHOD AddParamChild( aChild, lCatchAll ) CLASS RouteNode
   LOCAL aList := IIF( lCatchAll, ::aCatchAlls, ::aParams ), n := 0, i
   IF ! Empty( aChild[ C_CONSTRAINTS ] )
      FOR i := 1 TO Len( aList )
         IF Empty( aList[ i ][ C_CONSTRAINTS ] )
            n := i
            EXIT
         ENDIF
      NEXT
   ENDIF
   IF n == 0
      AAdd( aList, aChild )
   ELSE
      AIns( ASize( aList, Len( aList ) + 1 ), n )
      aList[ n ] := aChild
   ENDIF
RETURN NIL

METHOD SetEndpoint( cMethod, oEndpoint ) CLASS RouteNode
   IF ::hEndpoints == NIL
      ::hEndpoints := { => }
   ENDIF
   IF cMethod $ ::hEndpoints
      RETURN .F.
   ENDIF
   ::hEndpoints[ cMethod ] := oEndpoint
RETURN .T.

METHOD Endpoint( cMethod, aAllow ) CLASS RouteNode
   LOCAL oFound
   IF ::hEndpoints == NIL
      RETURN NIL
   ENDIF
   IF ( oFound := HGetDef( ::hEndpoints, cMethod, NIL ) ) == NIL .AND. cMethod == "HEAD"
      oFound := HGetDef( ::hEndpoints, "GET", NIL )
   ENDIF
   IF oFound == NIL
      oFound := HGetDef( ::hEndpoints, "*", NIL )
   ENDIF
   IF oFound == NIL
      ::AddAllowed( aAllow )
   ENDIF
RETURN oFound

METHOD AddAllowed( aAllow ) CLASS RouteNode
   LOCAL cKey
   FOR EACH cKey IN HKeys( ::hEndpoints )
      IF AScan( aAllow, cKey ) == 0
         AAdd( aAllow, cKey )
      ENDIF
      IF cKey == "GET" .AND. AScan( aAllow, "HEAD" ) == 0
         AAdd( aAllow, "HEAD" )
      ENDIF
   NEXT
RETURN NIL

// A route: its methods, pattern (its segments: { cLiteral, NIL } or { cText, aParam }), handler, and the middleware of
// its groups, which runs before the handler.
CLASS RouteEndpoint
   EXPORTED:
   METHOD New( cMethods, cPattern, xHandler, oGroup )
   METHOD Pattern() INLINE ::cPattern
   METHOD Segments() INLINE ::aSegments
   METHOD MethodList() INLINE ::aMethods
   METHOD Handler() INLINE ::xHandler
   // The RouteGroup it was mapped in (NIL: the application's own routes).
   METHOD ParentGroup() INLINE ::oGroup
   // A name of the route's, for the program's own use (links, logs); Self.
   METHOD WithName( cName ) INLINE ::cName := cName, Self
   METHOD Name() INLINE ::cName
   // Data the program attaches to the route (an authorization policy, a description): Self.
   METHOD WithMetadata( cKey, xValue ) INLINE ::hMetadata[ cKey ] := xValue, Self
   METHOD Metadata( cKey ) INLINE HGetDef( ::hMetadata, cKey, NIL )
   // The route values of a match: each parameter's value (past the path's end its default, none when optional, ""
   // for a catch-all).
   METHOD Values( aVals, nSegs )
   // Runs the route's group middleware, then the handler: the handler's result (a task of it).
   ASYNC METHOD Invoke( oCtx )
   // Runs the handler (the end of the chain of its groups' middleware).
   METHOD Dispatch( oCtx )
   // The chain of its groups' middleware, made when the application starts: Self.
   METHOD PrepareChain( aMiddleware )
   // Raises the error of a pattern that cannot be mapped.
   METHOD Refuse( cWhy ) INLINE s_oUtil:Fail( 0, cWhy, "ROUTER:ADD" )
   HIDDEN:
   VAR cPattern
   VAR aSegments INIT {}
   VAR aMethods INIT {}
   VAR xHandler
   VAR oGroup
   VAR cName
   VAR hMetadata INIT { => }
   VAR aParams INIT {}
   VAR oFirst
   METHOD ParsePattern()
   METHOD ParseParam( nDepth, cText )
ENDCLASS

METHOD New( cMethods, cPattern, xHandler, oGroup ) CLASS RouteEndpoint
   LOCAL cMethod
   ::cPattern := cPattern
   ::xHandler := xHandler
   ::oGroup := oGroup
   IF ValType( cPattern ) != "C" .OR. ! Left( cPattern, 1 ) == "/"
      ::Refuse( "a route's pattern starts with /" )
   ELSEIF ! ValType( xHandler ) $ "BS" .AND. ! ( ValType( xHandler ) == "A" .AND. Len( xHandler ) == 2 .AND. ;
                                               ValType( xHandler[ 2 ] ) == "C" )
      ::Refuse( "a handler is a block, a function reference or { object, method }" )
   ENDIF
   FOR EACH cMethod IN IIF( Empty( cMethods ), { "*" }, Upper( cMethods ):Split( "," ) )
      IF ! Empty( cMethod := AllTrim( cMethod ) ) .AND. AScan( ::aMethods, cMethod ) == 0
         AAdd( ::aMethods, cMethod )
      ENDIF
   NEXT
   ::ParsePattern()
RETURN Self

// The segments between the slashes (a trailing slash adds none): literals, and parameters in braces that take whole
// segments; once one is optional (or has a default) the others after it must be too; a catch-all comes last.
METHOD ParsePattern() CLASS RouteEndpoint
   LOCAL aPieces := ::cPattern:Split( "/" ), cSeg, aParam, lOptional := .F., nLast, i
   nLast := Len( aPieces )
   IF nLast > 1 .AND. aPieces[ nLast ] == ""
      nLast--
   ENDIF
   FOR i := 2 TO nLast
      cSeg := aPieces[ i ]
      aParam := NIL
      IF Left( cSeg, 1 ) == "{" .AND. Right( cSeg, 1 ) == "}"
         aParam := ::ParseParam( i - 1, SubStr( cSeg, 2, Len( cSeg ) - 2 ) )
      ELSEIF "{" $ cSeg .OR. "}" $ cSeg .OR. cSeg == ""
         ::Refuse( "a parameter takes a whole segment: " + ::cPattern )
      ENDIF
      IF lOptional .AND. ( aParam == NIL .OR. ! aParam[ P_OPTIONAL ] )
         ::Refuse( "only optional parameters may follow an optional one: " + ::cPattern )
      ELSEIF aParam != NIL .AND. aParam[ P_CATCHALL ] .AND. i != nLast
         ::Refuse( "a catch-all parameter must be the last segment: " + ::cPattern )
      ENDIF
      lOptional := aParam != NIL .AND. aParam[ P_OPTIONAL ]
      AAdd( ::aSegments, { cSeg, aParam } )
   NEXT
RETURN NIL

// The text inside a segment's braces: [*]name[:constraint...][?][=default] ("id:int:min(1)", "page=1", "slug?",
// "*path").
METHOD ParseParam( nDepth, cText ) CLASS RouteEndpoint
   LOCAL aParam := { nDepth, "", {}, NIL, .F., .F. }, nAt, cPart, cWhole := cText
   IF Left( cText, 1 ) == "*"
      aParam[ P_CATCHALL ] := .T.
      cText := IIF( Left( cText, 2 ) == "**", SubStr( cText, 3 ), SubStr( cText, 2 ) )
   ENDIF
   IF ( nAt := At( "=", cText ) ) > 0
      aParam[ P_DEFAULT ] := SubStr( cText, nAt + 1 )
      aParam[ P_OPTIONAL ] := .T.
      cText := Left( cText, nAt - 1 )
   ENDIF
   IF Right( cText, 1 ) == "?"
      aParam[ P_OPTIONAL ] := .T.
      cText := Left( cText, Len( cText ) - 1 )
   ENDIF
   nAt := At( ":", cText )
   aParam[ P_NAME ] := IIF( nAt == 0, cText, Left( cText, nAt - 1 ) )
   IF Empty( aParam[ P_NAME ] ) .OR. " " $ aParam[ P_NAME ]
      ::Refuse( "a parameter has a name: {" + cWhole + "}" )
   ENDIF
   IF nAt > 0
      FOR EACH cPart IN SubStr( cText, nAt + 1 ):Split( ":" )
         AAdd( aParam[ P_CONSTRAINTS ], s_oCheck:Parse( cPart ) )
      NEXT
   ENDIF
   IF aParam[ P_DEFAULT ] != NIL .AND. ;
      ( aParam[ P_DEFAULT ] := s_oCheck:Check( aParam[ P_CONSTRAINTS ], aParam[ P_DEFAULT ] ) ) == NIL
      ::Refuse( "a default breaks its parameter's constraints: {" + cWhole + "}" )
   ENDIF
   AAdd( ::aParams, aParam )
RETURN aParam

METHOD Values( aVals, nSegs ) CLASS RouteEndpoint
   LOCAL hOut := { => }, a, nDepth
   FOR EACH a IN ::aParams
      nDepth := a[ P_DEPTH ]
      IF ( nDepth <= nSegs .OR. a[ P_CATCHALL ] .AND. nDepth == nSegs + 1 ) .AND. aVals[ nDepth ] != NIL
         hOut[ a[ P_NAME ] ] := aVals[ nDepth ]
      ELSEIF a[ P_DEFAULT ] != NIL
         hOut[ a[ P_NAME ] ] := a[ P_DEFAULT ]
      ELSEIF a[ P_CATCHALL ]
         hOut[ a[ P_NAME ] ] := "" // the path ended before it
      ENDIF
   NEXT
RETURN hOut

METHOD PrepareChain( aMiddleware ) CLASS RouteEndpoint
   ::oFirst := IIF( Empty( aMiddleware ), NIL, NextMiddleware():Chain( aMiddleware, Self ) )
RETURN Self

ASYNC METHOD Invoke( oCtx ) CLASS RouteEndpoint
   IF ::oFirst == NIL
      RETURN AWAIT ::Dispatch( oCtx )
   ENDIF
RETURN AWAIT ::oFirst:Invoke( oCtx )

METHOD Dispatch( oCtx ) CLASS RouteEndpoint
   LOCAL xTarget
   IF ValType( ::xHandler ) != "A"
      RETURN Eval( ::xHandler, oCtx )
   ENDIF
   xTarget := ::xHandler[ 1 ]
   IF ValType( xTarget ) $ "BS"
      xTarget := Eval( xTarget, oCtx ) // an object for this request (a controller)
   ENDIF
RETURN ObjSend( xTarget, ::xHandler[ 2 ], oCtx )

// The constraints of route parameters: their text read when a route is mapped, a segment checked against them.
CLASS RouteConstraints
   EXPORTED:
   // { cName, aArgs (numbers), cArgsText } of a constraint's text ("min(1)"); an error for one not known or whose
   // arguments are wrong.
   METHOD Parse( cText )
   // The value a segment gives under constraints (converted by int, long, double, decimal, float and bool), NIL when
   // it breaks one of them. int and long: an optional minus and up to 18 digits; double, decimal and float: digits
   // with an optional point and fraction; bool: true or false; alpha: ASCII letters; guid: 8-4-4-4-12 hexadecimal
   // digits. min, max and range compare the number (an integer's, without a constraint that converts), length,
   // minlength and maxlength the length in bytes.
   METHOD Check( aConstraints, cValue )
   HIDDEN:
   METHOD IsNumber( cValue, lFraction )
   METHOD IsAlpha( cValue )
   METHOD IsGuid( cValue )
ENDCLASS

METHOD Parse( cText ) CLASS RouteConstraints
   LOCAL nOpen := At( "(", cText ), cName, cArgs := "", aArgs := {}, c, nArgs := 0
   IF nOpen > 0
      IF ! Right( cText, 1 ) == ")"
         s_oUtil:Fail( 0, "a constraint's arguments end with ): " + cText, "ROUTER:ADD" )
      ENDIF
      cName := Lower( Left( cText, nOpen - 1 ) )
      cArgs := SubStr( cText, nOpen + 1, Len( cText ) - nOpen - 1 )
      FOR EACH c IN cArgs:Split( "," )
         AAdd( aArgs, Val( AllTrim( c ) ) )
      NEXT
   ELSE
      cName := Lower( cText )
   ENDIF
   SWITCH cName
   CASE "int"
   CASE "long"
   CASE "double"
   CASE "decimal"
   CASE "float"
   CASE "bool"
   CASE "alpha"
   CASE "guid"
      EXIT
   CASE "min"
   CASE "max"
   CASE "minlength"
   CASE "maxlength"
      nArgs := 1
      EXIT
   CASE "range"
      nArgs := 2
      EXIT
   CASE "length"
      nArgs := IIF( Len( aArgs ) == 2, 2, 1 )
      EXIT
   OTHERWISE
      s_oUtil:Fail( 0, "a constraint not known: " + cText, "ROUTER:ADD" )
   ENDSWITCH
   IF Len( aArgs ) != nArgs
      s_oUtil:Fail( 0, "a constraint's arguments are wrong: " + cText, "ROUTER:ADD" )
   ENDIF
RETURN { cName, aArgs, cArgs }

METHOD Check( aConstraints, cValue ) CLASS RouteConstraints
   LOCAL xValue := cValue, a, nLen := Len( cValue )
   FOR EACH a IN aConstraints
      SWITCH a[ 1 ]
      CASE "int"
      CASE "long"
         IF ! ::IsNumber( cValue, .F. )
            RETURN NIL
         ENDIF
         xValue := Val( cValue )
         EXIT
      CASE "double"
      CASE "decimal"
      CASE "float"
         IF ! ::IsNumber( cValue, .T. )
            RETURN NIL
         ENDIF
         xValue := Val( cValue )
         EXIT
      CASE "bool"
         IF Lower( cValue ) == "true"
            xValue := .T.
         ELSEIF Lower( cValue ) == "false"
            xValue := .F.
         ELSE
            RETURN NIL
         ENDIF
         EXIT
      CASE "alpha"
         IF ! ::IsAlpha( cValue )
            RETURN NIL
         ENDIF
         EXIT
      CASE "guid"
         IF ! ::IsGuid( cValue )
            RETURN NIL
         ENDIF
         EXIT
      CASE "min"
      CASE "max"
      CASE "range"
         IF ValType( xValue ) == "C" // an integer's digits: the number is compared
            IF ! ::IsNumber( cValue, .F. )
               RETURN NIL
            ENDIF
            xValue := Val( cValue )
         ENDIF
         IF ValType( xValue ) != "N" .OR. a[ 1 ] == "min" .AND. xValue < a[ 2 ][ 1 ] .OR. ;
            a[ 1 ] == "max" .AND. xValue > a[ 2 ][ 1 ] .OR. ;
            a[ 1 ] == "range" .AND. ( xValue < a[ 2 ][ 1 ] .OR. xValue > a[ 2 ][ 2 ] )
            RETURN NIL
         ENDIF
         EXIT
      CASE "length"
         IF IIF( Len( a[ 2 ] ) == 1, nLen != a[ 2 ][ 1 ], nLen < a[ 2 ][ 1 ] .OR. nLen > a[ 2 ][ 2 ] )
            RETURN NIL
         ENDIF
         EXIT
      CASE "minlength"
         IF nLen < a[ 2 ][ 1 ]
            RETURN NIL
         ENDIF
         EXIT
      CASE "maxlength"
         IF nLen > a[ 2 ][ 1 ]
            RETURN NIL
         ENDIF
         EXIT
      ENDSWITCH
   NEXT
RETURN xValue

// An optional minus, then up to 18 digits; with lFraction a point and more digits may follow them.
METHOD IsNumber( cValue, lFraction ) CLASS RouteConstraints
   LOCAL i, c, nDigits := 0, lPoint := .F., nStart := IIF( Left( cValue, 1 ) == "-", 2, 1 )
   FOR i := nStart TO Len( cValue )
      c := Asc( SubStr( cValue, i, 1 ) )
      IF c >= 48 .AND. c <= 57
         nDigits++
      ELSEIF c == 46 .AND. lFraction .AND. ! lPoint .AND. nDigits > 0 .AND. i < Len( cValue )
         lPoint := .T.
      ELSE
         RETURN .F.
      ENDIF
   NEXT
RETURN nDigits > 0 .AND. ( lFraction .OR. nDigits <= 18 )

METHOD IsAlpha( cValue ) CLASS RouteConstraints
   LOCAL i, c
   FOR i := 1 TO Len( cValue )
      c := Asc( SubStr( cValue, i, 1 ) )
      IF ! ( c >= 65 .AND. c <= 90 .OR. c >= 97 .AND. c <= 122 )
         RETURN .F.
      ENDIF
   NEXT
RETURN Len( cValue ) > 0

// 8-4-4-4-12 hexadecimal digits: the dashes at their places and nowhere else, the 32 digits read 8 at a time.
METHOD IsGuid( cValue ) CLASS RouteConstraints
   LOCAL cDigits := StrTran( cValue, "-", "" ), i
   IF Len( cValue ) != 36 .OR. Len( cDigits ) != 32 .OR. ;
      ! SubStr( cValue, 9, 1 ) + SubStr( cValue, 14, 1 ) + SubStr( cValue, 19, 1 ) + SubStr( cValue, 24, 1 ) == "----"
      RETURN .F.
   ENDIF
   FOR i := 1 TO 32 STEP 8
      IF s_oUtil:HexValue( SubStr( cDigits, i, 8 ) ) == NIL
         RETURN .F.
      ENDIF
   NEXT
RETURN .T.

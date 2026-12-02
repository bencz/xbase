// The engine: the window, the loop that updates the scene on top at a fixed 60 steps a second and draws it, the
// scene stack, the input and the assets. A scene (Scene) is what the game shows: the title, a level, a pause.

#define STEP_SECONDS   ( 1 / 60 )
#define MAX_CATCH_UP   5            // steps at most after a slow frame: the game slows down rather than freezing

CLASS Engine
   VAR oSdl, oWindow, oCanvas, oInput, oAssets, oEvents
   VAR aScenes INIT {}
   VAR nWidth, nHeight
   VAR lRunning INIT .F.
   VAR nFrame INIT 0
   VAR nMaxFrames INIT 0
   VAR cShot INIT ""
   VAR lOffscreen INIT .F.
   METHOD Init( nWidth, nHeight, lOffscreen, nMaxFrames, cShot )
   METHOD Open( nScale, cTitle, cAssets, hKeys, cScript )
   METHOD Run( oScene )
   METHOD Push( oScene )
   METHOD Pop()
   METHOD Switch( oScene )
   METHOD Top()                  INLINE ATail( ::aScenes )
   METHOD Quit()                 INLINE ::lRunning := .F., NIL
   METHOD Shutdown()
ENDCLASS

// The screen's logical size, and the options of a run without a window (offscreen, how many frames, the last one's
// picture).
METHOD Init( nWidth, nHeight, lOffscreen, nMaxFrames, cShot ) CLASS Engine
   ::nWidth := nWidth
   ::nHeight := nHeight
   ::lOffscreen := lOffscreen
   ::nMaxFrames := nMaxFrames
   ::cShot := cShot
RETURN Self

// SDL started, the window (`nScale` times the logical size), the assets' folder, the input's keys (`hKeys`: the
// game's actions and their keys' names) and its script. What it made before an error stays for Shutdown.
METHOD Open( nScale, cTitle, cAssets, hKeys, cScript ) CLASS Engine
   ::oSdl := SdlSystem():New( ::lOffscreen )
   ::oWindow := SdlWindow():New( cTitle, ::nWidth * nScale, ::nHeight * nScale )
   ::oWindow:oRenderer:Logical( ::nWidth, ::nHeight )
   ::oWindow:oRenderer:VSync( .T. )
   ::oCanvas := Canvas():New( ::oWindow:oRenderer, ::nWidth, ::nHeight )
   ::oAssets := Assets():New( ::oWindow:oRenderer, cAssets, ::oSdl:BasePath() )
   ::oInput := Input():New( SdlKeyboard():New(), hKeys, cScript )
   ::oEvents := ::oSdl:Events()
RETURN Self

// The loop: events, then as many fixed steps as the time passed asks (one a frame without a window: the frames are
// counted, not timed), then a drawing. The scene on top gets the steps; every scene of the stack is drawn, the lowest
// first, so a pause shows over its level.
METHOD Run( oScene ) CLASS Engine
   LOCAL nLast, nNow, nAhead := 0, nSteps, k, oScene2
   ::Push( oScene )
   nLast := ::oSdl:Millis() // after the first scene loaded its pictures: no catching up for that time
   ::lRunning := .T.
   DO WHILE ::lRunning .AND. ! Empty( ::aScenes )
      ::oEvents:Poll()
      IF ::oEvents:lQuit
         EXIT
      ENDIF
      ::oInput:Update( ::oEvents:aKeys, ::nFrame )
      IF ::lOffscreen
         nSteps := 1
      ELSE
         nNow := ::oSdl:Millis()
         nAhead += ( nNow - nLast ) / 1000
         nLast := nNow
         nSteps := Min( Int( nAhead / STEP_SECONDS ), MAX_CATCH_UP )
         nAhead := IIf( nSteps == MAX_CATCH_UP, 0, nAhead - nSteps * STEP_SECONDS )
      ENDIF
      FOR k := 1 TO nSteps
         IF Empty( ::aScenes ) .OR. ! ::lRunning
            EXIT
         ENDIF
         ::Top():Update( STEP_SECONDS )
         ::oInput:Consume()
      NEXT
      ::oCanvas:Begin()
      FOR EACH oScene2 IN ::aScenes
         oScene2:Draw( ::oCanvas )
      NEXT
      ::nFrame++
      IF ::nMaxFrames > 0 .AND. ::nFrame >= ::nMaxFrames
         ::oCanvas:Finish( ::cShot )
         EXIT
      ENDIF
      ::oCanvas:Finish()
      IF nSteps == 0 .AND. ! ::lOffscreen
         ::oSdl:Delay( 1 )
      ENDIF
   ENDDO
RETURN NIL

METHOD Push( oScene ) CLASS Engine
   oScene:oEngine := Self
   AAdd( ::aScenes, oScene )
   oScene:Enter()
RETURN oScene

METHOD Pop() CLASS Engine
   LOCAL oScene := ATail( ::aScenes )
   IF oScene != NIL
      ASize( ::aScenes, Len( ::aScenes ) - 1 )
      oScene:Leave()
   ENDIF
RETURN oScene

// The stack's scenes all replaced by one (the title after a game, the next level).
METHOD Switch( oScene ) CLASS Engine
   DO WHILE ! Empty( ::aScenes )
      ::Pop()
   ENDDO
RETURN ::Push( oScene )

// The textures and the window given back to SDL, in that order, then SDL stopped.
METHOD Shutdown() CLASS Engine
   DO WHILE ! Empty( ::aScenes )
      ::Pop()
   ENDDO
   IF ::oAssets != NIL
      ::oAssets:Free()
   ENDIF
   IF ::oWindow != NIL
      ::oWindow:Destroy()
   ENDIF
   IF ::oSdl != NIL
      ::oSdl:Quit()
   ENDIF
RETURN NIL

// What the game shows and runs: entered when it goes on the stack, updated a step at a time while on top, drawn every
// frame while on the stack, left when it comes off.
ABSTRACT CLASS Scene
   VAR oEngine
   METHOD Enter()                INLINE NIL
   METHOD Leave()                INLINE NIL
   METHOD Update( nDt )          ABSTRACT
   METHOD Draw( oCanvas )        ABSTRACT
ENDCLASS

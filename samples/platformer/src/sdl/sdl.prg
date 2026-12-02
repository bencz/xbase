// The SDL3 wrappers: classes over the C functions of sdl3.ch, which the engine uses (src/engine). Each keeps the C
// handles it owns and gives xBase values: numbers, logicals, strings and objects of these classes. A failed call is an
// error of the subsystem SDL with SDL's own message (SdlFail), which the program's sequence recovers.
#include "sdl3.ch"

// SDL itself: started for video (the offscreen driver when asked: no window shows, the frames are still drawn), stopped
// at the end; its clock in milliseconds and the folder the program runs from.
CLASS SdlSystem
   METHOD Init( lOffscreen )
   METHOD Quit()           INLINE SDL_Quit()
   METHOD Millis()         INLINE SDL_GetTicksNS() / 1000000
   METHOD Delay( nMs )     INLINE SDL_Delay( Max( 0, Int( nMs ) ) )
   METHOD BasePath()       INLINE IIf( Empty( SDL_GetBasePath() ), "", SDL_GetBasePath() )
   METHOD Events()         INLINE SdlEventQueue():New()
ENDCLASS

METHOD Init( lOffscreen ) CLASS SdlSystem
   IF lOffscreen
      SDL_SetHint( SDL_HINT_VIDEO_DRIVER, "offscreen" )
   ENDIF
   IF ! SDL_Init( SDL_INIT_VIDEO )
      SdlFail( "SDL_Init" )
   ENDIF
RETURN Self

// A window and the renderer that draws into it. The renderer works in a logical size of its own, letterboxed into the
// window whatever its size, and is destroyed before the window.
CLASS SdlWindow
   VAR pWindow, oRenderer
   METHOD Init( cTitle, nWidth, nHeight )
   METHOD Destroy()
ENDCLASS

METHOD Init( cTitle, nWidth, nHeight ) CLASS SdlWindow
   LOCAL pWindow, pRenderer
   IF ! SDL_CreateWindowAndRenderer( cTitle, nWidth, nHeight, SDL_WINDOW_RESIZABLE, @pWindow, @pRenderer )
      SdlFail( "SDL_CreateWindowAndRenderer" )
   ENDIF
   ::pWindow := pWindow
   ::oRenderer := SdlRenderer():New( pRenderer )
RETURN Self

METHOD Destroy() CLASS SdlWindow
   IF ::oRenderer != NIL
      ::oRenderer:Destroy()
      ::oRenderer := NIL
   ENDIF
   IF ::pWindow != NIL
      SDL_DestroyWindow( ::pWindow )
      ::pWindow := NIL
   ENDIF
RETURN NIL

// The renderer: colors, rectangles, textures (a part of one into a rectangle, mirrored when asked), SDL's own 8x8
// text, and a copy of what it drew saved as a BMP file. Two rectangles of C memory are kept for every call: drawing
// makes no new objects. A frame is drawn into a texture of the logical size, then that texture scaled to the window
// whole: scaled one by one, side by side pictures would leave seams between them at a window size that is no whole
// multiple of the logical one.
CLASS SdlRenderer
   VAR pRenderer, oSrc, oDst, oFrame
   METHOD Init( pRenderer )
   METHOD Logical( nWidth, nHeight )
   METHOD BeginFrame()
   METHOD EndFrame( cShot )
   METHOD VSync( lOn )                INLINE SDL_SetRenderVSync( ::pRenderer, IIf( lOn, 1, 0 ) )
   METHOD Color( nR, nG, nB, nA )     INLINE SDL_SetRenderDrawColor( ::pRenderer, nR, nG, nB, ;
                                                                     IIf( nA == NIL, 255, nA ) )
   METHOD Scale( nScale )             INLINE SDL_SetRenderScale( ::pRenderer, nScale, nScale )
   METHOD Clear()                     INLINE SDL_RenderClear( ::pRenderer )
   METHOD Present()                   INLINE SDL_RenderPresent( ::pRenderer )
   METHOD FillRect( nX, nY, nW, nH )
   METHOD Texture( oTexture, nSX, nSY, nSW, nSH, nDX, nDY, nDW, nDH, lFlip )
   METHOD Text( nX, nY, cText )       INLINE SDL_RenderDebugText( ::pRenderer, nX, nY, cText )
   METHOD LoadTexture( cFile )
   METHOD SaveBMP( cFile )
   METHOD Destroy()
ENDCLASS

METHOD Init( pRenderer ) CLASS SdlRenderer
   ::pRenderer := pRenderer
   ::oSrc := SDL_FRect():New()
   ::oDst := SDL_FRect():New()
   SDL_SetRenderDrawBlendMode( pRenderer, SDL_BLENDMODE_BLEND )
RETURN Self

METHOD Logical( nWidth, nHeight ) CLASS SdlRenderer
   LOCAL pFrame
   IF ! SDL_SetRenderLogicalPresentation( ::pRenderer, nWidth, nHeight, SDL_LOGICAL_PRESENTATION_LETTERBOX )
      SdlFail( "SDL_SetRenderLogicalPresentation" )
   ENDIF
   pFrame := SDL_CreateTexture( ::pRenderer, SDL_PIXELFORMAT_ARGB8888, SDL_TEXTUREACCESS_TARGET, nWidth, nHeight )
   IF pFrame == NIL
      SdlFail( "SDL_CreateTexture" )
   ENDIF
   ::oFrame := SdlTexture():New( pFrame )
RETURN NIL

// What is drawn from now on goes into the frame's texture.
METHOD BeginFrame() CLASS SdlRenderer
   SDL_SetRenderTarget( ::pRenderer, ::oFrame:pTexture )
RETURN NIL

// The frame's texture onto the window, whole, then shown (and saved first as the BMP file `cShot` when given: the
// window as the player sees it).
METHOD EndFrame( cShot ) CLASS SdlRenderer
   SDL_SetRenderTarget( ::pRenderer, NIL )
   ::Color( 0, 0, 0 )
   ::Clear()
   ::oDst:New( 0, 0, ::oFrame:nWidth, ::oFrame:nHeight )
   SDL_RenderTexture( ::pRenderer, ::oFrame:pTexture, NIL, ::oDst )
   IF ! Empty( cShot )
      ::SaveBMP( cShot )
   ENDIF
RETURN ::Present()

METHOD FillRect( nX, nY, nW, nH ) CLASS SdlRenderer
   ::oDst:New( nX, nY, nW, nH )
RETURN SDL_RenderFillRect( ::pRenderer, ::oDst )

METHOD Texture( oTexture, nSX, nSY, nSW, nSH, nDX, nDY, nDW, nDH, lFlip ) CLASS SdlRenderer
   ::oSrc:New( nSX, nSY, nSW, nSH )
   ::oDst:New( nDX, nDY, nDW, nDH )
RETURN SDL_RenderTextureRotated( ::pRenderer, oTexture:pTexture, ::oSrc, ::oDst, 0, NIL, ;
                                 IIf( lFlip == .T., SDL_FLIP_HORIZONTAL, SDL_FLIP_NONE ) )

METHOD LoadTexture( cFile ) CLASS SdlRenderer
   LOCAL pSurface := SDL_LoadPNG( cFile ), pTexture
   IF pSurface == NIL
      SdlFail( "SDL_LoadPNG " + cFile )
   ENDIF
   pTexture := SDL_CreateTextureFromSurface( ::pRenderer, pSurface )
   SDL_DestroySurface( pSurface )
   IF pTexture == NIL
      SdlFail( "SDL_CreateTextureFromSurface " + cFile )
   ENDIF
RETURN SdlTexture():New( pTexture )

METHOD SaveBMP( cFile ) CLASS SdlRenderer
   LOCAL pSurface := SDL_RenderReadPixels( ::pRenderer, NIL ), lSaved
   IF pSurface == NIL
      SdlFail( "SDL_RenderReadPixels" )
   ENDIF
   lSaved := SDL_SaveBMP( pSurface, cFile )
   SDL_DestroySurface( pSurface )
   IF ! lSaved
      SdlFail( "saving " + cFile )
   ENDIF
RETURN NIL

METHOD Destroy() CLASS SdlRenderer
   IF ::oFrame != NIL
      ::oFrame:Destroy()
      ::oFrame := NIL
   ENDIF
   IF ::pRenderer != NIL
      SDL_DestroyRenderer( ::pRenderer )
      ::pRenderer := NIL
   ENDIF
RETURN NIL

// A texture (loaded from a PNG file, or the frame drawn into): its size, drawn without smoothing (pixel art).
CLASS SdlTexture
   VAR pTexture, nWidth, nHeight
   METHOD Init( pTexture )
   METHOD Destroy()
ENDCLASS

METHOD Init( pTexture ) CLASS SdlTexture
   LOCAL nW := 0, nH := 0
   ::pTexture := pTexture
   SDL_GetTextureSize( pTexture, @nW, @nH )
   ::nWidth := nW
   ::nHeight := nH
   SDL_SetTextureScaleMode( pTexture, SDL_SCALEMODE_NEAREST )
RETURN Self

METHOD Destroy() CLASS SdlTexture
   IF ::pTexture != NIL
      SDL_DestroyTexture( ::pTexture )
      ::pTexture := NIL
   ENDIF
RETURN NIL

// The events SDL queued since the last look: whether the window was closed, and the keys pressed (their scancodes).
CLASS SdlEventQueue
   VAR oEvent
   VAR lQuit INIT .F.
   VAR aKeys INIT {}
   METHOD Init()                 INLINE ::oEvent := SDL_Event():New(), Self
   METHOD Poll()
ENDCLASS

METHOD Poll() CLASS SdlEventQueue
   ::lQuit := .F.
   ASize( ::aKeys, 0 )
   DO WHILE SDL_PollEvent( ::oEvent )
      SWITCH ::oEvent:type
      CASE SDL_EVENT_QUIT
         ::lQuit := .T.
         EXIT
      CASE SDL_EVENT_KEY_DOWN
         IF ! ::oEvent:key:repeat
            AAdd( ::aKeys, ::oEvent:key:scancode )
         ENDIF
         EXIT
      ENDSWITCH
   ENDDO
RETURN Self

// The keyboard as SDL sees it now: whether a key (its scancode) is held, SDL keeping the array for the program's life;
// and the scancodes of the keys by name (SDL_scancode.h's SDL_SCANCODE_* values), for the program to bind keys by
// name.
CLASS SdlKeyboard
   VAR aState
   VAR hScancodes INIT { "A" => 4, "D" => 7, "J" => 13, "K" => 14, "P" => 19, "S" => 22, "W" => 26, "X" => 27, ;
                         "Z" => 29, "RETURN" => 40, "ESCAPE" => 41, "SPACE" => 44, "RIGHT" => 79, "LEFT" => 80, ;
                         "DOWN" => 81, "UP" => 82 }
   METHOD Init()
   METHOD Held( nScancode )      INLINE nScancode >= 0 .AND. nScancode < Len( ::aState ) .AND. ;
                                        ::aState:AtC( nScancode )
   METHOD Scancode( cName )      INLINE IIf( cName $ ::hScancodes, ::hScancodes[ cName ], -1 )
ENDCLASS

METHOD Init() CLASS SdlKeyboard
   LOCAL nKeys := 0, pState := SDL_GetKeyboardState( @nKeys )
   ::aState := pState:AsArray( nKeys )
RETURN Self

// An error of SDL: `cWhat` failed, SDL_GetError() says why.
STATIC FUNCTION SdlFail( cWhat )
RETURN Failure():Raise( "SDL", cWhat + ": " + SDL_GetError() )

// The program's errors (SDL's, a level's file, a script's): an error of `cSubsystem` that stops what runs, up to the
// sequence of the program's start, which shows it.
CLASS Failure
   METHOD Raise( cSubsystem, cText )
ENDCLASS

METHOD Raise( cSubsystem, cText ) CLASS Failure
   LOCAL oError := ErrorNew()
   oError:subSystem := cSubsystem
   oError:description := cText
   oError:severity := 2
   Break( oError )
RETURN NIL

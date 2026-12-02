// The part of SDL3 (3.4 and later: SDL_LoadPNG) the game calls, declared for the FFI (docs/ffi.md) from SDL's own
// headers: its structures, the functions with their C types, and the constants the game passes. Only the wrapper
// classes of src/sdl include it: the rest of the game talks to those classes.

#ifndef SDL3_CH
#define SDL3_CH

#ifdef __PLATFORM__WINDOWS
   #define SDL_LIBRARY LIBRARY "SDL3.dll"
#else
   #ifdef __PLATFORM__DARWIN
      #define SDL_LIBRARY LIBRARY "libSDL3.0.dylib"
   #else
      #define SDL_LIBRARY LIBRARY "libSDL3.so.0"
   #endif
#endif

// SDL_init.h, SDL_video.h, SDL_render.h, SDL_surface.h, SDL_blendmode.h
#define SDL_INIT_VIDEO                     0x20
#define SDL_WINDOW_RESIZABLE               0x20
#define SDL_LOGICAL_PRESENTATION_LETTERBOX 2
#define SDL_SCALEMODE_NEAREST              0
#define SDL_FLIP_NONE                      0
#define SDL_FLIP_HORIZONTAL                1
#define SDL_BLENDMODE_BLEND                1
#define SDL_PIXELFORMAT_ARGB8888           0x16362004
#define SDL_TEXTUREACCESS_TARGET           2

// SDL_events.h
#define SDL_EVENT_QUIT                     0x100
#define SDL_EVENT_KEY_DOWN                 0x300

// SDL_hints.h
#define SDL_HINT_VIDEO_DRIVER              "SDL_VIDEO_DRIVER"

OPAQUE STRUCTURE SDL_Window
OPAQUE STRUCTURE SDL_Renderer
OPAQUE STRUCTURE SDL_Texture
OPAQUE STRUCTURE SDL_Surface

STRUCTURE SDL_FRect
   x AS FLOAT
   y AS FLOAT
   w AS FLOAT
   h AS FLOAT
ENDSTRUCTURE

STRUCTURE SDL_KeyboardEvent
   type      AS UINT32
   reserved  AS UINT32
   timestamp AS UINT64
   windowID  AS UINT32
   which     AS UINT32
   scancode  AS INT32
   key       AS UINT32
   mod       AS UINT16
   raw       AS UINT16
   down      AS BOOLEAN
   repeat    AS BOOLEAN
ENDSTRUCTURE

UNION SDL_Event
   type    AS UINT32
   key     AS SDL_KeyboardEvent
   padding AS UINT8[128]
ENDUNION

EXTERN C FUNCTION SDL_Init( nFlags AS UINT32 ) AS BOOLEAN SDL_LIBRARY
EXTERN C FUNCTION SDL_Quit() SDL_LIBRARY
EXTERN C FUNCTION SDL_GetError() AS CSTRING SDL_LIBRARY
EXTERN C FUNCTION SDL_SetHint( cName AS CSTRING, cValue AS CSTRING ) AS BOOLEAN SDL_LIBRARY
EXTERN C FUNCTION SDL_GetTicksNS() AS INT64 SDL_LIBRARY
EXTERN C FUNCTION SDL_Delay( nMs AS UINT32 ) SDL_LIBRARY
EXTERN C FUNCTION SDL_GetBasePath() AS CSTRING SDL_LIBRARY

EXTERN C FUNCTION SDL_CreateWindowAndRenderer( cTitle AS CSTRING, nW AS INT, nH AS INT, nFlags AS UINT64, ;
   @pWindow AS POINTER TO SDL_Window OWNED BY SDL_DestroyWindow, ;
   @pRenderer AS POINTER TO SDL_Renderer OWNED BY SDL_DestroyRenderer ) AS BOOLEAN SDL_LIBRARY
EXTERN C FUNCTION SDL_DestroyWindow( pWindow AS POINTER TO SDL_Window ) SDL_LIBRARY
EXTERN C FUNCTION SDL_DestroyRenderer( pRenderer AS POINTER TO SDL_Renderer ) SDL_LIBRARY
EXTERN C FUNCTION SDL_SetRenderLogicalPresentation( pRenderer AS POINTER TO SDL_Renderer, nW AS INT, nH AS INT, ;
   nMode AS INT ) AS BOOLEAN SDL_LIBRARY
EXTERN C FUNCTION SDL_SetRenderVSync( pRenderer AS POINTER TO SDL_Renderer, nVSync AS INT ) AS BOOLEAN SDL_LIBRARY
EXTERN C FUNCTION SDL_SetRenderDrawColor( pRenderer AS POINTER TO SDL_Renderer, nR AS UINT8, nG AS UINT8, ;
   nB AS UINT8, nA AS UINT8 ) AS BOOLEAN SDL_LIBRARY
EXTERN C FUNCTION SDL_SetRenderDrawBlendMode( pRenderer AS POINTER TO SDL_Renderer, nMode AS UINT32 ) AS BOOLEAN ;
   SDL_LIBRARY
EXTERN C FUNCTION SDL_SetRenderScale( pRenderer AS POINTER TO SDL_Renderer, nX AS FLOAT, nY AS FLOAT ) AS BOOLEAN ;
   SDL_LIBRARY
EXTERN C FUNCTION SDL_RenderClear( pRenderer AS POINTER TO SDL_Renderer ) AS BOOLEAN SDL_LIBRARY
EXTERN C FUNCTION SDL_RenderPresent( pRenderer AS POINTER TO SDL_Renderer ) AS BOOLEAN SDL_LIBRARY
EXTERN C FUNCTION SDL_RenderFillRect( pRenderer AS POINTER TO SDL_Renderer, oRect AS POINTER TO SDL_FRect ) ;
   AS BOOLEAN SDL_LIBRARY
EXTERN C FUNCTION SDL_RenderTextureRotated( pRenderer AS POINTER TO SDL_Renderer, pTexture AS POINTER TO SDL_Texture, ;
   oSrc AS POINTER TO SDL_FRect, oDst AS POINTER TO SDL_FRect, nAngle AS DOUBLE, oCenter AS POINTER, nFlip AS INT ) ;
   AS BOOLEAN SDL_LIBRARY
EXTERN C FUNCTION SDL_RenderDebugText( pRenderer AS POINTER TO SDL_Renderer, nX AS FLOAT, nY AS FLOAT, ;
   cText AS CSTRING ) AS BOOLEAN SDL_LIBRARY
EXTERN C FUNCTION SDL_RenderReadPixels( pRenderer AS POINTER TO SDL_Renderer, oRect AS POINTER ) ;
   AS POINTER TO SDL_Surface OWNED BY SDL_DestroySurface SDL_LIBRARY

EXTERN C FUNCTION SDL_LoadPNG( cFile AS CSTRING ) AS POINTER TO SDL_Surface OWNED BY SDL_DestroySurface SDL_LIBRARY
EXTERN C FUNCTION SDL_SaveBMP( pSurface AS POINTER TO SDL_Surface, cFile AS CSTRING ) AS BOOLEAN SDL_LIBRARY
EXTERN C FUNCTION SDL_DestroySurface( pSurface AS POINTER TO SDL_Surface ) SDL_LIBRARY
EXTERN C FUNCTION SDL_CreateTextureFromSurface( pRenderer AS POINTER TO SDL_Renderer, ;
   pSurface AS POINTER TO SDL_Surface ) AS POINTER TO SDL_Texture OWNED BY SDL_DestroyTexture SDL_LIBRARY
EXTERN C FUNCTION SDL_CreateTexture( pRenderer AS POINTER TO SDL_Renderer, nFormat AS UINT32, nAccess AS INT, ;
   nW AS INT, nH AS INT ) AS POINTER TO SDL_Texture OWNED BY SDL_DestroyTexture SDL_LIBRARY
EXTERN C FUNCTION SDL_SetRenderTarget( pRenderer AS POINTER TO SDL_Renderer, pTexture AS POINTER TO SDL_Texture ) ;
   AS BOOLEAN SDL_LIBRARY
EXTERN C FUNCTION SDL_RenderTexture( pRenderer AS POINTER TO SDL_Renderer, pTexture AS POINTER TO SDL_Texture, ;
   oSrc AS POINTER TO SDL_FRect, oDst AS POINTER TO SDL_FRect ) AS BOOLEAN SDL_LIBRARY
EXTERN C FUNCTION SDL_DestroyTexture( pTexture AS POINTER TO SDL_Texture ) SDL_LIBRARY
EXTERN C FUNCTION SDL_GetTextureSize( pTexture AS POINTER TO SDL_Texture, @nW AS FLOAT, @nH AS FLOAT ) AS BOOLEAN ;
   SDL_LIBRARY
EXTERN C FUNCTION SDL_SetTextureScaleMode( pTexture AS POINTER TO SDL_Texture, nMode AS INT ) AS BOOLEAN SDL_LIBRARY

EXTERN C FUNCTION SDL_PollEvent( oEvent AS POINTER TO SDL_Event ) AS BOOLEAN SDL_LIBRARY
EXTERN C FUNCTION SDL_GetKeyboardState( @nKeys AS INT ) AS POINTER TO BOOLEAN SDL_LIBRARY

#endif

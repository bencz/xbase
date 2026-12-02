// The game's start: its options, the engine (a 480x270 screen, three times as large in its window) and the title.
#define SCREEN_W  480
#define SCREEN_H  270

PROCEDURE Main( ... )
   LOCAL oCmd := CommandLine():New( "platformer", "A platform game written in xBase on SDL3." )
   LOCAL oEngine, oError, oGame := Game():New()
   oCmd:AddOption( "assets", "a", "the folder of the game's files", "" )
   oCmd:AddOption( "level", "l", "start at this level (1, 2, ...) instead of the title", "0" )
   oCmd:AddOption( "scale", "s", "the window's size, times 480x270", "3" )
   oCmd:AddOption( "frames", "", "stop after this many frames (with --offscreen: steps)", "0" )
   oCmd:AddOption( "screenshot", "", "save the last frame as this BMP file", "" )
   oCmd:AddOption( "script", "", "a file of actions held at given frames", "" )
   oCmd:AddFlag( "offscreen", "", "no window: SDL's offscreen driver, one step a frame" )
   IF ! oCmd:Parse( { ... } )
      IF ! oCmd:HelpRequested()
         OutErr( "platformer: " + oCmd:ErrorText() + Chr( 10 ) )
         ErrorLevel( 2 )
      ENDIF
      ? oCmd:Usage()
      RETURN
   ENDIF
   BEGIN SEQUENCE WITH {| e | Break( e ) }
      oEngine := Engine():New( SCREEN_W, SCREEN_H, oCmd:Value( "offscreen" ), Val( oCmd:Value( "frames" ) ), ;
                               oCmd:Value( "screenshot" ) )
      oEngine:Open( Max( 1, Val( oCmd:Value( "scale" ) ) ), "xBase Forest", oCmd:Value( "assets" ), oGame:Keys(), ;
                    oCmd:Value( "script" ) )
      oEngine:Run( oGame:FirstScene( Val( oCmd:Value( "level" ) ) ) )
   RECOVER USING oError
      OutErr( "platformer: " + IIf( ValType( oError ) == "O", oError:description, "stopped" ) + Chr( 10 ) )
      ErrorLevel( 1 )
   END SEQUENCE
   IF oEngine != NIL
      oEngine:Shutdown()
   ENDIF
RETURN

#include "game.ch"

// The game's scenes: the title, a level being played, the pause over it, and the messages between levels (a level
// done, the game over, the end).

// A menu of choices: up and down move, confirm chooses (Chosen() gives it once, then 0).
CLASS Menu
   VAR aItems
   VAR nAt INIT 1
   VAR nChosen INIT 0
   METHOD Init( aItems )                 INLINE ::aItems := aItems, Self
   METHOD Update( oInput )
   METHOD Chosen()                       INLINE ::nChosen
   METHOD Draw( oCanvas, nY )
ENDCLASS

METHOD Update( oInput ) CLASS Menu
   ::nChosen := 0
   IF oInput:Pressed( "up" )
      ::nAt := IIf( ::nAt == 1, Len( ::aItems ), ::nAt - 1 )
   ELSEIF oInput:Pressed( "down" )
      ::nAt := IIf( ::nAt == Len( ::aItems ), 1, ::nAt + 1 )
   ELSEIF oInput:Pressed( "confirm" ) .OR. oInput:Pressed( "attack" )
      ::nChosen := ::nAt
   ENDIF
RETURN NIL

METHOD Draw( oCanvas, nY ) CLASS Menu
   LOCAL k
   FOR k := 1 TO Len( ::aItems )
      oCanvas:CenteredText( nY, IIf( k == ::nAt, "> " + ::aItems[ k ] + " <", ::aItems[ k ] ), 2, ;
                            IIf( k == ::nAt, { 255, 236, 140 }, { 230, 230, 230 } ) )
      nY += 24
   NEXT
RETURN NIL

// The forest behind every scene: the sky, then two rows of pines moving slower than the camera, the far ones the
// slowest. Behind a level it follows the level's camera; on its own (the title, the messages) it drifts by.
CLASS Backdrop
   VAR oParallax, oCamera
   METHOD Init( oEngine )
   METHOD Drift( nDt )                   INLINE ::oCamera:nX += 25 * nDt, NIL
   METHOD Draw( oCanvas, oCamera )       INLINE ::oParallax:Draw( oCanvas, IIf( oCamera == NIL, ::oCamera, oCamera ) )
ENDCLASS

METHOD Init( oEngine ) CLASS Backdrop
   LOCAL oAssets := oEngine:oAssets, oTrees := oAssets:Texture( "trees.png" )
   ::oParallax := Parallax():New()
   ::oParallax:AddLayer( oAssets:Texture( "sky.png" ), { { 0, 0, 480, 272 } }, 0, 0, oEngine:nHeight )
   ::oParallax:AddLayer( oTrees, { { 352, 0, 96, 256 }, { 464, 0, 96, 256 }, { 576, 0, 127, 256 } }, 34, 0.15 )
   ::oParallax:AddLayer( oTrees, { { 0, 0, 96, 256 }, { 112, 0, 96, 256 }, { 224, 0, 127, 256 } }, 70, 0.35 )
   ::oCamera := Camera():New( oEngine:nWidth, oEngine:nHeight, oEngine:nWidth, oEngine:nHeight )
RETURN Self

// The title: the forest passing by, the game's name, the menu and the keys.
CLASS TitleScene INHERIT Scene
   VAR oGame, oBackdrop, oMenu
   METHOD Init( oGame )                  INLINE ::oGame := oGame, Self
   METHOD Enter()
   METHOD Update( nDt )
   METHOD Draw( oCanvas )
ENDCLASS

METHOD Enter() CLASS TitleScene
   ::oBackdrop := Backdrop():New( ::oEngine )
   ::oMenu := Menu():New( { "Start", "Quit" } )
RETURN NIL

METHOD Update( nDt ) CLASS TitleScene
   ::oBackdrop:Drift( nDt )
   ::oMenu:Update( ::oEngine:oInput )
   SWITCH ::oMenu:Chosen()
   CASE 1
      ::oEngine:Switch( ::oGame:Start( 1 ) )
      EXIT
   CASE 2
      ::oEngine:Quit()
      EXIT
   ENDSWITCH
RETURN NIL

METHOD Draw( oCanvas ) CLASS TitleScene
   oCanvas:Camera( 0, 0 )
   ::oBackdrop:Draw( oCanvas )
   oCanvas:CenteredText( 46, "XBASE FOREST", 4, { 255, 236, 170 } )
   oCanvas:CenteredText( 88, "a platform game written in xBase, on SDL3", 1, { 220, 240, 230 } )
   ::oMenu:Draw( oCanvas, 130 )
   oCanvas:ScreenFill( 0, 222, oCanvas:nWidth, 48, PANEL_COLOR )
   oCanvas:CenteredText( 228, "ARROWS / A D: move     SPACE / Z: jump     X / J: sword", 1 )
   oCanvas:CenteredText( 242, "DOWN + JUMP: drop through     ESC / P: pause", 1 )
   oCanvas:CenteredText( 256, "find the key, open the chest", 1, { 255, 236, 170 } )
RETURN NIL

// A level being played: the map, the hero, the things, the camera after the hero, the background and the HUD; the
// hero's death (the level again, or the game over) and the chest opened (the next level).
CLASS PlayScene INHERIT Scene
   VAR oGame, nLevel, oLevel, oMap, oPlayer, oCamera, oBackdrop, oHud
   VAR aThings INIT {}
   VAR lHasKey INIT .F.
   VAR cMessage INIT ""
   VAR nMessage INIT 0
   VAR nTime INIT 0
   VAR nEnding INIT 0
   VAR lFinished INIT .F.
   METHOD Init( oGame, nLevel )
   METHOD Enter()
   METHOD oInput()                       INLINE ::oEngine:oInput
   METHOD Update( nDt )
   METHOD Draw( oCanvas )
   METHOD Say( cText )                   INLINE ::cMessage := cText, ::nMessage := 2.5, NIL
   METHOD Finish()                       INLINE ::lFinished := .T., NIL
ENDCLASS

METHOD Init( oGame, nLevel ) CLASS PlayScene
   ::oGame := oGame
   ::nLevel := nLevel
RETURN Self

METHOD Enter() CLASS PlayScene
   LOCAL oSprites := ::oGame:Prepare( ::oEngine:oAssets ):oSprites, aSpawn
   ::nLevel := Min( ::nLevel, Len( ::oGame:aLevels ) )
   ::oLevel := Level():New( ::oEngine:oAssets:Path( "levels/" + ::oGame:LevelFile( ::nLevel ) ), oSprites )
   ::oMap := ::oLevel:oMap
   ::oPlayer := Player():New( oSprites:hHero, ::oLevel:nStartX, ::oLevel:nStartY )
   FOR EACH aSpawn IN ::oLevel:aSpawns
      AAdd( ::aThings, Spawn( oSprites, aSpawn[ 1 ], aSpawn[ 2 ], aSpawn[ 3 ] ) )
   NEXT
   ::oCamera := Camera():New( ::oEngine:nWidth, ::oEngine:nHeight, ::oMap:Width(), ::oMap:Height() )
   ::oCamera:Follow( ::oPlayer:CenterX(), ::oPlayer:CenterY(), .T. )
   ::oBackdrop := Backdrop():New( ::oEngine )
   ::oHud := Hud():New( oSprites )
RETURN NIL

METHOD Update( nDt ) CLASS PlayScene
   LOCAL oThing, aKept := {}
   ::nTime += nDt
   ::nMessage := Max( 0, ::nMessage - nDt )
   IF ::oInput:Pressed( "pause" ) .AND. ! ::oPlayer:lDead .AND. ! ::lFinished
      ::oEngine:Push( PauseScene():New( Self ) )
      RETURN NIL
   ENDIF
   ::oPlayer:Update( nDt, Self )
   FOR EACH oThing IN ::aThings
      oThing:Update( nDt, Self )
      IF ! oThing:lRemove .AND. ! ::oPlayer:lDead
         IF ::oPlayer:Struck( oThing )
            oThing:Sword( Self )
         ENDIF
         IF oThing:Overlaps( ::oPlayer )
            oThing:Touch( Self )
         ENDIF
      ENDIF
      IF ! oThing:lRemove
         AAdd( aKept, oThing )
      ENDIF
   NEXT
   ::aThings := aKept
   ::oCamera:Follow( ::oPlayer:CenterX(), ::oPlayer:CenterY() )
   IF ::oPlayer:Gone() .OR. ::lFinished
      ::nEnding += nDt
      IF ::nEnding > 1
         IF ::lFinished
            ::oGame:LevelDone( ::oEngine, ::nLevel )
         ELSE
            ::oGame:LifeLost( ::oEngine, ::nLevel )
         ENDIF
      ENDIF
   ENDIF
RETURN NIL

METHOD Draw( oCanvas ) CLASS PlayScene
   LOCAL oThing
   oCanvas:Camera( 0, 0 )
   ::oBackdrop:Draw( oCanvas, ::oCamera )
   oCanvas:Camera( ::oCamera:nX, ::oCamera:nY )
   ::oMap:Draw( oCanvas, ::oCamera )
   FOR EACH oThing IN ::aThings
      oThing:Draw( oCanvas )
   NEXT
   ::oPlayer:Draw( oCanvas )
   oCanvas:Camera( 0, 0 )
   ::oHud:Draw( oCanvas, Self )
RETURN NIL

// The thing a level's map character `c` puts at `nX`, `nFeetY`.
STATIC FUNCTION Spawn( oSprites, c, nX, nFeetY )
   DO CASE
   CASE c == "B"
      RETURN Boar():New( oSprites:hBoar, nX, nFeetY )
   CASE c == "E"
      RETURN Bee():New( oSprites:hBee, nX, nFeetY )
   CASE c == "S"
      RETURN Snail():New( oSprites:hSnail, nX, nFeetY )
   CASE c == "c"
      RETURN Coin():New( oSprites, nX, nFeetY )
   CASE c == "h"
      RETURN Potion():New( oSprites, nX, nFeetY )
   CASE c == "k"
      RETURN KeyItem():New( oSprites, nX, nFeetY )
   ENDCASE
RETURN Chest():New( oSprites, nX, nFeetY )

// The pause, over its level: go on, start the level again (a life lost), or back to the title.
CLASS PauseScene INHERIT Scene
   VAR oPlay, oMenu
   METHOD Init( oPlay )
   METHOD Update( nDt )
   METHOD Draw( oCanvas )
ENDCLASS

METHOD Init( oPlay ) CLASS PauseScene
   ::oPlay := oPlay
   ::oMenu := Menu():New( { "Resume", "Restart level (a life)", "Quit to title" } )
RETURN Self

METHOD Update( nDt ) CLASS PauseScene
   ::oMenu:Update( ::oEngine:oInput )
   IF ::oEngine:oInput:Pressed( "pause" )
      ::oEngine:Pop()
      RETURN NIL
   ENDIF
   SWITCH ::oMenu:Chosen()
   CASE 1
      ::oEngine:Pop()
      EXIT
   CASE 2 // as a death: the game over when it was the last life
      ::oPlay:oGame:LifeLost( ::oEngine, ::oPlay:nLevel )
      EXIT
   CASE 3
      ::oEngine:Switch( TitleScene():New( ::oPlay:oGame ) )
      EXIT
   ENDSWITCH
RETURN NIL

METHOD Draw( oCanvas ) CLASS PauseScene
   oCanvas:Camera( 0, 0 )
   oCanvas:ScreenFill( 0, 0, oCanvas:nWidth, oCanvas:nHeight, { 10, 14, 20, 160 } )
   oCanvas:CenteredText( 70, "PAUSED", 3, { 255, 236, 170 } )
   ::oMenu:Draw( oCanvas, 120 )
RETURN NIL

// A message between levels (a level done, the game over, the end): a title and lines over the forest; confirm goes
// on with `bNext`.
CLASS MessageScene INHERIT Scene
   VAR cTitle, aLines, bNext, oBackdrop
   VAR nTime INIT 0
   METHOD Init( cTitle, aLines, bNext )  INLINE ::cTitle := cTitle, ::aLines := aLines, ::bNext := bNext, Self
   METHOD Enter()                        INLINE ::oBackdrop := Backdrop():New( ::oEngine ), NIL
   METHOD Update( nDt )
   METHOD Draw( oCanvas )
ENDCLASS

METHOD Update( nDt ) CLASS MessageScene
   ::nTime += nDt
   ::oBackdrop:Drift( nDt )
   IF ::nTime > 0.5 .AND. ( ::oEngine:oInput:Pressed( "confirm" ) .OR. ::oEngine:oInput:Pressed( "attack" ) )
      Eval( ::bNext )
   ENDIF
RETURN NIL

METHOD Draw( oCanvas ) CLASS MessageScene
   LOCAL cLine, nY := 120
   oCanvas:Camera( 0, 0 )
   ::oBackdrop:Draw( oCanvas )
   oCanvas:ScreenFill( 0, 0, oCanvas:nWidth, oCanvas:nHeight, { 10, 14, 20, 150 } )
   oCanvas:CenteredText( 70, ::cTitle, 3, { 255, 236, 170 } )
   FOR EACH cLine IN ::aLines
      oCanvas:CenteredText( nY, cLine, 1 )
      nY += 14
   NEXT
   IF ::nTime > 0.5 .AND. Int( ::nTime * 2 ) % 2 == 0
      oCanvas:CenteredText( 220, "press ENTER", 1, { 255, 236, 140 } )
   ENDIF
RETURN NIL

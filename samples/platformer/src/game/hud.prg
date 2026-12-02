// What the screen shows over a level: the hero's health (red pips, brown for those lost), the coins, the score, the
// lives left, the key once found, the level's name for a while, and a message at the bottom.
#include "game.ch"

CLASS Hud
   VAR oSprites
   METHOD Init( oSprites )               INLINE ::oSprites := oSprites, Self
   METHOD Draw( oCanvas, oPlay )
   METHOD Image( oCanvas, oTexture, aImage, nX, nY )
ENDCLASS

METHOD Draw( oCanvas, oPlay ) CLASS Hud
   LOCAL oGame := oPlay:oGame, oHero := oPlay:oPlayer, oSprites := ::oSprites, k, cScore, nWidth
   oCanvas:ScreenFill( 4, 4, 118, 32, PANEL_COLOR )
   FOR k := 1 TO oHero:nMaxHp
      ::Image( oCanvas, oSprites:oHud, IIf( k <= oHero:nHp, oSprites:aPip, oSprites:aPipLost ), 8 + ( k - 1 ) * 13, 8 )
   NEXT
   ::Image( oCanvas, oSprites:oTiles, oSprites:aCoin, 6, 19 )
   oCanvas:Text( 24, 23, "x" + LTrim( Str( oGame:nCoins ) ) )
   oCanvas:Text( 70, 23, "LIVES " + LTrim( Str( oGame:nLives ) ), 1, { 255, 220, 140 } )
   IF oPlay:lHasKey
      ::Image( oCanvas, oSprites:oTiles, oSprites:aKey, 100, 6 )
   ENDIF
   cScore := "SCORE " + StrZero( oGame:nScore, 6 )
   nWidth := oCanvas:TextWidth( cScore )
   oCanvas:ScreenFill( oCanvas:nWidth - nWidth - 12, 4, nWidth + 8, 16, PANEL_COLOR )
   oCanvas:Text( oCanvas:nWidth - nWidth - 8, 8, cScore )
   IF oPlay:nTime < 3
      oCanvas:CenteredText( 40, oPlay:oLevel:cName, 2, { 255, 236, 170 } )
   ENDIF
   IF oPlay:nMessage > 0
      oCanvas:ScreenFill( 0, oCanvas:nHeight - 22, oCanvas:nWidth, 18, PANEL_COLOR )
      oCanvas:CenteredText( oCanvas:nHeight - 17, oPlay:cMessage )
   ENDIF
RETURN NIL

// A part `aImage` ({ x, y, w, h }) of a texture at a point of the screen.
METHOD Image( oCanvas, oTexture, aImage, nX, nY ) CLASS Hud
RETURN oCanvas:ScreenImage( oTexture, aImage[ 1 ], aImage[ 2 ], aImage[ 3 ], aImage[ 4 ], nX, nY )

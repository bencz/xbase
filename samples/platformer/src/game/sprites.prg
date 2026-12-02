// The game's pictures: every animation of the hero and the creatures (frame sizes, counts and anchors measured on the
// sheets: the feet' middle of each), and the parts of the tileset the levels and the items use. Made once, when the
// first level starts.
#include "game.ch"

CLASS Sprites
   VAR oTiles, oHud
   VAR hHero, hBoar, hBee, hSnail
   VAR aCoin, aPotion, aKey, aChest, aChestOpen, aPip, aPipLost
   METHOD Init( oAssets )
   METHOD Tile( nCol, nRow, nCols, nRows )  INLINE { nCol * TILE, nRow * TILE, IIf( nCols == NIL, 1, nCols ) * TILE, ;
                                                     IIf( nRows == NIL, 1, nRows ) * TILE }
ENDCLASS

METHOD Init( oAssets ) CLASS Sprites
   LOCAL oJump := oAssets:Texture( "hero/jump.png" )
   ::oTiles := oAssets:Texture( "tiles.png" )
   ::oHud := oAssets:Texture( "hud.png" )
   // the tileset's items (16 x 16, the chest 32 x 32) and the HUD's health pips (11 x 11, of hud.png)
   ::aCoin := ::Tile( 15, 21 )
   ::aPotion := ::Tile( 15, 22 )
   ::aKey := ::Tile( 15, 20 )
   ::aChest := ::Tile( 18, 17, 2, 2 )
   ::aChestOpen := ::Tile( 20, 17, 2, 2 )
   ::aPip := { 3, 114, 11, 11 }
   ::aPipLost := { 3, 130, 11, 11 }
   // Animation():New( texture, frame width, height, frames, frames a second, loops, anchor x, anchor y, first frame )
   ::hHero := { ;
      "idle"   => Animation():New( oAssets:Texture( "hero/idle.png" ), 64, 80, 4, 7, .T., 38, 64 ), ;
      "run"    => Animation():New( oAssets:Texture( "hero/run.png" ), 80, 80, 8, 13, .T., 44, 67 ), ;
      "attack" => Animation():New( oAssets:Texture( "hero/attack.png" ), 96, 80, 8, 18, .F., 50, 64 ), ;
      "rise"   => Animation():New( oJump, 64, 64, 4, 12, .F., 31, 64, 2 ), ;
      "apex"   => Animation():New( oJump, 64, 64, 2, 10, .F., 31, 64, 6 ), ;
      "fall"   => Animation():New( oJump, 64, 64, 4, 10, .T., 31, 64, 8 ), ;
      "land"   => Animation():New( oJump, 64, 64, 3, 20, .F., 32, 64, 12 ), ;
      "dead"   => Animation():New( oAssets:Texture( "hero/dead.png" ), 80, 64, 8, 10, .F., 30, 53 ) }
   ::hBoar := { ;
      "walk" => Animation():New( oAssets:Texture( "boar/walk.png" ), 48, 32, 6, 8, .T., 22, 32 ), ;
      "run"  => Animation():New( oAssets:Texture( "boar/run.png" ), 48, 32, 6, 14, .T., 23, 32 ), ;
      "hit"  => Animation():New( oAssets:Texture( "boar/hit.png" ), 48, 32, 4, 10, .F., 23, 32 ) }
   ::hBee := { ;
      "fly"    => Animation():New( oAssets:Texture( "bee/fly.png" ), 64, 64, 4, 12, .T., 34, 40 ), ;
      "attack" => Animation():New( oAssets:Texture( "bee/attack.png" ), 64, 64, 4, 12, .T., 30, 42 ), ;
      "hit"    => Animation():New( oAssets:Texture( "bee/hit.png" ), 64, 64, 4, 10, .F., 34, 40 ) }
   ::hSnail := { ;
      "walk" => Animation():New( oAssets:Texture( "snail/walk.png" ), 48, 32, 8, 8, .T., 24, 32 ), ;
      "hide" => Animation():New( oAssets:Texture( "snail/hide.png" ), 48, 32, 8, 14, .F., 24, 32 ), ;
      "dead" => Animation():New( oAssets:Texture( "snail/dead.png" ), 48, 32, 8, 10, .F., 22, 32 ) }
RETURN Self

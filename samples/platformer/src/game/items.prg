// What the hero picks up (a part of the tileset, bobbing in the air), each with its effect, and the chest that ends a
// level when the hero brings the key.

ABSTRACT CLASS Pickup INHERIT Thing
   VAR oTiles, aImage, nBaseY
   VAR nTime INIT 0
   METHOD Init( oSprites, aImage, nX, nFeetY )
   METHOD Update( nDt, oPlay )
   METHOD Draw( oCanvas )
   METHOD Touch( oPlay )                 INLINE ::Collect( oPlay )
   METHOD Collect( oPlay )               ABSTRACT
ENDCLASS

METHOD Init( oSprites, aImage, nX, nFeetY ) CLASS Pickup
   ::Super:Init()
   ::oTiles := oSprites:oTiles
   ::aImage := aImage
   ::nW := 12
   ::nH := 12
   ::nX := nX - 6
   ::nY := nFeetY - 14
   ::nBaseY := ::nY
   ::nTime := nX % 5
RETURN Self

METHOD Update( nDt, oPlay ) CLASS Pickup
   ::nTime += nDt
   ::nY := ::nBaseY + Sin( ::nTime * 4 ) * 2
RETURN NIL

METHOD Draw( oCanvas ) CLASS Pickup
RETURN oCanvas:Image( ::oTiles, ::aImage[ 1 ], ::aImage[ 2 ], ::aImage[ 3 ], ::aImage[ 4 ], ;
                      ::CenterX() - ::aImage[ 3 ] / 2, ::nY - 2 )

// A coin: points, and a life for every hundred.
CLASS Coin INHERIT Pickup
   METHOD Init( oSprites, nX, nFeetY )   INLINE ::Super:Init( oSprites, oSprites:aCoin, nX, nFeetY )
   METHOD Collect( oPlay )
ENDCLASS

METHOD Collect( oPlay ) CLASS Coin
   oPlay:oGame:AddCoin()
   ::lRemove := .T.
RETURN NIL

// A potion: two points of health (kept for later when the hero has all).
CLASS Potion INHERIT Pickup
   METHOD Init( oSprites, nX, nFeetY )   INLINE ::Super:Init( oSprites, oSprites:aPotion, nX, nFeetY )
   METHOD Collect( oPlay )
ENDCLASS

METHOD Collect( oPlay ) CLASS Potion
   IF oPlay:oPlayer:nHp < oPlay:oPlayer:nMaxHp
      oPlay:oPlayer:Heal( 2 )
      ::lRemove := .T.
   ENDIF
RETURN NIL

// The key that opens the level's chest.
CLASS KeyItem INHERIT Pickup
   METHOD Init( oSprites, nX, nFeetY )   INLINE ::Super:Init( oSprites, oSprites:aKey, nX, nFeetY )
   METHOD Collect( oPlay )
ENDCLASS

METHOD Collect( oPlay ) CLASS KeyItem
   oPlay:lHasKey := .T.
   oPlay:Say( "You found the key!" )
   ::lRemove := .T.
RETURN NIL

// The chest: the hero who reaches it with the key opens it, and the level is done; without the key it says so.
CLASS Chest INHERIT Thing
   VAR oSprites
   VAR lOpen INIT .F.
   METHOD Init( oSprites, nX, nFeetY )
   METHOD Update( nDt, oPlay )           INLINE NIL
   METHOD Draw( oCanvas )
   METHOD Touch( oPlay )
ENDCLASS

METHOD Init( oSprites, nX, nFeetY ) CLASS Chest
   ::Super:Init()
   ::oSprites := oSprites
   ::nW := 24
   ::nH := 20
   ::nX := nX - 4 // two cells wide, its left one the one the map names
   ::nY := nFeetY - ::nH
RETURN Self

METHOD Draw( oCanvas ) CLASS Chest
   LOCAL aImage := IIf( ::lOpen, ::oSprites:aChestOpen, ::oSprites:aChest )
RETURN oCanvas:Image( ::oSprites:oTiles, aImage[ 1 ], aImage[ 2 ], aImage[ 3 ], aImage[ 4 ], ::nX - 4, ;
                      ::Bottom() - aImage[ 4 ] )

METHOD Touch( oPlay ) CLASS Chest
   IF ::lOpen
      RETURN NIL
   ENDIF
   IF oPlay:lHasKey
      ::lOpen := .T.
      oPlay:Finish()
   ELSE
      oPlay:Say( "The chest is locked: find the key." )
   ENDIF
RETURN NIL

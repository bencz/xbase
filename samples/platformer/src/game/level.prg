// A level read from its text file (assets/levels/): `name: <text>` and comments (`//`), then `map:` and the map's rows,
// every line after it a row (no comments there), a character a cell of TILE pixels. The ground's look comes from its
// neighbours (an edge where the ground ends), so the file says only where things are:
//   #  grassy ground        %  stony ground       =  a wooden platform (stood on from above)
//   ~  water (deadly)      P  the hero's start    B  a boar     E  a bee      S  a snail
//   c  a coin              h  a potion (health)   k  the key    X  the chest (the goal, opened with the key)
//   m  a mushroom          f  a flower            t  grass      (decorations)
// Anything else is empty.
#include "engine.ch"
#include "game.ch"

CLASS Level
   VAR oMap
   VAR cName INIT ""
   VAR aRows INIT {}
   VAR aSpawns INIT {}
   VAR nStartX INIT 32
   VAR nStartY INIT 32
   METHOD Init( cFile, oSprites )
   METHOD Char( nCol, nRow )
   METHOD Ground( nCol, nRow )         INLINE nRow >= Len( ::aRows ) .OR. ::Char( nCol, nRow ) $ "#%"
   METHOD Build( oSprites )
   METHOD GroundTile( oSprites, nCol, nRow, nTop )
ENDCLASS

METHOD Init( cFile, oSprites ) CLASS Level
   LOCAL cLine, lMap := .F., nCols := 0
   FOR EACH cLine IN TextLines():New( MemoRead( cFile ) ):aLines
      IF ! lMap
         IF Left( cLine, 5 ) == "name:"
            ::cName := AllTrim( SubStr( cLine, 6 ) )
         ELSEIF AllTrim( cLine ) == "map:"
            lMap := .T.
         ENDIF
      ELSE
         AAdd( ::aRows, cLine )
         nCols := Max( nCols, Len( cLine ) )
      ENDIF
   NEXT
   IF Empty( ::aRows )
      Failure():Raise( "LEVEL", cFile + ": no map" )
   ENDIF
   ::oMap := TileMap():New( nCols, Len( ::aRows ), TILE, oSprites:oTiles )
   ::Build( oSprites )
RETURN Self

METHOD Char( nCol, nRow ) CLASS Level
   IF nRow < 0 .OR. nRow >= Len( ::aRows ) .OR. nCol < 0 .OR. nCol >= Len( ::aRows[ nRow + 1 ] )
      RETURN " "
   ENDIF
RETURN SubStr( ::aRows[ nRow + 1 ], nCol + 1, 1 )

// Each cell's kind and pictures, and what starts where.
METHOD Build( oSprites ) CLASS Level
   LOCAL nRow, nCol, c, aPart
   FOR nRow := 0 TO ::oMap:nRows - 1
      FOR nCol := 0 TO ::oMap:nCols - 1
         c := ::Char( nCol, nRow )
         DO CASE
         CASE c == "#"
            ::oMap:SetKind( nCol, nRow, TILE_SOLID )
            ::GroundTile( oSprites, nCol, nRow, 0 )
         CASE c == "%"
            ::oMap:SetKind( nCol, nRow, TILE_SOLID )
            ::GroundTile( oSprites, nCol, nRow, 5 )
         CASE c == "="
            ::oMap:SetKind( nCol, nRow, TILE_PLATFORM )
            aPart := oSprites:Tile( IIf( ::Char( nCol - 1, nRow ) != "=", 5, IIf( ::Char( nCol + 1, nRow ) != "=", ;
                                         7, 6 ) ), 6 )
            ::oMap:AddImage( nCol, nRow, aPart[ 1 ], aPart[ 2 ], aPart[ 3 ], aPart[ 4 ] )
         CASE c == "~"
            ::oMap:SetKind( nCol, nRow, TILE_HAZARD )
            aPart := oSprites:Tile( 6 + nCol % 4, IIf( ::Char( nCol, nRow - 1 ) != "~", 18, 19 + nRow % 2 ) )
            ::oMap:AddImage( nCol, nRow, aPart[ 1 ], aPart[ 2 ], aPart[ 3 ], aPart[ 4 ] )
         CASE c == "m"
            aPart := oSprites:Tile( 15, 16 )
            ::oMap:AddImage( nCol, nRow, aPart[ 1 ], aPart[ 2 ], aPart[ 3 ], aPart[ 4 ] )
         CASE c == "f"
            aPart := oSprites:Tile( 15 + nCol % 2, 17, 1, 2 )
            ::oMap:AddImage( nCol, nRow, aPart[ 1 ], aPart[ 2 ], aPart[ 3 ], aPart[ 4 ], 0, -TILE )
         CASE c == "t"
            aPart := oSprites:Tile( 16, 19 )
            ::oMap:AddImage( nCol, nRow, aPart[ 1 ], aPart[ 2 ], aPart[ 3 ], aPart[ 4 ] )
         CASE c == "P"
            ::nStartX := ( nCol + 0.5 ) * TILE
            ::nStartY := ( nRow + 1 ) * TILE
         CASE c $ "BESchkX"
            AAdd( ::aSpawns, { c, ( nCol + 0.5 ) * TILE, ( nRow + 1 ) * TILE } )
         ENDCASE
      NEXT
   NEXT
RETURN NIL

// A ground cell's picture from the 5x5 block of the tileset whose rows start at `nTop` (0: grass, 5: stone): its
// first row hangs over the cell above (the grass), the next is the surface, the last the bottom edge; its first and
// last columns are the sides. The inner cells take the middle ones in turn, so long grounds do not repeat one tile.
// Below the map counts as ground: the map's last row is no bottom edge.
METHOD GroundTile( oSprites, nCol, nRow, nTop ) CLASS Level
   LOCAL lUp := ::Ground( nCol, nRow - 1 ), lDown := ::Ground( nCol, nRow + 1 )
   LOCAL nTileCol, nTileRow, aPart
   nTileCol := IIf( ! ::Ground( nCol - 1, nRow ), 0, IIf( ! ::Ground( nCol + 1, nRow ), 4, 1 + nCol % 3 ) )
   nTileRow := IIf( ! lUp, 1, IIf( ! lDown, 4, 2 + nRow % 2 ) )
   aPart := oSprites:Tile( nTileCol, nTop + nTileRow )
   ::oMap:AddImage( nCol, nRow, aPart[ 1 ], aPart[ 2 ], aPart[ 3 ], aPart[ 4 ] )
   IF ! lUp
      aPart := oSprites:Tile( nTileCol, nTop )
      ::oMap:AddImage( nCol, nRow, aPart[ 1 ], aPart[ 2 ], aPart[ 3 ], aPart[ 4 ], 0, -TILE )
   ENDIF
RETURN NIL

// A level's grid of tiles: what each cell is to a body (empty, solid, a platform stood on from above, a hazard) and the
// parts of the tileset drawn in it (several, in order: ground, then what grows over it). Outside the grid, the sides
// are walls and the bottom is open: a body that falls out of it is lost.

#include "engine.ch"

CLASS TileMap
   VAR nCols, nRows, nSize, oTexture, aKinds, aImages
   METHOD Init( nCols, nRows, nSize, oTexture )
   METHOD Kind( nCol, nRow )
   METHOD SetKind( nCol, nRow, nKind )      INLINE ::aKinds[ nRow + 1, nCol + 1 ] := nKind
   METHOD AddImage( nCol, nRow, nSX, nSY, nSW, nSH, nDX, nDY )
   METHOD Solid( nCol, nRow )               INLINE ::Kind( nCol, nRow ) == TILE_SOLID
   METHOD Platform( nCol, nRow )            INLINE ::Kind( nCol, nRow ) == TILE_PLATFORM
   METHOD Hazard( nCol, nRow )              INLINE ::Kind( nCol, nRow ) == TILE_HAZARD
   METHOD Width()                           INLINE ::nCols * ::nSize
   METHOD Height()                          INLINE ::nRows * ::nSize
   METHOD Cell( nPixels )                   INLINE Floor( nPixels / ::nSize )
   METHOD Draw( oCanvas, oCamera )
ENDCLASS

METHOD Init( nCols, nRows, nSize, oTexture ) CLASS TileMap
   LOCAL nRow
   ::nCols := nCols
   ::nRows := nRows
   ::nSize := nSize
   ::oTexture := oTexture
   ::aKinds := Array( nRows )
   ::aImages := Array( nRows )
   FOR nRow := 1 TO nRows
      ::aKinds[ nRow ] := AFill( Array( nCols ), TILE_EMPTY )
      ::aImages[ nRow ] := Array( nCols )
   NEXT
RETURN Self

METHOD Kind( nCol, nRow ) CLASS TileMap
   IF nCol < 0 .OR. nCol >= ::nCols
      RETURN TILE_SOLID
   ENDIF
   IF nRow < 0 .OR. nRow >= ::nRows
      RETURN TILE_EMPTY
   ENDIF
RETURN ::aKinds[ nRow + 1, nCol + 1 ]

// A part of the tileset (`nSX`, `nSY`, `nSW` x `nSH` pixels) drawn at the cell's corner moved by `nDX`, `nDY`.
METHOD AddImage( nCol, nRow, nSX, nSY, nSW, nSH, nDX, nDY ) CLASS TileMap
   LOCAL aImage := { nSX, nSY, nSW, nSH, IIf( nDX == NIL, 0, nDX ), IIf( nDY == NIL, 0, nDY ) }
   IF ::aImages[ nRow + 1, nCol + 1 ] == NIL
      ::aImages[ nRow + 1, nCol + 1 ] := { aImage }
   ELSE
      AAdd( ::aImages[ nRow + 1, nCol + 1 ], aImage )
   ENDIF
RETURN NIL

// The cells the camera sees (and one more around them: an image may reach past its cell).
METHOD Draw( oCanvas, oCamera ) CLASS TileMap
   LOCAL nCol0 := Max( 0, ::Cell( oCamera:nX ) - 1 )
   LOCAL nCol1 := Min( ::nCols - 1, ::Cell( oCamera:nX + oCamera:nViewW ) + 1 )
   LOCAL nRow0 := Max( 0, ::Cell( oCamera:nY ) - 1 )
   LOCAL nRow1 := Min( ::nRows - 1, ::Cell( oCamera:nY + oCamera:nViewH ) + 1 )
   LOCAL nRow, nCol, aCell, aImage
   FOR nRow := nRow0 TO nRow1
      FOR nCol := nCol0 TO nCol1
         aCell := ::aImages[ nRow + 1, nCol + 1 ]
         IF aCell != NIL
            FOR EACH aImage IN aCell
               oCanvas:Image( ::oTexture, aImage[ 1 ], aImage[ 2 ], aImage[ 3 ], aImage[ 4 ], ;
                              nCol * ::nSize + aImage[ 5 ], nRow * ::nSize + aImage[ 6 ] )
            NEXT
         ENDIF
      NEXT
   NEXT
RETURN NIL

// A box that moves in the tile map: its top left corner, size and velocity (pixels a second); it stops at solid
// cells, stands on platforms only when it comes down onto them, and tells what it touched.
CLASS Body
   VAR nX INIT 0
   VAR nY INIT 0
   VAR nW INIT 16
   VAR nH INIT 16
   VAR nVX INIT 0
   VAR nVY INIT 0
   VAR lOnGround INIT .F.
   VAR lDropThrough INIT .F.
   METHOD Move( oMap, nDt )
   METHOD MoveX( oMap, nDX )
   METHOD MoveY( oMap, nDY )
   METHOD Touches( oMap, nKind )
   METHOD GroundAhead( oMap, nDir )
   METHOD WallAhead( oMap, nDir )
   METHOD CenterX()                         INLINE ::nX + ::nW / 2
   METHOD CenterY()                         INLINE ::nY + ::nH / 2
   METHOD Bottom()                          INLINE ::nY + ::nH
   METHOD Overlaps( oOther )
ENDCLASS

METHOD Move( oMap, nDt ) CLASS Body
   ::MoveX( oMap, ::nVX * nDt )
   ::MoveY( oMap, ::nVY * nDt )
RETURN NIL

METHOD MoveX( oMap, nDX ) CLASS Body
   LOCAL nCol, nRow, nRow0, nRow1
   IF nDX == 0
      RETURN NIL
   ENDIF
   ::nX += nDX
   nRow0 := oMap:Cell( ::nY + 0.01 )
   nRow1 := oMap:Cell( ::nY + ::nH - 0.01 )
   nCol := oMap:Cell( IIf( nDX > 0, ::nX + ::nW - 0.01, ::nX ) )
   FOR nRow := nRow0 TO nRow1
      IF oMap:Solid( nCol, nRow )
         ::nX := IIf( nDX > 0, nCol * oMap:nSize - ::nW, ( nCol + 1 ) * oMap:nSize )
         ::nVX := 0
         EXIT
      ENDIF
   NEXT
RETURN NIL

METHOD MoveY( oMap, nDY ) CLASS Body
   LOCAL nCol, nRow, nCol0, nCol1, nBottomBefore := ::nY + ::nH
   ::lOnGround := .F.
   IF nDY == 0
      nDY := 0.01 // a body at rest still looks at what is under it
   ENDIF
   ::nY += nDY
   nCol0 := oMap:Cell( ::nX + 0.01 )
   nCol1 := oMap:Cell( ::nX + ::nW - 0.01 )
   nRow := oMap:Cell( IIf( nDY > 0, ::nY + ::nH - 0.01, ::nY ) )
   FOR nCol := nCol0 TO nCol1
      IF nDY > 0
         IF oMap:Solid( nCol, nRow ) .OR. ( oMap:Platform( nCol, nRow ) .AND. ! ::lDropThrough .AND. ;
                                            nBottomBefore <= nRow * oMap:nSize + 0.02 )
            ::nY := nRow * oMap:nSize - ::nH
            ::nVY := 0
            ::lOnGround := .T.
            EXIT
         ENDIF
      ELSEIF oMap:Solid( nCol, nRow )
         ::nY := ( nRow + 1 ) * oMap:nSize
         ::nVY := 0
         EXIT
      ENDIF
   NEXT
RETURN NIL

// Whether a cell of `nKind` lies under the box.
METHOD Touches( oMap, nKind ) CLASS Body
   LOCAL nCol, nRow
   FOR nRow := oMap:Cell( ::nY + 0.01 ) TO oMap:Cell( ::nY + ::nH - 0.01 )
      FOR nCol := oMap:Cell( ::nX + 0.01 ) TO oMap:Cell( ::nX + ::nW - 0.01 )
         IF oMap:Kind( nCol, nRow ) == nKind
            RETURN .T.
         ENDIF
      NEXT
   NEXT
RETURN .F.

// Whether the ground goes on a step ahead (`nDir` 1 right, -1 left): what keeps a walker off ledges.
METHOD GroundAhead( oMap, nDir ) CLASS Body
   LOCAL nCol := oMap:Cell( IIf( nDir > 0, ::nX + ::nW + 1, ::nX - 1 ) ), nRow := oMap:Cell( ::nY + ::nH + 1 )
RETURN oMap:Solid( nCol, nRow ) .OR. oMap:Platform( nCol, nRow )

METHOD WallAhead( oMap, nDir ) CLASS Body
   LOCAL nCol := oMap:Cell( IIf( nDir > 0, ::nX + ::nW + 1, ::nX - 1 ) )
RETURN oMap:Solid( nCol, oMap:Cell( ::nY + ::nH - 1 ) ) .OR. oMap:Solid( nCol, oMap:Cell( ::nY + 1 ) )

METHOD Overlaps( oOther ) CLASS Body
RETURN ::nX < oOther:nX + oOther:nW .AND. oOther:nX < ::nX + ::nW .AND. ;
       ::nY < oOther:nY + oOther:nH .AND. oOther:nY < ::nY + ::nH

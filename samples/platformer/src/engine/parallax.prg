// A background of layers that move slower than the camera (`nFactor` of its motion: 0 still, 1 with the world), each a
// row of parts of a texture side by side, repeated across the screen, its top at `nY` of the screen.
CLASS Parallax
   VAR aLayers INIT {}
   METHOD AddLayer( oTexture, aParts, nY, nFactor, nHeight )
   METHOD Draw( oCanvas, oCamera )
   METHOD DrawLayer( oCanvas, aLayer, nX )
ENDCLASS

// `aParts`: { { nSX, nSY, nSW, nSH }, ... } of the texture, drawn in turn; `nHeight` stretches them (their own when
// NIL).
METHOD AddLayer( oTexture, aParts, nY, nFactor, nHeight ) CLASS Parallax
   LOCAL nWidth := 0, aPart
   FOR EACH aPart IN aParts
      nWidth += aPart[ 3 ]
   NEXT
   AAdd( ::aLayers, { oTexture, aParts, nY, nFactor, nWidth, nHeight } )
RETURN Self

METHOD Draw( oCanvas, oCamera ) CLASS Parallax
   LOCAL aLayer
   FOR EACH aLayer IN ::aLayers
      ::DrawLayer( oCanvas, aLayer, -( Int( oCamera:nX * aLayer[ 4 ] ) % aLayer[ 5 ] ) )
   NEXT
RETURN NIL

// A layer's parts in turn from `nX` (at most a part's width left of the screen) to the screen's right side.
METHOD DrawLayer( oCanvas, aLayer, nX ) CLASS Parallax
   LOCAL aPart
   DO WHILE nX < oCanvas:nWidth
      FOR EACH aPart IN aLayer[ 2 ]
         oCanvas:ScreenImage( aLayer[ 1 ], aPart[ 1 ], aPart[ 2 ], aPart[ 3 ], aPart[ 4 ], nX, aLayer[ 3 ], ;
                              aPart[ 3 ], IIf( aLayer[ 6 ] == NIL, aPart[ 4 ], aLayer[ 6 ] ) )
         nX += aPart[ 3 ]
      NEXT
   ENDDO
RETURN NIL

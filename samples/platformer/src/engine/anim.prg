// An animation: frames of one size in a row of a sprite sheet (from frame `nFirst`), shown at `nFps`, looping or not.
// Its anchor is the point of a frame that stands on the entity's position (the feet's middle): sheets of different
// frame sizes line up, and a mirrored frame (facing left) mirrors its anchor too.
CLASS Animation
   VAR oTexture, nFrameW, nFrameH, nCount, nFps, lLoop, nAnchorX, nAnchorY, nFirst
   METHOD Init( oTexture, nFrameW, nFrameH, nCount, nFps, lLoop, nAnchorX, nAnchorY, nFirst )
   METHOD Duration()                       INLINE ::nCount / ::nFps
   METHOD Draw( oCanvas, nIndex, nX, nY, lFlip )
ENDCLASS

METHOD Init( oTexture, nFrameW, nFrameH, nCount, nFps, lLoop, nAnchorX, nAnchorY, nFirst ) CLASS Animation
   ::oTexture := oTexture
   ::nFrameW := nFrameW
   ::nFrameH := nFrameH
   ::nCount := nCount
   ::nFps := nFps
   ::lLoop := lLoop
   ::nAnchorX := IIf( nAnchorX == NIL, nFrameW / 2, nAnchorX )
   ::nAnchorY := IIf( nAnchorY == NIL, nFrameH, nAnchorY )
   ::nFirst := IIf( nFirst == NIL, 0, nFirst )
RETURN Self

METHOD Draw( oCanvas, nIndex, nX, nY, lFlip ) CLASS Animation
   LOCAL nLeft := nX - IIf( lFlip, ::nFrameW - ::nAnchorX, ::nAnchorX )
RETURN oCanvas:Image( ::oTexture, ( ::nFirst + nIndex ) * ::nFrameW, 0, ::nFrameW, ::nFrameH, nLeft, ;
                      nY - ::nAnchorY, lFlip )

// What plays an animation: its time, the frame it shows, whether a one-shot animation reached its end.
CLASS Animator
   VAR oAnimation
   VAR nTime INIT 0
   VAR nIndex INIT 0
   VAR lDone INIT .F.
   METHOD Play( oAnimation, lRestart )
   METHOD Update( nDt )
   METHOD Draw( oCanvas, nX, nY, lFlip )     INLINE ::oAnimation:Draw( oCanvas, ::nIndex, nX, nY, lFlip )
   METHOD Is( oAnimation )                   INLINE ::oAnimation == oAnimation
ENDCLASS

// Plays `oAnimation` from its start, unless it is the one playing (`lRestart` starts it again).
METHOD Play( oAnimation, lRestart ) CLASS Animator
   IF ! ::oAnimation == oAnimation .OR. lRestart == .T.
      ::oAnimation := oAnimation
      ::nTime := 0
      ::nIndex := 0
      ::lDone := .F.
   ENDIF
RETURN NIL

METHOD Update( nDt ) CLASS Animator
   LOCAL nFrame
   ::nTime += nDt
   nFrame := Int( ::nTime * ::oAnimation:nFps )
   IF ::oAnimation:lLoop
      ::nIndex := nFrame % ::oAnimation:nCount
   ELSE
      ::nIndex := Min( nFrame, ::oAnimation:nCount - 1 )
      ::lDone := nFrame >= ::oAnimation:nCount
   ENDIF
RETURN NIL

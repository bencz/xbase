// Drawing in the game's logical pixels: images and rectangles of the world (moved by the camera) or of the screen,
// and text (SDL's 8x8 font, at any whole scale). Positions are rounded to whole pixels: pixel art does not shimmer.
CLASS Canvas
   VAR oRenderer, nWidth, nHeight
   VAR nCamX INIT 0
   VAR nCamY INIT 0
   METHOD Init( oRenderer, nWidth, nHeight )
   METHOD Begin()
   METHOD Finish( cShot )                INLINE ::oRenderer:EndFrame( cShot )
   METHOD Camera( nX, nY )               INLINE ::nCamX := Int( nX ), ::nCamY := Int( nY ), NIL
   METHOD Image( oTex, nSX, nSY, nSW, nSH, nX, nY, lFlip, nDW, nDH )
   METHOD ScreenImage( oTex, nSX, nSY, nSW, nSH, nX, nY, nDW, nDH )
   METHOD ScreenFill( nX, nY, nW, nH, aColor )
   METHOD Text( nX, nY, cText, nScale, aColor )
   METHOD CenteredText( nY, cText, nScale, aColor )
   METHOD TextWidth( cText, nScale )     INLINE Len( cText ) * 8 * IIf( nScale == NIL, 1, nScale )
ENDCLASS

METHOD Init( oRenderer, nWidth, nHeight ) CLASS Canvas
   ::oRenderer := oRenderer
   ::nWidth := nWidth
   ::nHeight := nHeight
RETURN Self

METHOD Begin() CLASS Canvas
   ::oRenderer:BeginFrame()
   ::oRenderer:Color( 0, 0, 0 )
   ::oRenderer:Clear()
RETURN NIL

// A part of a texture at a point of the world, its size kept unless given, mirrored when asked.
METHOD Image( oTex, nSX, nSY, nSW, nSH, nX, nY, lFlip, nDW, nDH ) CLASS Canvas
RETURN ::oRenderer:Texture( oTex, nSX, nSY, nSW, nSH, Round( nX, 0 ) - ::nCamX, Round( nY, 0 ) - ::nCamY, ;
                            IIf( nDW == NIL, nSW, nDW ), IIf( nDH == NIL, nSH, nDH ), lFlip )

METHOD ScreenImage( oTex, nSX, nSY, nSW, nSH, nX, nY, nDW, nDH ) CLASS Canvas
RETURN ::oRenderer:Texture( oTex, nSX, nSY, nSW, nSH, Round( nX, 0 ), Round( nY, 0 ), ;
                            IIf( nDW == NIL, nSW, nDW ), IIf( nDH == NIL, nSH, nDH ), .F. )

// A rectangle of the screen, of a color { r, g, b[, a] }.
METHOD ScreenFill( nX, nY, nW, nH, aColor ) CLASS Canvas
   ::oRenderer:Color( aColor[ 1 ], aColor[ 2 ], aColor[ 3 ], IIf( Len( aColor ) > 3, aColor[ 4 ], 255 ) )
RETURN ::oRenderer:FillRect( nX, nY, nW, nH )

// Text at a point of the screen, `nScale` times SDL's 8x8 font (1 by default), with a dark shadow under it.
METHOD Text( nX, nY, cText, nScale, aColor ) CLASS Canvas
   nScale := IIf( nScale == NIL, 1, nScale )
   aColor := IIf( aColor == NIL, { 255, 255, 255 }, aColor )
   ::oRenderer:Scale( nScale )
   ::oRenderer:Color( 20, 24, 30 )
   ::oRenderer:Text( Round( nX / nScale, 0 ) + 1, Round( nY / nScale, 0 ) + 1, cText )
   ::oRenderer:Color( aColor[ 1 ], aColor[ 2 ], aColor[ 3 ] )
   ::oRenderer:Text( Round( nX / nScale, 0 ), Round( nY / nScale, 0 ), cText )
   ::oRenderer:Scale( 1 )
RETURN NIL

METHOD CenteredText( nY, cText, nScale, aColor ) CLASS Canvas
RETURN ::Text( Int( ( ::nWidth - ::TextWidth( cText, nScale ) ) / 2 ), nY, cText, nScale, aColor )

// The game's files: its folder (--assets, else "assets" beside the program, else in the folder it runs in), the
// textures loaded once each by their path in it, all given back to SDL at the end.
CLASS Assets
   VAR oRenderer, cDir, hTextures
   METHOD Init( oRenderer, cDir, cBase )
   METHOD Path( cFile )                  INLINE ::cDir + cFile
   METHOD Texture( cFile )
   METHOD Free()
ENDCLASS

METHOD Init( oRenderer, cDir, cBase ) CLASS Assets
   LOCAL cTry
   ::oRenderer := oRenderer
   ::hTextures := { => }
   IF Empty( cDir )
      cDir := "assets"
      FOR EACH cTry IN { cBase + "assets", "assets" }
         IF File( cTry + "/levels/levels.txt" )
            cDir := cTry
            EXIT
         ENDIF
      NEXT
   ENDIF
   ::cDir := IIf( Right( cDir, 1 ) $ "/\", cDir, cDir + "/" )
RETURN Self

METHOD Texture( cFile ) CLASS Assets
   IF ! HHasKey( ::hTextures, cFile )
      ::hTextures[ cFile ] := ::oRenderer:LoadTexture( ::Path( cFile ) )
   ENDIF
RETURN ::hTextures[ cFile ]

METHOD Free() CLASS Assets
   LOCAL oTexture
   FOR EACH oTexture IN ::hTextures
      oTexture:Destroy()
   NEXT
   ::hTextures := { => }
RETURN NIL

// The camera: the world's point at the screen's top left, following a point (the player) a little behind, kept within
// the level.
CLASS Camera
   VAR nViewW, nViewH, nWorldW, nWorldH
   VAR nX INIT 0
   VAR nY INIT 0
   METHOD Init( nViewW, nViewH, nWorldW, nWorldH )
   METHOD Follow( nX, nY, lSnap )
ENDCLASS

METHOD Init( nViewW, nViewH, nWorldW, nWorldH ) CLASS Camera
   ::nViewW := nViewW
   ::nViewH := nViewH
   ::nWorldW := nWorldW
   ::nWorldH := nWorldH
RETURN Self

METHOD Follow( nX, nY, lSnap ) CLASS Camera
   LOCAL nWantX := nX - ::nViewW / 2, nWantY := nY - ::nViewH * 0.6
   IF lSnap == .T.
      ::nX := nWantX
      ::nY := nWantY
   ELSE
      ::nX += ( nWantX - ::nX ) * 0.15
      ::nY += ( nWantY - ::nY ) * 0.10
   ENDIF
   ::nX := Max( 0, Min( ::nX, ::nWorldW - ::nViewW ) )
   ::nY := Max( 0, Min( ::nY, ::nWorldH - ::nViewH ) )
RETURN NIL

// Something that lives in a level: a body (Body) with an animation drawn at its feet, facing left or right (its
// sheets drawn facing right, or left when `lDrawnLeft`: mirrored when it faces the other way). A level updates its
// actors a step at a time and drops those that are done (lRemove).
ABSTRACT CLASS Actor INHERIT Body
   VAR oAnimator
   VAR lFacingLeft INIT .F.
   VAR lDrawnLeft INIT .F.
   VAR lRemove INIT .F.
   VAR nBlink INIT 0
   METHOD Init()                      INLINE ::oAnimator := Animator():New(), Self
   METHOD Update( nDt, oLevel )       ABSTRACT
   METHOD Draw( oCanvas )
   METHOD Face( nDir )                INLINE IIf( nDir != 0, ::lFacingLeft := nDir < 0, NIL ), NIL
   METHOD Dir()                       INLINE IIf( ::lFacingLeft, -1, 1 )
ENDCLASS

// The animation at the feet' middle; while `nBlink` runs down (hurt), every other few frames are skipped.
METHOD Draw( oCanvas ) CLASS Actor
   IF ::nBlink > 0 .AND. Int( ::nBlink * 20 ) % 2 == 1
      RETURN NIL
   ENDIF
RETURN ::oAnimator:Draw( oCanvas, ::CenterX(), ::Bottom(), ::lFacingLeft != ::lDrawnLeft )

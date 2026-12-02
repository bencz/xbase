// The creatures: each hurts the hero it touches, takes the sword's hits (thrown back, then dying at no health) and
// gives points when it dies. A boar walks and charges, a bee hovers and dives, a snail crawls and hides in its shell.
#include "game.ch"

ABSTRACT CLASS Enemy INHERIT Thing
   VAR hAnims
   VAR nHp INIT 1
   VAR nStun INIT 0
   VAR lDying INIT .F.
   VAR nPoints INIT 50
   VAR nTime INIT 0
   METHOD Init( hAnims, nX, nFeetY, nW, nH )
   METHOD Harmful()                      INLINE ! ::lDying
   METHOD Touch( oPlay )
   METHOD Sword( oPlay )
   METHOD Hurt( nDamage, nFromX )
   METHOD Die()
   METHOD Fall( nDt, oMap )
ENDCLASS

METHOD Init( hAnims, nX, nFeetY, nW, nH ) CLASS Enemy
   ::Super:Init()
   ::hAnims := hAnims
   ::nW := nW
   ::nH := nH
   ::nX := nX - nW / 2
   ::nY := nFeetY - nH
   ::lFacingLeft := .T.
   ::lDrawnLeft := .T. // the creatures' sheets face left
RETURN Self

// A hit of the sword from `nFromX`: thrown back and stunned, or dying. .T. when it counted.
METHOD Hurt( nDamage, nFromX ) CLASS Enemy
   IF ::lDying
      RETURN .F.
   ENDIF
   ::nHp -= nDamage
   ::nBlink := 0.3
   ::nStun := 0.35
   ::nVX := IIf( nFromX < ::CenterX(), 1, -1 ) * 110
   IF ::nHp <= 0
      ::Die()
   ENDIF
RETURN .T.

METHOD Die() CLASS Enemy
   ::lDying := .T.
   ::nBlink := 0
RETURN NIL

// The hero who touches it is hurt (unless it is harmless now).
METHOD Touch( oPlay ) CLASS Enemy
   IF ::Harmful()
      oPlay:oPlayer:Hurt( 1, ::CenterX() )
   ENDIF
RETURN NIL

// The sword hurts it; its points when that kills it.
METHOD Sword( oPlay ) CLASS Enemy
   IF ::Hurt( 1, oPlay:oPlayer:CenterX() ) .AND. ::lDying
      oPlay:oGame:AddScore( ::nPoints )
   ENDIF
RETURN NIL

// Gravity and the ground, for those that walk.
METHOD Fall( nDt, oMap ) CLASS Enemy
   ::nVY := Min( ::nVY + GRAVITY * nDt, MAX_FALL )
   ::Move( oMap, nDt )
RETURN NIL

// A boar: walks its ground to and fro (turning at walls and edges), and charges the hero it sees ahead of it.
CLASS Boar INHERIT Enemy
   METHOD Init( hAnims, nX, nFeetY )
   METHOD Update( nDt, oPlay )
   METHOD Die()
ENDCLASS

METHOD Init( hAnims, nX, nFeetY ) CLASS Boar
   ::Super:Init( hAnims, nX, nFeetY, 26, 18 )
   ::nHp := 3
   ::nPoints := 100
   ::oAnimator:Play( hAnims[ "walk" ] )
RETURN Self

METHOD Update( nDt, oPlay ) CLASS Boar
   LOCAL oHero := oPlay:oPlayer, nDX, lSees
   ::nBlink := Max( 0, ::nBlink - nDt )
   IF ::lDying
      ::nVX := 0
   ELSEIF ::nStun > 0
      ::nStun -= nDt
      ::nVX *= 0.9
   ELSE
      nDX := oHero:CenterX() - ::CenterX()
      lSees := ! oHero:lDead .AND. Abs( nDX ) < 150 .AND. Abs( oHero:Bottom() - ::Bottom() ) < 28 .AND. ;
               ( nDX > 0 ) == ( ! ::lFacingLeft )
      IF ::WallAhead( oPlay:oMap, ::Dir() ) .OR. ! ::GroundAhead( oPlay:oMap, ::Dir() )
         ::Face( -::Dir() )
      ENDIF
      ::nVX := ::Dir() * IIf( lSees, 125, 35 )
      ::oAnimator:Play( ::hAnims[ IIf( lSees, "run", "walk" ) ] )
   ENDIF
   ::Fall( nDt, oPlay:oMap )
   ::oAnimator:Update( nDt )
   ::lRemove := ( ::lDying .AND. ::oAnimator:lDone ) .OR. ::nY > oPlay:oMap:Height() // or fallen out of the level
RETURN NIL

METHOD Die() CLASS Boar
   ::Super:Die()
   ::oAnimator:Play( ::hAnims[ "hit" ], .T. )
RETURN NIL

// A bee: hovers around where it was put, and dives at the hero who comes near, then flies back (through the trees:
// it flies over the map, not in it).
CLASS Bee INHERIT Enemy
   VAR nHomeX, nHomeY
   VAR nDive INIT 0
   VAR nRest INIT 0
   VAR nDiveX INIT 0
   VAR nDiveY INIT 0
   METHOD Init( hAnims, nX, nFeetY )
   METHOD Update( nDt, oPlay )
   METHOD Die()
ENDCLASS

METHOD Init( hAnims, nX, nFeetY ) CLASS Bee
   ::Super:Init( hAnims, nX, nFeetY - 20, 16, 14 )
   ::nHomeX := ::nX
   ::nHomeY := ::nY
   ::nPoints := 75
   ::nTime := nX % 7
   ::oAnimator:Play( hAnims[ "fly" ] )
RETURN Self

METHOD Update( nDt, oPlay ) CLASS Bee
   LOCAL oHero := oPlay:oPlayer, nDX, nDY, nLen
   ::nTime += nDt
   ::nBlink := Max( 0, ::nBlink - nDt )
   IF ::lDying
      ::Fall( nDt, oPlay:oMap )
   ELSEIF ::nDive > 0
      ::nDive -= nDt
      ::nX += ::nDiveX * nDt
      ::nY += ::nDiveY * nDt
      IF ::nDive <= 0
         ::nRest := 1.5
         ::oAnimator:Play( ::hAnims[ "fly" ] )
      ENDIF
   ELSE
      ::nRest := Max( 0, ::nRest - nDt )
      nDX := oHero:CenterX() - ::CenterX()
      nDY := oHero:CenterY() - ::CenterY()
      nLen := Sqrt( nDX * nDX + nDY * nDY )
      IF ::nRest == 0 .AND. nLen > 0 .AND. nLen < 110 .AND. ! oHero:lDead
         ::nDive := 0.7
         ::nDiveX := nDX / nLen * 150
         ::nDiveY := nDY / nLen * 150
         ::Face( nDX )
         ::oAnimator:Play( ::hAnims[ "attack" ] )
      ELSE // back home, hovering
         ::nX += ( ::nHomeX + Sin( ::nTime * 1.3 ) * 28 - ::nX ) * Min( 1, nDt * 2 )
         ::nY += ( ::nHomeY + Sin( ::nTime * 3.1 ) * 6 - ::nY ) * Min( 1, nDt * 2 )
         ::Face( Cos( ::nTime * 1.3 ) )
      ENDIF
   ENDIF
   ::oAnimator:Update( nDt )
   ::lRemove := ::lDying .AND. ( ::oAnimator:lDone .OR. ::nY > oPlay:oMap:Height() )
RETURN NIL

METHOD Die() CLASS Bee
   ::Super:Die()
   ::nVX := 0
   ::nVY := -60
   ::oAnimator:Play( ::hAnims[ "hit" ], .T. )
RETURN NIL

// A snail: crawls slowly; the first hit sends it into its shell for a while (harmless, and the sword does nothing
// there), the second kills it.
CLASS Snail INHERIT Enemy
   VAR nHide INIT 0
   METHOD Init( hAnims, nX, nFeetY )
   METHOD Update( nDt, oPlay )
   METHOD Harmful()                      INLINE ! ::lDying .AND. ::nHide == 0
   METHOD Hurt( nDamage, nFromX )
   METHOD Die()
ENDCLASS

METHOD Init( hAnims, nX, nFeetY ) CLASS Snail
   ::Super:Init( hAnims, nX, nFeetY, 20, 14 )
   ::nHp := 2
   ::nPoints := 60
   ::oAnimator:Play( hAnims[ "walk" ] )
RETURN Self

METHOD Update( nDt, oPlay ) CLASS Snail
   ::nBlink := Max( 0, ::nBlink - nDt )
   IF ::lDying .OR. ::nHide > 0
      ::nVX := 0
      IF ::nHide > 0
         ::nHide := Max( 0, ::nHide - nDt )
         IF ::nHide == 0
            ::oAnimator:Play( ::hAnims[ "walk" ] )
         ENDIF
      ENDIF
   ELSE
      IF ::WallAhead( oPlay:oMap, ::Dir() ) .OR. ! ::GroundAhead( oPlay:oMap, ::Dir() )
         ::Face( -::Dir() )
      ENDIF
      ::nVX := ::Dir() * 14
   ENDIF
   ::Fall( nDt, oPlay:oMap )
   ::oAnimator:Update( nDt )
   ::lRemove := ( ::lDying .AND. ::oAnimator:lDone ) .OR. ::nY > oPlay:oMap:Height() // or fallen out of the level
RETURN NIL

METHOD Hurt( nDamage, nFromX ) CLASS Snail
   IF ::nHide > 0 .OR. ! ::Super:Hurt( nDamage, nFromX )
      RETURN .F.
   ENDIF
   IF ! ::lDying
      ::nHide := 2.5
      ::nStun := 0
      ::oAnimator:Play( ::hAnims[ "hide" ], .T. )
   ENDIF
RETURN .T.

METHOD Die() CLASS Snail
   ::Super:Die()
   ::oAnimator:Play( ::hAnims[ "dead" ], .T. )
RETURN NIL

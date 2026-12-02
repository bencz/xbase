// The hero: runs, jumps (higher while the jump is held; a jump pressed a moment before landing, or a moment after
// running off a ledge, still counts), drops through a platform (down and jump), swings the sword, is hurt (thrown back,
// blinking, unhurt for a while) and dies.
#include "engine.ch"
#include "game.ch"

#define RUN_SPEED      115
#define GROUND_ACCEL   1100
#define AIR_ACCEL      700
#define JUMP_SPEED     335
#define JUMP_CUT       110
#define COYOTE_TIME    0.09
#define JUMP_BUFFER    0.12
#define DROP_TIME      0.25
#define HURT_TIME      1.2
#define STUN_TIME      0.3
#define MAX_HP         5

CLASS Player INHERIT Actor
   VAR hAnims
   VAR nHp INIT MAX_HP
   VAR nMaxHp INIT MAX_HP
   VAR lDead INIT .F.
   VAR nCoyote INIT 0
   VAR nJumpBuffer INIT 0
   VAR nDrop INIT 0
   VAR nAttack INIT 0
   VAR nHurt INIT 0
   VAR lLanding INIT .F.
   VAR lJumping INIT .F.
   VAR aStruck INIT {}
   METHOD Init( hAnims, nX, nFeetY )
   METHOD Update( nDt, oPlay )
   METHOD Steer( nDt, oInput, oMap )
   METHOD Animate()
   METHOD AttackBox()
   METHOD Struck( oEnemy )
   METHOD Hurt( nDamage, nFromX )
   METHOD Heal( nAmount )                INLINE ::nHp := Min( ::nMaxHp, ::nHp + nAmount ), NIL
   METHOD Kill()
   METHOD Gone()                         INLINE ::lDead .AND. ::oAnimator:lDone
   METHOD Invulnerable()                 INLINE ::nHurt > 0 .OR. ::lDead
ENDCLASS

METHOD Init( hAnims, nX, nFeetY ) CLASS Player
   ::Super:Init()
   ::hAnims := hAnims
   ::nW := 14
   ::nH := 40
   ::nX := nX - ::nW / 2
   ::nY := nFeetY - ::nH
   ::oAnimator:Play( hAnims[ "idle" ] )
RETURN Self

METHOD Update( nDt, oPlay ) CLASS Player
   LOCAL lWasOnGround := ::lOnGround
   ::nBlink := Max( 0, ::nBlink - nDt )
   ::nHurt := Max( 0, ::nHurt - nDt )
   IF ::lDead
      ::nVX := 0
   ELSE
      ::Steer( nDt, oPlay:oInput, oPlay:oMap )
   ENDIF
   ::nVY := Min( ::nVY + GRAVITY * nDt, MAX_FALL )
   ::Move( oPlay:oMap, nDt )
   IF ::lOnGround .AND. ! lWasOnGround .AND. Abs( ::nVX ) < 30
      ::lLanding := .T.
   ENDIF
   IF ! ::lDead .AND. ( ::Touches( oPlay:oMap, TILE_HAZARD ) .OR. ::nY > oPlay:oMap:Height() + 16 )
      ::Kill()
   ENDIF
   ::Animate()
   ::oAnimator:Update( nDt )
RETURN NIL

// The input's effect: speed toward what the arrows ask (slowly while swinging on the ground, none while thrown back),
// the sword, the jump and the drop.
METHOD Steer( nDt, oInput, oMap ) CLASS Player
   LOCAL nAxis := oInput:Axis(), nTarget, nStep
   ::nCoyote := IIf( ::lOnGround, COYOTE_TIME, Max( 0, ::nCoyote - nDt ) )
   ::nJumpBuffer := IIf( oInput:Pressed( "jump" ), JUMP_BUFFER, Max( 0, ::nJumpBuffer - nDt ) )
   ::nDrop := Max( 0, ::nDrop - nDt )
   ::lDropThrough := ::nDrop > 0
   IF ::nAttack > 0
      ::nAttack := Max( 0, ::nAttack - nDt )
   ELSEIF oInput:Pressed( "attack" ) .AND. ::nHurt < HURT_TIME - STUN_TIME
      ::nAttack := ::hAnims[ "attack" ]:Duration()
      ::aStruck := {}
      ::oAnimator:Play( ::hAnims[ "attack" ], .T. )
   ENDIF
   IF ::nHurt > HURT_TIME - STUN_TIME // thrown back: no steering, no jump
      nTarget := ::nVX
      ::nJumpBuffer := 0
   ELSE
      nTarget := nAxis * RUN_SPEED * IIf( ::nAttack > 0 .AND. ::lOnGround, 0.3, 1 )
      IF ::nAttack == 0
         ::Face( nAxis )
      ENDIF
   ENDIF
   nStep := IIf( ::lOnGround, GROUND_ACCEL, AIR_ACCEL ) * nDt
   ::nVX := IIf( ::nVX < nTarget, Min( nTarget, ::nVX + nStep ), Max( nTarget, ::nVX - nStep ) )
   IF ::nJumpBuffer > 0 .AND. ::nCoyote > 0
      IF oInput:Held( "down" ) .AND. ::lOnGround .AND. ;
         oMap:Platform( oMap:Cell( ::CenterX() ), oMap:Cell( ::Bottom() ) )
         ::nDrop := DROP_TIME
         ::lDropThrough := .T.
      ELSE
         ::nVY := -JUMP_SPEED
         ::lJumping := .T.
         ::lLanding := .F.
      ENDIF
      ::nCoyote := 0
      ::nJumpBuffer := 0
   ENDIF
   IF ::lJumping .AND. ! oInput:Held( "jump" ) .AND. ::nVY < -JUMP_CUT // a jump let go early: a lower one
      ::nVY := -JUMP_CUT
   ENDIF
   ::lJumping := ::lJumping .AND. ::nVY < 0
RETURN NIL

METHOD Animate() CLASS Player
   LOCAL h := ::hAnims
   DO CASE
   CASE ::lDead
      ::oAnimator:Play( h[ "dead" ] )
   CASE ::nAttack > 0
      ::oAnimator:Play( h[ "attack" ] )
   CASE ! ::lOnGround
      ::lLanding := .F.
      ::oAnimator:Play( h[ IIf( ::nVY < -70, "rise", IIf( ::nVY < 70, "apex", "fall" ) ) ] )
   CASE ::lLanding .AND. ! ( ::oAnimator:Is( h[ "land" ] ) .AND. ::oAnimator:lDone )
      ::oAnimator:Play( h[ "land" ] )
   OTHERWISE
      ::lLanding := .F.
      ::oAnimator:Play( h[ IIf( Abs( ::nVX ) > 12, "run", "idle" ) ] )
   ENDCASE
RETURN NIL

// The sword's reach while the swing cuts (its frames 2 to 5), in front of the hero: { x, y, w, h }, or NIL.
METHOD AttackBox() CLASS Player
   IF ::nAttack == 0 .OR. ! ::oAnimator:Is( ::hAnims[ "attack" ] ) .OR. ::oAnimator:nIndex < 2 .OR. ;
      ::oAnimator:nIndex > 5
      RETURN NIL
   ENDIF
RETURN { IIf( ::lFacingLeft, ::nX - 30, ::nX + ::nW ), ::nY + 6, 30, 28 }

// Whether the swing reaches `oEnemy` for the first time (a swing hurts each creature once).
METHOD Struck( oEnemy ) CLASS Player
   LOCAL aBox := ::AttackBox()
   IF aBox == NIL .OR. AScan( ::aStruck, {| o | o == oEnemy } ) > 0
      RETURN .F.
   ENDIF
   IF aBox[ 1 ] < oEnemy:nX + oEnemy:nW .AND. oEnemy:nX < aBox[ 1 ] + aBox[ 3 ] .AND. ;
      aBox[ 2 ] < oEnemy:nY + oEnemy:nH .AND. oEnemy:nY < aBox[ 2 ] + aBox[ 4 ]
      AAdd( ::aStruck, oEnemy )
      RETURN .T.
   ENDIF
RETURN .F.

// Hurt by `nDamage` from `nFromX`: thrown away from it, unhurt for a while; dead at no health. .F. while unhurt.
METHOD Hurt( nDamage, nFromX ) CLASS Player
   IF ::Invulnerable()
      RETURN .F.
   ENDIF
   ::nHp -= nDamage
   IF ::nHp <= 0
      ::Kill()
   ELSE
      ::nHurt := HURT_TIME
      ::nBlink := HURT_TIME
      ::nAttack := 0
      ::nVX := IIf( nFromX < ::CenterX(), 1, -1 ) * 150
      ::nVY := -200
   ENDIF
RETURN .T.

METHOD Kill() CLASS Player
   IF ! ::lDead
      ::lDead := .T.
      ::nHp := 0
      ::nBlink := 0
      ::oAnimator:Play( ::hAnims[ "dead" ], .T. )
   ENDIF
RETURN NIL
